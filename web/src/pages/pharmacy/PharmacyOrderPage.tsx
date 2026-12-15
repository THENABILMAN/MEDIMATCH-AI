import { ArrowLeft, Phone } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useParams } from 'react-router-dom'
import { ApiError } from '../../api/client'
import { useDecideOrder, usePharmacyOrder, type OrderDecision } from '../../api/pharmacy-hooks'
import { orderTone, paymentText } from '../../components/domain/medicine-facts'
import { OrderItems, OrderProgress } from '../../components/domain/medicine-order'
import { PrescriptionPhoto } from '../../components/domain/medicine-parts'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { Checkbox } from '../../components/ui/choice'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Input, Textarea } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatCurrency } from '../../lib/format'
import type { OrderStatus, OrderStep, PharmacyOrder } from '../../types'

const NEXT_STEP: Partial<Record<OrderStatus, OrderStep>> = {
  placed: 'accept',
  accepted: 'pack',
  packed: 'send',
  on_the_way: 'deliver',
}

/** What was prescribed, next to what was ordered, so the pharmacist can compare them. */
function Prescribed({ order }: { order: PharmacyOrder }) {
  const { t } = useTranslation()
  return (
    <section className="flex flex-col gap-4 rounded-xl border border-border bg-surface p-4 md:p-6">
      <div>
        <h2 className="heading-6">{t('pharmacy.prescription')}</h2>
        {order.sources.some((source) => source.kind === 'photo') && (
          <p className="body-6 text-muted">{t('pharmacy.prescriptionHint')}</p>
        )}
      </div>
      {order.sources.map((source) => (
        <div key={source.id} className="flex flex-col gap-3">
          {source.kind === 'photo' ? (
            <PrescriptionPhoto
              id={source.id}
              alt={t('pharmacy.photoAlt')}
              openLabel={t('pharmacy.openPhoto')}
              failed={t('pharmacy.photoFailed')}
            />
          ) : (
            <p className="body-1">{t('pharmacy.recordFrom', { doctor: source.doctor_name ?? '' })}</p>
          )}
          <ul className="flex flex-col gap-1">
            {source.lines.map((line, index) => (
              <li key={index} className="body-3">
                {line}
              </li>
            ))}
          </ul>
        </div>
      ))}
    </section>
  )
}

