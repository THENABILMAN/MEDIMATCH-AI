import { useMutation, useQuery, useQueries, useQueryClient } from '@tanstack/react-query'
import type {
  AdminPaymentView,
  BillingPricing,
  ChamberStatusUpdate,
  ChargeStatus,
  Closure,
  DeskMessage,
  DoctorProfile,
  DoctorProfileInput,
  DoctorSearchParams,
  PaymentSubmission,
  RecordInput,
  SerialDay,
  TableParams,
  VerificationStatus,
} from '../types'
import { nextOpenDay } from '../lib/serials'
import { api } from './client'

export const keys = {
  specialties: ['specialties'] as const,
  doctors: (params: DoctorSearchParams) => ['doctors', params] as const,
  doctor: (id: string) => ['doctor', id] as const,
  doctorDays: (id: string) => ['doctor', id, 'days'] as const,
  conversations: ['conversations'] as const,
  conversation: (id: string) => ['conversation', id] as const,
  appointments: ['appointments'] as const,
  myProfile: ['my-doctor-profile'] as const,
  myCredentials: ['my-credentials'] as const,
  schedule: ['my-schedule'] as const,
  closures: ['my-closures'] as const,
  verificationHistory: ['verification-history'] as const,
  adminDoctors: ['admin', 'doctors'] as const,
  adminPatients: ['admin', 'patients'] as const,
  auditLogs: ['admin', 'audit-logs'] as const,
  pricing: ['billing', 'pricing'] as const,
  myBilling: ['billing', 'me'] as const,
  adminCharges: ['admin', 'charges'] as const,
  paymentInfo: ['payments', 'info'] as const,
  myPayments: ['payments', 'mine'] as const,
  adminPayments: ['admin', 'payments'] as const,
  records: ['records'] as const,
  record: (id: string) => ['records', id] as const,
  unreadRecords: ['records', 'unread'] as const,
  patients: ['patients'] as const,
  patient: (id: string) => ['patients', id] as const,
}

/* Medical records */

export function useMyRecords() {
  return useQuery({ queryKey: keys.records, queryFn: api.records.mine, staleTime: 0 })
}

export function useUnreadRecords(enabled: boolean) {
  return useQuery({ queryKey: keys.unreadRecords, queryFn: api.records.unread, enabled, staleTime: 30 * 1000 })
}

export function useRecord(id: string | undefined) {
  const client = useQueryClient()
  return useQuery({
    queryKey: keys.record(id ?? ''),
    enabled: Boolean(id),
    staleTime: 0,
    queryFn: async () => {
      const record = await api.records.get(id ?? '')
      // Opening a record marks it read, so the list and the count change too
      void client.invalidateQueries({ queryKey: keys.unreadRecords })
      return record
    },
  })
}

export function usePatients() {
  return useQuery({ queryKey: keys.patients, queryFn: api.records.patients, staleTime: 0 })
}

export function usePatient(id: string) {
  return useQuery({ queryKey: keys.patient(id), queryFn: () => api.records.patient(id), staleTime: 0 })
}

/** Every change to a record refreshes the patient pages and the record itself. */
function useRecordMutation<T, R extends { id: string }>(mutationFn: (input: T) => Promise<R>) {
  const client = useQueryClient()
  return useMutation({
    mutationFn,
    onSuccess: (record) => {
      void client.invalidateQueries({ queryKey: keys.patients })
      void client.invalidateQueries({ queryKey: keys.records })
      if (record && 'id' in record) client.setQueryData(keys.record(record.id), record)
    },
  })
}

export function useSaveRecord() {
  return useRecordMutation(
    ({ id, data, patientId, appointmentId }: { id?: string; data: RecordInput; patientId: string; appointmentId?: string | null }) =>
      id ? api.records.update(id, data) : api.records.create({ ...data, patient_id: patientId, appointment_id: appointmentId })
  )
}

export function useSendRecord() {
  return useRecordMutation((id: string) => api.records.send(id))
}

