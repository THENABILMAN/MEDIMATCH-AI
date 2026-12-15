import { ArrowLeft, Phone } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useParams } from 'react-router-dom'
import { ApiError } from '../../api/client'
import { useCancelOrder, useMyOrder } from '../../api/pharmacy-hooks'
import { orderTone, paymentText } from '../../components/domain/medicine-facts'
import { OrderItems, OrderProgress } from '../../components/domain/medicine-order'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'

/** One order as the patient follows it. It refreshes on its own as the pharmacy moves it on. */
export default function OrderPage() {
  const { t, i18n } = useTranslation()
  const { id = '' } = useParams()
  const { toast } = useToast()
  const query = useMyOrder(id)
  const cancel = useCancelOrder()
  const [cancelling, setCancelling] = useState(false)

  async function confirmCancel() {
    try {
      await cancel.mutateAsync(id)
      toast(t('medicines.order.cancelled'))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
    setCancelling(false)
  }

  const order = query.data
  let body
  if (query.isPending) {
    body = <Skeleton className="h-96" />
  } else if (!order) {
    body =
      query.error instanceof ApiError && query.error.status === 404 ? (
        <EmptyState title={t('medicines.order.notFoundTitle')} description={t('medicines.order.notFoundBody')} />
      ) : (
        <ErrorState error={query.error} onRetry={() => void query.refetch()} />
      )
  } else {
    body = (
      <>
        <PageHeader
          title={t('medicines.order.number', { number: order.order_no })}
          description={order.pharmacy.name}
          actions={<Badge tone={orderTone(order.status)}>{t(`medicines.order.status.${order.status}`)}</Badge>}
        />
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
          <section className="rounded-xl border border-border bg-surface p-4 md:p-6 lg:self-start">
            <h2 className="mb-4 heading-6">{t('medicines.order.progress')}</h2>
            <OrderProgress order={order} />
          </section>
          <div className="flex flex-col gap-4">
            <section className="rounded-xl border border-border bg-surface p-4 md:p-6">
              <h2 className="mb-3 heading-6">{t('medicines.order.medicines')}</h2>
              <OrderItems order={order} />
            </section>
            <section className="rounded-xl border border-border bg-surface p-4 md:p-6">
              <h2 className="heading-6">{t('medicines.order.deliverTo')}</h2>
              <p className="body-3">{order.recipient_name}</p>
              <p className="body-3 tabular">{order.phone}</p>
              <p className="body-3 break-words">{order.address}</p>
              {order.note && <p className="mt-1 body-6 text-muted">{order.note}</p>}
              <h2 className="mt-4 heading-6">{t('medicines.order.payment')}</h2>
              <p className="body-3">{paymentText(order, t, i18n.language)}</p>
              <p className="body-6 text-muted">
                {[t(`medicines.order.method.${order.payment_method}`), order.transaction_id].filter(Boolean).join(' · ')}
              </p>
              <div className="mt-4 flex flex-wrap gap-2">
                {order.pharmacy.phone && (
                  <Button asChild variant="secondary">
                    <a href={`tel:${order.pharmacy.phone}`}>
                      <Phone aria-hidden className="size-4" />
                      {t('medicines.order.contact')}
                    </a>
                  </Button>
                )}
                {(order.status === 'placed' || order.status === 'accepted') && (
                  <Button variant="secondary" onClick={() => setCancelling(true)}>
                    {t('medicines.order.cancel')}
                  </Button>
                )}
              </div>
            </section>
          </div>
        </div>
        <ConfirmDialog
          open={cancelling}
          onOpenChange={setCancelling}
          title={t('medicines.order.cancelTitle')}
          description={t(order.payment_method === 'cash' ? 'medicines.order.cancelBody' : 'medicines.order.cancelPaidBody')}
          confirmLabel={t('medicines.order.cancel')}
          cancelLabel={t('medicines.order.keep')}
          loading={cancel.isPending}
          onConfirm={() => void confirmCancel()}
        />
      </>
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <Button asChild variant="ghost" size="sm" className="mb-4">
        <Link to="/medicines">
          <ArrowLeft aria-hidden className="size-4" />
          {t('medicines.order.back')}
        </Link>
      </Button>
      {body}
    </div>
  )
}
