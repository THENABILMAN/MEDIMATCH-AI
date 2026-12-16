import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { cn } from '../../lib/cn'
import { formatShortDate, formatTime } from '../../lib/format'
import type { DeskThread } from '../../types'
import { Avatar } from '../ui/avatar'

interface ThreadListProps {
  threads: DeskThread[]
  selected?: string
  /** Whose name to show for each chat: the doctor for a patient, the patient for the chamber */
  show: 'doctor' | 'patient'
  linkTo: (thread: DeskThread) => string
  label: string
}

export function ThreadList({ threads, selected, show, linkTo, label }: ThreadListProps) {
  const { t, i18n } = useTranslation()
  const [today] = useState(() => new Date().toDateString())
  return (
    <nav aria-label={label}>
      <ul className="rounded-2xl border border-border bg-surface">
        {threads.map((thread) => {
          const name = show === 'doctor' ? thread.doctor_name : thread.patient_name
          const at = new Date(thread.last_message_at)
          return (
            <li key={thread.id} className="border-b border-border last:border-b-0">
              <Link
                to={linkTo(thread)}
                aria-current={thread.id === selected ? 'page' : undefined}
                className={cn(
                  'flex items-center gap-3 p-4 transition-colors hover:bg-canvas',
                  thread.id === selected && 'bg-primary-tint'
                )}
              >
                <Avatar name={name} stitched />
                <span className="flex min-w-0 flex-1 flex-col gap-1">
                  <span className="flex items-baseline justify-between gap-2">
                    <span className={cn('min-w-0 truncate', thread.unread ? 'body-1' : 'body-3')}>{name}</span>
                    <span className="caption-4 shrink-0 text-muted tabular">
                      {at.toDateString() === today
                        ? formatTime(thread.last_message_at, i18n.language)
                        : formatShortDate(thread.last_message_at, i18n.language)}
                    </span>
                  </span>
                  <span className="flex items-center gap-2">
                    <span className="body-6 min-w-0 flex-1 truncate text-muted">{thread.last_message ?? t('desk.noMessagesYet')}</span>
                    {thread.unread && (
                      <span className="size-2 shrink-0 rounded-full bg-danger">
                        <span className="sr-only">{t('desk.new')}</span>
                      </span>
                    )}
                  </span>
                </span>
              </Link>
            </li>
          )
        })}
      </ul>
    </nav>
  )
}
