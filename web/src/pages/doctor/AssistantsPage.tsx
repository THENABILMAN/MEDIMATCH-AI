import { useState, type FormEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { useInviteAssistant, useMyAssistants, useRemoveAssistant } from '../../api/hooks'
import { AppointmentPanel, AppointmentsSkeleton } from '../../components/domain/appointment-list'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatShortDate } from '../../lib/format'
import type { AssistantRow } from '../../types'

/** The doctor adds assistants by Gmail. They run the chamber day and answer patients, and never see records. */
export default function AssistantsPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const assistants = useMyAssistants()
  const invite = useInviteAssistant()
  const remove = useRemoveAssistant()
  const [email, setEmail] = useState('')
  const [error, setError] = useState<string | undefined>()
  const [removing, setRemoving] = useState<AssistantRow | null>(null)

  async function submit(event: FormEvent) {
    event.preventDefault()
    const value = email.trim().toLowerCase()
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)) {
      setError(t('assistants.badEmail'))
      return
    }
    setError(undefined)
    try {
      const rows = await invite.mutateAsync(value)
      const added = rows.find((row) => row.email === value)
      toast(t(added?.status === 'active' ? 'assistants.linked' : 'assistants.invited', { email: value }))
      setEmail('')
    } catch (failure) {
      setError(errorMessage(failure, t))
    }
  }

  async function confirmRemove() {
    if (!removing) return
    try {
      await remove.mutateAsync(removing.id)
      toast(t('assistants.removed'))
      setRemoving(null)
    } catch (failure) {
      toast(errorMessage(failure, t), 'error')
    }
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('assistants.title')} description={t('assistants.lead')} />

      <form
        onSubmit={(event) => void submit(event)}
        className="mb-8 grid gap-3 rounded-xl border border-border bg-surface p-4 md:grid-cols-[minmax(0,1fr)_auto] md:items-start"
        noValidate
      >
        <Field label={t('assistants.emailLabel')} hint={t('assistants.emailHint')} error={error}>
          {(control) => (
            <Input
              {...control}
              type="email"
              autoComplete="off"
              placeholder="name@gmail.com"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
            />
          )}
        </Field>
        <Button type="submit" loading={invite.isPending} className="md:mt-6">
          {t('assistants.add')}
        </Button>
      </form>

      {assistants.isPending ? (
        <AppointmentsSkeleton />
      ) : assistants.isError ? (
        <ErrorState error={assistants.error} onRetry={() => void assistants.refetch()} />
      ) : assistants.data.length === 0 ? (
        <EmptyState illustration="calendar" title={t('assistants.emptyTitle')} description={t('assistants.emptyBody')} />
      ) : (
        <AppointmentPanel>
          {assistants.data.map((row) => (
            <li key={row.id} className="flex flex-wrap items-center gap-3 border-b border-border p-4 last:border-b-0">
              <div className="min-w-0 flex-1">
                <p className="body-1 truncate">{row.full_name ?? row.email}</p>
                {row.full_name && <p className="body-6 truncate text-muted">{row.email}</p>}
                <p className="body-6 text-muted">
                  {row.status === 'active' && row.joined_at
                    ? t('assistants.joinedOn', { date: formatShortDate(row.joined_at, i18n.language) })
                    : t('assistants.invitedOn', { date: formatShortDate(row.invited_at, i18n.language) })}
                </p>
              </div>
              <Badge tone={row.status === 'active' ? 'success' : 'warning'}>{t(`assistants.status.${row.status}`)}</Badge>
              <Button
                size="sm"
                variant="secondary"
                aria-label={t('assistants.removeNamed', { name: row.full_name ?? row.email })}
                onClick={() => setRemoving(row)}
              >
                {t('assistants.remove')}
              </Button>
            </li>
          ))}
        </AppointmentPanel>
      )}

      <ConfirmDialog
        open={Boolean(removing)}
        onOpenChange={(open) => !open && setRemoving(null)}
        title={t('assistants.removeTitle')}
        description={t('assistants.removeBody', { name: removing?.full_name ?? removing?.email ?? '' })}
        confirmLabel={t('assistants.remove')}
        cancelLabel={t('common.cancel')}
        loading={remove.isPending}
        onConfirm={() => void confirmRemove()}
      />
    </div>
  )
}
