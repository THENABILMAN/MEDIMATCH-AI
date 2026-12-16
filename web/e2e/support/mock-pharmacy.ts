import { deliveryFee, discount } from '../../src/lib/order-total'
import type { AssistantRow, Cart, CartItem, Coupon, DeliveryRegion, Pharmacy, PharmacyMedicine, PharmacyOrder, ReadLine } from '../../src/types'

// A blank sheet of paper stands in for the photo
const PHOTO =
  'data:image/svg+xml,' +
  encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="600" height="800"><rect width="600" height="800" fill="#f4f1ea"/></svg>')

const product = (id: string, name: string, strength: string, form: string, generic_name: string, price_bdt: number, in_stock = true): PharmacyMedicine => ({
  id, name, strength, form, generic_name, price_bdt, in_stock, manufacturer: 'Test Pharma Ltd.',
})

const MEDICINES = [
  product('m-napa', 'Napa', '500 mg', 'Tablet', 'Paracetamol', 1.2),
  product('m-ace', 'Ace', '500 mg', 'Tablet', 'Paracetamol', 1.25),
  product('m-zimax', 'Zimax', '500 mg', 'Tablet', 'Azithromycin', 40),
  product('m-zimax-syrup', 'Zimax', '200 mg/5 ml', 'Suspension', 'Azithromycin', 185, false),
  product('m-seclo', 'Seclo', '20 mg', 'Capsule', 'Omeprazole', 6),
]

const REGIONS: DeliveryRegion[] = [
  { name: 'Dhaka City', districts: [{ name: 'Dhaka City Corporation', areas: ['Adabor', 'Aftabnagar', 'Agargaon', 'Dhanmondi', 'Mirpur 10', 'Mirpur 13'] }] },
  { name: 'Dhaka (outside the city)', districts: [{ name: 'Dhaka District', areas: ['Savar'] }, { name: 'Gazipur', areas: [] }] },
  { name: 'Sylhet', districts: [{ name: 'Habiganj', areas: [] }, { name: 'Sylhet', areas: [] }] },
]

const line = (changes: Partial<ReadLine>): ReadLine => ({
  written: '', name: '', strength: '', form: '', dose: '', duration: '', match: 'none', options: [], quantity: null, ...changes,
})

/** The part of the mock API that sells medicines. */
export class MockPharmacy {
  pharmacy: Pharmacy = {
    id: 'ph1', name: 'Lazz Pharma', address: 'Kalabagan, Dhaka', phone: '01710000009', is_open: true, delivery_fee_bdt: 60, delivery_fee_outside_bdt: 120, payment_number: '01710000009',
  }
  medicines = structuredClone(MEDICINES)
  lines: ReadLine[] = [
    line({ name: 'Napa', strength: '500 mg', form: 'Tab.', dose: '1+1+1', duration: '5 days', match: 'sure', options: [MEDICINES[0]], quantity: 15 }),
    line({ name: 'Zimax', strength: '500', form: 'Cap.', dose: '0+0+1', duration: '3 days', match: 'check', options: [MEDICINES[2], MEDICINES[3]], suggestion: 'closest', quantity: 3 }),
    line({ name: 'Unreadable', match: 'none' }),
  ]
  cart: { id: string; quantity: number; prescription_id?: string | null }[] = []
  orders: PharmacyOrder[] = []
  coupons: Coupon[] = [{ id: 'cp1', code: 'SAVE10', percent_off: 10, min_subtotal_bdt: 100, last_day: null }]
  staff: AssistantRow[] = [
    { id: 'st1', email: 'pharmacy@gmail.com', status: 'active', full_name: 'Sadia Rahman', invited_at: '2026-12-10T04:00:00Z', joined_at: '2026-12-10T05:00:00Z' },
    { id: 'st2', email: 'newstaff@gmail.com', status: 'invited', full_name: null, invited_at: '2026-12-11T04:00:00Z', joined_at: null },
  ]

  constructor(private empty = false) {
    if (empty) {
      this.coupons = []
      return
    }
    this.cart = [
      { id: 'm-napa', quantity: 15, prescription_id: 'rx1' },
      { id: 'm-zimax', quantity: 3, prescription_id: 'rx1' },
    ]
    this.orders = [this.newOrder({ recipient_name: 'Demo Patient Karim', phone: '01710000002', region: 'Dhaka City', district: 'Dhaka City Corporation', area: 'Dhanmondi', address: 'House 12, Road 5' })]
    this.cart.push({ id: 'm-seclo', quantity: 10 })
  }

