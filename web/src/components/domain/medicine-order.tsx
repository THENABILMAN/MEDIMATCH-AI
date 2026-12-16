import { CaretRight } from '@phosphor-icons/react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { formatCurrency, formatDateTime, formatPrice } from '../../lib/format'
import type { MedicineOrder } from '../../types'
import { Badge } from '../ui/badge'
import { Cloth, motif } from '../ui/embroidery'
import { medicineDetail, medicineTitle, ORDER_STEPS, orderTone, stepTime } from './medicine-facts'

/** One order in a list, for the patient and the pharmacy. */
export function OrderRow({ order, to, showName }: { order: MedicineOrder; to: string; showName?: boolean }) {
  const { t, i18n } = useTranslation()
  return (
    <li className="border-b border-border last:border-b-0">
      <Link to={to} className="flex items-center gap-3 p-4 transition-colors hover:bg-canvas">
        <div className="min-w-0 flex-1">
          <p className="flex flex-wrap items-center gap-2">
            <span className="body-1 tabular">{t('medicines.order.number', { number: order.order_no })}</span>
            <Badge tone={orderTone(order.status)}>{t(`medicines.order.status.${order.status}`)}</Badge>
          </p>
          <p className="truncate body-3">
            {showName ? order.recipient_name : order.items.map(medicineTitle).join(', ')}
          </p>
          <p className="body-6 text-muted tabular">
            {[
              formatDateTime(order.placed_at, i18n.language),
              t('medicines.order.itemCount', { count: order.items.length }),
              formatCurrency(order.total_bdt, i18n.language),
            ].join(' · ')}
          </p>
        </div>
        <CaretRight aria-hidden className="size-4 shrink-0 text-muted" />
      </Link>
    </li>
  )
}

/** Where the order is: the gold thread has been pulled through as far as the last step done. */
export function OrderProgress({ order }: { order: MedicineOrder }) {
  const { t, i18n } = useTranslation()
  const stopped = order.status === 'rejected' || order.status === 'cancelled'
  const steps = stopped ? ORDER_STEPS.filter((step) => stepTime(order, step)) : ORDER_STEPS
  const current = stopped ? -1 : ORDER_STEPS.indexOf(order.status as (typeof ORDER_STEPS)[number])
  const done = steps.filter((step) => stepTime(order, step)).length

  return (
    <Cloth className="rounded-2xl p-6 md:p-8">
      <h2 className="mb-4 w-fit heading-5" {...motif({ kind: 'quiet' })}>
        {t('medicines.order.progress')}
      </h2>
      <div className="grid grid-cols-[56px_minmax(0,1fr)] gap-4">
        {steps.length > 0 && <div {...motif({ kind: 'steps', done, total: steps.length })} />}
        <ol className="col-start-2 grid w-fit auto-rows-fr" {...motif({ kind: 'quiet' })}>
          {steps.map((step, index) => {
            const time = stepTime(order, step)
            return (
              <li
                key={step}
                aria-current={index === current ? 'step' : undefined}
                className="flex min-h-20 flex-col justify-center"
              >
                <span className={index === current ? 'heading-5' : 'body-7'}>{t(`medicines.order.step.${step}`)}</span>
                {time && <span className="body-6 tabular">{formatDateTime(time, i18n.language)}</span>}
              </li>
            )
          })}
        </ol>
      </div>
      {stopped && (
        <div className="mt-4 rounded-xl bg-surface p-4 text-ink">
          <p className="body-1">{t(`medicines.order.status.${order.status}`)}</p>
          {order.closed_at && <p className="body-6 text-muted">{formatDateTime(order.closed_at, i18n.language)}</p>}
          {order.closed_reason && (
            <p className="mt-1 body-3">{t('medicines.order.reason', { reason: order.closed_reason })}</p>
          )}
        </div>
      )}
    </Cloth>
  )
}

/** What was ordered and what it costs. */
export function OrderItems({ order, flagUnprescribed }: { order: MedicineOrder; flagUnprescribed?: boolean }) {
  const { t, i18n } = useTranslation()
  return (
    <>
      <ul>
        {order.items.map((item) => (
          <li key={item.id} className="flex items-start justify-between gap-4 border-b border-border py-3 first:pt-0">
            <div className="min-w-0">
              <p className="body-1">{medicineTitle(item)}</p>
              <p className="body-6 text-muted">{medicineDetail(item)}</p>
              {flagUnprescribed && !item.prescription_id && !item.record_id && (
                <Badge tone="warning">{t('pharmacy.notPrescribed')}</Badge>
              )}
            </div>
            <p className="shrink-0 text-right body-3 tabular">
              <span className="block body-1">× {item.quantity}</span>
              {formatPrice(item.unit_price_bdt * item.quantity, i18n.language)}
            </p>
          </li>
        ))}
      </ul>
      <Totals
        subtotal={order.subtotal_bdt}
        discount={order.discount_bdt}
        delivery={order.delivery_fee_bdt}
        total={order.total_bdt}
      />
    </>
  )
}

interface TotalsProps {
  subtotal: number
  discount?: number
  /** Null until a region is chosen */
  delivery: number | null
  total: number
}

export function Totals({ subtotal, discount = 0, delivery, total }: TotalsProps) {
  const { t, i18n } = useTranslation()
  return (
    <dl className="mt-3 grid grid-cols-[1fr_auto] gap-2 body-3 tabular [&_dd]:text-right">
      <dt className="text-muted">{t('medicines.cart.subtotal')}</dt>
      <dd>{formatCurrency(subtotal, i18n.language)}</dd>
      {discount > 0 && (
        <>
          <dt className="text-muted">{t('medicines.coupon.discount')}</dt>
          <dd>{formatCurrency(-discount, i18n.language)}</dd>
        </>
      )}
      <dt className="text-muted">{t('medicines.cart.delivery')}</dt>
      <dd>{delivery === null ? t('medicines.checkout.chooseRegion') : formatCurrency(delivery, i18n.language)}</dd>
      <dt className="body-1">{t('medicines.cart.total')}</dt>
      <dd className="body-1">{formatCurrency(total, i18n.language)}</dd>
    </dl>
  )
}
