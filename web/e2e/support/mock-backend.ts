import type { Page, Route } from '@playwright/test'
import type {
  AdminBillingCharge,
  AdminDoctor,
  Appointment,
  AuditLog,
  BillingPlan,
  BillingPricing,
  ChamberSchedule,
  Closure,
  ChatMessage,
  AssistantRow,
  DayBoard,
  DeskMessage,
  DeskThread,
  DoctorCredential,
  DoctorProfile,
  MedicalRecord,
  Payment,
  PaymentInfo,
  SerialDay,
  Specialty,
  UserProfile,
  UserRole,
  VerificationEvent,
} from '../../src/types'
import { appointmentFor, buildDays, CRISIS_REPLY, DISCLAIMER, DOCTORS, EMERGENCY_REPLY, SPECIALTIES, USERS } from './fixtures'
import { MockPharmacy } from './mock-pharmacy'

const API = 'http://api.test'
const AUTH = 'http://supabase.test/auth/v1'
const STORAGE_KEY = 'sb-supabase-auth-token'
const PAYMENT_INFO: PaymentInfo = {
  pay_to_number: '019xxxxxxxx',
  methods: ['bkash', 'nagad'],
  deposit_percent: 10,
  patient_refund_percent: 50,
  hold_minutes: 30,
  refund_hours: 24,
}
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' }

interface Options {
  role?: UserRole
  signedIn?: boolean
  consent?: boolean
  doctorStatus?: DoctorProfile['verification_status']
  emptyDoctorProfile?: boolean
  empty?: boolean
}

function session(user: UserProfile) {
  const body = Buffer.from(JSON.stringify({ sub: user.id, exp: 4102444800 })).toString('base64url')
  return {
    access_token: `eyJhbGciOiJIUzI1NiJ9.${body}.sig`,
    refresh_token: 'refresh',
    token_type: 'bearer',
    expires_in: 3600000,
    expires_at: 4102444800,
    user: { id: user.id, email: user.email, aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {} },
  }
}

/** A small stateful stand-in for the API and Supabase Auth. */
export class MockBackend {
  user: UserProfile
  specialties: Specialty[] = structuredClone(SPECIALTIES)
  doctors: DoctorProfile[] = structuredClone(DOCTORS)
  /** Each bookable doctor's coming chamber days */
  days: Record<string, SerialDay[]> = {}
  schedule: ChamberSchedule = {
    days: [6, 0, 1].map((weekday) => ({ weekday, start_time: '16:00', max_serials: 30, minutes_per_patient: 10 })),
  }
  closures: Closure[] = []
  appointments: Appointment[] = []
  messages: ChatMessage[] = []
  credentials: DoctorCredential[] = []
  auditLogs: AuditLog[] = []
  history: VerificationEvent[] = []
  mine: DoctorProfile
  pending: AdminDoctor[]
  pricing: BillingPricing = { booking_fee_bdt: null, subscription_monthly_bdt: null }
  billingPlan: BillingPlan | null = null
  payments: Payment[] = []

  newPayment(body: Record<string, unknown>, amount: number, appointmentId: string | null): Payment {
    return {
      id: `pay-${Date.now()}`,
      purpose: 'appointment_deposit',
      appointment_id: appointmentId,
      amount_bdt: amount,
      method: body.method as Payment['method'],
      sender_number: String(body.sender_number),
      transaction_id: String(body.transaction_id).toUpperCase(),
      status: 'pending',
      review_note: null,
      reviewed_at: null,
      refund_bdt: null,
      refund_due_by: null,
      refund_transaction_id: null,
      refunded_at: null,
      created_at: new Date().toISOString(),
    }
  }
  records: MedicalRecord[] = []

