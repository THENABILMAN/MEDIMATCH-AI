import { zodResolver } from '@hookform/resolvers/zod'
import { Check, Copy } from '@phosphor-icons/react'
import { useMemo, useState } from 'react'
import { Controller, useForm } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import { z } from 'zod'
import { usePaymentInfo } from '../../api/hooks'
import { formatCurrency } from '../../lib/format'
import type { PaymentMethod, PaymentSubmission } from '../../types'
import { Button } from '../ui/button'
import { RadioGroup } from '../ui/choice'
import { Field } from '../ui/field'
import { Input } from '../ui/input'
import { Skeleton } from '../ui/skeleton'

interface PaymentFormProps {
  amount: number
  submitLabel: string
  /** Where to send the money. Chikitsync's own number when left out */
  payTo?: string
  onSubmit: (payment: PaymentSubmission) => Promise<void>
}

interface Values {
  method: PaymentMethod
  sender_number: string
  transaction_id: string
}

/** Pay by bKash or Nagad outside the app, then send the transaction ID for an admin to check. */
export function PaymentForm({ amount, submitLabel, payTo, onSubmit }: PaymentFormProps) {
  const { t, i18n } = useTranslation()
  const info = usePaymentInfo()
  const [copied, setCopied] = useState(false)

  const schema = useMemo(
    () =>
      z.object({
        method: z.enum(['bkash', 'nagad']),
        sender_number: z
          .string()
          .trim()
          .refine((text) => /^(\+?88)?01[3-9]\d{8}$/.test(text.replace(/[\s-]/g, '')), t('payment.senderInvalid')),
        transaction_id: z
          .string()
          .trim()
          .refine((text) => /^[A-Za-z0-9]{6,20}$/.test(text.replace(/\s/g, '')), t('payment.transactionInvalid')),
      }),
    [t]
  )
  const {
    control,
    register,
    handleSubmit,
    watch,
    formState: { errors, isSubmitting },
  } = useForm<Values>({ resolver: zodResolver(schema), mode: 'onTouched', defaultValues: { method: 'bkash' } })

  const method = watch('method')
  const methodName = t(`payment.method.${method}`)
  const number = payTo ?? info.data?.pay_to_number

  async function copy() {
    if (!number) return
    try {
      await navigator.clipboard.writeText(number)
      setCopied(true)
      setTimeout(() => setCopied(false), 2000)
    } catch {
      setCopied(false)
    }
  }

  return (
    <form onSubmit={(event) => void handleSubmit(onSubmit)(event)} noValidate className="flex flex-col gap-6">
      <Controller
        control={control}
        name="method"
        render={({ field }) => (
          <RadioGroup
            aria-label={t('payment.methodLabel')}
            value={field.value}
            onValueChange={field.onChange}
            className="sm:flex-row sm:gap-6"
            options={[
              { value: 'bkash', label: t('payment.method.bkash') },
              { value: 'nagad', label: t('payment.method.nagad') },
            ]}
          />
        )}
      />

      <ol className="flex flex-col gap-3 rounded-xl bg-primary-tint p-4">
        <li className="body-3">{t('payment.step1', { method: methodName })}</li>
        <li className="flex flex-col gap-2">
          <span className="body-3">{t('payment.step2', { amount: formatCurrency(amount, i18n.language) })}</span>
          {number ? (
            <span className="flex flex-wrap items-center gap-3">
              <span className="heading-4 tabular" translate="no">
                {number}
              </span>
              <Button type="button" variant="secondary" size="sm" onClick={() => void copy()}>
                {copied ? <Check aria-hidden className="size-4" /> : <Copy aria-hidden className="size-4" />}
                {copied ? t('payment.copied') : t('payment.copy')}
              </Button>
            </span>
          ) : (
            <Skeleton className="h-8 w-48" />
          )}
        </li>
        <li className="body-3">{t('payment.step3', { method: methodName })}</li>
      </ol>

      <div className="grid gap-4 sm:grid-cols-2">
        <Field label={t('payment.senderLabel', { method: methodName })} hint={t('payment.senderHint')} error={errors.sender_number?.message}>
          {(field) => (
            <Input {...field} type="tel" inputMode="tel" autoComplete="tel" placeholder="01712345678" {...register('sender_number')} />
          )}
        </Field>
        <Field label={t('payment.transactionLabel')} hint={t('payment.transactionHint')} error={errors.transaction_id?.message}>
          {(field) => (
            <Input
              {...field}
              autoComplete="off"
              spellCheck={false}
              className="uppercase tabular"
              placeholder="8N7A6D5EKL"
              {...register('transaction_id')}
            />
          )}
        </Field>
      </div>

      <Button type="submit" loading={isSubmitting} className="self-start">
        {submitLabel}
      </Button>
    </form>
  )
}