export function useCorrectRecord() {
  return useRecordMutation((id: string) => api.records.correct(id))
}

export function useDeleteRecord() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.records.remove,
    onSuccess: () => client.invalidateQueries({ queryKey: keys.patients }),
  })
}

export function useUploadReport(recordId: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ file, note }: { file: File; note: string }) => api.records.uploadReport(recordId, file, note),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: keys.record(recordId) })
      void client.invalidateQueries({ queryKey: keys.records })
    },
  })
}

export function useSpecialties() {
  return useQuery({ queryKey: keys.specialties, queryFn: api.specialties.list, staleTime: 10 * 60 * 1000 })
}

export function useDoctorSearch(params: DoctorSearchParams) {
  return useQuery({ queryKey: keys.doctors(params), queryFn: () => api.doctors.search(params) })
}

export function useDoctor(id: string) {
  return useQuery({ queryKey: keys.doctor(id), queryFn: () => api.doctors.getById(id) })
}

export function useDoctorDays(id: string) {
  return useQuery({ queryKey: keys.doctorDays(id), queryFn: () => api.doctors.getDays(id), staleTime: 0 })
}

const REGISTER_PAGE = 50
const CANDIDATES = 6

/** A real doctor from the register who still has a serial to give, for the home page to show. */
export function useNextBookable(): { doctor: DoctorProfile; day: SerialDay } | null {
  const { data } = useDoctorSearch({ page_size: REGISTER_PAGE })
  const doctors = data?.items.slice(0, CANDIDATES) ?? []
  const days = useDoctorsDays(doctors.map((doctor) => doctor.id))
  const index = days.findIndex((query) => nextOpenDay(query.data))
  const day = nextOpenDay(days[index]?.data)
  return day ? { doctor: doctors[index], day } : null
}

export function useDoctorsDays(ids: string[]) {
  return useQueries({
    queries: ids.map((id) => ({
      queryKey: keys.doctorDays(id),
      queryFn: () => api.doctors.getDays(id),
      staleTime: 60 * 1000,
    })),
  })
}

export function useBookSerial(doctorId: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (visitDate: string) => api.appointments.book(doctorId, visitDate),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: keys.doctorDays(doctorId) })
      void client.invalidateQueries({ queryKey: keys.appointments })
    },
  })
}
const QUEUE_REFRESH_MS = 15_000

export function useAppointments() {
  return useQuery({
    queryKey: keys.appointments,
    queryFn: api.appointments.getMy,
    // While a chamber is seeing patients the queue moves, so it is read again by itself
    refetchInterval: ({ state }) =>
      state.data?.some((visit) => visit.status === 'booked' && visit.now_serving) ? QUEUE_REFRESH_MS : false,
  })
}

export function useCancelAppointment() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ id, reason }: { id: string; reason?: string }) => api.appointments.cancel(id, reason),
    onSuccess: () => client.invalidateQueries({ queryKey: keys.appointments }),
  })
}

export function useCompleteAppointment() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.appointments.complete,
    onSuccess: () => client.invalidateQueries({ queryKey: keys.appointments }),
  })
}

export function useConversations(enabled = true) {
  return useQuery({ queryKey: keys.conversations, queryFn: api.chat.listConversations, enabled })
}

export function useConversation(id: string | undefined) {
  return useQuery({
    queryKey: keys.conversation(id ?? ''),
    queryFn: () => api.chat.getConversation(id ?? ''),
    enabled: Boolean(id),
    staleTime: 0,
  })
}

export function useMyDoctorProfile(enabled = true) {
  return useQuery({ queryKey: keys.myProfile, queryFn: api.doctors.getMyProfile, enabled })
}

export function useUpdateDoctorProfile() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (data: DoctorProfileInput) => api.doctors.updateMyProfile(data),
    onSuccess: (profile) => {
      client.setQueryData(keys.myProfile, profile)
      void client.invalidateQueries({ queryKey: keys.verificationHistory })
    },
  })
}

export function useMyCredentials() {
  return useQuery({ queryKey: keys.myCredentials, queryFn: api.doctors.getMyCredentials })
}

