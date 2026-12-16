import { zodResolver } from '@hookform/resolvers/zod'
import { useMemo, useState } from 'react'
import { useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { Link, Navigate, useNavigate } from 'react-router-dom'
import { z } from 'zod'
import { useCart, usePlaceOrder } from '../../api/pharmacy-hooks'
import { Totals } from '../../components/domain/medicine-order'
import { medicineTitle } from '../../components/domain/medicine-facts'
import { PaymentForm } from '../../components/domain/payment-form'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { RadioGroup } from '../../components/ui/choice'
import { Field } from '../../components/ui/field'
import { Input, Textarea } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { StitchEdge } from '../../components/ui/stitch'
import { useToast } from '../../components/ui/toast'
import { useAuth } from '../../contexts/AuthContext'
import { errorMessage } from '../../lib/errors'
import { formatCurrency } from '../../lib/format'
import type { Cart, PaymentSubmission } from '../../types'

interface Values {
  recipient_name: string
  phone: string
  address: string
  note: string
}

function CheckoutForm({ cart }: { cart: Cart }) {
  const { t, i18n } = useTranslation()
  const navigate = useNavigate()
  const { toast } = useToast()
  const { profile } = useAuth()
  const place = usePlaceOrder()
  const [paying, setPaying] = useState<'cash' | 'online'>('cash')
  const pharmacy = cart.pharmacy
  const total = formatCurrency(cart.total_bdt, i18n.language)

  const schema = useMemo(
    () =>
      z.object({
        recipient_name: z.string().trim().min(2, t('medicines.checkout.nameError')).max(100),
        phone: z
          .string()
          .refine((text) => /^(\+?88)?01[3-9]\d{8}$/.test(text.replace(/[\s-]/g, '')), t('medicines.checkout.phoneError')),
        address: z.string().trim().min(10, t('medicines.checkout.addressError')).max(300),
        note: z.string().trim().max(300),
      }),
    [t]
  )
  const {
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<Values>({
    resolver: zodResolver(schema),
    mode: 'onTouched',
    defaultValues: { recipient_name: profile?.full_name ?? '', phone: profile?.phone ?? '', address: '', note: '' },
  })

  async function order(values: Values, payment: PaymentSubmission | null) {
    try {
      const made = await place.mutateAsync({ ...values, expected_total_bdt: cart.total_bdt, payment })
      toast(t('medicines.checkout.placed', { pharmacy: made.pharmacy.name }))
      navigate(`/medicines/orders/${made.id}`, { replace: true })
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="flex flex-col gap-6 rounded-2xl border border-border bg-surface p-4 md:p-6">
      <form
        id="delivery"
        noValidate
        className="flex flex-col gap-4"
        onSubmit={(event) => void handleSubmit((values) => order(values, null))(event)}
      >
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label={t('medicines.checkout.name')} error={errors.recipient_name?.message}>
            {(control) => <Input {...control} autoComplete="name" {...register('recipient_name')} />}
          </Field>
          <Field label={t('medicines.checkout.phone')} hint={t('medicines.checkout.phoneHint')} error={errors.phone?.message}>
            {(control) => (
              <Input {...control} type="tel" inputMode="tel" autoComplete="tel" placeholder="01712345678" {...register('phone')} />
            )}
          </Field>
        </div>
        <Field label={t('medicines.checkout.address')} hint={t('medicines.checkout.addressHint')} error={errors.address?.message}>
          {(control) => <Textarea {...control} autoComplete="street-address" maxLength={300} {...register('address')} />}
        </Field>
        <Field label={t('medicines.checkout.note')} optional={t('common.optional')} error={errors.note?.message}>
          {(control) => <Input {...control} maxLength={300} {...register('note')} />}
        </Field>
      </form>

      {pharmacy?.payment_number && (
        <section>
          <h2 className="heading-6">{t('medicines.checkout.payment')}</h2>
          <RadioGroup
            aria-label={t('medicines.checkout.payment')}
            value={paying}
            onValueChange={(value) => setPaying(value as 'cash' | 'online')}
            options={[
              { value: 'cash', label: t('medicines.checkout.cash'), description: t('medicines.checkout.cashHint') },
              { value: 'online', label: t('medicines.checkout.online'), description: t('medicines.checkout.onlineHint') },
            ]}
          />
        </section>
      )}

      {paying === 'online' && pharmacy?.payment_number ? (
        <PaymentForm
          amount={cart.total_bdt}
          payTo={pharmacy.payment_number}
          submitLabel={t('medicines.checkout.place', { total })}
          // The address is checked first, so money details are never sent with a missing one
          onSubmit={(payment) => handleSubmit((values) => order(values, payment))()}
        />
      ) : (
        <div className="flex flex-col items-start gap-3">
          {!pharmacy?.payment_number && (
            <p className="body-3">
              {t('medicines.checkout.cash')}. {t('medicines.checkout.cashHint')}
            </p>
          )}
          <Button type="submit" form="delivery" size="lg" loading={place.isPending}>
            {t('medicines.checkout.place', { total })}
          </Button>
        </div>
      )}
    </div>
  )
}

/** Where the medicines go and how they are paid for. */
export default function CheckoutPage() {
  const { t } = useTranslation()
  const cart = useCart()

  if (cart.isSuccess && (!cart.data.pharmacy || cart.data.items.length === 0)) return <Navigate to="/medicines/cart" replace />

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader
        title={t('medicines.checkout.title')}
        description={cart.data?.pharmacy ? t('medicines.checkout.lead', { pharmacy: cart.data.pharmacy.name }) : undefined}
      />
      {cart.isPending ? (
        <Skeleton className="h-96" />
      ) : cart.isError ? (
        <ErrorState error={cart.error} onRetry={() => void cart.refetch()} />
      ) : (
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
          <CheckoutForm cart={cart.data} />
          <aside className="relative flex flex-col gap-3 rounded-2xl bg-surface p-6 md:p-8 lg:self-start">
            <StitchEdge radius={12} />
            <h2 className="heading-6">{t('medicines.checkout.summary')}</h2>
            <ul className="flex flex-col gap-1">
              {cart.data.items.map((item) => (
                <li key={item.medicine.id} className="flex justify-between gap-3 body-3">
                  <span>{medicineTitle(item.medicine)}</span>
                  <span className="shrink-0 tabular">× {item.quantity}</span>
                </li>
              ))}
            </ul>
            <Totals subtotal={cart.data.subtotal_bdt} delivery={cart.data.delivery_fee_bdt} total={cart.data.total_bdt} />
            <Button asChild variant="secondary">
              <Link to="/medicines/cart">{t('medicines.checkout.edit')}</Link>
            </Button>
            <p className="body-6 text-muted">{t('medicines.demo', { pharmacy: cart.data.pharmacy?.name })}</p>
          </aside>
        </div>
      )}
    </div>
  )
}
