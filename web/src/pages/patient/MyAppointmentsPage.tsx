import { useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate } from 'react-router-dom'
import { useAppointments, useCancelAppointment, useOpenThread, usePaymentInfo } from '../../api/hooks'
import {
  AppointmentPanel,
  appointmentTab,
  AppointmentsSkeleton,
  patientsAhead,
  type AppointmentTab,
} from '../../components/domain/appointment-list'
import { AppointmentRow } from '../../components/domain/appointment-row'
import { ChamberStatusLine } from '../../components/domain/chamber-status'
import { PaymentStatusLine } from '../../components/domain/payment-status'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Textarea } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Tabs } from '../../components/ui/tabs'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatCurrency, formatShortDate } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'
import type { Appointment } from '../../types'

const TABS: AppointmentTab[] = ['upcoming', 'past', 'cancelled']

function chamberOpened(appointment: Appointment, now: number): boolean {
  const opens = appointment.session_start ?? appointment.start_time
  return Boolean(opens) && new Date(opens ?? '').getTime() <= now
}

/** On the day: which serial the doctor is on, and how many are ahead. */
function NowServing({ appointment }: { appointment: Appointment }) {
  const { t } = useTranslation()
  const ahead = patientsAhead(appointment)
  if (ahead === null || appointment.status !== 'booked') return null
  return (
    <p className="mb-1 body-5 text-primary-hover" aria-live="polite">
      {ahead === 0
        ? t('appointments.yourTurnNow', { serial: appointment.now_serving })
        : t('appointments.nowServing', { serial: appointment.now_serving, count: ahead })}
    </p>
  )
}

export default function MyAppointmentsPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const { params, set } = useUrlState()
  const appointments = useAppointments()
  const cancel = useCancelAppointment()
  const info = usePaymentInfo()
  const openThread = useOpenThread()
  const navigate = useNavigate()
  const [cancelling, setCancelling] = useState<Appointment | null>(null)
  const [reason, setReason] = useState('')
  const [now] = useState(() => Date.now())

  const tab = (TABS as string[]).includes(params.get('tab') ?? '') ? (params.get('tab') as AppointmentTab) : 'upcoming'
  const visible = useMemo(
    () => (appointments.data ?? []).filter((item) => appointmentTab(item, now) === tab),
    [appointments.data, now, tab]
  )

  // Only a doctor with an account has a chamber desk to write to
  async function messageChamber(appointment: Appointment) {
    try {
      const thread = await openThread.mutateAsync(appointment.doctor_id)
      navigate(`/messages/${thread.id}`)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  async function confirmCancel() {
    if (!cancelling) return
    try {
      await cancel.mutateAsync({ id: cancelling.id, reason })
      toast(t('appointments.cancelled'))
      setCancelling(null)
      setReason('')
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('appointments.title')} />
      <Tabs
        value={tab}
        onValueChange={(next) => set({ tab: next === 'upcoming' ? undefined : next })}
        tabs={TABS.map((item) => ({ value: item, label: t(`appointments.tab.${item}`) }))}
      >
        {appointments.isPending ? (
          <AppointmentsSkeleton />
        ) : appointments.isError ? (
          <ErrorState error={appointments.error} onRetry={() => void appointments.refetch()} />
        ) : visible.length === 0 ? (
          <EmptyState
            illustration="calendar"
            title={t(`appointments.empty.${tab}.title`)}
            description={t(`appointments.empty.${tab}.body`)}
            action={
              tab === 'upcoming' ? (
                <Button asChild>
                  <Link to="/chat">{t('home.startChat')}</Link>
                </Button>
              ) : undefined
            }
          />
        ) : (
          <AppointmentPanel>
            {visible.map((appointment, index) => (
              <AppointmentRow
                key={appointment.id}
                featured={tab === 'upcoming' && index === 0}
                appointment={appointment}
                title={appointment.doctor?.full_name ?? t('appointments.unknownDoctor')}
                detail={[appointment.doctor?.specialties.join(', '), appointment.doctor?.clinic_name, appointment.doctor?.city]
                  .filter(Boolean)
                  .join(' · ')}
                note={
                  <>
                    <ChamberStatusLine appointment={appointment} />
                    <NowServing appointment={appointment} />
                    <PaymentStatusLine appointment={appointment} />
                  </>
                }
                actions={
                  tab === 'upcoming' ? (
                    <>
                      {appointment.status === 'pending_payment' && !appointment.payment && (
                        <Button asChild size="sm">
                          <Link to={`/appointments/${appointment.id}/pay`}>{t('payment.payDeposit')}</Link>
                        </Button>
                      )}
                      {appointment.doctor?.has_desk && ['booked', 'pending_payment'].includes(appointment.status) && (
                        <Button
                          variant="secondary"
                          size="sm"
                          loading={openThread.isPending && openThread.variables === appointment.doctor_id}
                          onClick={() => void messageChamber(appointment)}
                        >
                          {t('desk.messageChamber')}
                        </Button>
                      )}
                      {appointment.payment?.status !== 'pending' && !chamberOpened(appointment, now) && (
                        <Button variant="secondary" size="sm" onClick={() => setCancelling(appointment)}>
                          {t('appointments.cancel')}
                        </Button>
                      )}
                    </>
                  ) : undefined
                }
              />
            ))}
          </AppointmentPanel>
        )}
      </Tabs>

      <ConfirmDialog
        open={Boolean(cancelling)}
        onOpenChange={(open) => !open && setCancelling(null)}
        title={t('appointments.cancelTitle')}
        description={
          <>
            {t('appointments.cancelBody', {
              doctor: cancelling?.doctor?.full_name ?? '',
              serial: cancelling?.serial_no ?? '',
              date: cancelling?.session_start ? formatShortDate(cancelling.session_start, i18n.language) : '',
            })}
            {cancelling?.payment?.status === 'verified' && (
              <span className="mt-2 block">
                {t('payment.cancelRefund', {
                  amount: formatCurrency(
                    Math.floor((cancelling.payment.amount_bdt * (info.data?.patient_refund_percent ?? 50)) / 100),
                    i18n.language
                  ),
                  hours: info.data?.refund_hours ?? 24,
                })}
              </span>
            )}
          </>
        }
        confirmLabel={t('appointments.cancel')}
        cancelLabel={t('appointments.keep')}
        loading={cancel.isPending}
        onConfirm={() => void confirmCancel()}
      >
        <Field label={t('appointments.cancelReason')} optional={t('common.optional')}>
          {(control) => (
            <Textarea {...control} value={reason} maxLength={300} onChange={(event) => setReason(event.target.value)} />
          )}
        </Field>
      </ConfirmDialog>
    </div>
  )
}
