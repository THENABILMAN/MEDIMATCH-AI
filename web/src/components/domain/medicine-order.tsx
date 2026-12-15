import { CaretRight, Check } from '@phosphor-icons/react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { cn } from '../../lib/cn'
import { formatCurrency, formatDateTime, formatPrice } from '../../lib/format'
import type { MedicineOrder } from '../../types'
import { Badge } from '../ui/badge'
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

/** The order's steps, ticked as the pharmacy moves it on. */
export function OrderProgress({ order }: { order: MedicineOrder }) {
  const { t, i18n } = useTranslation()
  const stopped = order.status === 'rejected' || order.status === 'cancelled'
  const steps = stopped ? ORDER_STEPS.filter((step) => stepTime(order, step)) : ORDER_STEPS
  const current = stopped ? -1 : ORDER_STEPS.indexOf(order.status as (typeof ORDER_STEPS)[number])

  return (
    <ol className="flex flex-col">
      {steps.map((step, index) => {
        const time = stepTime(order, step)
        return (
          <li
            key={step}
            aria-current={index === current ? 'step' : undefined}
            className="relative flex gap-3 pb-4 last:pb-0 [&:not(:last-child)]:before:absolute [&:not(:last-child)]:before:top-6 [&:not(:last-child)]:before:bottom-0 [&:not(:last-child)]:before:left-3 [&:not(:last-child)]:before:w-px [&:not(:last-child)]:before:bg-border"
          >
            <span
              aria-hidden
              className={cn(
                'flex size-6 shrink-0 items-center justify-center rounded-full border',
                time ? 'border-primary bg-primary text-white' : 'border-control bg-surface'
              )}
            >
              {time && <Check className="size-4" />}
            </span>
            <span>
              <span className={cn('block', index === current ? 'body-1' : 'body-3', !time && 'text-muted')}>
                {t(`medicines.order.step.${step}`)}
              </span>
              {time && <span className="block body-6 text-muted">{formatDateTime(time, i18n.language)}</span>}
            </span>
          </li>
        )
      })}
      {stopped && (
        <li className="mt-4 rounded-xl bg-canvas p-3">
          <p className="body-1">{t(`medicines.order.status.${order.status}`)}</p>
          {order.closed_at && <p className="body-6 text-muted">{formatDateTime(order.closed_at, i18n.language)}</p>}
          {order.closed_reason && (
            <p className="mt-1 body-3">{t('medicines.order.reason', { reason: order.closed_reason })}</p>
          )}
        </li>
      )}
    </ol>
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
      <Totals subtotal={order.subtotal_bdt} delivery={order.delivery_fee_bdt} total={order.total_bdt} />
    </>
  )
}

export function Totals({ subtotal, delivery, total }: { subtotal: number; delivery: number; total: number }) {
  const { t, i18n } = useTranslation()
  return (
    <dl className="mt-3 grid grid-cols-[1fr_auto] gap-2 body-3 tabular [&_dd]:text-right">
      <dt className="text-muted">{t('medicines.cart.subtotal')}</dt>
      <dd>{formatCurrency(subtotal, i18n.language)}</dd>
      <dt className="text-muted">{t('medicines.cart.delivery')}</dt>
      <dd>{formatCurrency(delivery, i18n.language)}</dd>
      <dt className="body-1">{t('medicines.cart.total')}</dt>
      <dd className="body-1">{formatCurrency(total, i18n.language)}</dd>
    </dl>
  )
}
