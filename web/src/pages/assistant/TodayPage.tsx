import { ArrowDown, ArrowLineDown, ArrowUp, CaretLeft, CaretRight } from '@phosphor-icons/react'
import { useState, type FormEvent } from 'react'
import { useTranslation } from 'react-i18next'
import {
  useChamberAction,
  useChamberDays,
  useDayBoard,
  useMoveSerial,
  useRescheduleSerial,
  useSetChamberStatus,
} from '../../api/hooks'
import { AppointmentPanel, AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { DoctorPicker, useChamberDoctor } from '../../components/domain/chamber-picker'
import { CHAMBER_TONE } from '../../components/domain/chamber-status'
import { ServingStage } from '../../components/domain/serving-stage'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { ConfirmDialog, Dialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { IconButton } from '../../components/ui/icon-button'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Select } from '../../components/ui/select'
import { useToast } from '../../components/ui/toast'
import { cn } from '../../lib/cn'
import { errorMessage } from '../../lib/errors'
import { addDays, dhakaDay, dhakaToIso, formatDate, formatTime } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'
import type { ChamberStatus, DayBoard, QueueEntry } from '../../types'

const STATUSES: ChamberStatus[] = ['not_started', 'in_chamber', 'on_break', 'away', 'done']
const WAITING = ['booked', 'pending_payment']

function clockOf(iso: string | null): string {
  if (!iso) return ''
  return new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Dhaka', hour: '2-digit', minute: '2-digit' }).format(
    new Date(iso)
  )
}

/** The doctor's state for the day. Waiting patients are told whenever it changes. */
function StatusPanel({ board, doctorId }: { board: DayBoard; doctorId: string }) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const save = useSetChamberStatus(doctorId, board.day)
  const [status, setStatus] = useState<ChamberStatus>(board.status)
  const [back, setBack] = useState(clockOf(board.back_at))
  const [delay, setDelay] = useState(String(board.delay_minutes))
  const [note, setNote] = useState(board.note ?? '')
  const needsBack = status === 'on_break' || status === 'away'

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (needsBack && !back) {
      toast(t('desk.backRequired'), 'error')
      return
    }
    try {
      await save.mutateAsync({
        status,
        back_at: needsBack ? dhakaToIso(board.day, back) : null,
        delay_minutes: Math.max(0, Math.min(600, Number(delay) || 0)),
        note: note.trim() || null,
      })
      toast(t('desk.statusSaved'))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <section aria-labelledby="chamber-status" className="mb-6 rounded-2xl border border-border bg-surface p-4">
      <div className="mb-4 flex flex-wrap items-center gap-2">
        <h2 id="chamber-status" className="heading-6">
          {t('desk.statusTitle')}
        </h2>
        <Badge tone={CHAMBER_TONE[board.status]}>{t(`desk.status.${board.status}`)}</Badge>
        <p className="body-6 text-muted">
          {[
            board.session_start ? t('appointments.opensAt', { time: formatTime(board.session_start, i18n.language) }) : null,
            board.now_serving ? t('desk.nowServing', { serial: board.now_serving }) : null,
            board.back_at && ['on_break', 'away'].includes(board.status)
              ? t('desk.backAt', { time: formatTime(board.back_at, i18n.language) })
              : null,
            board.delay_minutes ? t('desk.lateBy', { count: board.delay_minutes }) : null,
          ]
            .filter(Boolean)
            .join(' · ')}
        </p>
      </div>
      <form onSubmit={(event) => void submit(event)} className="grid gap-4 md:grid-cols-[repeat(4,minmax(0,1fr))_auto] md:items-start">
        <Field label={t('desk.statusLabel')}>
          {(control) => (
            <Select
              {...control}
              value={status}
              onValueChange={(next) => setStatus(next as ChamberStatus)}
              options={STATUSES.map((value) => ({ value, label: t(`desk.status.${value}`) }))}
            />
          )}
        </Field>
        <Field label={t('desk.backLabel')} hint={needsBack ? undefined : t('desk.backHint')}>
          {(control) => (
            <Input {...control} type="time" value={back} disabled={!needsBack} onChange={(event) => setBack(event.target.value)} />
          )}
        </Field>
        <Field label={t('desk.delayLabel')}>
          {(control) => (
            <Input
              {...control}
              type="number"
              inputMode="numeric"
              min={0}
              max={600}
              step={5}
              value={delay}
              onChange={(event) => setDelay(event.target.value)}
            />
          )}
        </Field>
        <Field label={t('desk.noteLabel')} optional={t('common.optional')}>
          {(control) => <Input {...control} value={note} maxLength={200} onChange={(event) => setNote(event.target.value)} />}
        </Field>
        <Button type="submit" loading={save.isPending} className="md:mt-6">
          {t('desk.saveStatus')}
        </Button>
      </form>
    </section>
  )
}

