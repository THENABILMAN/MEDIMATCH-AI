export type UserRole = 'patient' | 'doctor' | 'assistant' | 'pharmacy' | 'admin'
export type VerificationStatus = 'pending' | 'approved' | 'rejected' | 'suspended'
export type AppointmentStatus = 'pending_payment' | 'booked' | 'cancelled' | 'completed' | 'no_show'

export interface Specialty {
  id: string
  name: string
  description?: string | null
}

export interface DoctorProfile {
  id: string
  user_id?: string
  full_name?: string | null
  bio?: string | null
  qualifications: string[]
  /** Null when not known. Doctors listed from a public directory often leave these out */
  years_experience: number | null
  consultation_fee: number | null
  clinic_name?: string | null
  city: string | null
  verification_status: VerificationStatus
  specialties: Specialty[]
  created_at?: string | null
  updated_at?: string | null
  /** "directory": listed from a public directory, not verified by Chikitsync, no online booking */
  listing_source?: ListingSource
  source_url?: string | null
  bmdc_number?: string | null
  designation?: string | null
  specialty_text?: string | null
}

export type ListingSource = 'registered' | 'directory' | 'partner'

export interface UserProfile {
  id: string
  email?: string | null
  role: UserRole
  full_name: string
  phone?: string | null
  doctor_profile?: DoctorProfile | null
  ai_consent_at?: string | null
  created_at?: string | null
}

export interface DoctorCredential {
  id: string
  doctor_id: string
  file_path: string
  document_type: string
  uploaded_at: string
}

export interface AdminDoctor extends DoctorProfile {
  phone?: string | null
  credentials: DoctorCredential[]
}

export interface AdminPatient {
  id: string
  full_name: string
  phone?: string | null
  created_at?: string | null
  appointment_count: number
}

/** A coming day patients can take a serial with a doctor. Times are ISO, Dhaka dates */
export interface SerialDay {
  visit_date: string
  session_start: string
  max_serials: number
  serials_left: number
  minutes_per_patient: number
  next_serial: number
}

/** One weekday the doctor sits. 0 is Sunday and 6 is Saturday; start_time is Dhaka time, HH:MM */
export interface ChamberDay {
  weekday: number
  start_time: string
  max_serials: number
  minutes_per_patient: number
}

export interface ChamberSchedule {
  days: ChamberDay[]
}

export interface Closure {
  closed_on: string
  reason?: string | null
}

export interface DoctorRecommendation {
  id: string
  user_id: string | null
  full_name: string
  specialties: Specialty[]
  bio?: string | null
  qualifications: string[]
  years_experience: number | null
  consultation_fee: number | null
  clinic_name?: string | null
  city: string | null
  match_score: number
  /** Serials left over the coming two weeks */
  available_slots_count: number
  /** When the doctor's next chamber with serials left opens */
  soonest_slot?: string | null
  match_explanation: string
  listing_source?: ListingSource
  online_booking?: boolean
  designation?: string | null
}

export interface Appointment {
  id: string
  patient_id: string
  doctor_id: string
  status: AppointmentStatus
  /** The chamber day, a Dhaka date */
  visit_date?: string | null
  serial_no?: number | null
  /** When the chamber opens that day */
  session_start?: string | null
  /** On the day, the serial the doctor is seeing now */
  now_serving?: number | null
  /** Where the serial is in the call order, which the chamber can change */
  queue_position?: number | null
  /** Waiting patients ahead in the call order */
  patients_ahead?: number | null
  chamber_status?: ChamberStatus | null
  /** When a doctor on a break or away is expected back */
  back_at?: string | null
  delay_minutes?: number
  chamber_note?: string | null
  created_at: string
  updated_at?: string | null
  /** The estimated turn, worked out from the serial */
  start_time?: string | null
  end_time?: string | null
  doctor?: {
    id: string
    full_name: string
    clinic_name?: string | null
    city: string | null
    consultation_fee: number | null
    specialties: string[]
    /** Only a doctor with an account has a chamber desk to message */
    has_desk?: boolean
  } | null
  patient?: {
    id: string
    full_name: string
    phone?: string | null
    email?: string | null
  } | null
  /** Taka the patient pays by bKash or Nagad to confirm the visit */
  deposit_bdt?: number | null
  /** When an unpaid hold is released. Null once a transaction ID was sent */
  hold_expires_at?: string | null
  cancelled_by?: 'patient' | 'doctor' | 'admin' | 'system' | null
  payment?: Payment | null
}

