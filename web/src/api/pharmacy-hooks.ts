import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import type { Cart, CartAdd, OrderInput, OrderStep, OrderView, PharmacyOrder, PharmacySettings } from '../types'
import { api } from './client'

export const medicineKeys = {
  prescription: (id: string) => ['prescription', id] as const,
  prescriptionPhoto: (id: string) => ['prescription', id, 'photo'] as const,
  fromRecord: (id: string) => ['prescription', 'record', id] as const,
  search: (text: string) => ['medicines', 'search', text] as const,
  alternatives: (id: string) => ['medicines', id, 'alternatives'] as const,
  cart: ['cart'] as const,
  areas: ['delivery-areas'] as const,
  orders: ['orders'] as const,
  order: (id: string) => ['orders', id] as const,
}

export const pharmacyKeys = {
  all: ['pharmacy'] as const,
  me: ['pharmacy', 'me'] as const,
  orders: ['pharmacy', 'orders'] as const,
  medicines: ['pharmacy', 'medicines'] as const,
  coupons: ['pharmacy', 'coupons'] as const,
  admin: ['admin', 'pharmacies'] as const,
}

// An order moves while someone is watching it, so open pages ask again on their own
const LIVE = { refetchInterval: 10_000, refetchIntervalInBackground: true, refetchOnWindowFocus: 'always' } as const
// A link to a photo works for five minutes
const PHOTO_STALE_MS = 4 * 60 * 1000

/* The patient's prescription */

export function useUploadPrescription() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.medicines.uploadPrescription,
    onSuccess: (read) => client.setQueryData(medicineKeys.prescription(read.id), read),
  })
}

export function usePrescription(id: string | undefined) {
  return useQuery({
    queryKey: medicineKeys.prescription(id ?? ''),
    queryFn: () => api.medicines.prescription(id ?? ''),
    enabled: Boolean(id),
  })
}

export function usePrescriptionPhoto(id: string | undefined) {
  return useQuery({
    queryKey: medicineKeys.prescriptionPhoto(id ?? ''),
    queryFn: () => api.medicines.prescriptionUrl(id ?? ''),
    enabled: Boolean(id),
    staleTime: PHOTO_STALE_MS,
  })
}

export function useRecordMedicines(recordId: string | undefined) {
  return useQuery({
    queryKey: medicineKeys.fromRecord(recordId ?? ''),
    queryFn: () => api.medicines.fromRecord(recordId ?? ''),
    enabled: Boolean(recordId),
  })
}

export function useMedicineSearch(text: string) {
  return useQuery({
    queryKey: medicineKeys.search(text),
    queryFn: () => api.medicines.search(text),
    enabled: text.length >= 2,
  })
}

export function useAlternatives(id: string | undefined) {
  return useQuery({
    queryKey: medicineKeys.alternatives(id ?? ''),
    queryFn: () => api.medicines.alternatives(id ?? ''),
    enabled: Boolean(id),
  })
}

/* The cart. Every change answers with the whole cart, so line prices are never worked out here */

export function useCart() {
  return useQuery({ queryKey: medicineKeys.cart, queryFn: api.medicines.cart, staleTime: 0 })
}

function useCartMutation<T>(mutationFn: (input: T) => Promise<Cart>, onMutate?: (input: T) => void) {
  const client = useQueryClient()
  return useMutation({
    mutationFn,
    // One at a time, so quick presses are saved in the order they were made
    scope: { id: 'cart' },
    mutationKey: medicineKeys.cart,
    onMutate: async (input: T) => {
      // A read already on its way would bring back the old numbers
      await client.cancelQueries({ queryKey: medicineKeys.cart })
      onMutate?.(input)
    },
    // Only the last answer is shown, so an earlier one cannot undo a newer press
    onSuccess: (cart) => {
      if (client.isMutating({ mutationKey: medicineKeys.cart }) === 1) client.setQueryData(medicineKeys.cart, cart)
    },
    onError: () => void client.invalidateQueries({ queryKey: medicineKeys.cart }),
  })
}

export function useAddToCart() {
  return useCartMutation((items: CartAdd[]) => api.medicines.addToCart(items))
}

interface CartChange {
  id: string
  quantity?: number
  swap_to?: string
}

export function useChangeCartItem() {
  const client = useQueryClient()
  return useCartMutation(
    ({ id, ...change }: CartChange) => api.medicines.changeItem(id, change),
    ({ id, quantity }) => {
      // The number moves at once. The totals follow when the server answers
      if (!quantity) return
      client.setQueryData<Cart>(medicineKeys.cart, (cart) =>
        cart && { ...cart, items: cart.items.map((item) => (item.medicine.id === id ? { ...item, quantity } : item)) }
      )
    }
  )
}

export function useRemoveCartItem() {
  return useCartMutation((id: string) => api.medicines.removeItem(id))
}

/* The patient's orders */

