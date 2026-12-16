import { useTranslation } from 'react-i18next'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useAppointments, usePayDeposit, usePaymentInfo } from '../../api/hooks'
import { PaymentForm } from '../../components/domain/payment-form'
import { PaymentStatusLine } from '../../components/domain/payment-status'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { Cloth, motif } from '../../components/ui/embroidery'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatCurrency, formatDateTime } from '../../lib/format'
import type { PaymentSubmission } from '../../types'

/** The deposit that confirms a held appointment: paid by bKash or Nagad, checked by an admin. */
export default function PayDepositPage() {
  const { t, i18n } = useTranslation()
  const { id = '' } = useParams()
  const navigate = useNavigate()
  const { toast } = useToast()
  const appointments = useAppointments()
  const info = usePaymentInfo()
  const pay = usePayDeposit()

  const appointment = appointments.data?.find((item) => item.id === id)
  const back = (
    <Button asChild variant="secondary">
      <Link to="/appointments">{t('payment.backToAppointments')}</Link>
    </Button>
  )

  async function submit(payment: PaymentSubmission) {
    try {
      await pay.mutateAsync({ id, payment })
      toast(t('payment.sent'))
      navigate('/appointments')
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  let body
  if (appointments.isPending) {
    body = <Skeleton className="h-96" />
  } else if (appointments.isError) {
    body = <ErrorState error={appointments.error} onRetry={() => void appointments.refetch()} />
  } else if (!appointment) {
    body = <EmptyState title={t('payment.notFoundTitle')} description={t('payment.notFoundBody')} action={back} />
  } else if (appointment.status !== 'pending_payment' || appointment.payment) {
    body = (
      <section className="flex flex-col gap-4 rounded-2xl border border-border bg-surface p-4 md:p-6">
        <PaymentStatusLine appointment={appointment} />
        {back}
      </section>
    )
  } else {
    const amount = appointment.deposit_bdt ?? 0
    body = (
      <div className="grid gap-6 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <section className="rounded-2xl border border-border bg-surface p-4 md:p-6">
          <PaymentForm amount={amount} submitLabel={t('payment.submitDeposit')} onSubmit={submit} />
        </section>
        <aside className="flex flex-col gap-4">
          <section className="overflow-hidden rounded-2xl border border-border bg-surface">
            <Cloth className="flex items-center justify-between gap-6 p-6">
              <div {...motif({ kind: 'quiet' })}>
                <p className="body-6">{t('payment.yourVisit')}</p>
                <p className="heading-5 mt-1">{appointment.doctor?.full_name}</p>
                {appointment.serial_no && (
                  <p className="body-1 tabular">{t('appointments.serial', { serial: appointment.serial_no })}</p>
                )}
                {appointment.session_start && (
                  <p className="body-3">
                    {t('payment.chamberOpens', { time: formatDateTime(appointment.session_start, i18n.language) })}
                  </p>
                )}
              </div>
              {appointment.serial_no && (
                <div className="mr-2 h-24 w-16 shrink-0" {...motif({ kind: 'numeral', text: String(appointment.serial_no) })} />
              )}
            </Cloth>
            <div className="p-4 md:p-6">
              <dl className="grid grid-cols-[1fr_auto] gap-2 body-3">
                <dt className="text-muted">{t('payment.fee')}</dt>
                <dd className="tabular">
                  {appointment.doctor?.consultation_fee ? formatCurrency(appointment.doctor.consultation_fee, i18n.language) : '–'}
                </dd>
                <dt className="body-1">{t('payment.depositNow', { percent: info.data?.deposit_percent ?? 10 })}</dt>
                <dd className="body-1 tabular">{formatCurrency(amount, i18n.language)}</dd>
              </dl>
              <p className="body-6 mt-3 text-muted">{t('payment.restAtVisit')}</p>
            </div>
          </section>
          {appointment.hold_expires_at && (
            <Banner tone="warning">
              {t('payment.heldUntil', { time: formatDateTime(appointment.hold_expires_at, i18n.language) })}
            </Banner>
          )}
          <p className="body-6 text-muted">
            {t('payment.refundPolicy', {
              percent: info.data?.patient_refund_percent ?? 50,
              hours: info.data?.refund_hours ?? 24,
            })}
          </p>
        </aside>
      </div>
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('payment.depositTitle')} description={t('payment.depositLead')} />
      {body}
    </div>
  )
}
