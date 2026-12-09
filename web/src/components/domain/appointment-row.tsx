import type { ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { cn } from '../../lib/cn'
import { formatDate, formatTime } from '../../lib/format'
import type { Appointment, AppointmentStatus } from '../../types'
import { Badge, type BadgeProps } from '../ui/badge'

const STATUS_TONE: Record<AppointmentStatus, BadgeProps['tone']> = {
  pending_payment: 'warning',
  booked: 'primary',
  completed: 'success',
  cancelled: 'neutral',
  no_show: 'danger',
}

interface AppointmentRowProps {
  appointment: Appointment
  title: string
  detail: string
  actions?: ReactNode
  featured?: boolean
  /** A line under the status, such as where the deposit stands */
  note?: ReactNode
}

/** A serial shows its number first, then the day and the estimated turn. */
export function AppointmentRow({ appointment, title, detail, actions, featured, note }: AppointmentRowProps) {
  const { t, i18n } = useTranslation()
  const { start_time: start, serial_no: serial, session_start: opens } = appointment
  return (
    <li
      className={cn(
        'grid gap-3 border-b border-border p-4 last:border-b-0 md:grid-cols-[220px_1fr_auto] md:items-center md:p-4',
        featured && 'bg-primary-tint md:py-8'
      )}
    >
      <div className="tabular">
        {serial ? (
          <>
            <p className={featured ? 'heading-3' : 'heading-5'}>{t('appointments.serial', { serial })}</p>
            {(opens ?? start) && <p className="body-6 text-muted">{formatDate(opens ?? start ?? '', i18n.language)}</p>}
            {start && (
              <p className="body-6 text-muted">{t('appointments.turnAbout', { time: formatTime(start, i18n.language) })}</p>
            )}
          </>
        ) : (
          <>
            <p className={featured ? 'heading-3' : 'heading-5'}>
              {start ? formatTime(start, i18n.language) : t('appointments.noTime')}
            </p>
            {start && <p className="body-6 text-muted">{formatDate(start, i18n.language)}</p>}
          </>
        )}
      </div>
      <div className="min-w-0">
        <p className={cn('body-1', featured && 'heading-5')}>{title}</p>
        <p className="body-6 text-muted">{detail}</p>
        <Badge tone={STATUS_TONE[appointment.status]} className="mt-1">
          {t(`appointments.status.${appointment.status}`)}
        </Badge>
        {note && <div className="mt-2">{note}</div>}
      </div>
      {actions && <div className="flex flex-wrap gap-2">{actions}</div>}
    </li>
  )
}
