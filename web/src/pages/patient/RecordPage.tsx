import { ArrowLeft, Printer, ShoppingCartSimple } from '@phosphor-icons/react'
import { useTranslation } from 'react-i18next'
import { Link, useParams } from 'react-router-dom'
import { useRecord } from '../../api/hooks'
import { RecordDocument, ReportList, ReportUploader } from '../../components/domain/record-document'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { ApiError } from '../../api/client'

/** One record from a doctor. Opening it tells the doctor it was read. */
export default function RecordPage() {
  const { t } = useTranslation()
  const { id = '' } = useParams()
  const record = useRecord(id)

  const back = (
    <Button asChild variant="ghost" size="sm" className="print:hidden">
      <Link to="/records">
        <ArrowLeft aria-hidden className="size-4" />
        {t('records.backToList')}
      </Link>
    </Button>
  )

  let body
  if (record.isPending) {
    body = <Skeleton className="h-96" />
  } else if (record.isError) {
    body =
      record.error instanceof ApiError && record.error.status === 404 ? (
        <EmptyState title={t('records.notFoundTitle')} description={t('records.notFoundBody')} />
      ) : (
        <ErrorState error={record.error} onRetry={() => void record.refetch()} />
      )
  } else {
    const data = record.data
    body = (
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <RecordDocument record={data} recordPath={(other) => `/records/${other}`} />
        <aside className="flex flex-col gap-4 print:hidden">
          {data.medicines.length > 0 && !data.replaced_by_id && (
            <Button asChild>
              <Link to={`/medicines/records/${data.id}`}>
                <ShoppingCartSimple aria-hidden className="size-4" />
                {t('medicines.orderFromRecord')}
              </Link>
            </Button>
          )}
          <Button variant="secondary" onClick={() => window.print()}>
            <Printer aria-hidden className="size-4" />
            {t('records.print')}
          </Button>
          <section className="flex flex-col gap-3">
            <h2 className="heading-6">{t('records.reportsTitle')}</h2>
            <p className="body-6 text-muted">
              {data.tests.length > 0 ? t('records.reportsLeadTests') : t('records.reportsLead')}
            </p>
            {data.reports.length > 0 && <ReportList reports={data.reports} />}
            <ReportUploader recordId={data.id} />
          </section>
        </aside>
      </div>
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <div className="mb-4">{back}</div>
      {body}
    </div>
  )
}
