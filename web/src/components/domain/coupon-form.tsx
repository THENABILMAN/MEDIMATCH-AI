import { Tag } from '@phosphor-icons/react'
import { useState, type FormEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { useCheckCoupon } from '../../api/pharmacy-hooks'
import { errorMessage } from '../../lib/errors'
import { formatCurrency } from '../../lib/format'
import type { CouponOffer } from '../../types'
import { Button } from '../ui/button'
import { Field } from '../ui/field'
import { Input } from '../ui/input'

interface CouponFormProps {
  offer: CouponOffer | null
  subtotal: number
  onChange: (offer: CouponOffer | null) => void
}

/** A code the pharmacy gave out. The server says what it takes off. */
export function CouponForm({ offer, subtotal, onChange }: CouponFormProps) {
  const { t, i18n } = useTranslation()
  const check = useCheckCoupon()
  const [code, setCode] = useState('')
  const [problem, setProblem] = useState<string>()

  async function apply(event: FormEvent) {
    event.preventDefault()
    const typed = code.trim()
    if (!/^[A-Za-z0-9]{3,20}$/.test(typed)) return setProblem(t('medicines.coupon.invalid'))
    setProblem(undefined)
    try {
      onChange(await check.mutateAsync(typed))
      setCode('')
    } catch (error) {
      setProblem(errorMessage(error, t))
    }
  }

  return (
    <section className="rounded-2xl border border-border bg-surface p-4">
      <h2 className="mb-3 flex items-center gap-2 heading-6">
        <Tag aria-hidden className="size-5" />
        {t('medicines.coupon.title')}
      </h2>
      {offer ? (
        <div className="flex flex-wrap items-center justify-between gap-2" role="status">
          <p className="body-3">
            {subtotal < offer.min_subtotal_bdt
              ? t('medicines.coupon.needsMore', { amount: formatCurrency(offer.min_subtotal_bdt, i18n.language) })
              : t('medicines.coupon.applied', { code: offer.code, percent: offer.percent_off })}
          </p>
          <Button size="sm" variant="ghost" onClick={() => onChange(null)}>
            {t('medicines.coupon.remove')}
          </Button>
        </div>
      ) : (
        <form noValidate onSubmit={(event) => void apply(event)} className="flex items-start gap-2">
          <Field label={t('medicines.coupon.code')} error={problem} className="min-w-0 flex-1">
            {(control) => (
              <Input {...control} autoComplete="off" maxLength={20} value={code} onChange={(event) => setCode(event.target.value)} />
            )}
          </Field>
          <Button type="submit" variant="secondary" className="mt-6" loading={check.isPending}>
            {t('medicines.coupon.apply')}
          </Button>
        </form>
      )}
    </section>
  )
}
