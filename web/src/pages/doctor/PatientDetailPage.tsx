import { ArrowLeft, CaretRight, NotePencil } from '@phosphor-icons/react'
import { useTranslation } from 'react-i18next'
import { Link, useParams } from 'react-router-dom'
import { ApiError } from '../../api/client'
import { usePatient } from '../../api/hooks'
import { recordSummary } from '../../components/domain/record-facts'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { formatDate, formatDateTime } from '../../lib/format'
import type { MedicalRecord } from '../../types'

function RecordState({ record }: { record: MedicalRecord }) {
  const { t } = useTranslation()
  if (record.status === 'draft') return <Badge tone="warning">{t('records.draft')}</Badge>
  if (record.replaced_by_id) return <Badge>{t('records.replacedBadge')}</Badge>
  return record.read_at ? <Badge tone="success">{t('records.read')}</Badge> : <Badge>{t('records.notOpened')}</Badge>
}

/** One patient: their visits with this doctor and every record written for them. */
export default function PatientDetailPage() {
  const { t, i18n } = useTranslation()
  const { id = '' } = useParams()
  const detail = usePatient(id)

  const back = (
    <Button asChild variant="ghost" size="sm">
      <Link to="/doctor/patients">
        <ArrowLeft aria-hidden className="size-4" />
        {t('myPatients.backToList')}
      </Link>
    </Button>
  )

  if (detail.isPending) {
    return (
      <div className="page-gutter py-6 md:py-8">
        <Skeleton className="h-96" />
      </div>
    )
  }
  if (detail.isError) {
    return (
      <div className="page-gutter py-6 md:py-8">
        <div className="mb-4">{back}</div>
        {detail.error instanceof ApiError && detail.error.status === 404 ? (
          <EmptyState title={t('myPatients.notFoundTitle')} description={t('myPatients.notFoundBody')} />
        ) : (
          <ErrorState error={detail.error} onRetry={() => void detail.refetch()} />
        )}
      </div>
    )
  }

  const { patient, visits, records } = detail.data
  return (
    <div className="page-gutter py-6 md:py-8">
      <div className="mb-4">{back}</div>
      <PageHeader
        title={patient.full_name}
        description={[patient.phone, t('myPatients.visitCount', { count: patient.visits })].filter(Boolean).join(' · ')}
        actions={
          <Button asChild>
            <Link to={`/doctor/records/new?patient=${patient.id}`}>
              <NotePencil aria-hidden className="size-4" />
              {t('records.write')}
            </Link>
          </Button>
        }
      />

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <section className="flex flex-col gap-3">
          <h2 className="heading-6">{t('myPatients.records')}</h2>
          {records.length === 0 ? (
            <EmptyState illustration="document" title={t('myPatients.noRecordsTitle')} description={t('myPatients.noRecordsBody')} />
          ) : (
            <ul className="rounded-xl border border-border bg-surface">
              {records.map((record) => {
                const newReports = record.reports.filter((report) => !report.seen_at).length
                return (
                  <li key={record.id} className="border-b border-border last:border-b-0">
                    <Link to={`/doctor/records/${record.id}`} className="flex items-center gap-3 p-4 transition-colors hover:bg-canvas">
                      <div className="min-w-0 flex-1">
                        <p className="flex flex-wrap items-center gap-2">
                          <span className="body-2">
                            {formatDate(record.sent_at ?? record.updated_at ?? record.created_at, i18n.language)}
                          </span>
                          <RecordState record={record} />
                          {record.replaces_id && <Badge>{t('records.correction')}</Badge>}
                          {newReports > 0 && <Badge tone="primary">{t('myPatients.newReports', { count: newReports })}</Badge>}
                        </p>
                        <p className="body-6 text-muted">{recordSummary(record, t) || t('records.empty')}</p>
                      </div>
                      <CaretRight aria-hidden className="size-4 shrink-0 text-muted" />
                    </Link>
                  </li>
                )
              })}
            </ul>
          )}
        </section>

        <section className="flex flex-col gap-3">
          <h2 className="heading-6">{t('myPatients.visits')}</h2>
          <ul className="rounded-xl border border-border bg-surface">
            {visits.map((visit) => (
              <li key={visit.appointment_id} className="flex items-center gap-3 border-b border-border p-3 last:border-b-0">
                <div className="min-w-0 flex-1">
                  <p className="body-3 tabular">
                    {visit.start_time ? formatDateTime(visit.start_time, i18n.language) : t('myPatients.noTime')}
                  </p>
                  <p className="body-6 text-muted">{t(`appointments.status.${visit.status}`)}</p>
                </div>
                <Button asChild variant="secondary" size="sm">
                  <Link
                    to={`/doctor/records/new?patient=${patient.id}&appointment=${visit.appointment_id}`}
                    aria-label={t('records.writeForVisitNamed', {
                      time: visit.start_time ? formatDateTime(visit.start_time, i18n.language) : '',
                    })}
                  >
                    {t('records.writeForVisit')}
                  </Link>
                </Button>
              </li>
            ))}
          </ul>
        </section>
      </div>
    </div>
  )
}