export function useDeliveryAreas() {
  return useQuery({ queryKey: medicineKeys.areas, queryFn: api.medicines.deliveryAreas, staleTime: Infinity })
}

export function useCheckCoupon() {
  return useMutation({ mutationFn: api.medicines.checkCoupon })
}

/** Fills the cart with an earlier order's medicines. Nothing is ordered by this. */
export function useRepeatOrder() {
  return useCartMutation(api.medicines.repeatOrder)
}

export function useStopMonthly() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.medicines.stopMonthly,
    onSettled: () => void client.invalidateQueries({ queryKey: medicineKeys.orders }),
  })
}

export function usePlaceOrder() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (order: OrderInput) => api.medicines.placeOrder(order),
    onSuccess: (order) => {
      client.setQueryData(medicineKeys.order(order.id), order)
      void client.invalidateQueries({ queryKey: medicineKeys.orders, exact: true })
    },
    // A price or stock change is why most orders are refused, so the cart is read again
    onError: () => void client.invalidateQueries({ queryKey: medicineKeys.cart }),
  })
}

export function useMyOrders() {
  return useQuery({ queryKey: medicineKeys.orders, queryFn: api.medicines.orders, ...LIVE })
}

export function useMyOrder(id: string) {
  return useQuery({ queryKey: medicineKeys.order(id), queryFn: () => api.medicines.order(id), ...LIVE })
}

export function useCancelOrder() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => api.medicines.cancelOrder(id, ''),
    onSettled: () => void client.invalidateQueries({ queryKey: medicineKeys.orders }),
  })
}

/* The pharmacy */

export function useWaitingOrders(enabled: boolean) {
  return useQuery({ queryKey: [...pharmacyKeys.orders, 'waiting'], queryFn: api.pharmacy.waiting, enabled, ...LIVE })
}

export function useMyPharmacy() {
  return useQuery({ queryKey: pharmacyKeys.me, queryFn: api.pharmacy.me })
}

export function useSavePharmacy() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (settings: PharmacySettings) => api.pharmacy.save(settings),
    onSuccess: (pharmacy) => client.setQueryData(pharmacyKeys.me, pharmacy),
  })
}

export function usePharmacyOrders(view: OrderView) {
  return useQuery({ queryKey: [...pharmacyKeys.orders, view], queryFn: () => api.pharmacy.orders(view), ...LIVE })
}

export function usePharmacyOrder(id: string) {
  return useQuery({ queryKey: [...pharmacyKeys.orders, 'one', id], queryFn: () => api.pharmacy.order(id), ...LIVE })
}

export type OrderDecision =
  | { kind: 'step'; step: OrderStep }
  | { kind: 'reject'; reason: string; moneyReceived: boolean }
  | { kind: 'refund'; transactionId: string | null }

export function useDecideOrder(id: string) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (decision: OrderDecision): Promise<PharmacyOrder> => {
      if (decision.kind === 'step') return api.pharmacy.step(id, decision.step)
      if (decision.kind === 'reject') return api.pharmacy.reject(id, decision.reason, decision.moneyReceived)
      return api.pharmacy.refund(id, decision.transactionId)
    },
    onSettled: () => void client.invalidateQueries({ queryKey: pharmacyKeys.orders }),
  })
}

export function useCoupons() {
  return useQuery({ queryKey: pharmacyKeys.coupons, queryFn: api.pharmacy.coupons })
}

export function useAddCoupon() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.pharmacy.addCoupon,
    onSuccess: (coupons) => client.setQueryData(pharmacyKeys.coupons, coupons),
  })
}

export function useRemoveCoupon() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.pharmacy.removeCoupon,
    onSuccess: (coupons) => client.setQueryData(pharmacyKeys.coupons, coupons),
  })
}

export function usePharmacyMedicines(params: { search?: string; limit: number; offset: number }) {
  return useQuery({
    queryKey: [...pharmacyKeys.medicines, params],
    queryFn: () => api.pharmacy.medicines(params),
    placeholderData: (previous) => previous,
  })
}

export function useSaveMedicine() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ id, ...data }: { id: string; price_bdt: number; in_stock: boolean }) =>
      api.pharmacy.saveMedicine(id, data),
    onSuccess: () => client.invalidateQueries({ queryKey: pharmacyKeys.medicines }),
  })
}

/* Admins */

export function useAdminPharmacies() {
  return useQuery({ queryKey: pharmacyKeys.admin, queryFn: api.admin.pharmacies })
}

export function useInvitePharmacyStaff() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: ({ pharmacyId, email }: { pharmacyId: string; email: string }) =>
      api.admin.invitePharmacyStaff(pharmacyId, email),
    onSuccess: (rows) => client.setQueryData(pharmacyKeys.admin, rows),
  })
}

export function useRemovePharmacyStaff() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: api.admin.removePharmacyStaff,
    onSuccess: (rows) => client.setQueryData(pharmacyKeys.admin, rows),
  })
}
