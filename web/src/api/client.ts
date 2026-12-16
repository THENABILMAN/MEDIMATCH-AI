import { supabase } from '../lib/supabase'
import type {
  AdminBillingCharge,
  AdminPayment,
  AdminPaymentView,
  AdminDoctor,
  AdminPatient,
  AdminPharmacy,
  Appointment,
  AssistantRow,
  AssistedDoctor,
  AuditLog,
  BillingPlan,
  BillingPricing,
  Cart,
  CartAdd,
  Coupon,
  CouponOffer,
  DeliveryRegion,
  ChamberSchedule,
  ChamberStatusUpdate,
  Closure,
  ChargeStatus,
  ChatReply,
  Conversation,
  DayBoard,
  DeskMessage,
  DeskThread,
  ConversationDetail,
  DoctorCredential,
  DoctorProfile,
  DoctorProfileInput,
  DoctorSearchParams,
  DoctorSearchResult,
  LabReport,
  MedicalRecord,
  MedicineOrder,
  MyBilling,
  PatientDetail,
  OrderInput,
  OrderStep,
  OrderView,
  PatientSummary,
  Pharmacy,
  PharmacyMedicine,
  PharmacyOrder,
  PharmacySettings,
  PrescriptionRead,
  ReadLine,
  RecordInput,
  SerialDay,
  Page,
  Payment,
  PaymentInfo,
  PaymentSubmission,
  Specialty,
  TableParams,
  UserProfile,
  UserRole,
  VerificationEvent,
  VerificationStatus,
} from '../types'

const API_BASE = import.meta.env.VITE_API_BASE_URL || 'http://localhost:8000'

/** A request the server answered with an error. `message` is safe to show. */
export class ApiError extends Error {
  readonly status: number

  constructor(status: number, message: string) {
    super(message)
    this.name = 'ApiError'
    this.status = status
  }
}

/** The request never reached the server. */
export class NetworkError extends Error {
  constructor() {
    super('The server could not be reached.')
    this.name = 'NetworkError'
  }
}

function errorDetail(body: unknown, status: number): string {
  const detail = (body as { detail?: unknown } | null)?.detail
  if (typeof detail === 'string') return detail
  if (Array.isArray(detail)) {
    const first = detail[0] as { msg?: string } | undefined
    if (first?.msg) return first.msg
  }
  return `Request failed with status ${status}`
}

async function authHeader(): Promise<Record<string, string>> {
  const { data } = await supabase.auth.getSession()
  const token = data.session?.access_token
  const headers: Record<string, string> = token ? { Authorization: `Bearer ${token}` } : {}
  // On the public site the API shares the page's address, and ngrok's free plan answers with a
  // warning page instead unless this header is sent
  if (API_BASE.startsWith('/')) headers['ngrok-skip-browser-warning'] = '1'
  return headers
}

async function request<T>(path: string, options: RequestInit = {}): Promise<T> {
  const headers: Record<string, string> = {
    ...(await authHeader()),
    ...(options.headers as Record<string, string> | undefined),
  }
  if (options.body && !(options.body instanceof FormData)) {
    headers['Content-Type'] = 'application/json'
  }
  let res: Response
  try {
    res = await fetch(`${API_BASE}${path}`, { ...options, headers })
  } catch {
    throw new NetworkError()
  }

  if (!res.ok) {
    const body: unknown = await res.json().catch(() => null)
    throw new ApiError(res.status, errorDetail(body, res.status))
  }
  if (res.status === 204) return undefined as T
  return res.json() as Promise<T>
}

function query(params: object): string {
  const search = new URLSearchParams()
  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined && value !== null && value !== '') search.set(key, String(value))
  }
  const text = search.toString()
  return text ? `?${text}` : ''
}

const json = (method: string, body?: unknown): RequestInit => ({
  method,
  body: body === undefined ? undefined : JSON.stringify(body),
})

export interface RegisterInput {
  email: string
  password: string
  full_name: string
  phone?: string
}

