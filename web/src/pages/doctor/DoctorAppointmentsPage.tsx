import { NotePencil } from '@phosphor-icons/react'
import { useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { useAppointments, useCancelAppointment, useCompleteAppointment, useNoShow } from '../../api/hooks'
import { AppointmentPanel, appointmentTab, AppointmentsSkeleton, type AppointmentTab } from '../../components/domain/appointment-list'
import { AppointmentRow } from '../../components/domain/appointment-row'
import { ServingStage } from '../../components/domain/serving-stage'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Tabs } from '../../components/ui/tabs'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatDate, formatShortDate, formatTime } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'
import type { Appointment } from '../../types'

const TABS: AppointmentTab[] = ['upcoming', 'past', 'cancelled']

function opened(appointment: Appointment, now: number): boolean {
  const opens = appointment.session_start ?? appointment.start_time
  return Boolean(opens) && new Date(opens ?? '').getTime() <= now
}

/** Visits grouped by chamber day, in serial order, the way a doctor works through them. */
function byDay(appointments: Appointment[]): [string, Appointment[]][] {
  const days = new Map<string, Appointment[]>()
  for (const appointment of appointments) {
    const day = appointment.visit_date ?? appointment.start_time?.slice(0, 10) ?? ''
    days.set(day, [...(days.get(day) ?? []), appointment])
  }
  return [...days.entries()].map(([day, items]) => [
    day,
    items.sort((a, b) => (a.serial_no ?? 0) - (b.serial_no ?? 0)),
  ])
}

/** Who the doctor calls after this patient. The chamber may have changed the order, so serials alone can't say. */
function nextInLine(booked: Appointment[], serving: Appointment | undefined): Appointment | undefined {
  const place = (item: Appointment) => item.patients_ahead ?? item.serial_no ?? 0
  return booked.filter((item) => item !== serving).sort((a, b) => place(a) - place(b))[0]
}