  private cartView(): Cart {
    const items: CartItem[] = this.cart.map(({ id, quantity, prescription_id }) => {
      const medicine = this.medicines.find((item) => item.id === id) as PharmacyMedicine
      return { medicine, quantity, prescription_id, record_id: null, line_total_bdt: medicine.price_bdt * quantity }
    })
    const subtotal_bdt = Math.ceil(items.reduce((sum, item) => sum + item.line_total_bdt, 0))
    return {
      pharmacy: items.length ? this.pharmacy : null,
      items,
      subtotal_bdt,
      has_prescription: items.some((item) => item.prescription_id),
    }
  }

  private newOrder(input: Record<string, unknown>): PharmacyOrder {
    const cart = this.cartView()
    const coupon = this.coupons.find((item) => item.code === input.coupon_code) ?? null
    const fee = deliveryFee(this.pharmacy, String(input.region)) ?? 0
    const off = discount(cart.subtotal_bdt, coupon)
    const payment = input.payment as { method: 'bkash' | 'nagad'; sender_number: string; transaction_id: string } | null | undefined
    return {
      id: `o${this.orders.length + 1}`,
      order_no: 1001 + this.orders.length,
      status: 'placed',
      pharmacy: this.pharmacy,
      recipient_name: String(input.recipient_name),
      phone: String(input.phone),
      full_address: [input.address, input.area, input.district, input.region].filter(Boolean).join(', '),
      monthly: Boolean(input.monthly),
      repeat_due: false,
      note: (input.note as string) || null,
      items: cart.items.map(({ medicine, quantity, prescription_id }) => ({
        ...medicine, id: `i-${medicine.id}`, unit_price_bdt: medicine.price_bdt, quantity, prescription_id, record_id: null,
      })),
      subtotal_bdt: cart.subtotal_bdt,
      discount_bdt: off,
      coupon_code: coupon?.code ?? null,
      delivery_fee_bdt: fee,
      total_bdt: cart.subtotal_bdt - off + fee,
      payment_method: payment?.method ?? 'cash',
      payment_status: payment ? 'checking' : 'on_delivery',
      sender_number: payment?.sender_number ?? null,
      transaction_id: payment?.transaction_id ?? null,
      placed_at: '2026-12-12T06:00:00Z',
      sources: [{ kind: 'photo', id: 'rx1', lines: ['Tab. Napa 500 mg, 1+1+1, 5 days', 'Cap. Zimax 500, 0+0+1, 3 days'] }],
    }
  }

  private adminView() {
    return [{ ...this.pharmacy, medicine_count: 2771, staff: this.staff }]
  }

