import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { useMyPharmacy, usePharmacyOrders } from '../../api/pharmacy-hooks'
import { AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { OrderRow } from '../../components/domain/medicine-order'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Tabs } from '../../components/ui/tabs'
import { useUrlState } from '../../lib/url-state'
import type { OrderView } from '../../types'

const VIEWS: OrderView[] = ['new', 'active', 'refunds', 'done']

/** The pharmacy's work list. New orders arrive here without a refresh. */
export default function PharmacyOrdersPage() {
  const { t } = useTranslation()
  const { params, set } = useUrlState()
  const asked = params.get('view') as OrderView | null
  const view = asked && VIEWS.includes(asked) ? asked : 'new'
  const orders = usePharmacyOrders(view)
  const pharmacy = useMyPharmacy()

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={pharmacy.data?.name ?? t('pharmacy.ordersTitle')} description={t('pharmacy.ordersLead')} />
      {pharmacy.data && !pharmacy.data.is_open && (
        <Banner
          tone="warning"
          className="mb-4"
          action={
            <Button asChild size="sm" variant="secondary">
              <Link to="/pharmacy/settings">{t('pharmacy.settingsTitle')}</Link>
            </Button>
          }
        >
          {t('pharmacy.closedNotice')}
        </Banner>
      )}
      <Tabs
        value={view}
        onValueChange={(next) => set({ view: next === 'new' ? undefined : next })}
        tabs={VIEWS.map((item) => ({ value: item, label: t(`pharmacy.view.${item}`) }))}
      >
        {orders.isPending ? (
          <AppointmentsSkeleton />
        ) : orders.isError ? (
          <ErrorState error={orders.error} onRetry={() => void orders.refetch()} />
        ) : orders.data.length === 0 ? (
          <EmptyState title={t(`pharmacy.empty.${view}.title`)} description={t(`pharmacy.empty.${view}.body`)} />
        ) : (
          <ul className="rounded-2xl border border-border bg-surface">
            {orders.data.map((order) => (
              <OrderRow key={order.id} order={order} to={`/pharmacy/orders/${order.id}`} showName />
            ))}
          </ul>
        )}
      </Tabs>
    </div>
  )
}
