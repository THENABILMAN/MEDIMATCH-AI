import { ArrowsLeftRight, Drop, Pill, Syringe, X } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { useAlternatives, useChangeCartItem, useRemoveCartItem } from '../../api/pharmacy-hooks'
import { errorMessage } from '../../lib/errors'
import { formatCurrency, formatPrice } from '../../lib/format'
import type { Cart, PharmacyMedicine } from '../../types'
import { Badge } from '../ui/badge'
import { Button } from '../ui/button'
import { Dialog } from '../ui/dialog'
import { IconButton } from '../ui/icon-button'
import { ErrorState } from '../ui/query-state'
import { Skeleton } from '../ui/skeleton'
import { useToast } from '../ui/toast'
import { medicineDetail, medicineTitle } from './medicine-facts'
import { MedicineLabel, QuantityPicker } from './medicine-parts'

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

/** We hold no product photos, so the form stands in for one. */
function FormIcon({ form = '' }: { form?: string }) {
  const Icon = /injection|infusion|insulin/i.test(form)
    ? Syringe
    : /tablet|capsule|suppository/i.test(form)
      ? Pill
      : Drop
  return (
    <span className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-primary-tint text-primary-hover">
      <Icon aria-hidden className="size-6" />
    </span>
  )
}

const COLUMNS = 'md:grid md:grid-cols-[minmax(0,1fr)_72px_160px_80px_40px] md:items-center md:gap-3'

/** Every medicine in the order. Quantities, brands and removals are saved as they are made. */
export function CartTable({ cart }: { cart: Cart }) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const change = useChangeCartItem()
  const remove = useRemoveCartItem()
  const [swapping, setSwapping] = useState<PharmacyMedicine | null>(null)
  const failed = (error: unknown) => toast(errorMessage(error, t), 'error')

  return (
    <div className="overflow-hidden rounded-2xl border border-border bg-surface">
      {/* Each row says the same in words, so the headings are for the eye only */}
      <div aria-hidden className={`hidden bg-canvas px-4 py-3 body-5 ${COLUMNS}`}>
        <span>{t('medicines.table.product')}</span>
        <span className="text-right">{t('medicines.table.price')}</span>
        <span className="text-center">{t('medicines.table.quantity')}</span>
        <span className="text-right">{t('medicines.table.amount')}</span>
      </div>
      <ul>
        {cart.items.map(({ medicine, quantity, line_total_bdt }) => {
          const name = medicineTitle(medicine)
          return (
            <li key={medicine.id} className={`relative flex flex-wrap items-center gap-3 border-b border-border p-4 ${COLUMNS}`}>
              <div className="flex w-full min-w-0 items-start gap-3 pr-10 md:w-auto md:pr-0">
                <FormIcon form={medicine.form ?? undefined} />
                <div className="min-w-0">
                  <p className="flex flex-wrap items-center gap-2 body-1">
                    {name}
                    {!medicine.in_stock && <Badge tone="warning">{t('medicines.check.outOfStock')}</Badge>}
                  </p>
                  <p className="body-6 text-muted">{medicineDetail(medicine)}</p>
                  <Button
                    size="sm"
                    variant="ghost"
                    className="-ml-3"
                    aria-label={t('medicines.cart.otherBrandsNamed', { name })}
                    onClick={() => setSwapping(medicine)}
                  >
                    <ArrowsLeftRight aria-hidden className="size-4" />
                    {t('medicines.cart.otherBrands')}
                  </Button>
                </div>
              </div>
              <p className="body-3 tabular md:text-right">
                <span className="sr-only">{t('medicines.table.price')} </span>
                {formatPrice(medicine.price_bdt, i18n.language)}
              </p>
              <div className="md:justify-self-center">
                <QuantityPicker
                  name={name}
                  value={quantity}
                  onChange={(next) => change.mutate({ id: medicine.id, quantity: next }, { onError: failed })}
                />
              </div>
              <p className="ml-auto body-1 tabular md:ml-0 md:text-right">
                <span className="sr-only">{t('medicines.table.amount')} </span>
                {formatPrice(line_total_bdt, i18n.language)}
              </p>
              <div className="absolute top-2 right-2 md:static">
                <IconButton
                  label={t('medicines.cart.removeNamed', { name })}
                  disabled={remove.isPending}
                  onClick={() => remove.mutate(medicine.id, { onError: failed })}
                >
                  <X aria-hidden className="size-4" />
                </IconButton>
              </div>
            </li>
          )
        })}
      </ul>
      <p className="flex justify-end gap-6 bg-canvas px-4 py-3 body-1 tabular">
        <span>{t('medicines.cart.total')}</span>
        <span>{formatCurrency(cart.subtotal_bdt, i18n.language)}</span>
      </p>
      {swapping && <OtherBrands medicine={swapping} onClose={() => setSwapping(null)} />}
    </div>
  )
}
