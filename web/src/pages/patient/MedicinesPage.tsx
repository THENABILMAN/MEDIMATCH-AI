import { Camera, ShoppingCartSimple } from '@phosphor-icons/react'
import { useRef } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate } from 'react-router-dom'
import { useCart, useMyOrders, useRepeatOrder } from '../../api/pharmacy-hooks'
import { AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { OrderRow } from '../../components/domain/medicine-order'
import { PHOTO_TYPES, useSendPrescription } from '../../components/domain/prescription-upload'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { Masthead } from '../../components/ui/masthead'
import { ErrorState } from '../../components/ui/query-state'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'

/** Where medicine orders start: a prescription photo, the cart, and orders already placed. */
export default function MedicinesPage() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const { toast } = useToast()
  const { onFile, problem, reading } = useSendPrescription()
  const repeat = useRepeatOrder()
  const cart = useCart()
  const orders = useMyOrders()
  const inputRef = useRef<HTMLInputElement>(null)
  const due = orders.data?.find((order) => order.repeat_due)
  const inCart = cart.data?.items.length ?? 0
  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader
        title={t('medicines.title')}
        description={t('medicines.lead')}
        actions={
          inCart > 0 && (
            <Button asChild variant="secondary">
              <Link to="/medicines/cart">
                <ShoppingCartSimple aria-hidden className="size-4" />
                {t('medicines.cartLink', { count: inCart })}
              </Link>
            </Button>
          )
        }
      />

      {due && (
        <Banner
          title={t('medicines.monthly.due')}
          className="mb-6"
          action={
            <Button
              size="sm"
              loading={repeat.isPending}
              onClick={() =>
                repeat.mutate(due.id, {
                  onSuccess: () => navigate('/medicines/cart'),
                  onError: (error) => toast(errorMessage(error, t), 'error'),
                })
              }
            >
              {t('medicines.monthly.again')}
            </Button>
          }
        >
          {t('medicines.monthly.dueBody', { number: t('medicines.order.number', { number: due.order_no }) })}
        </Banner>
      )}

      <Masthead as="h2" title={t('medicines.uploadTitle')} description={t('medicines.uploadBody')} art={{ kind: 'capsule' }}>
        <div className="flex flex-col items-start gap-3">
          <input
            ref={inputRef}
            type="file"
            aria-label={t('medicines.upload')}
            accept={PHOTO_TYPES.join(',')}
            onChange={(event) => void onFile(event)}
            className="sr-only"
            tabIndex={-1}
          />
          <Button size="lg" loading={reading} onClick={() => inputRef.current?.click()}>
            <Camera aria-hidden className="size-5" />
            {t('medicines.upload')}
          </Button>
          <p role="status" className="body-6">
            {reading ? t('medicines.reading') : t('medicines.uploadHint')}
          </p>
          {problem && (
            <Banner tone="warning" className="self-stretch">
              {problem}
            </Banner>
          )}
        </div>
      </Masthead>
      <aside className="flex flex-col items-start gap-3 rounded-2xl border border-border bg-surface p-4 md:flex-row md:items-center md:justify-between md:px-6">
        <p className="body-3">{t('medicines.fromDoctor')}</p>
        <Button asChild variant="secondary" className="shrink-0">
          <Link to="/records">{t('medicines.openRecords')}</Link>
        </Button>
      </aside>

      <h2 className="mt-8 mb-3 heading-5">{t('medicines.ordersTitle')}</h2>
      {orders.isPending ? (
        <AppointmentsSkeleton />
      ) : orders.isError ? (
        <ErrorState error={orders.error} onRetry={() => void orders.refetch()} />
      ) : orders.data.length === 0 ? (
        <EmptyState illustration="parcel" title={t('medicines.ordersEmptyTitle')} description={t('medicines.ordersEmptyBody')} />
      ) : (
        <ul className="rounded-2xl border border-border bg-surface">
          {orders.data.map((order) => (
            <OrderRow key={order.id} order={order} to={`/medicines/orders/${order.id}`} />
          ))}
        </ul>
      )}
      <p className="mt-6 body-6 text-muted">{t('medicines.demo', { pharmacy: 'Lazz Pharma' })}</p>
    </div>
  )
}
