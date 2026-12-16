import { CalendarX, Trash } from '@phosphor-icons/react'
import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { useCloseDate, useClosures, useMyDoctorProfile, useReopenDate, useSaveSchedule, useSchedule } from '../../api/hooks'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { Checkbox } from '../../components/ui/choice'
import { ConfirmDialog } from '../../components/ui/dialog'
import { Field } from '../../components/ui/field'
import { IconButton } from '../../components/ui/icon-button'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { addDays, dhakaDay, formatShortDate } from '../../lib/format'
import { WEEK_ORDER } from '../../lib/serials'
import type { ChamberDay } from '../../types'

const WEEKDAY_KEYS = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday']

interface DayRow extends ChamberDay {
  sits: boolean
}

function blankRow(weekday: number): DayRow {
  return { weekday, sits: false, start_time: '16:00', max_serials: 30, minutes_per_patient: 10 }
}

function rowsFrom(days: ChamberDay[] = []): DayRow[] {
  return WEEK_ORDER.map((weekday) => {
    const day = days.find((item) => item.weekday === weekday)
    return day ? { ...day, start_time: day.start_time.slice(0, 5), sits: true } : blankRow(weekday)
  })
}

/** The weekly chamber plan and the dates a doctor will not sit. */
export default function AvailabilityPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const profile = useMyDoctorProfile()
  const schedule = useSchedule()
  const save = useSaveSchedule()
  const closures = useClosures()
  const close = useCloseDate()
  const reopen = useReopenDate()
  const [rows, setRows] = useState<DayRow[]>(() => rowsFrom())
  const [today] = useState(() => dhakaDay(new Date()))
  const [closing, setClosing] = useState({ closed_on: '', reason: '' })
  const [confirmClose, setConfirmClose] = useState(false)

  useEffect(() => {
    if (schedule.data) setRows(rowsFrom(schedule.data.days))
  }, [schedule.data])

  function update(weekday: number, changes: Partial<DayRow>) {
    setRows((current) => current.map((row) => (row.weekday === weekday ? { ...row, ...changes } : row)))
  }

  async function savePlan() {
    try {
      await save.mutateAsync({
        days: rows
          .filter((row) => row.sits)
          .map(({ weekday, start_time, max_serials, minutes_per_patient }) => ({
            weekday,
            start_time,
            max_serials: Number(max_serials),
            minutes_per_patient: Number(minutes_per_patient),
          })),
      })
      toast(t('availability.saved'))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  async function closeDate() {
    try {
      await close.mutateAsync({ closed_on: closing.closed_on, reason: closing.reason.trim() || null })
      toast(t('availability.closed', { date: formatShortDate(`${closing.closed_on}T12:00:00+06:00`, i18n.language) }))
      setClosing({ closed_on: '', reason: '' })
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    } finally {
      setConfirmClose(false)
    }
  }

  const approved = profile.data?.verification_status === 'approved'
  const sitting = rows.filter((row) => row.sits)
  const invalid = sitting.some(
    (row) => !row.start_time || Number(row.max_serials) < 1 || Number(row.max_serials) > 200 || Number(row.minutes_per_patient) < 2
  )

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('availability.title')} description={t('availability.description')} />

      {profile.data && !approved && (
        <Banner tone="warning" className="mb-4">
          {t('availability.notApproved')}
        </Banner>
      )}

      {schedule.isPending ? (
        <Skeleton className="h-96" />
      ) : schedule.isError ? (
        <ErrorState error={schedule.error} onRetry={() => void schedule.refetch()} />
      ) : (
        <section aria-labelledby="plan-title" className="rounded-2xl border border-border bg-surface p-4 md:p-6">
          <h2 id="plan-title" className="heading-6">
            {t('availability.weekly')}
          </h2>
          <p className="body-6 text-muted">{t('availability.weeklyHint')}</p>
          <ul className="mt-4 flex flex-col">
            {rows.map((row) => {
              const name = t(`availability.weekday.${WEEKDAY_KEYS[row.weekday]}`)
              return (
                <li
                  key={row.weekday}
                  className="grid gap-3 border-b border-border py-3 last:border-b-0 md:grid-cols-[180px_repeat(3,minmax(0,1fr))] md:items-end"
                >
                  <Checkbox
                    label={name}
                    checked={row.sits}
                    onCheckedChange={(checked) => update(row.weekday, { sits: checked === true })}
                  />
                  {row.sits ? (
                    <>
                      <Field label={t('availability.opens')}>
                        {(control) => (
                          <Input
                            {...control}
                            type="time"
                            step={900}
                            value={row.start_time}
                            aria-label={t('availability.opensOn', { day: name })}
                            onChange={(event) => update(row.weekday, { start_time: event.target.value })}
                          />
                        )}
                      </Field>
                      <Field label={t('availability.maxSerials')}>
                        {(control) => (
                          <Input
                            {...control}
                            type="number"
                            min={1}
                            max={200}
                            inputMode="numeric"
                            value={row.max_serials}
                            aria-label={t('availability.maxSerialsOn', { day: name })}
                            onChange={(event) => update(row.weekday, { max_serials: Number(event.target.value) })}
                          />
                        )}
                      </Field>
                      <Field label={t('availability.minutesEach')}>
                        {(control) => (
                          <Input
                            {...control}
                            type="number"
                            min={2}
                            max={120}
                            inputMode="numeric"
                            value={row.minutes_per_patient}
                            aria-label={t('availability.minutesEachOn', { day: name })}
                            onChange={(event) => update(row.weekday, { minutes_per_patient: Number(event.target.value) })}
                          />
                        )}
                      </Field>
                    </>
                  ) : (
                    <p className="body-6 text-muted md:col-span-3">{t('availability.off')}</p>
                  )}
                </li>
              )
            })}
          </ul>
          {invalid && (
            <Banner tone="warning" className="mt-4">
              {t('availability.invalid')}
            </Banner>
          )}
          <div className="mt-4 flex flex-col gap-2 md:flex-row md:items-center">
            <Button loading={save.isPending} disabled={invalid} onClick={() => void savePlan()}>
              {t('availability.save')}
            </Button>
            <p className="body-6 text-muted">{t('availability.saveNote')}</p>
          </div>
        </section>
      )}

      <section aria-labelledby="closed-title" className="mt-6 rounded-2xl border border-border bg-surface p-4 md:p-6">
        <h2 id="closed-title" className="heading-6">
          {t('availability.closedTitle')}
        </h2>
        <p className="body-6 text-muted">{t('availability.closedHint')}</p>
        <form
          className="mt-4 grid gap-3 md:grid-cols-[200px_minmax(0,1fr)_auto] md:items-end"
          onSubmit={(event) => {
            event.preventDefault()
            if (closing.closed_on) setConfirmClose(true)
          }}
        >
          <Field label={t('availability.date')}>
            {(control) => (
              <Input
                {...control}
                type="date"
                min={today}
                max={addDays(today, 60)}
                value={closing.closed_on}
                onChange={(event) => setClosing((current) => ({ ...current, closed_on: event.target.value }))}
              />
            )}
          </Field>
          <Field label={t('availability.reason')} optional={t('common.optional')}>
            {(control) => (
              <Input
                {...control}
                maxLength={200}
                placeholder={t('availability.reasonPlaceholder')}
                value={closing.reason}
                onChange={(event) => setClosing((current) => ({ ...current, reason: event.target.value }))}
              />
            )}
          </Field>
          <Button type="submit" variant="secondary" disabled={!closing.closed_on}>
            <CalendarX aria-hidden className="size-4" />
            {t('availability.close')}
          </Button>
        </form>

        {closures.data && closures.data.length > 0 && (
          <ul className="mt-4 rounded-lg border border-border">
            {closures.data.map((closure) => {
              const date = formatShortDate(`${closure.closed_on}T12:00:00+06:00`, i18n.language)
              return (
                <li key={closure.closed_on} className="flex items-center gap-3 border-b border-border p-3 last:border-b-0">
                  <div className="min-w-0 flex-1">
                    <p className="body-2 tabular">{date}</p>
                    {closure.reason && <p className="body-6 text-muted">{closure.reason}</p>}
                  </div>
                  <IconButton
                    label={t('availability.reopen', { date })}
                    onClick={() =>
                      void reopen.mutateAsync(closure.closed_on).catch((error: unknown) => toast(errorMessage(error, t), 'error'))
                    }
                  >
                    <Trash aria-hidden className="size-4" />
                  </IconButton>
                </li>
              )
            })}
          </ul>
        )}
      </section>

      <p className="mt-2 body-6 text-muted">{t('booking.timezone')}</p>

      <ConfirmDialog
        open={confirmClose}
        onOpenChange={setConfirmClose}
        title={t('availability.closeTitle')}
        description={t('availability.closeBody', {
          date: closing.closed_on ? formatShortDate(`${closing.closed_on}T12:00:00+06:00`, i18n.language) : '',
        })}
        confirmLabel={t('availability.close')}
        cancelLabel={t('common.goBack')}
        loading={close.isPending}
        onConfirm={() => void closeDate()}
      />
    </div>
  )
}
