import { ArrowsLeftRight, Trash } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { useAddToCart, useAlternatives, useCart, useChangeCartItem, useRemoveCartItem } from '../../api/pharmacy-hooks'
import { medicineTitle } from '../../components/domain/medicine-facts'
import { Totals } from '../../components/domain/medicine-order'
import { MedicineLabel, MedicineSearch, QuantityPicker } from '../../components/domain/medicine-parts'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { Dialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { StitchEdge } from '../../components/ui/stitch'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatPrice } from '../../lib/format'
import type { PharmacyMedicine } from '../../types'

/** Other brands with the same generic, strength and form. The patient picks; nothing is suggested. */
function OtherBrands({ medicine, onClose }: { medicine: PharmacyMedicine; onClose: () => void }) {
  const { t } = useTranslation()
  const { toast } = useToast()
  const others = useAlternatives(medicine.id)
  const change = useChangeCartItem()

  async function swap(other: PharmacyMedicine) {
    try {
      await change.mutateAsync({ id: medicine.id, swap_to: other.id })
      toast(t('medicines.cart.swapped', { name: medicineTitle(other) }))
      onClose()
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <Dialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={t('medicines.cart.swapTitle', { name: medicineTitle(medicine) })}
      description={t('medicines.cart.swapBody')}
    >
      {others.isPending ? (
        <Skeleton className="h-40" />
      ) : others.isError ? (
        <ErrorState error={others.error} onRetry={() => void others.refetch()} />
      ) : others.data.length === 0 ? (
        <p className="body-3">{t('medicines.cart.swapNone')}</p>
      ) : (
        <ul>
          {others.data.map((other) => (
            <li key={other.id} className="flex items-center justify-between gap-3 border-b border-border py-3 last:border-b-0">
              <MedicineLabel medicine={other} />
              <Button
                size="sm"
                variant="secondary"
                disabled={change.isPending}
                aria-label={t('medicines.cart.swapNamed', { name: medicineTitle(other) })}
                onClick={() => void swap(other)}
              >
                {t('medicines.cart.swap')}
              </Button>
            </li>
          ))}
        </ul>
      )}
    </Dialog>
  )
}

/** The patient changes quantities and brands, adds and removes, then goes on to delivery. */
export default function CartPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const cart = useCart()
  const change = useChangeCartItem()
  const remove = useRemoveCartItem()
  const add = useAddToCart()
  const [swapping, setSwapping] = useState<PharmacyMedicine | null>(null)

  const busy = change.isPending || remove.isPending || add.isPending
  const failed = (error: unknown) => toast(errorMessage(error, t), 'error')

  if (cart.isPending || cart.isError || !cart.data.pharmacy) {
    return (
      <div className="page-gutter py-6 md:py-8">
        <PageHeader title={t('medicines.cart.title')} />
        {cart.isPending ? (
          <Skeleton className="h-96" />
        ) : cart.isError ? (
          <ErrorState error={cart.error} onRetry={() => void cart.refetch()} />
        ) : (
          <EmptyState
            illustration="capsule"
            title={t('medicines.cart.emptyTitle')}
            description={t('medicines.cart.emptyBody')}
            action={
              <Button asChild>
                <Link to="/medicines">{t('medicines.upload')}</Link>
              </Button>
            }
          />
        )}
      </div>
    )
  }

  const { pharmacy, items, ...totals } = cart.data
  const missing = items.some((item) => !item.medicine.in_stock)
  const problem = !pharmacy.is_open
    ? t('medicines.cart.closed', { pharmacy: pharmacy.name })
    : missing
      ? t('medicines.cart.outOfStock')
      : !totals.has_prescription
        ? t('medicines.cart.needsPrescription')
        : null

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('medicines.cart.title')} description={t('medicines.cart.lead', { pharmacy: pharmacy.name })} />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <div className="flex flex-col gap-6">
          <ul className="rounded-2xl border border-border bg-surface">
            {items.map(({ medicine, quantity, line_total_bdt }) => {
              const name = medicineTitle(medicine)
              return (
                <li key={medicine.id} className="flex flex-col gap-3 border-b border-border p-4 last:border-b-0">
                  <div className="flex items-start justify-between gap-4">
                    <MedicineLabel medicine={medicine} />
                    <span className="shrink-0 body-1 tabular">{formatPrice(line_total_bdt, i18n.language)}</span>
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    <QuantityPicker
                      name={name}
                      value={quantity}
                      onChange={(next) => change.mutate({ id: medicine.id, quantity: next }, { onError: failed })}
                    />
                    <Button
                      size="sm"
                      variant="ghost"
                      aria-label={t('medicines.cart.otherBrandsNamed', { name })}
                      onClick={() => setSwapping(medicine)}
                    >
                      <ArrowsLeftRight aria-hidden className="size-4" />
                      {t('medicines.cart.otherBrands')}
                    </Button>
                    <Button
                      size="sm"
                      variant="ghost"
                      disabled={busy}
                      aria-label={t('medicines.cart.removeNamed', { name })}
                      onClick={() => remove.mutate(medicine.id, { onError: failed })}
                    >
                      <Trash aria-hidden className="size-4" />
                      {t('medicines.cart.remove')}
                    </Button>
                  </div>
                </li>
              )
            })}
          </ul>
          <section className="rounded-2xl border border-border bg-surface p-4">
            <h2 className="mb-3 heading-6">{t('medicines.cart.addMore')}</h2>
            <MedicineSearch
              adding={busy}
              onAdd={(medicine) =>
                add.mutate([{ medicine_id: medicine.id, quantity: 1 }], {
                  onSuccess: () => toast(t('medicines.added', { name: medicineTitle(medicine) })),
                  onError: failed,
                })
              }
            />
          </section>
        </div>

        <aside className="relative flex flex-col gap-4 rounded-2xl bg-surface p-6 md:p-8 lg:sticky lg:top-24 lg:self-start">
          <StitchEdge radius={12} />
          <h2 className="heading-6">{t('medicines.checkout.summary')}</h2>
          <Totals subtotal={totals.subtotal_bdt} delivery={totals.delivery_fee_bdt} total={totals.total_bdt} />
          {problem && <Banner tone="warning">{problem}</Banner>}
          {problem ? (
            <Button disabled>{t('medicines.cart.checkout')}</Button>
          ) : (
            <Button asChild>
              <Link to="/medicines/checkout">{t('medicines.cart.checkout')}</Link>
            </Button>
          )}
          {!totals.has_prescription && (
            <Button asChild variant="secondary">
              <Link to="/medicines">{t('medicines.upload')}</Link>
            </Button>
          )}
        </aside>
      </div>
      {swapping && <OtherBrands medicine={swapping} onClose={() => setSwapping(null)} />}
    </div>
  )
}