export function useVerificationHistory() {
  return useQuery({ queryKey: keys.verificationHistory, queryFn: api.doctors.getVerificationHistory })
}

export function useSchedule() {
  return useQuery({ queryKey: keys.schedule, queryFn: api.doctors.getSchedule })
}

export function useSaveSchedule() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.doctors.saveSchedule,
    onSuccess: (schedule) => client.setQueryData(keys.schedule, schedule),
  })
}

export function useClosures() {
  return useQuery({ queryKey: keys.closures, queryFn: api.doctors.getClosures })
}

/** Closing a date cancels its serials, so appointments are refreshed too. */
export function useCloseDate() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.doctors.closeDate,
    onSuccess: (closures) => {
      client.setQueryData(keys.closures, closures)
      void client.invalidateQueries({ queryKey: keys.appointments })
    },
  })
}

export function useReopenDate() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.doctors.reopenDate,
    onSuccess: (closures) => client.setQueryData(keys.closures, closures),
  })
}

export function useNoShow() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.appointments.noShow,
    onSuccess: () => client.invalidateQueries({ queryKey: keys.appointments }),
  })
}
export function useAdminDoctors(params: TableParams & { status?: VerificationStatus }) {
  return useQuery({
    queryKey: [...keys.adminDoctors, params],
    queryFn: () => api.admin.listDoctors(params),
    placeholderData: (previous) => previous,
  })
}

export function useAdminPatients(params: TableParams & { search?: string }) {
  return useQuery({
    queryKey: [...keys.adminPatients, params],
    queryFn: () => api.admin.listPatients(params),
    placeholderData: (previous) => previous,
  })
}

export type DoctorDecision =
  | { doctorId: string; action: 'approve' }
  | { doctorId: string; action: 'reject' | 'suspend'; reason: string }

export function useDoctorDecision() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (decision: DoctorDecision) => {
      if (decision.action === 'approve') return api.admin.approveDoctor(decision.doctorId)
      if (decision.action === 'reject') return api.admin.rejectDoctor(decision.doctorId, decision.reason)
      return api.admin.suspendDoctor(decision.doctorId, decision.reason)
    },
    onSuccess: () => client.invalidateQueries({ queryKey: keys.adminDoctors }),
  })
}

export function useAuditLogs(params: Parameters<typeof api.admin.listAuditLogs>[0]) {
  return useQuery({
    queryKey: [...keys.auditLogs, params],
    queryFn: () => api.admin.listAuditLogs(params),
    placeholderData: (previous) => previous,
  })
}

export function useSaveSpecialty() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ id, ...data }: { id?: string; name: string; description?: string }) =>
      id ? api.admin.updateSpecialty(id, data) : api.admin.createSpecialty(data),
    onSuccess: () => client.invalidateQueries({ queryKey: keys.specialties }),
  })
}

export function useDeleteSpecialty() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.admin.deleteSpecialty,
    onSuccess: () => client.invalidateQueries({ queryKey: keys.specialties }),
  })
}

export function usePricing() {
  return useQuery({ queryKey: keys.pricing, queryFn: api.billing.pricing })
}

export function useMyBilling() {
  return useQuery({ queryKey: keys.myBilling, queryFn: api.billing.mine })
}

export function useChooseBillingPlan() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.billing.choosePlan,
    onSuccess: (billing) => client.setQueryData(keys.myBilling, billing),
  })
}

export function useSavePricing() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (data: BillingPricing) => api.admin.savePricing(data),
    onSuccess: (pricing) => client.setQueryData(keys.pricing, pricing),
  })
}

export function useAdminCharges(params: { status?: ChargeStatus; limit: number; offset: number }) {
  return useQuery({ queryKey: [...keys.adminCharges, params], queryFn: () => api.admin.listCharges(params) })
}

export function useSettleCharge() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ id, status }: { id: string; status: ChargeStatus }) => api.admin.settleCharge(id, status),
    onSuccess: () => client.invalidateQueries({ queryKey: keys.adminCharges }),
  })
}

