import { useTranslation } from 'react-i18next'
import { formatTime } from '../../lib/format'
import type { Appointment, ChamberStatus } from '../../types'
import { Badge, type BadgeProps } from '../ui/badge'

export const CHAMBER_TONE: Record<ChamberStatus, BadgeProps['tone']> = {
  not_started: 'neutral',
  in_chamber: 'success',
  on_break: 'warning',
  away: 'danger',
  done: 'neutral',
}

/** What the chamber says about the day: a break, the doctor away, running late, or a note. */
export function ChamberStatusLine({ appointment }: { appointment: Appointment }) {
  const { t, i18n } = useTranslation()
  const status = appointment.chamber_status
  if (!status || !['booked', 'pending_payment'].includes(appointment.status)) return null
  const lines: string[] = []
  if ((status === 'on_break' || status === 'away') && appointment.back_at) {
    lines.push(t(`desk.patientStatus.${status}`, { time: formatTime(appointment.back_at, i18n.language) }))
  } else if (status === 'in_chamber' || status === 'done') {
    lines.push(t(`desk.patientStatus.${status}`))
  }
  if (appointment.delay_minutes && appointment.delay_minutes > 0) {
    lines.push(t('desk.patientStatus.late', { count: appointment.delay_minutes }))
  }
  if (appointment.chamber_note) lines.push(appointment.chamber_note)
  if (lines.length === 0) return null
  return (
    <div className="mb-1 flex flex-wrap items-center gap-2" aria-live="polite">
      <Badge tone={CHAMBER_TONE[status]}>{t(`desk.status.${status}`)}</Badge>
      <p className="body-6">{lines.join(' ')}</p>
    </div>
  )
}