interface RowProps {
  entry: QueueEntry
  first: boolean
  last: boolean
  serving: boolean
  doctorId: string
  onReschedule: (entry: QueueEntry) => void
  onCancel: (entry: QueueEntry) => void
}

function QueueRow({ entry, first, last, serving, doctorId, onReschedule, onCancel }: RowProps) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const move = useMoveSerial(doctorId)
  const act = useChamberAction(doctorId)
  const waiting = WAITING.includes(entry.status)
  const name = entry.patient_name

  async function run(work: () => Promise<unknown>, done: string) {
    try {
      await work()
      toast(t(done))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <li
      className={cn(
        'grid gap-3 border-b border-border p-4 last:border-b-0 md:grid-cols-[160px_1fr_auto] md:items-center',
        serving && 'bg-primary-tint'
      )}
    >
      <div className="tabular">
        <p className={serving ? 'heading-4' : 'heading-5'}>{t('appointments.serial', { serial: entry.serial_no })}</p>
        {entry.turn && waiting && (
          <p className="body-6 text-muted">{t('appointments.turnAbout', { time: formatTime(entry.turn, i18n.language) })}</p>
        )}
      </div>
      <div className="min-w-0">
        <p className="body-1">{name}</p>
        <p className="body-6 text-muted">{entry.patient_phone ?? t('appointments.noPhone')}</p>
        <div className="mt-1 flex flex-wrap gap-2">
          <Badge tone={entry.status === 'booked' ? 'primary' : entry.status === 'completed' ? 'success' : 'warning'}>
            {t(`appointments.status.${entry.status}`)}
          </Badge>
          {serving && <Badge tone="success">{t('desk.serving')}</Badge>}
          {waiting && entry.ahead !== null && !serving && (
            <Badge>{t('desk.ahead', { count: entry.ahead })}</Badge>
          )}
          {entry.status === 'pending_payment' && !entry.deposit_checked && <Badge tone="warning">{t('desk.depositOpen')}</Badge>}
        </div>
      </div>
      {waiting && (
        <div className="flex flex-wrap items-center gap-2">
          <IconButton
            label={t('desk.moveUpNamed', { patient: name })}
            disabled={first || move.isPending}
            onClick={() => void run(() => move.mutateAsync({ id: entry.appointment_id, direction: 'up' }), 'desk.moved')}
          >
            <ArrowUp aria-hidden className="size-4" />
          </IconButton>
          <IconButton
            label={t('desk.moveDownNamed', { patient: name })}
            disabled={last || move.isPending}
            onClick={() => void run(() => move.mutateAsync({ id: entry.appointment_id, direction: 'down' }), 'desk.moved')}
          >
            <ArrowDown aria-hidden className="size-4" />
          </IconButton>
          <IconButton
            label={t('desk.moveEndNamed', { patient: name })}
            disabled={last || move.isPending}
            onClick={() => void run(() => move.mutateAsync({ id: entry.appointment_id, direction: 'end' }), 'desk.moved')}
          >
            <ArrowLineDown aria-hidden className="size-4" />
          </IconButton>
          {entry.status === 'booked' && (
            <>
              <Button
                size="sm"
                loading={act.isPending}
                onClick={() => void run(() => act.mutateAsync({ id: entry.appointment_id, action: 'complete' }), 'appointments.completed')}
              >
                {t('appointments.markSeen')}
              </Button>
              <Button
                size="sm"
                variant="secondary"
                loading={act.isPending}
                onClick={() => void run(() => act.mutateAsync({ id: entry.appointment_id, action: 'noShow' }), 'appointments.markedNoShow')}
              >
                {t('appointments.markNoShow')}
              </Button>
            </>
          )}
          <Button size="sm" variant="secondary" onClick={() => onReschedule(entry)}>
            {t('desk.anotherDay')}
          </Button>
          <Button size="sm" variant="ghost" onClick={() => onCancel(entry)}>
            {t('appointments.cancel')}
          </Button>
        </div>
      )}
    </li>
  )
}

