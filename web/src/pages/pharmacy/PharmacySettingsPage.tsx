import { zodResolver } from '@hookform/resolvers/zod'
import { useMemo } from 'react'
import { Controller, useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { z } from 'zod'
import { useMyPharmacy, useSavePharmacy } from '../../api/pharmacy-hooks'
import { PharmacyCoupons } from '../../components/domain/pharmacy-coupons'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { Switch } from '../../components/ui/choice'
import { Field } from '../../components/ui/field'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import type { Pharmacy } from '../../types'

interface Values {
  is_open: boolean
  delivery_fee: string
  delivery_fee_outside: string
  address: string
  phone: string
  payment_number: string
}

function SettingsForm({ pharmacy }: { pharmacy: Pharmacy }) {
  const { t } = useTranslation()
  const { toast } = useToast()
  const save = useSavePharmacy()
  const schema = useMemo(
    () =>
      z.object({
        is_open: z.boolean(),
        delivery_fee: z
          .string()
          .trim()
          .refine((text) => /^\d{1,4}$/.test(text) && Number(text) <= 5000, t('pharmacy.deliveryFeeError')),
        delivery_fee_outside: z
          .string()
          .trim()
          .refine((text) => /^\d{1,4}$/.test(text) && Number(text) <= 5000, t('pharmacy.deliveryFeeError')),
        address: z.string().trim().max(300),
        phone: z.string().trim().max(30),
        payment_number: z
          .string()
          .trim()
          .refine((text) => !text || /^(\+?88)?01[3-9]\d{8}$/.test(text.replace(/[\s-]/g, '')), t('medicines.checkout.phoneError')),
      }),
    [t]
  )
  const {
    control,
    register,
    handleSubmit,
    formState: { errors },
  } = useForm<Values>({
    resolver: zodResolver(schema),
    mode: 'onTouched',
    defaultValues: {
      is_open: pharmacy.is_open,
      delivery_fee: String(pharmacy.delivery_fee_bdt),
      delivery_fee_outside: String(pharmacy.delivery_fee_outside_bdt),
      address: pharmacy.address ?? '',
      phone: pharmacy.phone ?? '',
      payment_number: pharmacy.payment_number ?? '',
    },
  })

  async function submit({ delivery_fee, delivery_fee_outside, ...values }: Values) {
    try {
      await save.mutateAsync({
        ...values,
        delivery_fee_bdt: Number(delivery_fee),
        delivery_fee_outside_bdt: Number(delivery_fee_outside),
      })
      toast(t('pharmacy.saved'))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <form
      noValidate
      onSubmit={(event) => void handleSubmit(submit)(event)}
      className="flex max-w-2xl flex-col gap-4 rounded-2xl border border-border bg-surface p-4 md:p-6"
    >
      <Controller
        control={control}
        name="is_open"
        render={({ field }) => (
          <Switch label={t('pharmacy.isOpen')} description={t('pharmacy.isOpenHint')} checked={field.value} onCheckedChange={field.onChange} />
        )}
      />
      <Field label={t('pharmacy.deliveryFee')} error={errors.delivery_fee?.message}>
        {(field) => <Input {...field} inputMode="numeric" className="tabular" {...register('delivery_fee')} />}
      </Field>
      <Field label={t('pharmacy.deliveryFeeOutside')} error={errors.delivery_fee_outside?.message}>
        {(field) => <Input {...field} inputMode="numeric" className="tabular" {...register('delivery_fee_outside')} />}
      </Field>
      <Field label={t('pharmacy.address')} optional={t('common.optional')} error={errors.address?.message}>
        {(field) => <Input {...field} maxLength={300} {...register('address')} />}
      </Field>
      <Field label={t('pharmacy.phone')} optional={t('common.optional')} error={errors.phone?.message}>
        {(field) => <Input {...field} type="tel" maxLength={30} {...register('phone')} />}
      </Field>
      <Field
        label={t('pharmacy.paymentNumber')}
        hint={t('pharmacy.paymentNumberHint')}
        optional={t('common.optional')}
        error={errors.payment_number?.message}
      >
        {(field) => <Input {...field} type="tel" inputMode="tel" className="tabular" {...register('payment_number')} />}
      </Field>
      <Button type="submit" loading={save.isPending} className="self-start">
        {t('pharmacy.save')}
      </Button>
    </form>
  )
}

export default function PharmacySettingsPage() {
  const { t } = useTranslation()
  const pharmacy = useMyPharmacy()
  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={pharmacy.data?.name ?? t('pharmacy.settingsTitle')} description={t('pharmacy.settingsLead')} />
      {pharmacy.isPending ? (
        <Skeleton className="h-96 max-w-2xl" />
      ) : pharmacy.isError ? (
        <ErrorState error={pharmacy.error} onRetry={() => void pharmacy.refetch()} />
      ) : (
        <div className="flex flex-col gap-6">
          <SettingsForm pharmacy={pharmacy.data} />
          <PharmacyCoupons />
        </div>
      )}
    </div>
  )
}
