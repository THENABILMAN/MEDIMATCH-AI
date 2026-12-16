import type { CouponOffer, Pharmacy } from '../types'

const DHAKA_CITY = 'Dhaka City'

/** Null until the patient has said where the order goes. */
export function deliveryFee(pharmacy: Pharmacy, region: string): number | null {
  if (!region) return null
  return region === DHAKA_CITY ? pharmacy.delivery_fee_bdt : pharmacy.delivery_fee_outside_bdt
}

/** Off the medicines only. The database rounds the same way and refuses an order that differs. */
export function discount(subtotal: number, offer: CouponOffer | null): number {
  if (!offer || subtotal < offer.min_subtotal_bdt) return 0
  return Math.min(Math.floor((subtotal * offer.percent_off + 50) / 100), subtotal - 1)
}
