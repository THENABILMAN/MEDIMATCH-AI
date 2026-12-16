import { zodResolver } from '@hookform/resolvers/zod'
import { useMemo } from 'react'
import { useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { z } from 'zod'
import { useAddCoupon, useCoupons, useRemoveCoupon } from '../../api/pharmacy-hooks'
import { errorMessage } from '../../lib/errors'
import { formatCurrency, formatDate } from '../../lib/format'
import { Button } from '../ui/button'
import { Field } from '../ui/field'
import { Input } from '../ui/input'
import { ErrorState } from '../ui/query-state'
import { Skeleton } from '../ui/skeleton'
import { useToast } from '../ui/toast'

const EMPTY = { code: '', percent: '10', minimum: '0', last_day: '' }

/** Codes the pharmacy gives out. An order keeps its discount even after the code is removed. */
export function PharmacyCoupons() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const coupons = useCoupons()
  const add = useAddCoupon()
  const remove = useRemoveCoupon()
  const failed = (error: unknown) => toast(errorMessage(error, t), 'error')

  const schema = useMemo(
    () =>
      z.object({
        code: z.string().trim().regex(/^[A-Za-z0-9]{3,20}$/, t('pharmacy.coupons.codeError')),
        percent: z.string().trim().regex(/^([1-9]|[1-8]\d|90)$/, t('pharmacy.coupons.percentError')),
        minimum: z.string().trim().regex(/^\d{1,6}$/, t('pharmacy.coupons.minimumError')),
        last_day: z.string(),
      }),
    [t]
  )
  const {
    register,
    handleSubmit,
    reset,
    formState: { errors },
  } = useForm({ resolver: zodResolver(schema), mode: 'onTouched', defaultValues: EMPTY })

  async function submit(values: typeof EMPTY) {
    try {
      await add.mutateAsync({
        code: values.code,
        percent_off: Number(values.percent),
        min_subtotal_bdt: Number(values.minimum),
        last_day: values.last_day || null,
      })
      toast(t('pharmacy.coupons.added'))
      reset(EMPTY)
    } catch (error) {
      failed(error)
    }
  }

  return (
    <section className="flex max-w-2xl flex-col gap-4 rounded-2xl border border-border bg-surface p-4 md:p-6">
      <div>
        <h2 className="heading-6">{t('pharmacy.coupons.title')}</h2>
        <p className="body-6 text-muted">{t('pharmacy.coupons.lead')}</p>
      </div>
      {coupons.isPending ? (
        <Skeleton className="h-16" />
      ) : coupons.isError ? (
        <ErrorState error={coupons.error} onRetry={() => void coupons.refetch()} />
      ) : coupons.data.length === 0 ? (
        <p className="body-3">{t('pharmacy.coupons.none')}</p>
      ) : (
        <ul>
          {coupons.data.map((coupon) => (
            <li key={coupon.id} className="flex items-center justify-between gap-3 border-b border-border py-2">
              <div className="min-w-0">
                <p className="body-1">{coupon.code}</p>
                <p className="body-6 text-muted">
                  {[
                    t('pharmacy.coupons.off', { percent: coupon.percent_off }),
                    coupon.min_subtotal_bdt > 0 &&
                      t('pharmacy.coupons.from', { amount: formatCurrency(coupon.min_subtotal_bdt, i18n.language) }),
                    coupon.last_day && t('pharmacy.coupons.until', { date: formatDate(coupon.last_day, i18n.language) }),
                  ]
                    .filter(Boolean)
                    .join(', ')}
                </p>
              </div>
              <Button
                size="sm"
                variant="ghost"
                disabled={remove.isPending}
                aria-label={t('pharmacy.coupons.removeNamed', { code: coupon.code })}
                onClick={() =>
                  remove.mutate(coupon.id, { onSuccess: () => toast(t('pharmacy.coupons.removed')), onError: failed })
                }
              >
                {t('pharmacy.coupons.remove')}
              </Button>
            </li>
          ))}
        </ul>
      )}
      <form noValidate onSubmit={(event) => void handleSubmit(submit)(event)} className="flex flex-col gap-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label={t('pharmacy.coupons.code')} error={errors.code?.message}>
            {(field) => <Input {...field} autoComplete="off" maxLength={20} {...register('code')} />}
          </Field>
          <Field label={t('pharmacy.coupons.percent')} error={errors.percent?.message}>
            {(field) => <Input {...field} inputMode="numeric" className="tabular" {...register('percent')} />}
          </Field>
          <Field label={t('pharmacy.coupons.minimum')} error={errors.minimum?.message}>
            {(field) => <Input {...field} inputMode="numeric" className="tabular" {...register('minimum')} />}
          </Field>
          <Field label={t('pharmacy.coupons.lastDay')} optional={t('common.optional')}>
            {(field) => <Input {...field} type="date" {...register('last_day')} />}
          </Field>
        </div>
        <Button type="submit" variant="secondary" loading={add.isPending} className="self-start">
          {t('pharmacy.coupons.add')}
        </Button>
      </form>
    </section>
  )
}