  /** Answers a request, or undefined when the path is not about medicines. */
  handle(url: URL, method: string, body: Record<string, unknown>): { body: unknown; status?: number } | undefined {
    const path = url.pathname
    const read = { id: 'rx1', created_at: '2026-12-12T05:00:00Z', was_read: true, lines: this.lines }
    if (path === '/prescriptions') return { body: read, status: 201 }
    if (path === '/prescriptions/rx1') return { body: read }
    if (path === '/prescriptions/rx1/url') return { body: { url: PHOTO } }
    if (path.startsWith('/prescriptions/from-record/')) return { body: this.lines.slice(0, 2) }

    if (path === '/medicines') {
      const text = (url.searchParams.get('search') ?? '').toLowerCase()
      return { body: this.medicines.filter((item) => `${item.name} ${item.generic_name}`.toLowerCase().includes(text)) }
    }
    const others = /^\/medicines\/(.+)\/alternatives$/.exec(path)
    if (others) {
      const asked = this.medicines.find((item) => item.id === others[1])
      return { body: this.medicines.filter((item) => item.id !== asked?.id && item.generic_name === asked?.generic_name && item.form === asked?.form) }
    }

    if (path === '/medicines/delivery-areas') return { body: REGIONS }
    if (path === '/cart/coupon') {
      const coupon = this.coupons.find((item) => item.code === String(body.code).toUpperCase())
      return coupon ? { body: coupon } : { body: { detail: 'This coupon code is not valid.' }, status: 404 }
    }
    if (path === '/cart') return { body: this.cartView() }
    if (path === '/cart/items') {
      for (const item of body.items as { medicine_id: string; quantity: number; prescription_id?: string }[]) {
        this.cart = this.cart.filter((row) => row.id !== item.medicine_id)
        this.cart.push({ id: item.medicine_id, quantity: item.quantity, prescription_id: item.prescription_id })
      }
      return { body: this.cartView(), status: 201 }
    }
    if (path.startsWith('/cart/items/')) {
      const id = path.split('/')[3]
      if (method === 'DELETE') this.cart = this.cart.filter((row) => row.id !== id)
      for (const row of this.cart.filter((item) => item.id === id)) {
        row.quantity = (body.quantity as number) ?? row.quantity
        row.id = (body.swap_to as string) ?? row.id
      }
      return { body: this.cartView() }
    }

    if (path === '/orders/me') return { body: this.orders }
    if (path === '/orders') {
      const order = this.newOrder(body)
      this.orders.unshift(order)
      this.cart = []
      return { body: order, status: 201 }
    }
    const again = /^\/orders\/([^/]+)\/(repeat|stop-monthly)$/.exec(path)
    if (again) {
      const order = this.orders.find((item) => item.id === again[1])
      if (order && again[2] === 'stop-monthly') return { body: Object.assign(order, { monthly: false, repeat_due: false }) }
      this.cart = (order?.items ?? []).map((item) => ({ id: item.id.slice(2), quantity: item.quantity, prescription_id: item.prescription_id }))
      return { body: this.cartView() }
    }
    const mine = /^\/orders\/([^/]+)(\/cancel)?$/.exec(path)
    if (mine) {
      const order = this.orders.find((item) => item.id === mine[1])
      if (!order) return { body: { detail: 'Order not found' }, status: 404 }
      if (mine[2]) Object.assign(order, { status: 'cancelled', payment_status: 'not_paid', closed_at: '2026-12-12T07:00:00Z' })
      return { body: order }
    }

    if (path === '/pharmacy/me') {
      if (method === 'PUT') Object.assign(this.pharmacy, body)
      return { body: this.pharmacy }
    }
    if (path.startsWith('/pharmacy/coupons')) {
      if (method === 'POST') this.coupons.push({ ...(body as unknown as Coupon), code: String(body.code).toUpperCase(), id: `cp${this.coupons.length + 1}` })
      if (method === 'DELETE') this.coupons = this.coupons.filter((item) => item.id !== path.split('/')[3])
      return { body: this.coupons }
    }
    if (path === '/pharmacy/orders/waiting') return { body: { waiting: this.orders.filter((item) => item.status === 'placed').length } }
    if (path === '/pharmacy/orders') {
      const views: Record<string, string[]> = { new: ['placed'], active: ['accepted', 'packed', 'on_the_way'], refunds: [], done: ['delivered', 'rejected', 'cancelled'] }
      return { body: this.orders.filter((item) => views[url.searchParams.get('view') ?? 'new'].includes(item.status)) }
    }
    const step = /^\/pharmacy\/orders\/([^/]+)(?:\/(accept|pack|send|deliver|reject|refund))?$/.exec(path)
    if (step) {
      const order = this.orders.find((item) => item.id === step[1])
      if (!order) return { body: { detail: 'Order not found' }, status: 404 }
      const now = new Date().toISOString()
      if (step[2] === 'accept') Object.assign(order, { status: 'accepted', accepted_at: now })
      if (step[2] === 'pack') Object.assign(order, { status: 'packed', packed_at: now })
      if (step[2] === 'send') Object.assign(order, { status: 'on_the_way', sent_at: now })
      if (step[2] === 'deliver') Object.assign(order, { status: 'delivered', closed_at: now, payment_status: 'paid' })
      if (step[2] === 'reject') Object.assign(order, { status: 'rejected', closed_at: now, closed_reason: body.reason, payment_status: 'not_paid' })
      return { body: order }
    }
    if (path === '/pharmacy/medicines') {
      const text = (url.searchParams.get('search') ?? '').toLowerCase()
      const items = this.empty ? [] : this.medicines.filter((item) => item.name.toLowerCase().includes(text))
      return { body: { items, total: items.length, limit: 25, offset: 0 } }
    }
    if (path.startsWith('/pharmacy/medicines/')) {
      const medicine = this.medicines.find((item) => item.id === path.split('/')[3])
      return { body: Object.assign(medicine ?? {}, body) }
    }

    if (path === '/admin/pharmacies') return { body: this.empty ? [] : this.adminView() }
    if (path.startsWith('/admin/pharmacies/staff/')) {
      this.staff = this.staff.filter((row) => row.id !== path.split('/')[4])
      return { body: this.adminView() }
    }
    if (/^\/admin\/pharmacies\/.+\/staff$/.test(path)) {
      this.staff.push({ id: `st${this.staff.length + 1}`, email: String(body.email), status: 'invited', full_name: null, invited_at: new Date().toISOString(), joined_at: null })
      return { body: this.adminView(), status: 201 }
    }
    return undefined
  }
}
