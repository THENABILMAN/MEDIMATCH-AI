import { useTranslation } from 'react-i18next'
import { useDeskInbox } from '../../api/hooks'
import { AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { DoctorPicker, useChamberDoctor } from '../../components/domain/chamber-picker'
import { DeskChat } from '../../components/domain/desk-chat'
import { ThreadList } from '../../components/domain/thread-list'
import { PageHeader } from '../../components/layout/page-header'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { useAuth } from '../../contexts/AuthContext'
import { useUrlState } from '../../lib/url-state'

/** The chamber's chats with patients. The assistant answers; the doctor reads. */
export default function InboxPage() {
  const { t } = useTranslation()
  const { role } = useAuth()
  const { params } = useUrlState()
  const choice = useChamberDoctor()
  const inbox = useDeskInbox(choice.doctorId)
  const readOnly = role === 'doctor'
  const threads = inbox.data ?? []
  const selected = threads.find((thread) => thread.id === params.get('thread')) ?? threads[0]
  const base = readOnly ? '/doctor/messages' : '/assistant/messages'

  function linkTo(threadId: string) {
    const search = new URLSearchParams(params)
    search.set('thread', threadId)
    return `${base}?${search.toString()}`
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader
        title={t('desk.inboxTitle')}
        description={t(readOnly ? 'desk.inboxLeadDoctor' : 'desk.inboxLead')}
        actions={<DoctorPicker choice={choice} />}
      />
      {!choice.doctorId && !choice.isPending ? (
        <EmptyState illustration="calendar" title={t('desk.noDoctorsTitle')} description={t('desk.noDoctorsBody')} />
      ) : inbox.isPending ? (
        <AppointmentsSkeleton />
      ) : inbox.isError ? (
        <ErrorState error={inbox.error} onRetry={() => void inbox.refetch()} />
      ) : threads.length === 0 ? (
        <EmptyState illustration="search" title={t('desk.noChatsTitle')} description={t('desk.noChatsDesk')} />
      ) : (
        <div className="grid gap-4 md:grid-cols-[320px_minmax(0,1fr)] md:items-start">
          <ThreadList
            threads={threads}
            selected={selected?.id}
            show="patient"
            label={t('desk.chats')}
            linkTo={(thread) => linkTo(thread.id)}
          />
          {selected && (
            <DeskChat
              key={selected.id}
              threadId={selected.id}
              side="desk"
              readOnly={readOnly}
              title={t('desk.chatWith', { name: selected.patient_name })}
            />
          )}
        </div>
      )}
    </div>
  )
}
