import { RadioGroup as RadioPrimitive } from 'radix-ui'
import { useTranslation } from 'react-i18next'
import { cn } from '../../lib/cn'
import { formatDayNumber, formatNumber, formatShortDate, formatTime, formatWeekday } from '../../lib/format'
import { estimatedTurn } from '../../lib/serials'
import type { SerialDay } from '../../types'

const itemClasses =
  'rounded-lg border border-control bg-surface transition-colors hover:border-ink data-[state=checked]:border-primary data-[state=checked]:bg-primary data-[state=checked]:text-white data-disabled:cursor-not-allowed data-disabled:opacity-50 data-disabled:hover:border-control'

interface SerialPickerProps {
  days: SerialDay[]
  selectedDay?: string
  onDayChange: (day: string) => void
}

/** The coming chamber days. Arrow keys move between them, because they are a radio group. */
export function SerialPicker({ days, selectedDay, onDayChange }: SerialPickerProps) {
  const { t, i18n } = useTranslation()
  const chosen = days.find((day) => day.visit_date === selectedDay && day.serials_left > 0)

  return (
    <div className="flex min-w-0 flex-col gap-4">
      <RadioPrimitive.Root
        aria-label={t('booking.chooseDay')}
        value={chosen?.visit_date ?? ''}
        onValueChange={onDayChange}
        orientation="horizontal"
        className="flex gap-2 overflow-x-auto pb-1"
      >
        {days.map((day) => {
          const full = day.serials_left === 0
          return (
            <RadioPrimitive.Item
              key={day.visit_date}
              value={day.visit_date}
              disabled={full}
              aria-label={t('booking.dayLabel', {
                date: formatShortDate(day.session_start, i18n.language),
                left: full ? t('booking.full') : t('booking.left', { count: day.serials_left }),
              })}
              className={cn(itemClasses, 'flex min-h-20 w-16 shrink-0 flex-col items-center justify-center gap-0.5 px-1')}
            >
              <span className="caption-5">{formatWeekday(day.session_start, i18n.language)}</span>
              <span className="title-2 tabular">{formatDayNumber(day.session_start, i18n.language)}</span>
              <span className="caption-5 tabular">
                {full ? t('booking.full') : formatNumber(day.serials_left, i18n.language)}
              </span>
            </RadioPrimitive.Item>
          )
        })}
      </RadioPrimitive.Root>

      {chosen ? (
        <dl aria-live="polite" className="grid grid-cols-[1fr_auto] gap-x-4 gap-y-2 rounded-lg bg-canvas p-3 body-3">
          <dt className="text-muted">{t('booking.opens')}</dt>
          <dd className="tabular">{formatTime(chosen.session_start, i18n.language)}</dd>
          <dt className="text-muted">{t('booking.yourSerial')}</dt>
          <dd className="heading-6 tabular">{t('appointments.serial', { serial: chosen.next_serial })}</dd>
          <dt className="text-muted">{t('booking.yourTurn')}</dt>
          <dd className="tabular">
            {t('booking.about', { time: formatTime(estimatedTurn(chosen).toISOString(), i18n.language) })}
          </dd>
          <dt className="text-muted">{t('booking.serialsLeft')}</dt>
          <dd className="tabular">
            {t('booking.leftOf', { left: chosen.serials_left, total: chosen.max_serials })}
          </dd>
        </dl>
      ) : null}

      <p className="body-6 text-muted">{t('booking.serialNote')}</p>
    </div>
  )
}