  newRecord(changes: Partial<MedicalRecord>): MedicalRecord {
    return {
      id: `r-${this.records.length + 1}`,
      status: 'sent',
      doctor: {
        id: 'd0',
        full_name: USERS.doctor.full_name,
        specialties: ['Neurology'],
        qualifications: ['MBBS', 'FCPS (Medicine)'],
        clinic_name: 'Square Hospital',
        city: 'Dhaka',
        bmdc_number: 'A41234',
      },
      patient: { id: USERS.patient.id, full_name: USERS.patient.full_name },
      appointment_id: null,
      visit_time: '2026-11-28T04:00:00Z',
      diagnosis: 'Most likely a migraine. No sign of anything more serious.',
      medicines: [
        { name: 'Napa Extend 665 mg', dose: '1 tablet', frequency: '1+0+1', duration: '5 days', instructions: 'After meals' },
        { name: 'Domperidone 10 mg', dose: '1 tablet', frequency: '1+1+1', duration: '3 days', instructions: 'Before meals' },
      ],
      tests: [{ name: 'CBC', note: '' }],
      advice: 'Sleep at regular times, drink plenty of water and keep a headache diary.',
      follow_up_date: '2026-12-15',
      sent_at: '2026-11-28T06:00:00Z',
      read_at: null,
      replaces_id: null,
      replaced_by_id: null,
      created_at: '2026-11-28T05:00:00Z',
      updated_at: null,
      reports: [],
      ...changes,
    }
  }

  patientSummary() {
    return {
      id: USERS.patient.id,
      full_name: USERS.patient.full_name,
      phone: '+8801711000002',
      visits: this.appointments.length,
      last_visit: '2026-11-28T04:00:00Z',
      next_visit: this.appointments[0]?.start_time ?? null,
      records: this.records.length,
      new_reports: 1,
    }
  }

  /** Hands out the next serial on a day, as the real booking function does. */
  take(doctorProfile: DoctorProfile, day: SerialDay, patient: UserProfile, status: Appointment['status']): Appointment {
    const created: Appointment = {
      ...appointmentFor(doctorProfile, day, patient),
      status,
      deposit_bdt: Math.ceil((doctorProfile.consultation_fee ?? 1000) / 10),
      hold_expires_at: status === 'pending_payment' ? new Date(Date.now() + 30 * 60 * 1000).toISOString() : null,
      payment: null,
    }
    day.next_serial += 1
    day.serials_left -= 1
    return created
  }

  assistants: AssistantRow[] = []
  /** The doctor's chamber on a day it is open: one patient with the doctor and one waiting. */
  startChamber() {
    this.startQueue(0, 5)
    const [current] = this.appointments
    this.appointments.push({
      ...current,
      id: 'next-in-line',
      serial_no: 6,
      patients_ahead: 1,
      patient: { id: 'patient-2', full_name: 'Salma Begum', phone: '+8801710000009' },
    } as Appointment)
  }

  /** Opens the chamber of the patient's first visit, with this many patients still ahead. */
  startQueue(ahead: number, serial = 7) {
    const opened = Date.now() - 60 * 60 * 1000
    Object.assign(this.appointments[0], {
      serial_no: serial,
      now_serving: serial - ahead,
      patients_ahead: ahead,
      chamber_status: 'in_chamber',
      delay_minutes: 10,
      session_start: new Date(opened).toISOString(),
      visit_date: new Date(opened + 6 * 60 * 60 * 1000).toISOString().slice(0, 10),
      start_time: new Date(Date.now() + ahead * 10 * 60 * 1000).toISOString(),
    })
  }

  board: Omit<DayBoard, 'day'> = {
    doctor_id: 'd0',
    sits: true,
    closed: false,
    status: 'in_chamber',
    back_at: null,
    delay_minutes: 0,
    note: null,
    session_start: null,
    minutes_per_patient: 10,
    max_serials: 30,
    now_serving: 1,
    entries: [],
  }
  threads: DeskThread[] = []
  deskMessages: DeskMessage[] = []
  charges: AdminBillingCharge[] = []
  chips: { label: string }[] = []
  turn = 0
  delayMs = 0
  shop: MockPharmacy

