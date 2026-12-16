import type { ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { formatDate, formatTime } from '../../lib/format'
import type { Appointment } from '../../types'
import { Badge } from '../ui/badge'
import { Cloth, motif } from '../ui/embroidery'
import { patientsAhead } from './appointment-list'
import { ChamberStatusLine } from './chamber-status'
import { PaymentStatusLine } from './payment-status'

/**
 * The next visit, sewn on cloth. On the day it is the live queue: the gold thread reaches the serial being
 * seen, with a knot for each patient between that one and you. Before that it is your number.
 */
export function VisitStage({ appointment, actions }: { appointment: Appointment; actions?: ReactNode }) {
  const { t, i18n } = useTranslation()
  const { doctor, serial_no: serial, start_time: turn, session_start: opens } = appointment
  if (!serial) return null

  const ahead = appointment.status === 'booked' ? patientsAhead(appointment) : null
  const live = ahead !== null
  const name = doctor?.full_name ?? t('appointments.unknownDoctor')
  const day = opens ?? turn

  return (
    <li className="list-none overflow-hidden rounded-2xl border border-border bg-surface">
      <Cloth className="p-6 md:p-10">
        <div className="flex flex-col gap-4 md:flex-row md:items-start md:justify-between">
          <div className="flex flex-col items-start gap-2" {...motif({ kind: 'quiet' })}>
            <p className="heading-4 md:heading-2">
              {!live
                ? t('appointments.serial', { serial })
                : ahead === 0
                  ? t('appointments.yourTurnTitle')
                  : t('appointments.aheadTitle', { count: ahead })}
            </p>
            {live && (
              <p className="body-7" aria-live="polite">
                {ahead === 0
                  ? t('appointments.yourTurnNow', { serial: appointment.now_serving })
                  : t('appointments.nowServing', { serial: appointment.now_serving, count: ahead })}
              </p>
            )}
            {turn && ahead !== 0 && (
              <p className="body-7 tabular">{t('appointments.turnAbout', { time: formatTime(turn, i18n.language) })}</p>
            )}
          </div>
          <div className="md:text-right" {...motif({ kind: 'quiet' })}>
            <p className="heading-5">{name}</p>
            <p>{[doctor?.clinic_name, doctor?.city].filter(Boolean).join(', ')}</p>
            {day && (
              <p className="tabular">
                {t('appointments.opensOn', {
                  date: formatDate(day, i18n.language),
                  time: formatTime(day, i18n.language),
                })}
              </p>
            )}
          </div>
        </div>
        {live ? (
          <div
            data-testid="queue"
            className="mt-8 h-[440px] md:h-[320px]"
            {...motif({ kind: 'queue', now: appointment.now_serving ?? 0, you: serial, ahead })}
          />
        ) : (
          <div
            className="mx-auto mt-10 mb-4 h-32 w-full max-w-60 md:h-44"
            {...motif({ kind: 'numeral', text: String(serial) })}
          />
        )}
      </Cloth>
      <div className="flex flex-col gap-4 p-4 md:flex-row md:items-center md:justify-between md:p-6">
        <div className="min-w-0">
          <Badge tone={appointment.status === 'booked' ? 'primary' : 'warning'} className="mb-1">
            {t(`appointments.status.${appointment.status}`)}
          </Badge>
          <ChamberStatusLine appointment={appointment} />
          <PaymentStatusLine appointment={appointment} />
        </div>
        {actions && <div className="flex flex-wrap gap-2">{actions}</div>}
      </div>
    </li>
  )
}
