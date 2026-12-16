import type { ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import type { Appointment } from '../../types'
import { Skeleton } from '../ui/skeleton'

export type AppointmentTab = 'upcoming' | 'past' | 'cancelled'

/** A serial stays upcoming for its whole chamber day, however early the doctor reaches it. */
export function appointmentTab(appointment: Appointment, now: number): AppointmentTab {
  if (appointment.status === 'cancelled') return 'cancelled'
  if (appointment.status === 'completed' || appointment.status === 'no_show') return 'past'
  if (appointment.visit_date) {
    const endOfDay = new Date(`${appointment.visit_date}T23:59:59+06:00`).getTime()
    return endOfDay < now ? 'past' : 'upcoming'
  }
  return appointment.start_time && new Date(appointment.start_time).getTime() < now ? 'past' : 'upcoming'
}

/** Patients count from the doctor's current serial; null before the chamber opens. */
export function patientsAhead(appointment: Appointment): number | null {
  if (!appointment.serial_no || !appointment.now_serving) return null
  // The chamber may change the call order, so the server's count is the one to trust
  if (typeof appointment.patients_ahead === 'number') return appointment.patients_ahead
  return Math.max(0, appointment.serial_no - appointment.now_serving)
}

export function AppointmentsSkeleton() {
  const { t } = useTranslation()
  return (
    <div role="status" className="rounded-2xl border border-border bg-surface">
      <span className="sr-only">{t('common.loading')}</span>
      {[0, 1, 2].map((row) => (
        <div key={row} className="flex gap-6 border-b border-border p-4 last:border-b-0 md:p-4">
          <Skeleton className="h-10 w-32" />
          <Skeleton className="h-10 flex-1" />
        </div>
      ))}
    </div>
  )
}

export function AppointmentPanel({ children }: { children: ReactNode }) {
  return <ul className="rounded-2xl border border-border bg-surface">{children}</ul>
}
