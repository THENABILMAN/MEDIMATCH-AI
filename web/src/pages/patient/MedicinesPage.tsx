import { Camera, ShoppingCartSimple } from '@phosphor-icons/react'
import { useRef, useState, type ChangeEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate } from 'react-router-dom'
import { useCart, useMyOrders, useUploadPrescription } from '../../api/pharmacy-hooks'
import { AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { OrderRow } from '../../components/domain/medicine-order'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { Masthead } from '../../components/ui/masthead'
import { ErrorState } from '../../components/ui/query-state'
import { errorMessage } from '../../lib/errors'
import { shrinkPhoto } from '../../lib/photo'

const ACCEPTED_TYPES = ['image/jpeg', 'image/png', 'image/webp']
const MAX_BYTES = 10 * 1024 * 1024

/** Where medicine orders start: a prescription photo, the cart, and orders already placed. */
export default function MedicinesPage() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const upload = useUploadPrescription()
  const cart = useCart()
  const orders = useMyOrders()
  const inputRef = useRef<HTMLInputElement>(null)
  const [problem, setProblem] = useState<string | null>(null)

  async function onFile(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0]
    event.target.value = ''
    if (!file) return
    if (!ACCEPTED_TYPES.includes(file.type)) return setProblem(t('credentials.wrongType'))
    setProblem(null)
    try {
      const photo = await shrinkPhoto(file)
      if (photo.size > MAX_BYTES) return setProblem(t('credentials.tooLarge'))
      const read = await upload.mutateAsync(photo)
      navigate(`/medicines/prescriptions/${read.id}`)
    } catch (error) {
      setProblem(errorMessage(error, t))
    }
  }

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

      <Masthead as="h2" title={t('medicines.uploadTitle')} description={t('medicines.uploadBody')} art={{ kind: 'capsule' }}>
        <div className="flex flex-col items-start gap-3">
          <input
            ref={inputRef}
            type="file"
            aria-label={t('medicines.upload')}
            accept={ACCEPTED_TYPES.join(',')}
            onChange={(event) => void onFile(event)}
            className="sr-only"
            tabIndex={-1}
          />
          <Button size="lg" loading={upload.isPending} onClick={() => inputRef.current?.click()}>
            <Camera aria-hidden className="size-5" />
            {t('medicines.upload')}
          </Button>
          <p role="status" className="body-6">
            {upload.isPending ? t('medicines.reading') : t('medicines.uploadHint')}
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
