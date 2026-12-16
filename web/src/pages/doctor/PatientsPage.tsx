import { CaretRight, MagnifyingGlass } from '@phosphor-icons/react'
import { useMemo } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { usePatients } from '../../api/hooks'
import { PageHeader } from '../../components/layout/page-header'
import { Avatar } from '../../components/ui/avatar'
import { Badge } from '../../components/ui/badge'
import { EmptyState } from '../../components/ui/empty-state'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { formatDate } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'

/** Everyone with a booked or completed visit with this doctor. */
export default function PatientsPage() {
  const { t, i18n } = useTranslation()
  const { params, set } = useUrlState()
  const patients = usePatients()
  const q = params.get('q') ?? ''

  const visible = useMemo(() => {
    const words = q.toLowerCase().split(/\s+/).filter(Boolean)
    return (patients.data ?? []).filter((patient) => {
      const text = `${patient.full_name} ${patient.phone ?? ''}`.toLowerCase()
      return words.every((word) => text.includes(word))
    })
  }, [patients.data, q])

  let body
  if (patients.isPending) {
    body = <Skeleton className="h-64" />
  } else if (patients.isError) {
    body = <ErrorState error={patients.error} onRetry={() => void patients.refetch()} />
  } else if (patients.data.length === 0) {
    body = <EmptyState illustration="person" title={t('myPatients.emptyTitle')} description={t('myPatients.emptyBody')} />
  } else if (visible.length === 0) {
    body = <EmptyState illustration="search" title={t('myPatients.noMatchTitle')} description={t('myPatients.noMatchBody')} />
  } else {
    body = (
      <ul className="rounded-2xl border border-border bg-surface">
        {visible.map((patient) => {
          const facts = [
            t('myPatients.visitCount', { count: patient.visits }),
            patient.last_visit ? t('myPatients.lastVisit', { date: formatDate(patient.last_visit, i18n.language) }) : null,
            patient.next_visit ? t('myPatients.nextVisit', { date: formatDate(patient.next_visit, i18n.language) }) : null,
          ].filter(Boolean)
          return (
            <li key={patient.id} className="border-b border-border last:border-b-0">
              <Link to={`/doctor/patients/${patient.id}`} className="flex items-center gap-4 p-4 transition-colors hover:bg-canvas">
                <Avatar name={patient.full_name} stitched className="size-12" />
                <div className="min-w-0 flex-1">
                  <p className="flex flex-wrap items-center gap-2">
                    <span className="body-1">{patient.full_name}</span>
                    {patient.new_reports > 0 && (
                      <Badge tone="primary">{t('myPatients.newReports', { count: patient.new_reports })}</Badge>
                    )}
                  </p>
                  <p className="body-6 text-muted">{[patient.phone, ...facts].filter(Boolean).join(' · ')}</p>
                </div>
                <span className="hidden body-6 text-muted md:block">
                  {t('myPatients.recordCount', { count: patient.records })}
                </span>
                <CaretRight aria-hidden className="size-4 shrink-0 text-muted" />
              </Link>
            </li>
          )
        })}
      </ul>
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('myPatients.title')} description={t('myPatients.description')} />
      <div className="relative mb-4">
        <MagnifyingGlass aria-hidden className="pointer-events-none absolute top-1/2 left-3 size-5 -translate-y-1/2 text-muted" />
        <Input
          type="search"
          aria-label={t('myPatients.search')}
          placeholder={t('myPatients.search')}
          defaultValue={q}
          className="pl-10"
          onChange={(event) => set({ q: event.target.value || undefined })}
        />
      </div>
      {body}
    </div>
  )
}