export default function TodayPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const { params, set } = useUrlState()
  const choice = useChamberDoctor()
  const doctorId = choice.doctorId
  const [today] = useState(() => dhakaDay(new Date()))
  const day = /^\d{4}-\d{2}-\d{2}$/.test(params.get('day') ?? '') ? (params.get('day') as string) : today
  const board = useDayBoard(doctorId, day)
  const days = useChamberDays(doctorId)
  const reschedule = useRescheduleSerial(doctorId)
  const act = useChamberAction(doctorId)
  const [moving, setMoving] = useState<QueueEntry | null>(null)
  const [target, setTarget] = useState('')
  const [cancelling, setCancelling] = useState<QueueEntry | null>(null)

  const otherDays = (days.data ?? []).filter((item) => item.visit_date !== day && item.serials_left > 0)
  const entries = board.data?.entries ?? []
  const waiting = entries.filter((entry) => WAITING.includes(entry.status))
  const booked = entries.filter((entry) => entry.status === 'booked')
  const serving = booked.find((entry) => entry.serial_no !== null && entry.serial_no === board.data?.now_serving)
  const next = booked.find((entry) => entry !== serving)

  async function confirmMove() {
    if (!moving || !target) return
    try {
      await reschedule.mutateAsync({ id: moving.appointment_id, visitDate: target })
      toast(t('desk.rescheduled'))
      setMoving(null)
      setTarget('')
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  async function confirmCancel() {
    if (!cancelling) return
    try {
      await act.mutateAsync({ id: cancelling.appointment_id, action: 'cancel' })
      toast(t('appointments.cancelled'))
      setCancelling(null)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  if (!doctorId) {
    return (
      <div className="page-gutter py-6 md:py-8">
        <PageHeader title={t('desk.todayTitle')} />
        {choice.isPending ? (
          <AppointmentsSkeleton />
        ) : choice.error ? (
          <ErrorState error={choice.error} onRetry={choice.refetch} />
        ) : (
          <EmptyState illustration="calendar" title={t('desk.noDoctorsTitle')} description={t('desk.noDoctorsBody')} />
        )}
      </div>
    )
  }

  const dayLabel = formatDate(`${day}T12:00:00+06:00`, i18n.language)

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader
        title={day === today ? t('desk.todayTitle') : dayLabel}
        description={day === today ? `${dayLabel}. ${t('desk.todayLead')}` : t('desk.todayLead')}
        actions={
          <>
            <DoctorPicker choice={choice} />
            <div className="flex items-center gap-1">
              <IconButton label={t('desk.previousDay')} onClick={() => set({ day: addDays(day, -1) === today ? undefined : addDays(day, -1) })}>
                <CaretLeft aria-hidden className="size-4" />
              </IconButton>
              <Input
                type="date"
                aria-label={t('desk.pickDay')}
                value={day}
                className="w-40"
                onChange={(event) => set({ day: event.target.value === today ? undefined : event.target.value })}
              />
              <IconButton label={t('desk.nextDay')} onClick={() => set({ day: addDays(day, 1) === today ? undefined : addDays(day, 1) })}>
                <CaretRight aria-hidden className="size-4" />
              </IconButton>
            </div>
          </>
        }
      />

      {board.isPending ? (
        <AppointmentsSkeleton />
      ) : board.isError ? (
        <ErrorState error={board.error} onRetry={() => void board.refetch()} />
      ) : !board.data.sits ? (
        <EmptyState illustration="calendar" title={t('desk.noSittingTitle')} description={t('desk.noSittingBody')} />
      ) : board.data.closed ? (
        <Banner tone="warning">{t('desk.closedDay')}</Banner>
      ) : (
        <>
          {serving?.serial_no && (
            <ServingStage
              serial={serving.serial_no}
              patient={serving.patient_name}
              next={next?.serial_no ? { serial: next.serial_no, patient: next.patient_name } : undefined}
              after={booked.length - 1}
            />
          )}
          <StatusPanel key={`${doctorId}-${day}-${board.data.status}-${board.data.back_at}-${board.data.delay_minutes}`} board={board.data} doctorId={doctorId} />
          <div className="mb-2 flex flex-wrap items-baseline justify-between gap-2">
            <h2 className="heading-6">{t('desk.queueTitle')}</h2>
            <p className="body-6 text-muted">
              {t('appointments.serialCount', { count: entries.length })} · {t('appointments.waitingCount', { count: waiting.length })}
            </p>
          </div>
          {entries.length === 0 ? (
            <EmptyState illustration="calendar" title={t('desk.emptyQueueTitle')} description={t('desk.emptyQueueBody')} />
          ) : (
            <AppointmentPanel>
              {entries.map((entry) => {
                const index = waiting.indexOf(entry)
                return (
                  <QueueRow
                    key={entry.appointment_id}
                    entry={entry}
                    doctorId={doctorId}
                    first={index === 0}
                    last={index === waiting.length - 1}
                    serving={entry === serving}
                    onReschedule={(next) => {
                      setMoving(next)
                      setTarget(otherDays[0]?.visit_date ?? '')
                    }}
                    onCancel={setCancelling}
                  />
                )
              })}
            </AppointmentPanel>
          )}
        </>
      )}

      <Dialog
        open={Boolean(moving)}
        onOpenChange={(open) => !open && setMoving(null)}
        title={t('desk.rescheduleTitle')}
        description={t('desk.rescheduleBody', { patient: moving?.patient_name ?? '', serial: moving?.serial_no ?? '' })}
        footer={
          <>
            <Button variant="secondary" onClick={() => setMoving(null)} disabled={reschedule.isPending}>
              {t('common.cancel')}
            </Button>
            <Button loading={reschedule.isPending} disabled={!target} onClick={() => void confirmMove()}>
              {t('desk.moveThere')}
            </Button>
          </>
        }
      >
        {otherDays.length === 0 ? (
          <p className="body-6 text-muted">{t('desk.noOtherDays')}</p>
        ) : (
          <Field label={t('desk.newDay')}>
            {(control) => (
              <Select
                {...control}
                value={target}
                onValueChange={setTarget}
                options={otherDays.map((item) => ({
                  value: item.visit_date,
                  label: `${formatDate(item.session_start, i18n.language)} · ${t('desk.left', { count: item.serials_left })}`,
                }))}
              />
            )}
          </Field>
        )}
      </Dialog>

      <ConfirmDialog
        open={Boolean(cancelling)}
        onOpenChange={(open) => !open && setCancelling(null)}
        title={t('appointments.cancelTitle')}
        description={t('desk.cancelBody', { patient: cancelling?.patient_name ?? '', serial: cancelling?.serial_no ?? '' })}
        confirmLabel={t('appointments.cancel')}
        cancelLabel={t('appointments.keep')}
        loading={act.isPending}
        onConfirm={() => void confirmCancel()}
      />
    </div>
  )
}