export type PaymentMethod = 'bkash' | 'nagad'
export type PaymentStatus = 'pending' | 'verified' | 'rejected'

export interface Payment {
  id: string
  purpose: 'appointment_deposit' | 'doctor_dues'
  appointment_id: string | null
  amount_bdt: number
  method: PaymentMethod
  sender_number: string
  transaction_id: string
  status: PaymentStatus
  review_note: string | null
  reviewed_at: string | null
  refund_bdt: number | null
  refund_due_by: string | null
  refund_transaction_id: string | null
  refunded_at: string | null
  created_at: string
}

export interface PaymentSubmission {
  method: PaymentMethod
  sender_number: string
  transaction_id: string
}

export interface PaymentInfo {
  pay_to_number: string
  methods: PaymentMethod[]
  deposit_percent: number
  patient_refund_percent: number
  hold_minutes: number
  refund_hours: number
}

export interface AdminPayment extends Payment {
  payer_id: string
  payer_name: string | null
  payer_phone: string | null
  doctor_name: string | null
  appointment_start: string | null
  appointment_status: AppointmentStatus | null
}

export type AdminPaymentView = 'pending' | 'refunds' | 'all'

export type SafetyKind = 'physical' | 'self_harm'

export interface ChatMessage {
  id: string
  conversation_id: string
  sender: 'patient' | 'assistant' | 'system'
  content: string
  created_at: string
  metadata?: {
    is_emergency?: boolean
    safety_kind?: SafetyKind | null
    recommendations?: DoctorRecommendation[]
  } | null
}

export interface Conversation {
  id: string
  patient_id: string
  title: string
  created_at: string
  updated_at?: string
  initial_message?: string
}

/** What the assistant has understood so far. Null before it has noted anything, and in a crisis */
export interface ChatNotes {
  findings: string[]
  city?: string | null
  /** Set only once the assistant has said it in the chat */
  likely?: string | null
}

export interface ConversationDetail extends Conversation {
  messages: ChatMessage[]
  notes?: ChatNotes | null
}

export interface ChatReply {
  conversation_id: string
  assistant_reply: string
  current_step: string
  safety_status: string
  is_emergency: boolean
  recommendations?: DoctorRecommendation[] | null
  followup_field?: string | null
  chips?: { label: string }[]
  safety_kind?: SafetyKind | null
  notes?: ChatNotes | null
}

export interface AuditLog {
  id: string
  actor_id?: string | null
  action: string
  target_type: string
  target_id?: string | null
  metadata: Record<string, unknown>
  created_at: string
}

export interface VerificationEvent {
  action: string
  created_at: string
  reason?: string | null
}

export interface Page<T> {
  items: T[]
  total: number
  limit: number
  offset: number
}

export interface DoctorSearchResult {
  items: DoctorProfile[]
  total: number
  page: number
  page_size: number
  total_pages: number
}

export interface DoctorSearchParams {
  /** Words to find in the doctor's name, hospital, job title or specialty */
  q?: string
  specialty?: string
  city?: string
  max_fee?: number
  min_experience?: number
  sort_by?: string
  page?: number
  page_size?: number
}

export interface DoctorProfileInput {
  bio?: string | null
  qualifications: string[]
  years_experience: number
  consultation_fee: number
  clinic_name?: string | null
  city: string
  specialty_ids: string[]
}

export interface TableParams {
  limit: number
  offset: number
  sort?: string
  descending?: boolean
}

export type BillingPlan = 'booking_fee' | 'subscription'
export type ChargeStatus = 'owed' | 'paid' | 'waived'

/** Whole taka. Null means the price is unset, and nothing is charged. */
export interface BillingPricing {
  booking_fee_bdt: number | null
  subscription_monthly_bdt: number | null
}