  constructor(private page: Page, private options: Options) {
    this.user = structuredClone(USERS[options.role ?? 'patient'])
    this.shop = new MockPharmacy(options.empty)
    if (options.consent === false) this.user.ai_consent_at = null
    if (!options.empty) {
      for (const item of this.doctors.filter((doctor) => doctor.listing_source !== 'directory')) this.days[item.id] = buildDays()
      this.days.d0 = buildDays()
    }
    if (options.empty) this.doctors = []

    this.mine = {
      ...structuredClone(DOCTORS[0]),
      id: 'd0',
      user_id: USERS.doctor.id,
      full_name: USERS.doctor.full_name,
      verification_status: options.doctorStatus ?? 'approved',
    }
    if (options.emptyDoctorProfile) {
      Object.assign(this.mine, { bio: null, qualifications: [], clinic_name: null, consultation_fee: 0, years_experience: 0, specialties: [] })
    }

    this.pending = options.empty
      ? []
      : [
          { ...structuredClone(DOCTORS[1]), id: 'p1', full_name: 'Dr. Jamil Pending', verification_status: 'pending', phone: '+8801711000001', credentials: [
            { id: 'c1', doctor_id: 'p1', file_path: 'u/1111_bmdc_registration.pdf', document_type: 'bmdc_license', uploaded_at: '2026-10-20T04:00:00Z' },
          ] },
          { ...structuredClone(DOCTORS[3]), id: 'p2', full_name: 'Dr. Zubaida Pending', verification_status: 'pending', phone: null, credentials: [] },
          { ...structuredClone(DOCTORS[0]), id: 'p3', full_name: 'Dr. Rafiqul Suspended', verification_status: 'suspended', credentials: [] },
        ]

    this.auditLogs = options.empty
      ? []
      : [
          { id: 'l1', actor_id: USERS.admin.id, action: 'APPROVE_DOCTOR', target_type: 'doctor_profiles', target_id: 'd1', metadata: { old_status: 'pending', new_status: 'approved' }, created_at: '2026-10-28T06:00:00Z' },
          { id: 'l2', actor_id: USERS.patient.id, action: 'APPOINTMENT_BOOKED', target_type: 'appointment', target_id: 'a1', metadata: { serial_no: 3, doctor_id: 'd1' }, created_at: '2026-10-27T06:00:00Z' },
        ]
    this.history = options.empty
      ? []
      : [
          { action: 'CREATE_DOCTOR_PROFILE', created_at: '2026-09-01T04:00:00Z' },
          { action: 'REJECT_DOCTOR', created_at: '2026-09-03T04:00:00Z', reason: 'The BMDC certificate photo was too blurry to read.' },
          { action: 'APPROVE_DOCTOR', created_at: '2026-09-06T04:00:00Z' },
        ]

    if (!options.empty && this.user.role === 'patient') {
      this.appointments.push(this.take(this.doctors[0], this.days[this.doctors[0].id][0], this.user, 'booked'))
    }
    if (!options.empty && this.user.role === 'doctor') {
      this.appointments.push(this.take(this.mine, this.days.d0[1], USERS.patient, 'booked'))
    }
    if (!options.empty) {
      const names = ['Karim Uddin', 'Salma Begum', 'Rafi Hasan']
      this.board.entries = names.map((patient_name, index) => ({
        appointment_id: `q${index + 1}`,
        serial_no: index + 1,
        queue_position: index + 1,
        status: 'booked',
        patient_id: `pt${index + 1}`,
        patient_name,
        patient_phone: `+88017100000${index + 1}`,
        turn: null,
        ahead: index,
        deposit_checked: true,
      }))
      this.assistants = [
        { id: 'inv1', email: 'assistant@gmail.com', status: 'active', full_name: 'Rina Akter', invited_at: '2026-12-01T04:00:00Z', joined_at: '2026-12-01T05:00:00Z' },
        { id: 'inv2', email: 'helper@gmail.com', status: 'invited', full_name: null, invited_at: '2026-12-05T04:00:00Z', joined_at: null },
      ]
      this.threads = [
        { id: 't1', doctor_id: 'd0', doctor_name: USERS.doctor.full_name, patient_id: USERS.patient.id, patient_name: USERS.patient.full_name, last_message_at: '2026-12-10T09:00:00Z', last_message: 'Is the doctor in today?', unread: true },
      ]
      this.deskMessages = [
        { id: 'm1', thread_id: 't1', sender_role: 'notice', sender_name: null, body: 'The doctor is running 20 minutes late.', created_at: '2026-12-10T08:30:00Z' },
        { id: 'm2', thread_id: 't1', sender_role: 'patient', sender_name: USERS.patient.full_name, body: 'Is the doctor in today?', created_at: '2026-12-10T09:00:00Z' },
      ]
      for (const appointment of this.appointments) if (appointment.doctor) appointment.doctor.has_desk = true
    }
    if (!options.empty && this.user.role !== 'admin' && this.user.role !== 'assistant') {
      this.records.push(
        this.newRecord({
          id: 'r1',
          private_note: this.user.role === 'doctor' ? 'Ask about screen time at the next visit.' : undefined,
          reports: [
            { id: 'rep1', record_id: 'r1', file_name: 'cbc-result.jpg', content_type: 'image/jpeg', note: 'From Popular Diagnostic', seen_at: null, created_at: '2026-11-30T06:00:00Z' },
          ],
        })
      )
    }
  }

