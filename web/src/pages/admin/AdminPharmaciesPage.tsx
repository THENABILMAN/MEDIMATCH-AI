import { useState, type FormEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { useAdminPharmacies, useInvitePharmacyStaff, useRemovePharmacyStaff } from '../../api/pharmacy-hooks'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Input } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatNumber } from '../../lib/format'
import type { AdminPharmacy, AssistantRow } from '../../types'

function PharmacyCard({ pharmacy, onRemove }: { pharmacy: AdminPharmacy; onRemove: (staff: AssistantRow) => void }) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const invite = useInvitePharmacyStaff()
  const [email, setEmail] = useState('')
  const [error, setError] = useState<string | undefined>()

  async function submit(event: FormEvent) {
    event.preventDefault()
    const value = email.trim().toLowerCase()
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)) return setError(t('assistants.badEmail'))
    setError(undefined)
    try {
      await invite.mutateAsync({ pharmacyId: pharmacy.id, email: value })
      toast(t('adminPharmacies.invited', { email: value }))
      setEmail('')
    } catch (failure) {
      setError(errorMessage(failure, t))
    }
  }

  return (
    <section className="flex flex-col gap-4 rounded-2xl border border-border bg-surface p-4 md:p-6">
      <div className="flex flex-wrap items-center gap-2">
        <h2 className="heading-5">{pharmacy.name}</h2>
        <Badge tone={pharmacy.is_open ? 'success' : 'neutral'}>
          {t(pharmacy.is_open ? 'adminPharmacies.open' : 'adminPharmacies.closed')}
        </Badge>
        <span className="body-6 text-muted">
          {t('adminPharmacies.medicineCount', { number: formatNumber(pharmacy.medicine_count, i18n.language) })}
        </span>
      </div>
      {pharmacy.staff.length === 0 ? (
        <p className="body-3 text-muted">{t('adminPharmacies.noStaff')}</p>
      ) : (
        <ul>
          {pharmacy.staff.map((staff) => (
            <li key={staff.id} className="flex flex-wrap items-center gap-3 border-b border-border py-3">
              <div className="min-w-0 flex-1">
                <p className="truncate body-1">{staff.full_name ?? staff.email}</p>
                {staff.full_name && <p className="truncate body-6 text-muted">{staff.email}</p>}
              </div>
              <Badge tone={staff.status === 'active' ? 'success' : 'warning'}>{t(`assistants.status.${staff.status}`)}</Badge>
              <Button
                size="sm"
                variant="secondary"
                aria-label={t('adminPharmacies.removeNamed', { name: staff.full_name ?? staff.email })}
                onClick={() => onRemove(staff)}
              >
                {t('adminPharmacies.remove')}
              </Button>
            </li>
          ))}
        </ul>
      )}
      <form noValidate onSubmit={(event) => void submit(event)} className="grid gap-3 md:grid-cols-[minmax(0,1fr)_auto] md:items-start">
        <Field label={t('adminPharmacies.staffEmail')} hint={t('adminPharmacies.staffHint')} error={error}>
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
          {t('adminPharmacies.add')}
        </Button>
      </form>
    </section>
  )
}

/** Admins decide which Gmail runs each pharmacy. */
export default function AdminPharmaciesPage() {
  const { t } = useTranslation()
  const { toast } = useToast()
  const pharmacies = useAdminPharmacies()
  const remove = useRemovePharmacyStaff()
  const [removing, setRemoving] = useState<AssistantRow | null>(null)

  async function confirmRemove() {
    if (!removing) return
    try {
      await remove.mutateAsync(removing.id)
      toast(t('adminPharmacies.removed'))
      setRemoving(null)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('adminPharmacies.title')} description={t('adminPharmacies.lead')} />
      {pharmacies.isPending ? (
        <Skeleton className="h-64" />
      ) : pharmacies.isError ? (
        <ErrorState error={pharmacies.error} onRetry={() => void pharmacies.refetch()} />
      ) : pharmacies.data.length === 0 ? (
        <EmptyState title={t('adminPharmacies.emptyTitle')} description={t('adminPharmacies.emptyBody')} />
      ) : (
        <div className="flex flex-col gap-4">
          {pharmacies.data.map((pharmacy) => (
            <PharmacyCard key={pharmacy.id} pharmacy={pharmacy} onRemove={setRemoving} />
          ))}
        </div>
      )}
      <ConfirmDialog
        open={Boolean(removing)}
        onOpenChange={(open) => !open && setRemoving(null)}
        title={t('adminPharmacies.removeTitle')}
        description={t('adminPharmacies.removeBody', { name: removing?.full_name ?? removing?.email ?? '' })}
        confirmLabel={t('adminPharmacies.remove')}
        cancelLabel={t('common.cancel')}
        loading={remove.isPending}
        onConfirm={() => void confirmRemove()}
      />
    </div>
  )
}
