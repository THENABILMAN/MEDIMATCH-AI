import type { SerialDay } from '../types'

/** The doctor's next chamber day that still has serials left. */
export function nextOpenDay(days: SerialDay[] = []): SerialDay | undefined {
  return days.find((day) => day.serials_left > 0 && new Date(day.session_start) > new Date())
}

/** The turn a serial can expect: the chamber opening plus the patients ahead. */
export function estimatedTurn(day: SerialDay, serial = day.next_serial): Date {
  return new Date(new Date(day.session_start).getTime() + (serial - 1) * day.minutes_per_patient * 60_000)
}

/** Weekdays in the order a Bangladeshi week runs, Saturday first. 0 is Sunday. */
export const WEEK_ORDER = [6, 0, 1, 2, 3, 4, 5]