export default function DoctorAppointmentsPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const { params, set } = useUrlState()
  const appointments = useAppointments()
  const cancel = useCancelAppointment()
  const complete = useCompleteAppointment()
  const noShow = useNoShow()
  const [cancelling, setCancelling] = useState<Appointment | null>(null)
  const [now] = useState(() => Date.now())

  const tab = (TABS as string[]).includes(params.get('tab') ?? '') ? (params.get('tab') as AppointmentTab) : 'upcoming'
  const days = useMemo(() => {
    const visible = (appointments.data ?? []).filter((item) => appointmentTab(item, now) === tab)
    const grouped = byDay(visible)
    return tab === 'upcoming' ? grouped.sort(([a], [b]) => a.localeCompare(b)) : grouped.sort(([a], [b]) => b.localeCompare(a))
  }, [appointments.data, now, tab])

  async function mark(id: string, seen: boolean) {
    try {
      await (seen ? complete : noShow).mutateAsync(id)
      toast(t(seen ? 'appointments.completed' : 'appointments.markedNoShow'))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  async function confirmCancel() {
    if (!cancelling) return
    try {
      await cancel.mutateAsync({ id: cancelling.id })
      toast(t('appointments.cancelled'))
      setCancelling(null)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('appointments.doctorTitle')} description={t('appointments.doctorLead')} />
      <Tabs
        value={tab}
        onValueChange={(next) => set({ tab: next === 'upcoming' ? undefined : next })}
        tabs={TABS.map((item) => ({ value: item, label: t(`appointments.tab.${item}`) }))}
      >
        {appointments.isPending ? (
          <AppointmentsSkeleton />
        ) : appointments.isError ? (
          <ErrorState error={appointments.error} onRetry={() => void appointments.refetch()} />
        ) : days.length === 0 ? (
          <EmptyState
            illustration="calendar"
            title={t(`appointments.doctorEmpty.${tab}.title`)}
            description={t(`appointments.doctorEmpty.${tab}.body`)}
            action={
              tab === 'upcoming' ? (
                <Button asChild>
                  <Link to="/doctor/availability">{t('verification.setAvailability')}</Link>
                </Button>
              ) : undefined
            }
          />
        ) : (
          <div className="flex flex-col gap-6">
            {days.map(([day, items]) => {
              const first = items[0]
              const opens = first?.session_start
              const booked = items.filter((item) => item.status === 'booked')
              const serving = tab === 'upcoming' ? booked.find((item) => item.serial_no === first?.now_serving) : undefined
              const next = nextInLine(booked, serving)
              return (
                <section key={day} aria-label={opens ? formatDate(opens, i18n.language) : day}>
                  <div className="mb-2 flex flex-wrap items-baseline justify-between gap-2">
                    <h2 className="heading-6">{opens ? formatDate(opens, i18n.language) : day}</h2>
                    <p className="body-6 text-muted">
                      {[
                        opens ? t('appointments.opensAt', { time: formatTime(opens, i18n.language) }) : null,
                        t('appointments.serialCount', { count: items.length }),
                        tab === 'upcoming' ? t('appointments.waitingCount', { count: booked.length }) : null,
                      ]
                        .filter(Boolean)
                        .join(' · ')}
                    </p>
                  </div>
                  {serving?.serial_no && (
                    <ServingStage
                      serial={serving.serial_no}
                      patient={serving.patient?.full_name ?? t('appointments.unknownPatient')}
                      next={
                        next?.serial_no
                          ? { serial: next.serial_no, patient: next.patient?.full_name ?? t('appointments.unknownPatient') }
                          : undefined
                      }
                      after={booked.length - 1}
                    />
                  )}
                  <AppointmentPanel>
                    {items.map((appointment) => {
                      const waits = appointment.status === 'booked'
                      const started = opened(appointment, now)
                      const writeRecord = (waits || appointment.status === 'completed') && (
                        <Button asChild variant="secondary" size="sm">
                          <Link
                            to={`/doctor/records/new?patient=${appointment.patient_id}&appointment=${appointment.id}`}
                            aria-label={t('records.writeForNamed', { patient: appointment.patient?.full_name ?? '' })}
                          >
                            <NotePencil aria-hidden className="size-4" />
                            {t('records.write')}
                          </Link>
                        </Button>
                      )
                      return (
                        <AppointmentRow
                          key={appointment.id}
                          featured={appointment === serving}
                          appointment={appointment}
                          title={appointment.patient?.full_name ?? t('appointments.unknownPatient')}
                          detail={appointment.patient?.phone ?? t('appointments.noPhone')}
                          actions={
                            waits ? (
                              <>
                                {started && (
                                  <>
                                    <Button size="sm" loading={complete.isPending} onClick={() => void mark(appointment.id, true)}>
                                      {t('appointments.markSeen')}
                                    </Button>
                                    <Button
                                      variant="secondary"
                                      size="sm"
                                      loading={noShow.isPending}
                                      onClick={() => void mark(appointment.id, false)}
                                    >
                                      {t('appointments.markNoShow')}
                                    </Button>
                                  </>
                                )}
                                {writeRecord}
                                {!started && (
                                  <Button variant="secondary" size="sm" onClick={() => setCancelling(appointment)}>
                                    {t('appointments.cancel')}
                                  </Button>
                                )}
                              </>
                            ) : (
                              writeRecord || undefined
                            )
                          }
                        />
                      )
                    })}
                  </AppointmentPanel>
                </section>
              )
            })}
          </div>
        )}
      </Tabs>

      <ConfirmDialog
        open={Boolean(cancelling)}
        onOpenChange={(open) => !open && setCancelling(null)}
        title={t('appointments.cancelTitle')}
        description={t('appointments.cancelBodyDoctor', {
          patient: cancelling?.patient?.full_name ?? '',
          serial: cancelling?.serial_no ?? '',
          date: cancelling?.session_start ? formatShortDate(cancelling.session_start, i18n.language) : '',
        })}
        confirmLabel={t('appointments.cancel')}
        cancelLabel={t('appointments.keep')}
        loading={cancel.isPending}
        onConfirm={() => void confirmCancel()}
      />
    </div>
  )
}
