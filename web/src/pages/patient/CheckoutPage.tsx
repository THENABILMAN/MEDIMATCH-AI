import { zodResolver } from '@hookform/resolvers/zod'
import { CheckCircle, UploadSimple } from '@phosphor-icons/react'
import { useMemo, useRef, useState } from 'react'
import { useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate } from 'react-router-dom'
import { z } from 'zod'
import { useAddToCart, useCart, useDeliveryAreas, usePlaceOrder } from '../../api/pharmacy-hooks'
import { CartTable } from '../../components/domain/cart-table'
import { CouponForm } from '../../components/domain/coupon-form'
import { DeliveryFields, type DeliveryValues } from '../../components/domain/delivery-fields'
import { medicineTitle } from '../../components/domain/medicine-facts'
import { Totals } from '../../components/domain/medicine-order'
import { MedicineSearch } from '../../components/domain/medicine-parts'
import { PaymentForm } from '../../components/domain/payment-form'
import { PHOTO_TYPES, useSendPrescription } from '../../components/domain/prescription-upload'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { Checkbox, RadioGroup } from '../../components/ui/choice'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { StitchEdge } from '../../components/ui/stitch'
import { useToast } from '../../components/ui/toast'
import { useAuth } from '../../contexts/AuthContext'
import { errorMessage } from '../../lib/errors'
import { formatCurrency } from '../../lib/format'
import { deliveryFee, discount } from '../../lib/order-total'
import type { Cart, CouponOffer, DeliveryRegion, PaymentSubmission, Pharmacy } from '../../types'

/** A photo of the prescription. The order cannot go without one. */
function PrescriptionBox({ added }: { added: boolean }) {
  const { t } = useTranslation()
  const { onFile, problem, reading } = useSendPrescription()
  const inputRef = useRef<HTMLInputElement>(null)
  return (
    <section className="flex flex-col items-start gap-2">
      <h2 className="heading-6">{t('medicines.checkout.prescription')}</h2>
      <p className="flex items-center gap-2 body-3">
        {added && <CheckCircle aria-hidden weight="fill" className="size-5 shrink-0 text-success" />}
        {t(added ? 'medicines.checkout.prescriptionAdded' : 'medicines.cart.needsPrescription')}
      </p>
      <input
        ref={inputRef}
        type="file"
        aria-label={t('medicines.upload')}
        accept={PHOTO_TYPES.join(',')}
        onChange={(event) => void onFile(event)}
        className="sr-only"
        tabIndex={-1}
      />
      <Button variant="secondary" loading={reading} onClick={() => inputRef.current?.click()}>
        <UploadSimple aria-hidden className="size-4" />
        {t(added ? 'medicines.checkout.prescriptionAnother' : 'medicines.checkout.prescriptionSelect')}
      </Button>
      <p role="status" className="body-6 text-muted empty:hidden">
        {reading && t('medicines.reading')}
      </p>
      {problem && <Banner tone="warning">{problem}</Banner>}
    </section>
  )
}