export function usePaymentInfo() {
  return useQuery({ queryKey: keys.paymentInfo, queryFn: api.payments.info, staleTime: 10 * 60 * 1000 })
}

export function usePayDeposit() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ id, payment }: { id: string; payment: PaymentSubmission }) => api.appointments.payDeposit(id, payment),
    onSuccess: () => client.invalidateQueries({ queryKey: keys.appointments }),
  })
}

export function useMyPayments() {
  return useQuery({ queryKey: keys.myPayments, queryFn: api.payments.mine })
}

export function usePayDues() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.payments.payDues,
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: keys.myPayments })
      void client.invalidateQueries({ queryKey: keys.myBilling })
    },
  })
}

export function useAdminPayments(params: { view: AdminPaymentView; limit: number; offset: number }) {
  return useQuery({
    queryKey: [...keys.adminPayments, params],
    queryFn: () => api.payments.adminList(params),
    placeholderData: (previous) => previous,
  })
}

export type PaymentDecision =
  | { id: string; action: 'verify'; note?: string }
  | { id: string; action: 'reject'; note: string }
  | { id: string; action: 'refund'; transactionId: string }

export function usePaymentDecision() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (decision: PaymentDecision) => {
      if (decision.action === 'verify') return api.payments.verify(decision.id, decision.note)
      if (decision.action === 'reject') return api.payments.reject(decision.id, decision.note)
      return api.payments.refund(decision.id, decision.transactionId)
    },
    onSuccess: () => client.invalidateQueries({ queryKey: keys.adminPayments }),
  })
}

/* Chamber assistants */

export const deskKeys = {
  assistants: ['assistants'] as const,
  assistedDoctors: ['assistant', 'doctors'] as const,
  board: (doctorId: string, day: string) => ['chamber', doctorId, 'board', day] as const,
  chamber: (doctorId: string) => ['chamber', doctorId] as const,
  serialDays: (doctorId: string) => ['chamber', doctorId, 'serial-days'] as const,
  closures: (doctorId: string) => ['chamber', doctorId, 'closures'] as const,
  threads: ['desk', 'threads'] as const,
  unread: ['desk', 'unread'] as const,
  inbox: (doctorId: string) => ['desk', 'inbox', doctorId] as const,
  messages: (threadId: string) => ['desk', 'messages', threadId] as const,
}

// Chats and the day board refresh on their own every few seconds while open. They keep going in a
// window behind another one, as when a patient and an assistant chat side by side, and check at
// once when the window comes back
const LIVE_MS = 3000
const LIVE = { refetchIntervalInBackground: true, refetchOnWindowFocus: 'always' } as const

export function useMyAssistants() {
  return useQuery({ queryKey: deskKeys.assistants, queryFn: api.assistants.list, staleTime: 0 })
}

export function useInviteAssistant() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.assistants.invite,
    onSuccess: (rows) => client.setQueryData(deskKeys.assistants, rows),
  })
}

export function useRemoveAssistant() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.assistants.remove,
    onSuccess: (rows) => client.setQueryData(deskKeys.assistants, rows),
  })
}

export function useAssistedDoctors(enabled = true) {
  return useQuery({ queryKey: deskKeys.assistedDoctors, queryFn: api.assistants.doctors, enabled })
}

export function useDayBoard(doctorId: string | undefined, day: string) {
  return useQuery({
    queryKey: deskKeys.board(doctorId ?? '', day),
    queryFn: () => api.chamber.board(doctorId ?? '', day),
    enabled: Boolean(doctorId),
    staleTime: 0,
    refetchInterval: LIVE_MS * 5,
    ...LIVE,
  })
}

/** Anything done on a chamber refreshes its board, days and the inbox notices. */
function useChamberMutation<T, R>(doctorId: string | undefined, mutationFn: (input: T) => Promise<R>) {
  const client = useQueryClient()
  return useMutation({
    mutationFn,
    onSuccess: () => {
      if (doctorId) void client.invalidateQueries({ queryKey: deskKeys.chamber(doctorId) })
      void client.invalidateQueries({ queryKey: ['desk'] })
      void client.invalidateQueries({ queryKey: keys.appointments })
    },
  })
}

