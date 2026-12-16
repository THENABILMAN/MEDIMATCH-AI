import { RadioGroup as RadioPrimitive } from 'radix-ui'
import { useTranslation } from 'react-i18next'
import { cn } from '../../lib/cn'
import { formatDayNumber, formatNumber, formatShortDate, formatTime, formatWeekday } from '../../lib/format'
import { estimatedTurn } from '../../lib/serials'
import type { SerialDay } from '../../types'
import { motif } from '../ui/embroidery'

const dayClasses =
  'flex min-h-20 w-16 shrink-0 flex-col items-center justify-center gap-0.5 rounded-xl border-2 border-thread bg-primary px-1 text-white transition-colors hover:bg-primary-hover focus-visible:outline-white data-[state=checked]:border-white data-[state=checked]:bg-white data-[state=checked]:text-ink data-disabled:cursor-not-allowed data-disabled:border-primary-hover data-disabled:hover:bg-primary'

/** Every place in the chamber that day as a thread: taken, yours, then still open. */
function Places({ day }: { day: SerialDay }) {
  const { t } = useTranslation()
  const before = day.next_serial - 1
  const after = day.serials_left - 1
  return (
    <div {...motif({ kind: 'quiet' })}>
      <div aria-hidden className="flex h-10 items-center justify-between">
        {Array.from({ length: before + 1 + after }, (_, index) => (
          <span
            key={index}
            className={cn(
              'w-1 rounded-full',
              index < before && 'h-7 bg-white',
              index === before && 'h-10 w-2 bg-action',
              index > before && 'h-3 bg-thread'
            )}
          />
        ))}
      </div>
      <p className="mt-2 flex flex-wrap justify-between gap-x-4 body-6">
        <span>{t('booking.before', { count: before })}</span>
        <span>{t('booking.after', { count: after })}</span>
      </p>
    </div>
  )
}

interface SerialPickerProps {
  days: SerialDay[]
  selectedDay?: string
  onDayChange: (day: string) => void
}

/** The coming chamber days, shown on cloth. Arrow keys move between them, because they are a radio group. */
export function SerialPicker({ days, selectedDay, onDayChange }: SerialPickerProps) {
  const { t, i18n } = useTranslation()
  const chosen = days.find((day) => day.visit_date === selectedDay && day.serials_left > 0)

  return (
    <div className="flex min-w-0 flex-col gap-8">
      <div {...motif({ kind: 'quiet' })}>
        <RadioPrimitive.Root
          aria-label={t('booking.chooseDay')}
          value={chosen?.visit_date ?? ''}
          onValueChange={onDayChange}
          orientation="horizontal"
          className="flex gap-2 overflow-x-auto p-1"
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
                className={dayClasses}
              >
                <span className="caption-4">{formatWeekday(day.session_start, i18n.language)}</span>
                <span className="heading-5 tabular">{formatDayNumber(day.session_start, i18n.language)}</span>
                <span className="caption-4 tabular">
                  {full
                    ? t('booking.full')
                    : t('booking.leftShort', { left: formatNumber(day.serials_left, i18n.language) })}
                </span>
              </RadioPrimitive.Item>
            )
          })}
        </RadioPrimitive.Root>
      </div>

      {chosen && (
        <>
          <div className="grid grid-cols-[minmax(0,1fr)_minmax(0,1fr)] items-center gap-12 py-2">
            <dl aria-live="polite" className="flex flex-col gap-3" {...motif({ kind: 'quiet' })}>
              <div>
                <dt className="body-6">{t('booking.yourSerial')}</dt>
                <dd className="heading-5 tabular">{t('appointments.serial', { serial: chosen.next_serial })}</dd>
              </div>
              <div>
                <dt className="body-6">{t('booking.yourTurn')}</dt>
                <dd className="heading-5 tabular">
                  {t('booking.about', { time: formatTime(estimatedTurn(chosen).toISOString(), i18n.language) })}
                </dd>
              </div>
              <div>
                <dt className="body-6">{t('booking.opens')}</dt>
                <dd className="body-1 tabular">{formatTime(chosen.session_start, i18n.language)}</dd>
              </div>
            </dl>
            <div className="h-48 md:h-64" {...motif({ kind: 'numeral', text: String(chosen.next_serial) })} />
          </div>
          <Places day={chosen} />
        </>
      )}
    </div>
  )
}