function Checkout({ cart, pharmacy, regions }: { cart: Cart; pharmacy: Pharmacy; regions: DeliveryRegion[] }) {
  const { t, i18n } = useTranslation()
  const navigate = useNavigate()
  const { toast } = useToast()
  const { profile } = useAuth()
  const add = useAddToCart()
  const place = usePlaceOrder()
  const [paying, setPaying] = useState<'cash' | 'online'>('cash')
  const [monthly, setMonthly] = useState(false)
  const [offer, setOffer] = useState<CouponOffer | null>(null)

  const schema = useMemo(
    () =>
      z.object({
        recipient_name: z.string().trim().min(2, t('medicines.checkout.nameError')).max(100),
        phone: z
          .string()
          .refine((text) => /^(\+?88)?01[3-9]\d{8}$/.test(text.replace(/[\s-]/g, '')), t('medicines.checkout.phoneError')),
        region: z.string().min(1, t('medicines.checkout.regionError')),
        district: z.string().min(1, t('medicines.checkout.districtError')),
        area: z.string().trim().max(100),
        address: z.string().trim().min(10, t('medicines.checkout.addressError')).max(300),
        note: z.string().trim().max(300),
      }),
    [t]
  )
  const form = useForm<DeliveryValues>({
    resolver: zodResolver(schema),
    mode: 'onTouched',
    defaultValues: {
      recipient_name: profile?.full_name ?? '',
      phone: profile?.phone ?? '',
      region: '',
      district: '',
      area: '',
      address: '',
      note: '',
    },
  })

  const delivery = deliveryFee(pharmacy, form.watch('region'))
  const off = discount(cart.subtotal_bdt, offer)
  const total = cart.subtotal_bdt - off + (delivery ?? 0)
  const problem = !pharmacy.is_open
    ? t('medicines.cart.closed', { pharmacy: pharmacy.name })
    : cart.items.some((item) => !item.medicine.in_stock)
      ? t('medicines.cart.outOfStock')
      : null
  const ready = !problem && cart.has_prescription
  const payTo = paying === 'online' ? pharmacy.payment_number : null
  const submitLabel =
    delivery === null
      ? t('medicines.checkout.placeFirst')
      : t('medicines.checkout.place', { total: formatCurrency(total, i18n.language) })

  async function order(values: DeliveryValues, payment: PaymentSubmission | null) {
    try {
      const made = await place.mutateAsync({
        ...values,
        monthly,
        coupon_code: off > 0 ? offer?.code : null,
        expected_total_bdt: total,
        payment,
      })
      toast(t('medicines.checkout.placed', { pharmacy: made.pharmacy.name }))
      navigate(`/medicines/orders/${made.id}`, { replace: true })
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <>
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] lg:items-start">
        <div className="flex min-w-0 flex-col gap-6">
          <section>
            <h2 className="mb-3 heading-5">{t('medicines.checkout.summary')}</h2>
            <CartTable cart={cart} />
          </section>
          {problem && <Banner tone="warning">{problem}</Banner>}
          <CouponForm offer={offer} subtotal={cart.subtotal_bdt} onChange={setOffer} />
          <section className="rounded-2xl border border-border bg-surface p-4">
            <Checkbox
              checked={monthly}
              onCheckedChange={(checked) => setMonthly(checked === true)}
              label={
                <>
                  <span className="block body-1">{t('medicines.monthly.label')}</span>
                  <span className="block body-6 text-muted">{t('medicines.monthly.hint')}</span>
                </>
              }
            />
          </section>
          <section className="rounded-2xl border border-border bg-surface p-4">
            <h2 className="mb-3 heading-6">{t('medicines.cart.addMore')}</h2>
            <MedicineSearch
              adding={add.isPending}
              onAdd={(medicine) =>
                add.mutate([{ medicine_id: medicine.id, quantity: 1 }], {
                  onSuccess: () => toast(t('medicines.added', { name: medicineTitle(medicine) })),
                  onError: (error) => toast(errorMessage(error, t), 'error'),
                })
              }
            />
          </section>
        </div>

        <div className="flex min-w-0 flex-col gap-6">
          <section className="relative rounded-2xl bg-surface p-6">
            <StitchEdge radius={12} />
            <h2 className="heading-5">{t('medicines.checkout.orderSummary')}</h2>
            <Totals subtotal={cart.subtotal_bdt} discount={off} delivery={delivery} total={total} />
          </section>
          <section className="flex flex-col gap-6 rounded-2xl border border-border bg-surface p-4 md:p-6">
            <form
              id="delivery"
              noValidate
              className="flex flex-col gap-4"
              onSubmit={(event) => {
                // Enter in a box must not get past a button that is off
                if (ready && !payTo) return void form.handleSubmit((values) => order(values, null))(event)
                event.preventDefault()
              }}
            >
              <h2 className="heading-5">{t('medicines.checkout.shipping')}</h2>
              <DeliveryFields form={form} regions={regions} />
            </form>
            <PrescriptionBox added={cart.has_prescription} />
            <section>
              <h2 className="heading-6">{t('medicines.checkout.payment')}</h2>
              {pharmacy.payment_number ? (
                <RadioGroup
                  aria-label={t('medicines.checkout.payment')}
                  value={paying}
                  onValueChange={(value) => setPaying(value as 'cash' | 'online')}
                  options={[
                    { value: 'cash', label: t('medicines.checkout.cash'), description: t('medicines.checkout.cashHint') },
                    { value: 'online', label: t('medicines.checkout.online'), description: t('medicines.checkout.onlineHint') },
                  ]}
                />
              ) : (
                <p className="body-3">
                  {t('medicines.checkout.cash')}. {t('medicines.checkout.cashHint')}
                </p>
              )}
            </section>
            {ready &&
              payTo &&
              // The amount to send is not known until the region is
              (delivery === null ? (
                <p className="body-3">{t('medicines.checkout.payAfterRegion')}</p>
              ) : (
                <PaymentForm
                  amount={total}
                  payTo={payTo}
                  submitLabel={submitLabel}
                  // The address is checked first, so money details are never sent with a missing one
                  onSubmit={(payment) => form.handleSubmit((values) => order(values, payment))()}
                />
              ))}
          </section>
        </div>
      </div>
      {!(ready && payTo) && (
        <div className="mt-8 flex justify-center">
          <Button type="submit" form="delivery" size="lg" disabled={!ready} loading={place.isPending}>
            {submitLabel}
          </Button>
        </div>
      )}
      <p className="mt-6 text-center body-6 text-muted">{t('medicines.demo', { pharmacy: pharmacy.name })}</p>
    </>
  )
}

/** The whole order on one page: what is in it, what it costs, where it goes and how it is paid. */
export default function CheckoutPage() {
  const { t } = useTranslation()
  const cart = useCart()
  const areas = useDeliveryAreas()
  const failed = [cart, areas].find((query) => query.isError)

  let body
  if (failed) {
    body = <ErrorState error={failed.error} onRetry={() => void failed.refetch()} />
  } else if (!cart.data || !areas.data) {
    body = <Skeleton className="h-96" />
  } else if (!cart.data.pharmacy) {
    body = (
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
    )
  } else {
    body = <Checkout cart={cart.data} pharmacy={cart.data.pharmacy} regions={areas.data} />
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader
        title={t('medicines.checkout.title')}
        description={cart.data?.pharmacy ? t('medicines.cart.lead', { pharmacy: cart.data.pharmacy.name }) : undefined}
      />
      {body}
    </div>
  )
}