export interface BillingCharge {
  id: string
  kind: BillingPlan
  billing_month: string | null
  amount_bdt: number
  status: ChargeStatus
  created_at: string
  settled_at: string | null
}

export interface MyBilling {
  plan: BillingPlan | null
  chosen_at: string | null
  pricing: BillingPricing
  total_owed_bdt: number
  charges: BillingCharge[]
}

export interface AdminBillingCharge extends BillingCharge {
  doctor_id: string
  doctor_name: string | null
}

/* Medical records a doctor sends a patient */

export interface Medicine {
  name: string
  dose: string
  frequency: string
  duration: string
  instructions: string
}

export interface LabTest {
  name: string
  note: string
}

export interface LabReport {
  id: string
  record_id: string
  file_name: string
  content_type: string
  note: string | null
  seen_at: string | null
  created_at: string
}

export interface RecordDoctor {
  id: string
  full_name: string
  specialties: string[]
  qualifications: string[]
  clinic_name: string | null
  city: string | null
  bmdc_number: string | null
}

export type RecordStatus = 'draft' | 'sent'

export interface MedicalRecord {
  id: string
  status: RecordStatus
  doctor: RecordDoctor
  patient: { id: string; full_name: string }
  appointment_id: string | null
  visit_time: string | null
  diagnosis: string | null
  medicines: Medicine[]
  tests: LabTest[]
  advice: string | null
  follow_up_date: string | null
  sent_at: string | null
  read_at: string | null
  replaces_id: string | null
  replaced_by_id: string | null
  created_at: string
  updated_at: string | null
  reports: LabReport[]
  /** Only ever present for the doctor who wrote it */
  private_note?: string | null
}

export interface RecordInput {
  diagnosis: string
  medicines: Medicine[]
  tests: LabTest[]
  advice: string
  follow_up_date: string | null
  private_note: string
}

export interface PatientSummary {
  id: string
  full_name: string
  phone: string | null
  visits: number
  last_visit: string | null
  next_visit: string | null
  records: number
  new_reports: number
}

export interface PatientDetail {
  patient: PatientSummary
  visits: { appointment_id: string; status: AppointmentStatus; start_time: string | null }[]
  records: MedicalRecord[]
}
/* Chamber assistants, the day board and the chamber chat */

export type ChamberStatus = 'not_started' | 'in_chamber' | 'on_break' | 'away' | 'done'

export interface AssistantRow {
  id: string
  email: string
  status: 'invited' | 'active'
  full_name: string | null
  invited_at: string
  joined_at: string | null
}

export interface AssistedDoctor {
  doctor_id: string
  full_name: string
  clinic_name: string | null
  city: string | null
  specialties: string[]
}

export interface QueueEntry {
  appointment_id: string
  serial_no: number | null
  queue_position: number | null
  status: AppointmentStatus
  patient_id: string
  patient_name: string
  patient_phone: string | null
  turn: string | null
  ahead: number | null
  deposit_checked: boolean
}

export interface DayBoard {
  doctor_id: string
  day: string
  sits: boolean
  closed: boolean
  status: ChamberStatus
  back_at: string | null
  delay_minutes: number
  note: string | null
  session_start: string | null
  minutes_per_patient: number
  max_serials: number
  now_serving: number | null
  entries: QueueEntry[]
}

export interface ChamberStatusUpdate {
  status: ChamberStatus
  back_at?: string | null
  delay_minutes: number
  note?: string | null
}

export interface DeskThread {
  id: string
  doctor_id: string
  doctor_name: string
  patient_id: string
  patient_name: string
  last_message_at: string
  last_message: string | null
  unread: boolean
}

export interface DeskMessage {
  id: string
  thread_id: string
  sender_role: 'patient' | 'assistant' | 'doctor' | 'notice'
  sender_name: string | null
  body: string
  created_at: string
}
/* Medicines delivered by a pharmacy */

export interface Pharmacy {
  id: string
  name: string
  address?: string | null
  phone?: string | null
  is_open: boolean
  /** Inside Dhaka City */
  delivery_fee_bdt: number
  delivery_fee_outside_bdt: number
  /** Null when the pharmacy takes cash on delivery only */
  payment_number?: string | null
}

