import { useTranslation } from 'react-i18next'
import { Link, useParams } from 'react-router-dom'
import { useDeskThreads } from '../../api/hooks'
import { AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { DeskChat } from '../../components/domain/desk-chat'
import { ThreadList } from '../../components/domain/thread-list'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'

/** The patient's chats with the chambers of doctors they have booked. */
export default function MessagesPage() {
  const { t } = useTranslation()
  const { threadId } = useParams()
  const threads = useDeskThreads()
  const list = threads.data ?? []
  const selected = list.find((thread) => thread.id === threadId) ?? (threadId ? undefined : list[0])

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('desk.messagesTitle')} description={t('desk.messagesLead')} />
      {threads.isPending ? (
        <AppointmentsSkeleton />
      ) : threads.isError ? (
        <ErrorState error={threads.error} onRetry={() => void threads.refetch()} />
      ) : list.length === 0 ? (
        <EmptyState
          illustration="search"
          title={t('desk.noChatsTitle')}
          description={t('desk.noChatsPatient')}
          action={
            <Button asChild>
              <Link to="/appointments">{t('nav.appointments')}</Link>
            </Button>
          }
        />
      ) : (
        <div className="grid gap-4 md:grid-cols-[320px_minmax(0,1fr)] md:items-start">
          <ThreadList
            threads={list}
            selected={selected?.id}
            show="doctor"
            label={t('desk.chats')}
            linkTo={(thread) => `/messages/${thread.id}`}
          />
          {selected ? (
            <DeskChat
              key={selected.id}
              threadId={selected.id}
              side="patient"
              title={t('desk.chamberOf', { name: selected.doctor_name })}
            />
          ) : (
            <EmptyState illustration="search" title={t('desk.chatMissingTitle')} description={t('desk.chatMissingBody')} />
          )}
        </div>
      )}
    </div>
  )
}
