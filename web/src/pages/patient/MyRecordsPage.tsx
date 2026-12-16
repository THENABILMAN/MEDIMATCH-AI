import { CaretRight } from '@phosphor-icons/react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { useMyRecords } from '../../api/hooks'
import { Avatar } from '../../components/ui/avatar'
import { Badge } from '../../components/ui/badge'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { Masthead } from '../../components/ui/masthead'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { formatDate } from '../../lib/format'
import { recordSummary } from '../../components/domain/record-facts'

/** Everything the patient's doctors have sent them, newest first. */
export default function MyRecordsPage() {
  const { t, i18n } = useTranslation()
  const records = useMyRecords()

  let body
  if (records.isPending) {
    body = <Skeleton className="h-64" />
  } else if (records.isError) {
    body = <ErrorState error={records.error} onRetry={() => void records.refetch()} />
  } else if (records.data.length === 0) {
    body = (
      <EmptyState
        illustration="record"
        title={t('records.emptyTitle')}
        description={t('records.emptyBody')}
        action={
          <Button asChild variant="secondary">
            <Link to="/appointments">{t('nav.appointments')}</Link>
          </Button>
        }
      />
    )
  } else {
    body = (
      <ul className="rounded-2xl border border-border bg-surface">
        {records.data.map((record) => (
          <li key={record.id} className="border-b border-border last:border-b-0">
            <Link
              to={`/records/${record.id}`}
              className="flex items-center gap-4 p-4 transition-colors hover:bg-canvas md:p-6"
            >
              <Avatar name={record.doctor.full_name} stitched className="size-12" />
              <div className="min-w-0 flex-1">
                <p className="flex flex-wrap items-center gap-2">
                  <span className={record.read_at ? 'body-2' : 'body-1'}>{record.doctor.full_name}</span>
                  {!record.read_at && <Badge tone="primary">{t('records.new')}</Badge>}
                  {record.replaced_by_id && <Badge>{t('records.replacedBadge')}</Badge>}
                  {record.reports.length > 0 && (
                    <Badge tone="success">{t('records.reportCount', { count: record.reports.length })}</Badge>
                  )}
                </p>
                <p className="body-6 text-muted">
                  {[record.sent_at ? formatDate(record.sent_at, i18n.language) : null, recordSummary(record, t)]
                    .filter(Boolean)
                    .join(' · ')}
                </p>
              </div>
              <CaretRight aria-hidden className="size-4 shrink-0 text-muted" />
            </Link>
          </li>
        ))}
      </ul>
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <Masthead title={t('records.title')} description={t('records.description')} art={{ kind: 'record' }} />
      {body}
    </div>
  )
}
