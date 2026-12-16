import { describe, expect, it } from 'vitest'
import { deliveryFee, discount } from '../src/lib/order-total'
import type { Pharmacy } from '../src/types'

const pharmacy = { delivery_fee_bdt: 80, delivery_fee_outside_bdt: 120 } as Pharmacy
const offer = (percent_off: number, min_subtotal_bdt = 0) => ({ code: 'SAVE', percent_off, min_subtotal_bdt })

describe('what an order costs', () => {
  it('charges by region, and nothing is known before one is chosen', () => {
    expect(deliveryFee(pharmacy, '')).toBeNull()
    expect(deliveryFee(pharmacy, 'Dhaka City')).toBe(80)
    expect(deliveryFee(pharmacy, 'Sylhet')).toBe(120)
  })

  // The database works the discount out the same way and refuses an order that differs
  it('rounds a coupon to whole taka, half up', () => {
    expect(discount(205, offer(10))).toBe(21)
    expect(discount(204, offer(10))).toBe(20)
    expect(discount(1, offer(90))).toBe(0)
  })

  it('takes nothing off below the smallest order', () => {
    expect(discount(99, offer(10, 100))).toBe(0)
    expect(discount(100, offer(10, 100))).toBe(10)
    expect(discount(100, null)).toBe(0)
  })
})