export const api = {
  auth: {
    registerPatient: (data: RegisterInput) => request<unknown>('/auth/register-patient', json('POST', data)),
    registerDoctor: (data: RegisterInput) => request<unknown>('/auth/register-doctor', json('POST', data)),
    becomeDoctor: () => request<unknown>('/auth/become-doctor', json('POST')),
    getMe: () => request<UserProfile>('/me'),
    updateMe: (data: { full_name?: string; phone?: string; ai_consent?: boolean }) =>
      request<UserProfile>('/me', json('PATCH', data)),
    deleteChatHistory: () => request<{ conversations_deleted: number }>('/me/conversations', json('DELETE')),
    closeAccount: () => request<{ message: string }>('/me', json('DELETE')),
  },

  chat: {
    createConversation: (title: string) => request<Conversation>('/chat/conversations', json('POST', { title })),
    listConversations: () => request<Conversation[]>('/chat/conversations'),
    getConversation: (id: string) => request<ConversationDetail>(`/chat/conversations/${id}`),
    sendMessage: (conversationId: string, content: string) =>
      request<ChatReply>(`/chat/conversations/${conversationId}/messages`, json('POST', { content })),
  },

  specialties: {
    list: () => request<Specialty[]>('/specialties'),
  },

  doctors: {
    search: (params: DoctorSearchParams) => request<DoctorSearchResult>(`/doctors/search${query(params)}`),
    getById: (id: string) => request<DoctorProfile>(`/doctors/${id}`),
    getDays: (doctorId: string) => request<SerialDay[]>(`/doctors/${doctorId}/days`),
    getMyProfile: () => request<DoctorProfile>('/doctors/me/profile'),
    updateMyProfile: (data: DoctorProfileInput) => request<DoctorProfile>('/doctors/me/profile', json('PUT', data)),
    getMyCredentials: () => request<DoctorCredential[]>('/doctors/me/credentials'),
    getCredentialUrl: (id: string) => request<{ url: string }>(`/doctors/credentials/${id}/url`),
    getVerificationHistory: () => request<VerificationEvent[]>('/doctors/me/verification-history'),
    getSchedule: () => request<ChamberSchedule>('/doctors/me/schedule'),
    saveSchedule: (schedule: ChamberSchedule) => request<ChamberSchedule>('/doctors/me/schedule', json('PUT', schedule)),
    getClosures: () => request<Closure[]>('/doctors/me/closures'),
    closeDate: (closure: Closure) => request<Closure[]>('/doctors/me/closures', json('POST', closure)),
    reopenDate: (day: string) => request<Closure[]>(`/doctors/me/closures/${day}`, json('DELETE')),
  },

  appointments: {
    book: (doctorId: string, visitDate: string) =>
      request<Appointment>('/appointments', json('POST', { doctor_id: doctorId, visit_date: visitDate })),
    getMy: () => request<Appointment[]>('/appointments/me'),
    noShow: (id: string) => request<Appointment>(`/appointments/${id}/no-show`, json('POST')),
    cancel: (id: string, reason?: string) =>
      request<Appointment>(`/appointments/${id}/cancel`, json('POST', { reason: reason || null })),
    complete: (id: string) => request<Appointment>(`/appointments/${id}/complete`, json('POST')),
    payDeposit: (id: string, payment: PaymentSubmission) =>
      request<Appointment>(`/appointments/${id}/payment`, json('POST', payment)),
  },

  records: {
    mine: () => request<MedicalRecord[]>('/records/me'),
    unread: () => request<{ unread: number }>('/records/me/unread'),
    get: (id: string) => request<MedicalRecord>(`/records/${id}`),
    create: (data: RecordInput & { patient_id: string; appointment_id?: string | null }) =>
      request<MedicalRecord>('/records', json('POST', data)),
    update: (id: string, data: RecordInput) => request<MedicalRecord>(`/records/${id}`, json('PUT', data)),
    remove: (id: string) => request<void>(`/records/${id}`, json('DELETE')),
    send: (id: string) => request<MedicalRecord>(`/records/${id}/send`, json('POST')),
    correct: (id: string) => request<MedicalRecord>(`/records/${id}/correct`, json('POST')),
    uploadReport: (id: string, file: File, note: string) => {
      const form = new FormData()
      form.append('file', file)
      if (note.trim()) form.append('note', note.trim())
      return request<LabReport>(`/records/${id}/reports`, { method: 'POST', body: form })
    },
    reportUrl: (reportId: string) => request<{ url: string }>(`/records/reports/${reportId}/url`),
    patients: () => request<PatientSummary[]>('/doctors/me/patients'),
    patient: (id: string) => request<PatientDetail>(`/doctors/me/patients/${id}`),
  },

  assistants: {
    list: () => request<AssistantRow[]>('/doctors/me/assistants'),
    invite: (email: string) => request<AssistantRow[]>('/doctors/me/assistants', json('POST', { email })),
    remove: (id: string) => request<AssistantRow[]>(`/doctors/me/assistants/${id}`, json('DELETE')),
    claim: () => request<{ role: UserRole; linked: number }>('/assistant/claim', json('POST')),
    doctors: () => request<AssistedDoctor[]>('/assistant/doctors'),
  },

  chamber: {
    board: (doctorId: string, day: string) => request<DayBoard>(`/chamber/${doctorId}/days/${day}`),
    setStatus: (doctorId: string, day: string, update: ChamberStatusUpdate) =>
      request<DayBoard>(`/chamber/${doctorId}/days/${day}/status`, json('PUT', update)),
    serialDays: (doctorId: string) => request<SerialDay[]>(`/chamber/${doctorId}/serial-days`),
    closures: (doctorId: string) => request<Closure[]>(`/chamber/${doctorId}/closures`),
    closeDate: (doctorId: string, closure: Closure) =>
      request<Closure[]>(`/chamber/${doctorId}/closures`, json('POST', closure)),
    reopenDate: (doctorId: string, day: string) =>
      request<Closure[]>(`/chamber/${doctorId}/closures/${day}`, json('DELETE')),
    move: (appointmentId: string, direction: 'up' | 'down' | 'end') =>
      request<DayBoard>(`/chamber/appointments/${appointmentId}/move`, json('POST', { direction })),
    reschedule: (appointmentId: string, visitDate: string) =>
      request<Appointment>(`/chamber/appointments/${appointmentId}/reschedule`, json('POST', { visit_date: visitDate })),
    complete: (appointmentId: string) => request<Appointment>(`/chamber/appointments/${appointmentId}/complete`, json('POST')),
    noShow: (appointmentId: string) => request<Appointment>(`/chamber/appointments/${appointmentId}/no-show`, json('POST')),
    cancel: (appointmentId: string) => request<Appointment>(`/chamber/appointments/${appointmentId}/cancel`, json('POST')),
  },

  desk: {
    threads: () => request<DeskThread[]>('/desk/threads'),
    unread: () => request<{ unread: number }>('/desk/unread'),
    open: (doctorId: string) => request<DeskThread>('/desk/threads', json('POST', { doctor_id: doctorId })),
    inbox: (doctorId: string) => request<DeskThread[]>(`/desk/inbox/${doctorId}`),
    messages: (threadId: string, after?: string) =>
      request<DeskMessage[]>(`/desk/threads/${threadId}/messages${query({ after })}`),
    send: (threadId: string, body: string) =>
      request<DeskMessage>(`/desk/threads/${threadId}/messages`, json('POST', { body })),
  },

  medicines: {
    uploadPrescription: (file: Blob) => {
      const form = new FormData()
      form.append('file', file, 'prescription.jpg')
      return request<PrescriptionRead>('/prescriptions', { method: 'POST', body: form })
    },
    prescription: (id: string) => request<PrescriptionRead>(`/prescriptions/${id}`),
    prescriptionUrl: (id: string) => request<{ url: string }>(`/prescriptions/${id}/url`),
    fromRecord: (recordId: string) => request<ReadLine[]>(`/prescriptions/from-record/${recordId}`),
    search: (search: string) => request<PharmacyMedicine[]>(`/medicines${query({ search })}`),
    alternatives: (id: string) => request<PharmacyMedicine[]>(`/medicines/${id}/alternatives`),
    cart: () => request<Cart>('/cart'),
    addToCart: (items: CartAdd[]) => request<Cart>('/cart/items', json('POST', { items })),
    changeItem: (id: string, change: { quantity?: number; swap_to?: string }) =>
      request<Cart>(`/cart/items/${id}`, json('PATCH', change)),
    removeItem: (id: string) => request<Cart>(`/cart/items/${id}`, json('DELETE')),
    deliveryAreas: () => request<DeliveryRegion[]>('/medicines/delivery-areas'),
    checkCoupon: (code: string) => request<CouponOffer>('/cart/coupon', json('POST', { code })),
    placeOrder: (order: OrderInput) => request<MedicineOrder>('/orders', json('POST', order)),
    orders: () => request<MedicineOrder[]>('/orders/me'),
    order: (id: string) => request<MedicineOrder>(`/orders/${id}`),
    cancelOrder: (id: string, reason: string) => request<MedicineOrder>(`/orders/${id}/cancel`, json('POST', { reason })),
    repeatOrder: (id: string) => request<Cart>(`/orders/${id}/repeat`, json('POST')),
    stopMonthly: (id: string) => request<MedicineOrder>(`/orders/${id}/stop-monthly`, json('POST')),
  },

  pharmacy: {
    me: () => request<Pharmacy>('/pharmacy/me'),
    save: (settings: PharmacySettings) => request<Pharmacy>('/pharmacy/me', json('PUT', settings)),
    waiting: () => request<{ waiting: number }>('/pharmacy/orders/waiting'),
    orders: (view: OrderView) => request<MedicineOrder[]>(`/pharmacy/orders${query({ view })}`),
    order: (id: string) => request<PharmacyOrder>(`/pharmacy/orders/${id}`),
    step: (id: string, step: OrderStep) => request<PharmacyOrder>(`/pharmacy/orders/${id}/${step}`, json('POST')),
    reject: (id: string, reason: string, moneyReceived: boolean) =>
      request<PharmacyOrder>(`/pharmacy/orders/${id}/reject`, json('POST', { reason, money_received: moneyReceived })),
    refund: (id: string, transactionId: string | null) =>
      request<PharmacyOrder>(
        `/pharmacy/orders/${id}/refund`,
        json('POST', transactionId ? { transaction_id: transactionId } : { never_received: true })
      ),
    coupons: () => request<Coupon[]>('/pharmacy/coupons'),
    addCoupon: (coupon: Omit<Coupon, 'id'>) => request<Coupon[]>('/pharmacy/coupons', json('POST', coupon)),
    removeCoupon: (id: string) => request<Coupon[]>(`/pharmacy/coupons/${id}`, json('DELETE')),
    medicines: (params: { search?: string; limit: number; offset: number }) =>
      request<Page<PharmacyMedicine>>(`/pharmacy/medicines${query(params)}`),
    saveMedicine: (id: string, data: { price_bdt: number; in_stock: boolean }) =>
      request<PharmacyMedicine>(`/pharmacy/medicines/${id}`, json('PUT', data)),
  },

  payments: {
    info: () => request<PaymentInfo>('/billing/payment-info'),
    mine: () => request<Payment[]>('/billing/me/payments'),
    payDues: (payment: PaymentSubmission) => request<Payment>('/billing/me/payments', json('POST', payment)),
    adminList: (params: { view: AdminPaymentView; limit: number; offset: number }) =>
      request<Page<AdminPayment>>(`/admin/payments${query(params)}`),
    verify: (id: string, note?: string) =>
      request<AdminPayment>(`/admin/payments/${id}/verify`, json('POST', { note: note || null })),
    reject: (id: string, note: string) => request<AdminPayment>(`/admin/payments/${id}/reject`, json('POST', { note })),
    refund: (id: string, transactionId: string) =>
      request<AdminPayment>(`/admin/payments/${id}/refund`, json('POST', { transaction_id: transactionId })),
  },

  billing: {
    pricing: () => request<BillingPricing>('/billing/pricing'),
    mine: () => request<MyBilling>('/billing/me'),
    choosePlan: (plan: BillingPlan) => request<MyBilling>('/billing/me/plan', json('PUT', { plan })),
  },
  admin: {
    pharmacies: () => request<AdminPharmacy[]>('/admin/pharmacies'),
    invitePharmacyStaff: (pharmacyId: string, email: string) =>
      request<AdminPharmacy[]>(`/admin/pharmacies/${pharmacyId}/staff`, json('POST', { email })),
    removePharmacyStaff: (id: string) => request<AdminPharmacy[]>(`/admin/pharmacies/staff/${id}`, json('DELETE')),
    savePricing: (data: BillingPricing) => request<BillingPricing>('/admin/billing/pricing', json('PUT', data)),
    listCharges: (params: { status?: ChargeStatus; limit: number; offset: number }) =>
      request<Page<AdminBillingCharge>>(`/admin/billing/charges${query(params)}`),
    settleCharge: (id: string, status: ChargeStatus) =>
      request<AdminBillingCharge>(`/admin/billing/charges/${id}/settle`, json('POST', { status })),
    listDoctors: (params: TableParams & { status?: VerificationStatus }) =>
      request<Page<AdminDoctor>>(`/admin/doctors${query(params)}`),
    listPatients: (params: TableParams & { search?: string }) =>
      request<Page<AdminPatient>>(`/admin/patients${query(params)}`),
    approveDoctor: (id: string) => request<unknown>(`/admin/doctors/${id}/approve`, json('POST', {})),
    rejectDoctor: (id: string, reason: string) =>
      request<unknown>(`/admin/doctors/${id}/reject`, json('POST', { reason })),
    suspendDoctor: (id: string, reason: string) =>
      request<unknown>(`/admin/doctors/${id}/suspend`, json('POST', { reason })),
    createSpecialty: (data: { name: string; description?: string }) =>
      request<Specialty>('/admin/specialties', json('POST', data)),
    updateSpecialty: (id: string, data: { name: string; description?: string }) =>
      request<Specialty>(`/admin/specialties/${id}`, json('PUT', data)),
    deleteSpecialty: (id: string) => request<unknown>(`/admin/specialties/${id}`, json('DELETE')),
    listAuditLogs: (params: { limit: number; offset: number; action?: string; date_from?: string; date_to?: string }) =>
      request<Page<AuditLog>>(`/admin/audit-logs${query(params)}`),
  },
}

/** Uploads a credential with XHR, because fetch cannot report upload progress. */
export async function uploadCredential(
  file: File,
  documentType: string,
  onProgress: (percent: number) => void
): Promise<DoctorCredential> {
  const headers = await authHeader()
  const form = new FormData()
  form.append('document_type', documentType)
  form.append('file', file)

  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest()
    xhr.open('POST', `${API_BASE}/doctors/me/credentials`)
    for (const [name, value] of Object.entries(headers)) xhr.setRequestHeader(name, value)
    xhr.upload.onprogress = (event) => {
      if (event.lengthComputable) onProgress(Math.round((event.loaded / event.total) * 100))
    }
    xhr.onerror = () => reject(new NetworkError())
    xhr.onload = () => {
      let body: unknown = null
      try {
        body = JSON.parse(xhr.responseText)
      } catch {
        // A non-JSON failure falls through to the status message
      }
      if (xhr.status >= 200 && xhr.status < 300) resolve(body as DoctorCredential)
      else reject(new ApiError(xhr.status, errorDetail(body, xhr.status)))
    }
    xhr.send(form)
  })
}
