import type { TFunction } from 'i18next'
import { formatCurrency } from '../../lib/format'
import type { MedicineOrder, OrderStatus } from '../../types'

interface Named {
  name: string
  strength?: string | null
  form?: string | null
  generic_name?: string | null
  manufacturer?: string | null
}

export function medicineTitle({ name, strength }: Named): string {
  return [name, strength].filter(Boolean).join(' ')
}

export function medicineDetail({ form, generic_name, manufacturer }: Named): string {
  return [form, generic_name, manufacturer].filter(Boolean).join(' · ')
}

export const ORDER_STEPS = ['placed', 'accepted', 'packed', 'on_the_way', 'delivered'] as const

const TONES: Record<OrderStatus, 'primary' | 'success' | 'warning' | 'neutral' | 'danger'> = {
  placed: 'warning',
  accepted: 'primary',
  packed: 'primary',
  on_the_way: 'primary',
  delivered: 'success',
  rejected: 'danger',
  cancelled: 'neutral',
}

export function orderTone(status: OrderStatus) {
  return TONES[status]
}

/** When an order reached a step, or null when it has not. */
export function stepTime(order: MedicineOrder, step: (typeof ORDER_STEPS)[number]): string | null {
  const times = {
    placed: order.placed_at,
    accepted: order.accepted_at,
    packed: order.packed_at,
    on_the_way: order.sent_at,
    delivered: order.status === 'delivered' ? order.closed_at : null,
  }
  return times[step] ?? null
}

export function paymentText(order: MedicineOrder, t: TFunction, language: string): string {
  return t(`medicines.order.paymentStatus.${order.payment_status}`, {
    amount: formatCurrency(order.total_bdt, language),
    id: order.refund_transaction_id ?? '',
  })
}
