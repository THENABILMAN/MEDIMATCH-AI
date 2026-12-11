import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { useChamberCloseDate, useChamberClosures, useChamberDays, useChamberReopenDate } from '../../api/hooks'
import { AppointmentPanel, AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { DoctorPicker, useChamberDoctor } from '../../components/domain/chamber-picker'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatDate, formatShortDate, formatTime } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'
import type { SerialDay } from '../../types'

/** The coming chamber days, how full each is, and dates the chamber is closed. */
export default function DaysPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const { params } = useUrlState()
  const choice = useChamberDoctor()
  const doctorId = choice.doctorId
  const days = useChamberDays(doctorId)
  const closures = useChamberClosures(doctorId)
  const close = useChamberCloseDate(doctorId)
  const reopen = useChamberReopenDate(doctorId)
  const [closing, setClosing] = useState<SerialDay | null>(null)
  const [reason, setReason] = useState('')
  const doctorParam = params.get('doctor')

  function boardLink(day: string) {
    const search = new URLSearchParams({ day })
    if (doctorParam) search.set('doctor', doctorParam)
    return `/assistant?${search.toString()}`
  }

  async function confirmClose() {
    if (!closing) return
    try {
      await close.mutateAsync({ closed_on: closing.visit_date, reason: reason.trim() || null })
      toast(t('desk.dayClosed'))
      setClosing(null)
      setReason('')
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('desk.daysTitle')} description={t('desk.daysLead')} actions={<DoctorPicker choice={choice} />} />
      {!doctorId ? (
        choice.isPending ? (
          <AppointmentsSkeleton />
        ) : (
          <EmptyState illustration="calendar" title={t('desk.noDoctorsTitle')} description={t('desk.noDoctorsBody')} />
        )
      ) : days.isPending ? (
        <AppointmentsSkeleton />
      ) : days.isError ? (
        <ErrorState error={days.error} onRetry={() => void days.refetch()} />
      ) : days.data.length === 0 ? (
        <EmptyState illustration="calendar" title={t('desk.noDaysTitle')} description={t('desk.noDaysBody')} />
      ) : (
        <AppointmentPanel>
          {days.data.map((day) => {
            const taken = day.max_serials - day.serials_left
            return (
              <li
                key={day.visit_date}
                className="grid gap-3 border-b border-border p-4 last:border-b-0 md:grid-cols-[1fr_auto] md:items-center"
              >
                <div>
                  <p className="heading-6">{formatDate(day.session_start, i18n.language)}</p>
                  <p className="body-6 text-muted">
                    {t('appointments.opensAt', { time: formatTime(day.session_start, i18n.language) })} ·{' '}
                    {t('desk.taken', { taken, max: day.max_serials })}
                  </p>
                </div>
                <div className="flex flex-wrap gap-2">
                  <Button asChild size="sm" variant="secondary">
                    <Link to={boardLink(day.visit_date)}>{t('desk.openDay')}</Link>
                  </Button>
                  <Button size="sm" variant="ghost" onClick={() => setClosing(day)}>
                    {t('desk.closeDay')}
                  </Button>
                </div>
              </li>
            )
          })}
        </AppointmentPanel>
      )}

      {closures.data && closures.data.length > 0 && (
        <section className="mt-8" aria-labelledby="closed-days">
          <h2 id="closed-days" className="heading-6 mb-2">
            {t('desk.closedDays')}
          </h2>
          <AppointmentPanel>
            {closures.data.map((closure) => (
              <li key={closure.closed_on} className="flex items-center gap-3 border-b border-border p-3 last:border-b-0">
                <div className="min-w-0 flex-1">
                  <p className="body-5">{formatShortDate(`${closure.closed_on}T12:00:00+06:00`, i18n.language)}</p>
                  {closure.reason && <p className="body-6 text-muted">{closure.reason}</p>}
                </div>
                <Button
                  size="sm"
                  variant="secondary"
                  loading={reopen.isPending}
                  onClick={() =>
                    void reopen
                      .mutateAsync(closure.closed_on)
                      .then(() => toast(t('desk.dayReopened')))
                      .catch((error: unknown) => toast(errorMessage(error, t), 'error'))
                  }
                >
                  {t('desk.reopen')}
                </Button>
              </li>
            ))}
          </AppointmentPanel>
        </section>
      )}

      <ConfirmDialog
        open={Boolean(closing)}
        onOpenChange={(open) => !open && setClosing(null)}
        title={t('desk.closeTitle')}
        description={t('desk.closeBody', {
          date: closing ? formatDate(closing.session_start, i18n.language) : '',
          count: closing ? closing.max_serials - closing.serials_left : 0,
        })}
        confirmLabel={t('desk.closeDay')}
        cancelLabel={t('common.cancel')}
        loading={close.isPending}
        onConfirm={() => void confirmClose()}
      >
        <Field label={t('desk.closeReason')} optional={t('common.optional')}>
          {(control) => <Input {...control} value={reason} maxLength={200} onChange={(event) => setReason(event.target.value)} />}
        </Field>
      </ConfirmDialog>
    </div>
  )
}