  async install() {
    const { page, options } = this
    if (options.signedIn !== false) {
      await page.addInitScript(
        ([key, value]) => localStorage.setItem(key, value),
        [STORAGE_KEY, JSON.stringify(session(this.user))]
      )
    }
    await page.route(`${AUTH}/**`, (route) => this.handleAuth(route))
    await page.route(`${API}/**`, (route) => this.handleApi(route))
  }

  private async handleAuth(route: Route) {
    const url = route.request().url()
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS })
    if (url.includes('/token')) return route.fulfill({ json: session(this.user), headers: CORS })
    if (url.includes('/logout')) return route.fulfill({ status: 204, headers: CORS })
    return route.fulfill({ json: session(this.user).user, headers: CORS })
  }

  private async handleApi(route: Route) {
    const request = route.request()
    const url = new URL(request.url())
    const method = request.method()
    if (method === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS })
    if (this.delayMs) await new Promise((resolve) => setTimeout(resolve, this.delayMs))

    const reply = (body: unknown, status = 200) => route.fulfill({ status, json: body, headers: CORS })
    const path = url.pathname
    const isJson = request.headers()['content-type']?.includes('application/json')
    const body = (isJson ? request.postDataJSON() : {}) as Record<string, string>

    if (path === '/me' && method === 'GET') return reply({ ...this.user, doctor_profile: this.user.role === 'doctor' ? this.mine : null })
    if (path === '/me' && method === 'PATCH') {
      if ('ai_consent' in body) this.user.ai_consent_at = body.ai_consent ? new Date().toISOString() : null
      Object.assign(this.user, { full_name: body.full_name ?? this.user.full_name, phone: body.phone ?? this.user.phone })
      return reply(this.user)
    }
    if (path === '/me/conversations') return reply({ conversations_deleted: 1 })
    if (path === '/me') return reply({ message: 'closed' })
    if (path === '/specialties') return reply(this.specialties)
    const desk = this.desk(path, method, body)
    if (desk !== undefined) return reply(desk.body, desk.status)
    const shop = this.shop.handle(url, method, body)
    if (shop !== undefined) return reply(shop.body, shop.status)

    if (path === '/doctors/search') return reply(this.search(url))
    if (path === '/doctors/me/profile') {
      if (method !== 'GET') {
        const input = request.postDataJSON() as Partial<DoctorProfile> & { specialty_ids: string[] }
        Object.assign(this.mine, input, {
          specialties: this.specialties.filter((item) => input.specialty_ids.includes(item.id)),
          verification_status: 'pending',
        })
      }
      return reply(this.mine)
    }
    if (path === '/doctors/me/credentials') {
      if (method === 'POST') {
        const type = /name="document_type"\r\n\r\n([^\r]+)/.exec(request.postData() ?? '')?.[1] ?? 'bmdc_license'
        const created = { id: `c${this.credentials.length + 10}`, doctor_id: 'd0', file_path: 'u/1111_bmdc.pdf', document_type: type, uploaded_at: new Date().toISOString() }
        this.credentials.push(created)
        return reply(created)
      }
      return reply(this.credentials)
    }
    if (path === '/doctors/me/verification-history') return reply(this.history)
    if (/^\/doctors\/credentials\/.+\/url$/.test(path)) return reply({ url: 'about:blank' })
    if (path === '/doctors/me/schedule') {
      if (method === 'PUT') this.schedule = request.postDataJSON() as ChamberSchedule
      return reply(this.schedule)
    }
    if (path === '/doctors/me/closures') {
      if (method === 'POST') {
        const closure = request.postDataJSON() as Closure
        this.closures.push(closure)
        for (const item of this.appointments) if (item.visit_date === closure.closed_on) item.status = 'cancelled'
      }
      return reply(this.closures)
    }
    if (path.startsWith('/doctors/me/closures/')) {
      this.closures = this.closures.filter((item) => item.closed_on !== path.split('/').pop())
      return reply(this.closures)
    }
    const doctorDays = /^\/doctors\/([^/]+)\/days$/.exec(path)
    if (doctorDays) return reply(this.days[doctorDays[1]] ?? [])
    const doctorDetail = /^\/doctors\/([^/]+)$/.exec(path)
    if (doctorDetail) {
      const found = this.doctors.find((item) => item.id === doctorDetail[1])
      return found ? reply(found) : reply({ detail: 'Doctor not found' }, 404)
    }

    if (path === '/chat/conversations') {
      if (method === 'POST') {
        this.messages = [{ id: 'm0', conversation_id: 'conv-1', sender: 'assistant', content: DISCLAIMER, created_at: new Date().toISOString() }]
        return reply(this.conversation(), 201)
      }
      return reply(this.messages.length ? [this.conversation()] : [])
    }
    if (path === '/chat/conversations/conv-1') return reply({ ...this.conversation(), messages: this.messages })
    if (path === '/chat/conversations/conv-1/messages') return reply(this.chat(body.content))

    if (path === '/appointments/me') return reply(this.appointments)
    if (path === '/appointments') {
      const day = this.days[body.doctor_id]?.find((item) => item.visit_date === body.visit_date)
      if (!day) return reply({ detail: 'The doctor does not sit on that day.' }, 400)
      if (day.serials_left === 0) return reply({ detail: 'All serials for that day are taken. Choose another day.' }, 409)
      const doctorProfile = this.doctors.find((item) => item.id === body.doctor_id) ?? this.doctors[0]
      // Taking a serial holds it until the deposit is paid and checked, as the real API does
      const created = this.take(doctorProfile, day, this.user, 'pending_payment')
      this.appointments.push(created)
      return reply(created, 201)
    }
    const deposit = /^\/appointments\/([^/]+)\/payment$/.exec(path)
    if (deposit) {
      const found = this.appointments.find((item) => item.id === deposit[1])
      if (!found) return reply({ detail: 'Appointment not found' }, 404)
      found.payment = this.newPayment(body, found.deposit_bdt ?? 100, found.id)
      found.hold_expires_at = null
      return reply(found)
    }
    const appointmentAction = /^\/appointments\/([^/]+)\/(cancel|complete|no-show)$/.exec(path)
    if (appointmentAction) {
      const found = this.appointments.find((item) => item.id === appointmentAction[1])
      const outcome = { cancel: 'cancelled', complete: 'completed', 'no-show': 'no_show' } as const
      if (found) found.status = outcome[appointmentAction[2] as keyof typeof outcome]
      return reply(found)
    }

    if (path === '/admin/doctors') {
      const status = url.searchParams.get('status')
      const all: AdminDoctor[] = [
        ...this.pending,
        ...this.doctors.map((item) => ({ ...item, credentials: [] })),
      ]
      const items = status ? all.filter((item) => item.verification_status === status) : all
      return reply({ items, total: items.length, limit: 25, offset: 0 })
    }
    const decision = /^\/admin\/doctors\/([^/]+)\/(approve|reject|suspend)$/.exec(path)
    if (decision) {
      const found = this.pending.find((item) => item.id === decision[1])
      if (found) found.verification_status = { approve: 'approved', reject: 'rejected', suspend: 'suspended' }[decision[2]] as DoctorProfile['verification_status']
      return reply({ ok: true })
    }
    if (path === '/admin/patients') {
      const items = this.options.empty
        ? []
        : [
            { id: 'pa1', full_name: 'Demo Patient Karim', phone: '+8801710000002', created_at: '2026-09-02T04:00:00Z', appointment_count: 3 },
            { id: 'pa2', full_name: 'Nusrat Jahan', phone: null, created_at: '2026-10-11T04:00:00Z', appointment_count: 0 },
          ]
      return reply({ items, total: items.length, limit: 25, offset: 0 })
    }
    if (path === '/admin/specialties' && method === 'POST') {
      const created = { id: `s${Date.now()}`, name: body.name, description: body.description }
      this.specialties.push(created)
      return reply(created, 201)
    }
    if (path.startsWith('/admin/specialties/')) {
      const id = path.split('/').pop()
      if (method === 'DELETE') this.specialties = this.specialties.filter((item) => item.id !== id)
      return reply({ ok: true })
    }
    if (path === '/billing/pricing') return reply(this.pricing)
    if (path === '/billing/me/plan') {
      this.billingPlan = body.plan as BillingPlan
      if (body.plan === 'subscription' && this.pricing.subscription_monthly_bdt) {
        this.charges.push({
          id: 'c1',
          kind: 'subscription',
          billing_month: '2026-11-01',
          amount_bdt: this.pricing.subscription_monthly_bdt,
          status: 'owed',
          created_at: '2026-11-06T06:00:00Z',
          settled_at: null,
          doctor_id: 'd1',
          doctor_name: 'Dr. Kazi Ahmed',
        })
      }
    }
    if (path === '/records/me/unread') return reply({ unread: this.records.filter((item) => !item.read_at).length })
    if (path === '/records/me') return reply(this.records.filter((item) => item.status === 'sent'))
    if (path === '/records' && method === 'POST') {
      const created = this.newRecord({ ...body, status: 'draft', sent_at: null } as unknown as Partial<MedicalRecord>)
      this.records.unshift(created)
      return reply(created, 201)
    }
    const recordPath = path.match(/^\/records\/([^/]+)(?:\/(send|correct))?$/)
    if (recordPath) {
      const record = this.records.find((item) => item.id === recordPath[1])
      if (!record) return reply({ detail: 'Record not found' }, 404)
      if (recordPath[2] === 'send') Object.assign(record, { status: 'sent', sent_at: new Date().toISOString() })
      else if (recordPath[2] === 'correct') {
        const draft = this.newRecord({ ...record, status: 'draft', sent_at: null, replaces_id: record.id })
        this.records.unshift(draft)
        return reply(draft)
      } else if (method === 'PUT') Object.assign(record, body)
      else if (this.user.role === 'patient') record.read_at ??= new Date().toISOString()
      return reply(record)
    }
    if (path === '/doctors/me/patients') return reply(this.options.empty ? [] : [this.patientSummary()])
    if (path.startsWith('/doctors/me/patients/')) {
      return reply({
        patient: this.patientSummary(),
        visits: this.appointments.map((item) => ({ appointment_id: item.id, status: item.status, start_time: item.start_time })),
        records: this.records,
      })
    }
    if (path === '/billing/payment-info') return reply(PAYMENT_INFO)
    if (path === '/billing/me/payments') {
      if (method === 'POST') {
        const owed = this.charges.filter((item) => item.status === 'owed').reduce((sum, item) => sum + item.amount_bdt, 0)
        const created = { ...this.newPayment(body, owed, null), purpose: 'doctor_dues' as const }
        this.payments.push(created)
        return reply(created, 201)
      }
      return reply(this.payments)
    }
    if (path === '/admin/payments') {
      const view = url.searchParams.get('view') ?? 'pending'
      const all = [
        ...this.payments,
        ...this.appointments.flatMap((item) => (item.payment ? [item.payment] : [])),
      ].map((payment) => ({
        ...payment,
        payer_id: 'p1',
        payer_name: 'Demo Patient Karim',
        payer_phone: '01710000002',
        doctor_name: 'Dr. Kazi Ahmed',
        appointment_start: null,
        appointment_status: null,
      }))
      const items = all.filter((item) =>
        view === 'pending' ? item.status === 'pending' : view === 'refunds' ? item.refund_bdt && !item.refunded_at : true
      )
      return reply({ items, total: items.length, limit: 25, offset: 0 })
    }
    const paymentAction = /^\/admin\/payments\/([^/]+)\/(verify|reject|refund)$/.exec(path)
    if (paymentAction) {
      const all = [...this.payments, ...this.appointments.flatMap((item) => (item.payment ? [item.payment] : []))]
      const found = all.find((item) => item.id === paymentAction[1])
      if (!found) return reply({ detail: 'Payment not found' }, 404)
      if (paymentAction[2] === 'refund') {
        found.refund_transaction_id = String(body.transaction_id).toUpperCase()
        found.refunded_at = new Date().toISOString()
      } else {
        found.status = paymentAction[2] === 'verify' ? 'verified' : 'rejected'
        found.review_note = (body.note as string | null) ?? null
      }
      return reply(found)
    }
    if (path.startsWith('/billing/me')) {
      const owed = this.charges.filter((item) => item.status === 'owed')
      return reply({
        plan: this.billingPlan,
        chosen_at: this.billingPlan ? '2026-11-06T06:00:00Z' : null,
        pricing: this.pricing,
        total_owed_bdt: owed.reduce((sum, item) => sum + item.amount_bdt, 0),
        charges: this.charges,
      })
    }
    if (path === '/admin/billing/pricing') {
      this.pricing = body as unknown as BillingPricing
      return reply(this.pricing)
    }
    if (path === '/admin/billing/charges') {
      return reply({ items: this.charges, total: this.charges.length, limit: 25, offset: 0 })
    }
    if (path.startsWith('/admin/billing/charges/')) {
      const charge = this.charges.find((item) => item.id === path.split('/')[4])
      if (!charge) return reply({ detail: 'Charge not found' }, 404)
      charge.status = body.status as AdminBillingCharge['status']
      return reply(charge)
    }
    if (path === '/admin/audit-logs') {
      return reply({ items: this.auditLogs, total: this.auditLogs.length, limit: 25, offset: 0 })
    }

    return reply({ detail: `Unmocked ${method} ${path}` }, 501)
  }

  /** The chamber desk: assistants, the day board and chat. Returns undefined for any other path. */
  private desk(path: string, method: string, body: Record<string, string>): { body: unknown; status?: number } | undefined {
    if (path === '/assistant/claim') return { body: { role: this.user.role, linked: 0 } }
    if (path === '/assistant/doctors') {
      return { body: [{ doctor_id: 'd0', full_name: USERS.doctor.full_name, clinic_name: this.mine.clinic_name, city: this.mine.city, specialties: ['Neurology'] }] }
    }
    if (path === '/doctors/me/assistants') {
      if (method === 'POST') {
        this.assistants.push({ id: `inv${this.assistants.length + 1}`, email: body.email, status: 'invited', full_name: null, invited_at: new Date().toISOString(), joined_at: null })
        return { body: this.assistants, status: 201 }
      }
      return { body: this.assistants }
    }
    const removal = /^\/doctors\/me\/assistants\/(.+)$/.exec(path)
    if (removal) {
      this.assistants = this.assistants.filter((row) => row.id !== removal[1])
      return { body: this.assistants }
    }
    const boardPath = /^\/chamber\/d0\/days\/([\d-]+)(\/status)?$/.exec(path)
    if (boardPath) {
      if (boardPath[2]) Object.assign(this.board, body)
      return { body: { ...this.board, day: boardPath[1], session_start: `${boardPath[1]}T10:00:00Z` } }
    }
    if (path === '/chamber/d0/serial-days') return { body: this.days.d0 ?? [] }
    if (path === '/chamber/d0/closures') return { body: [] }
    const action = /^\/chamber\/appointments\/(.+)\/(move|reschedule|complete|no-show|cancel)$/.exec(path)
    if (action) {
      const index = this.board.entries.findIndex((entry) => entry.appointment_id === action[1])
      const [entry] = this.board.entries.splice(index, 1)
      if (action[2] === 'move') {
        const to = body.direction === 'up' ? Math.max(0, index - 1) : body.direction === 'down' ? index + 1 : this.board.entries.length
        this.board.entries.splice(to, 0, entry)
        return { body: { ...this.board, day: dhakaToday() } }
      }
      if (action[2] === 'complete' || action[2] === 'no-show') {
        this.board.entries.splice(index, 0, { ...entry, status: action[2] === 'complete' ? 'completed' : 'no_show' })
      }
      return { body: { id: action[1], status: 'booked' } }
    }
    if (path === '/desk/unread') return { body: { unread: this.threads.filter((thread) => thread.unread).length } }
    if (path === '/desk/threads') {
      if (method === 'POST') return { body: this.threads[0], status: 201 }
      return { body: this.threads }
    }
    if (path === '/desk/inbox/d0') return { body: this.threads }
    const thread = /^\/desk\/threads\/(.+)\/messages$/.exec(path)
    if (thread) {
      if (method === 'POST') {
        const sender_role = this.user.role === 'patient' ? 'patient' : 'assistant'
        const message: DeskMessage = { id: `m${this.deskMessages.length + 1}`, thread_id: thread[1], sender_role, sender_name: this.user.full_name, body: body.body, created_at: new Date().toISOString() }
        this.deskMessages.push(message)
        return { body: message, status: 201 }
      }
      for (const item of this.threads) if (item.id === thread[1]) item.unread = false
      return { body: this.deskMessages.filter((message) => message.thread_id === thread[1]) }
    }
    return undefined
  }

  private conversation() {
    return { id: 'conv-1', patient_id: this.user.id, title: 'Symptom Consultation', created_at: '2026-11-03T08:00:00Z' }
  }

  private search(url: URL) {
    const specialty = url.searchParams.get('specialty')?.toLowerCase()
    const city = url.searchParams.get('city')?.toLowerCase()
    const maxFee = Number(url.searchParams.get('max_fee')) || Infinity
    const items = this.doctors.filter(
      (item) =>
        (item.consultation_fee ?? 0) <= maxFee &&
        (!city || (item.city ?? '').toLowerCase().includes(city)) &&
        (!specialty || item.specialties.some((entry) => entry.name.toLowerCase().includes(specialty)))
    )
    return { items, total: items.length, page: 1, page_size: 10, total_pages: 1 }
  }

  private chat(content: string) {
    const now = new Date().toISOString()
    this.messages.push({ id: `u${this.messages.length}`, conversation_id: 'conv-1', sender: 'patient', content, created_at: now })

    if (/end my life/i.test(content)) {
      return { conversation_id: 'conv-1', assistant_reply: CRISIS_REPLY, current_step: 'emergency_escalated', safety_status: 'emergency', is_emergency: true, recommendations: [], chips: [], safety_kind: 'self_harm' }
    }
    if (/chest pain|can't breathe/i.test(content)) {
      return { conversation_id: 'conv-1', assistant_reply: EMERGENCY_REPLY, current_step: 'emergency_escalated', safety_status: 'emergency', is_emergency: true, recommendations: [], chips: [], safety_kind: 'physical' }
    }

    this.turn += 1
    if (this.turn === 1) {
      return { conversation_id: 'conv-1', assistant_reply: 'How long have you been experiencing these symptoms (e.g. hours, days, weeks)?', current_step: 'ask_followup', safety_status: 'safe', is_emergency: false, recommendations: [], followup_field: 'duration', chips: this.chips, notes: { findings: ['headache', 'dizziness'], city: null, likely: null } }
    }
    const [first, second] = this.doctors
    const recommendations = [first, second].map((item, index) => ({
      ...item,
      match_score: 88 - index * 6,
      available_slots_count: 8,
      soonest_slot: this.days[item.id]?.find((day) => day.serials_left > 0)?.session_start,
      match_explanation: `Specializes in Neurology in Dhaka. Has ${item.years_experience} years of clinical experience.`,
    }))
    return {
      conversation_id: 'conv-1',
      assistant_reply: 'Thank you for sharing your symptoms. Based on what you described, I recommend consulting a specialist in **Neurology** in **Dhaka**.',
      current_step: 'completed',
      safety_status: 'safe',
      is_emergency: false,
      recommendations,
      notes: { findings: ['headache', 'dizziness', 'for 2 to 3 days'], city: 'Dhaka', likely: 'Migraine' },
    }
  }
}

function dhakaToday(): string {
  return new Date(Date.now() + 6 * 3600000).toISOString().slice(0, 10)
}

/** Fails the test if a page makes any request that isn't handled locally or mocked. */
export function trackProblems(page: Page) {
  const problems: string[] = []
  page.on('console', (message) => {
    if (message.type() === 'error') problems.push(`console: ${message.text()}`)
  })
  page.on('pageerror', (error) => problems.push(`pageerror: ${error.message}`))
  page.on('requestfailed', (request) => {
    if (!request.url().startsWith('about:')) problems.push(`failed: ${request.method()} ${request.url()}`)
  })
  page.on('response', (response) => {
    if (response.status() >= 500) problems.push(`status ${response.status()}: ${response.url()}`)
  })
  return problems
}

export async function setup(page: Page, options: Options = {}) {
  await page.route(/^https?:\/\/(?!localhost|api\.test|supabase\.test)/, (route) => route.abort())
  const backend = new MockBackend(page, options)
  await backend.install()
  return backend
}