export function useSetChamberStatus(doctorId: string | undefined, day: string) {
  return useChamberMutation(doctorId, (update: ChamberStatusUpdate) =>
    api.chamber.setStatus(doctorId ?? '', day, update)
  )
}

export function useMoveSerial(doctorId: string | undefined) {
  return useChamberMutation(doctorId, ({ id, direction }: { id: string; direction: 'up' | 'down' | 'end' }) =>
    api.chamber.move(id, direction)
  )
}

export function useRescheduleSerial(doctorId: string | undefined) {
  return useChamberMutation(doctorId, ({ id, visitDate }: { id: string; visitDate: string }) =>
    api.chamber.reschedule(id, visitDate)
  )
}

export function useChamberAction(doctorId: string | undefined) {
  return useChamberMutation(doctorId, ({ id, action }: { id: string; action: 'complete' | 'noShow' | 'cancel' }) =>
    api.chamber[action](id)
  )
}

export function useChamberDays(doctorId: string | undefined) {
  return useQuery({
    queryKey: deskKeys.serialDays(doctorId ?? ''),
    queryFn: () => api.chamber.serialDays(doctorId ?? ''),
    enabled: Boolean(doctorId),
    staleTime: 0,
  })
}

export function useChamberClosures(doctorId: string | undefined) {
  return useQuery({
    queryKey: deskKeys.closures(doctorId ?? ''),
    queryFn: () => api.chamber.closures(doctorId ?? ''),
    enabled: Boolean(doctorId),
  })
}

export function useChamberCloseDate(doctorId: string | undefined) {
  return useChamberMutation(doctorId, (closure: Closure) => api.chamber.closeDate(doctorId ?? '', closure))
}

export function useChamberReopenDate(doctorId: string | undefined) {
  return useChamberMutation(doctorId, (day: string) => api.chamber.reopenDate(doctorId ?? '', day))
}

/* Chat with the chamber */

export function useDeskThreads(enabled = true) {
  return useQuery({ queryKey: deskKeys.threads, queryFn: api.desk.threads, enabled, refetchInterval: LIVE_MS * 2, ...LIVE })
}

export function useDeskUnread(enabled: boolean) {
  return useQuery({ queryKey: deskKeys.unread, queryFn: api.desk.unread, enabled, refetchInterval: 15 * 1000, ...LIVE })
}

export function useDeskInbox(doctorId: string | undefined) {
  return useQuery({
    queryKey: deskKeys.inbox(doctorId ?? ''),
    queryFn: () => api.desk.inbox(doctorId ?? ''),
    enabled: Boolean(doctorId),
    refetchInterval: LIVE_MS * 2,
    ...LIVE,
  })
}

export function useOpenThread() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.desk.open,
    onSuccess: () => client.invalidateQueries({ queryKey: deskKeys.threads }),
  })
}

export function useDeskMessages(threadId: string | undefined) {
  const client = useQueryClient()
  return useQuery({
    queryKey: deskKeys.messages(threadId ?? ''),
    enabled: Boolean(threadId),
    staleTime: 0,
    refetchInterval: LIVE_MS,
    ...LIVE,
    queryFn: async () => {
      const messages = await api.desk.messages(threadId ?? '')
      // Opening a chat marks it read
      void client.invalidateQueries({ queryKey: deskKeys.unread })
      return messages
    },
  })
}

export function useSendDeskMessage(threadId: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (body: string) => api.desk.send(threadId, body),
    onSuccess: (message) => {
      client.setQueryData<DeskMessage[]>(deskKeys.messages(threadId), (old) => [...(old ?? []), message])
      void client.invalidateQueries({ queryKey: ['desk', 'inbox'] })
      void client.invalidateQueries({ queryKey: deskKeys.threads })
    },
  })
}
