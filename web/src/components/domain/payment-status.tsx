import { useTranslation } from 'react-i18next'
import { formatCurrency, formatDateTime } from '../../lib/format'
import type { Appointment, Payment } from '../../types'
import { Badge } from '../ui/badge'

/** One line on where an appointment's deposit stands, including any refund. */
export function PaymentStatusLine({ appointment }: { appointment: Appointment }) {
  const { t, i18n } = useTranslation()
  const payment = appointment.payment
  const money = (amount: number) => formatCurrency(amount, i18n.language)

  if (appointment.status === 'pending_payment' && !payment) {
    return (
      <p className="body-6 text-warning">
        {appointment.hold_expires_at
          ? t('payment.line.payBy', {
              amount: money(appointment.deposit_bdt ?? 0),
              time: formatDateTime(appointment.hold_expires_at, i18n.language),
            })
          : t('payment.line.pay', { amount: money(appointment.deposit_bdt ?? 0) })}
      </p>
    )
  }
  if (!payment) {
    return appointment.cancelled_by === 'system' ? <p className="body-6 text-muted">{t('payment.line.expired')}</p> : null
  }
  return <PaymentLine payment={payment} />
}

export function PaymentLine({ payment }: { payment: Payment }) {
  const { t, i18n } = useTranslation()
  const money = (amount: number) => formatCurrency(amount, i18n.language)
  const paid = t('payment.line.paid', {
    amount: money(payment.amount_bdt),
    method: t(`payment.method.${payment.method}`),
    id: payment.transaction_id,
  })

  if (payment.status === 'pending') {
    return (
      <p className="body-6 text-muted">
        <Badge tone="warning">{t('payment.status.pending')}</Badge> {paid}
      </p>
    )
  }
  if (payment.status === 'rejected') {
    return (
      <p className="body-6 text-danger">
        <Badge tone="danger">{t('payment.status.rejected')}</Badge> {payment.review_note ?? t('payment.line.rejected')}
      </p>
    )
  }
  if (payment.refund_bdt && payment.refunded_at) {
    return (
      <p className="body-6 text-muted">
        <Badge tone="success">{t('payment.status.refunded')}</Badge>{' '}
        {t('payment.line.refunded', { amount: money(payment.refund_bdt), id: payment.refund_transaction_id })}
      </p>
    )
  }
  if (payment.refund_bdt && payment.refund_due_by) {
    return (
      <p className="body-6 text-muted">
        <Badge tone="warning">{t('payment.status.refundDue')}</Badge>{' '}
        {t('payment.line.refundDue', {
          amount: money(payment.refund_bdt),
          time: formatDateTime(payment.refund_due_by, i18n.language),
        })}
      </p>
    )
  }
  return (
    <p className="body-6 text-muted">
      <Badge tone="success">{t('payment.status.verified')}</Badge> {paid}
    </p>
  )
}
