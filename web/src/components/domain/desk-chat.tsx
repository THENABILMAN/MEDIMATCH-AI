import { PaperPlaneRight } from '@phosphor-icons/react'
import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { useDeskMessages, useSendDeskMessage } from '../../api/hooks'
import { cn } from '../../lib/cn'
import { errorMessage } from '../../lib/errors'
import { formatShortDate, formatTime } from '../../lib/format'
import type { DeskMessage } from '../../types'
import { Button } from '../ui/button'
import { Textarea } from '../ui/input'
import { ErrorState } from '../ui/query-state'
import { Skeleton } from '../ui/skeleton'
import { useToast } from '../ui/toast'

interface DeskChatProps {
  threadId: string
  /** Whose side of the chat this screen is on */
  side: 'patient' | 'desk'
  /** The doctor reads the chamber's chats but does not write in them */
  readOnly?: boolean
  title: string
}

function mine(message: DeskMessage, side: DeskChatProps['side']): boolean {
  if (side === 'patient') return message.sender_role === 'patient'
  return message.sender_role === 'assistant' || message.sender_role === 'doctor'
}

/** A chat between a patient and a doctor's chamber. It checks for new messages every few seconds. */
export function DeskChat({ threadId, side, readOnly, title }: DeskChatProps) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const messages = useDeskMessages(threadId)
  const send = useSendDeskMessage(threadId)
  const [draft, setDraft] = useState('')
  const end = useRef<HTMLDivElement>(null)
  const count = messages.data?.length ?? 0

  useEffect(() => {
    end.current?.scrollIntoView?.({ block: 'end' })
  }, [count])

  async function submit(event: FormEvent) {
    event.preventDefault()
    const body = draft.trim()
    if (!body) return
    try {
      await send.mutateAsync(body)
      setDraft('')
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <section aria-label={title} className="flex min-h-0 flex-1 flex-col rounded-2xl border border-border bg-surface">
      <h2 className="heading-6 border-b border-border p-4">{title}</h2>
      <div className="flex max-h-[60dvh] min-h-64 flex-1 flex-col gap-3 overflow-y-auto p-4" aria-live="polite">
        {messages.isPending ? (
          <div role="status" className="flex flex-col gap-3">
            <span className="sr-only">{t('common.loading')}</span>
            <Skeleton className="h-10 w-2/3" />
            <Skeleton className="ml-auto h-10 w-1/2" />
          </div>
        ) : messages.isError ? (
          <ErrorState error={messages.error} onRetry={() => void messages.refetch()} />
        ) : count === 0 ? (
          <p className="body-6 m-auto max-w-[40ch] text-center text-muted">
            {t(side === 'patient' ? 'desk.emptyPatient' : 'desk.emptyDesk')}
          </p>
        ) : (
          messages.data?.map((message) =>
            message.sender_role === 'notice' ? (
              <p key={message.id} className="body-6 mx-auto max-w-[56ch] rounded-lg bg-canvas px-3 py-2 text-center text-muted">
                {message.body}
                <span className="caption-4 mt-1 block">{formatTime(message.created_at, i18n.language)}</span>
              </p>
            ) : (
              <div
                key={message.id}
                className={cn(
                  'max-w-[80%] rounded-xl px-3 py-2',
                  mine(message, side) ? 'ml-auto bg-primary text-white' : 'bg-canvas text-ink'
                )}
              >
                <p className="caption-4 opacity-80">
                  {message.sender_name ?? t(`desk.sender.${message.sender_role}`)}
                  {' · '}
                  {formatShortDate(message.created_at, i18n.language)} {formatTime(message.created_at, i18n.language)}
                </p>
                <p className="body-3 whitespace-pre-wrap break-words">{message.body}</p>
              </div>
            )
          )
        )}
        <div ref={end} />
      </div>
      {readOnly ? (
        <p className="body-6 border-t border-border p-4 text-muted">{t('desk.readOnly')}</p>
      ) : (
        <form onSubmit={(event) => void submit(event)} className="flex items-end gap-2 border-t border-border p-3">
          <Textarea
            aria-label={t('desk.messageLabel')}
            placeholder={t('desk.placeholder')}
            value={draft}
            maxLength={2000}
            rows={2}
            className="min-h-12 flex-1 resize-none"
            onChange={(event) => setDraft(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && !event.shiftKey) {
                event.preventDefault()
                void submit(event)
              }
            }}
          />
          <Button type="submit" loading={send.isPending} disabled={!draft.trim()}>
            <PaperPlaneRight aria-hidden className="size-4" />
            {t('desk.send')}
          </Button>
        </form>
      )}
    </section>
  )
}