/** Checking, packing and delivering one order. */
export default function PharmacyOrderPage() {
  const { t, i18n } = useTranslation()
  const { id = '' } = useParams()
  const { toast } = useToast()
  const query = usePharmacyOrder(id)
  const decide = useDecideOrder(id)
  const [dialog, setDialog] = useState<'reject' | 'refund' | null>(null)
  const [text, setText] = useState('')
  const [neverArrived, setNeverArrived] = useState(false)

  function open(kind: 'reject' | 'refund') {
    setText('')
    setNeverArrived(false)
    setDialog(kind)
  }

  async function run(decision: OrderDecision) {
    try {
      await decide.mutateAsync(decision)
      toast(t(`pharmacy.done.${decision.kind === 'step' ? decision.step : decision.kind}`))
      setDialog(null)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  const back = (
    <Button asChild variant="ghost" size="sm" className="mb-4">
      <Link to="/pharmacy">
        <ArrowLeft aria-hidden className="size-4" />
        {t('medicines.order.back')}
      </Link>
    </Button>
  )

  const order = query.data
  if (!order) {
    return (
      <div className="page-gutter py-6 md:py-8">
        {back}
        {query.isPending ? (
          <Skeleton className="h-96" />
        ) : query.error instanceof ApiError && query.error.status === 404 ? (
          <EmptyState title={t('medicines.order.notFoundTitle')} description={t('medicines.order.notFoundBody')} />
        ) : (
          <ErrorState error={query.error} onRetry={() => void query.refetch()} />
        )}
      </div>
    )
  }

  const step = NEXT_STEP[order.status]
  const amount = formatCurrency(order.total_bdt, i18n.language)
  const method = t(`medicines.order.method.${order.payment_method}`)
  const mayBeUnpaid = order.payment_method !== 'cash' && !order.accepted_at

  return (
    <div className="page-gutter py-6 md:py-8">
      {back}
      <PageHeader
        title={t('medicines.order.number', { number: order.order_no })}
        actions={<Badge tone={orderTone(order.status)}>{t(`medicines.order.status.${order.status}`)}</Badge>}
      />

      {order.payment_status === 'checking' && (
        <Banner tone="warning" className="mb-4">
          {t('pharmacy.paymentCheck', { amount, number: order.sender_number, id: order.transaction_id })}
        </Banner>
      )}
      {order.payment_status === 'refund_due' && (
        <Banner
          tone="warning"
          className="mb-4"
          title={t('pharmacy.refundTitle', { amount })}
          action={
            <Button size="sm" onClick={() => open('refund')}>
              {t('pharmacy.refund')}
            </Button>
          }
        >
          {t('pharmacy.refundBody', { method, number: order.sender_number })}
        </Banner>
      )}

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <Prescribed order={order} />
        <div className="flex flex-col gap-4">
          <section className="rounded-xl border border-border bg-surface p-4 md:p-6">
            <h2 className="mb-3 heading-6">{t('pharmacy.ordered')}</h2>
            <OrderItems order={order} flagUnprescribed />
          </section>
          <section className="flex flex-col items-start gap-1 rounded-xl border border-border bg-surface p-4 md:p-6">
            <h2 className="heading-6">{t('pharmacy.patient')}</h2>
            <p className="body-3">{order.recipient_name}</p>
            <p className="body-3 break-words">{order.address}</p>
            {order.note && (
              <p className="body-3">
                {t('pharmacy.note')}: {order.note}
              </p>
            )}
            <p className="body-6 text-muted">{[method, paymentText(order, t, i18n.language)].join(' · ')}</p>
            <Button asChild variant="secondary" size="sm" className="mt-2">
              <a href={`tel:${order.phone}`}>
                <Phone aria-hidden className="size-4" />
                {t('pharmacy.call')} {order.phone}
              </a>
            </Button>
          </section>
          {step && (
            <div className="flex flex-wrap gap-2">
              <Button size="lg" loading={decide.isPending} onClick={() => void run({ kind: 'step', step })}>
                {step === 'deliver' && order.payment_method === 'cash'
                  ? t('pharmacy.action.deliverCash', { amount })
                  : t(`pharmacy.action.${step}`)}
              </Button>
              <Button size="lg" variant="secondary" onClick={() => open('reject')}>
                {t('pharmacy.reject')}
              </Button>
            </div>
          )}
          <section className="rounded-xl border border-border bg-surface p-4 md:p-6">
            <h2 className="mb-4 heading-6">{t('medicines.order.progress')}</h2>
            <OrderProgress order={order} />
          </section>
        </div>
      </div>

      <ConfirmDialog
        open={dialog === 'reject'}
        onOpenChange={(next) => !next && setDialog(null)}
        title={t('pharmacy.rejectTitle')}
        description={t('pharmacy.rejectBody')}
        confirmLabel={t('pharmacy.reject')}
        cancelLabel={t('common.cancel')}
        loading={decide.isPending}
        onConfirm={() => {
          if (text.trim().length >= 3) void run({ kind: 'reject', reason: text.trim(), moneyReceived: !neverArrived })
        }}
      >
        <Field label={t('pharmacy.rejectReason')} hint={t('pharmacy.rejectReasonHint')}>
          {(control) => <Textarea {...control} maxLength={300} value={text} onChange={(event) => setText(event.target.value)} />}
        </Field>
        {mayBeUnpaid && (
          <Checkbox
            label={t('pharmacy.neverArrived')}
            checked={neverArrived}
            onCheckedChange={(checked) => setNeverArrived(checked === true)}
          />
        )}
      </ConfirmDialog>

      <ConfirmDialog
        open={dialog === 'refund'}
        onOpenChange={(next) => !next && setDialog(null)}
        title={t('pharmacy.refundTitle', { amount })}
        description={t('pharmacy.refundBody', { method, number: order.sender_number })}
        confirmLabel={t('pharmacy.refund')}
        cancelLabel={t('common.cancel')}
        destructive={false}
        loading={decide.isPending}
        onConfirm={() => {
          if (neverArrived) void run({ kind: 'refund', transactionId: null })
          else if (text.trim()) void run({ kind: 'refund', transactionId: text.trim() })
        }}
      >
        <Field label={t('pharmacy.refundId')} hint={t('payment.transactionHint')}>
          {(control) => (
            <Input
              {...control}
              autoComplete="off"
              spellCheck={false}
              className="uppercase tabular"
              disabled={neverArrived}
              value={text}
              onChange={(event) => setText(event.target.value)}
            />
          )}
        </Field>
        {mayBeUnpaid && (
          <Checkbox
            label={t('pharmacy.refundNever')}
            checked={neverArrived}
            onCheckedChange={(checked) => setNeverArrived(checked === true)}
          />
        )}
      </ConfirmDialog>
    </div>
  )
}