export interface PharmacyMedicine {
  id: string
  name: string
  generic_name?: string | null
  strength?: string | null
  form?: string | null
  manufacturer?: string | null
  /** For one tablet or capsule, or one bottle, tube or pack of anything else */
  price_bdt: number
  in_stock: boolean
}

/** One prescribed medicine, with the pharmacy's products that could be it */
export interface ReadLine {
  written: string
  name: string
  strength: string
  form: string
  dose: string
  duration: string
  /** "sure" is preselected. "check" must be chosen by the patient. "none" has no options */
  match: 'sure' | 'check' | 'none'
  options: PharmacyMedicine[]
  /** Why the first option is recommended. Null when no option is clearly the right one */
  suggestion?: 'exact' | 'same' | 'closest' | null
  /** Null when the dose or duration was not clear */
  quantity: number | null
}

export interface PrescriptionRead {
  id: string
  created_at: string
  was_read: boolean
  lines: ReadLine[]
}

export interface CartAdd {
  medicine_id: string
  quantity: number
  prescription_id?: string | null
  record_id?: string | null
}

export interface CartItem {
  medicine: PharmacyMedicine
  quantity: number
  prescription_id?: string | null
  record_id?: string | null
  line_total_bdt: number
}

export interface Cart {
  pharmacy: Pharmacy | null
  items: CartItem[]
  /** Delivery is added once the patient says where */
  subtotal_bdt: number
  has_prescription: boolean
}

export type OrderStatus = 'placed' | 'accepted' | 'packed' | 'on_the_way' | 'delivered' | 'rejected' | 'cancelled'
export type OrderPaymentStatus = 'on_delivery' | 'checking' | 'paid' | 'not_paid' | 'refund_due' | 'refunded'
export type OrderView = 'new' | 'active' | 'refunds' | 'done'
export type OrderStep = 'accept' | 'pack' | 'send' | 'deliver'

export interface CouponOffer {
  code: string
  percent_off: number
  min_subtotal_bdt: number
}

export interface Coupon extends CouponOffer {
  id: string
  last_day?: string | null
}

export interface DeliveryRegion {
  name: string
  /** With no areas listed, the patient types one */
  districts: { name: string; areas: string[] }[]
}

export interface OrderInput {
  recipient_name: string
  phone: string
  region: string
  district: string
  area: string
  address: string
  note: string
  monthly: boolean
  coupon_code?: string | null
  expected_total_bdt: number
  payment: PaymentSubmission | null
}

export interface MedicineOrder {
  id: string
  order_no: number
  status: OrderStatus
  pharmacy: Pharmacy
  recipient_name: string
  phone: string
  /** The address with its area, district and region */
  full_address: string
  note?: string | null
  monthly: boolean
  /** A month has passed since a monthly order */
  repeat_due: boolean
  items: {
    id: string
    name: string
    generic_name?: string | null
    strength?: string | null
    form?: string | null
    unit_price_bdt: number
    quantity: number
    prescription_id?: string | null
    record_id?: string | null
  }[]
  subtotal_bdt: number
  discount_bdt: number
  coupon_code?: string | null
  delivery_fee_bdt: number
  total_bdt: number
  payment_method: 'cash' | PaymentMethod
  payment_status: OrderPaymentStatus
  sender_number?: string | null
  transaction_id?: string | null
  refund_transaction_id?: string | null
  closed_reason?: string | null
  placed_at: string
  accepted_at?: string | null
  packed_at?: string | null
  sent_at?: string | null
  closed_at?: string | null
}

export interface PharmacyOrder extends MedicineOrder {
  /** What was prescribed, for the pharmacist to compare with the order */
  sources: { kind: 'photo' | 'record'; id: string; doctor_name?: string | null; written_at?: string | null; lines: string[] }[]
}

export interface PharmacySettings {
  is_open: boolean
  delivery_fee_bdt: number
  delivery_fee_outside_bdt: number
  address: string
  phone: string
  payment_number: string
}

export interface AdminPharmacy extends Pharmacy {
  medicine_count: number
  staff: AssistantRow[]
}
