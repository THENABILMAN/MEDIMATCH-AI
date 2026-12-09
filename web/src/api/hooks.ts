import { useMutation, useQuery, useQueries, useQueryClient } from '@tanstack/react-query'
import type {
  AdminPaymentView,
  BillingPricing,
  ChargeStatus,
  DoctorProfileInput,
  DoctorSearchParams,
  PaymentSubmission,
  RecordInput,
  TableParams,
  VerificationStatus,
} from '../types'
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
export function useAppointments() {
  return useQuery({ queryKey: keys.appointments, queryFn: api.appointments.getMy })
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

export function useMyDoctorProfile() {
  return useQuery({ queryKey: keys.myProfile, queryFn: api.doctors.getMyProfile })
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
