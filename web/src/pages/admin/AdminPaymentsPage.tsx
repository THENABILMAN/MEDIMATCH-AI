import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { useAdminPayments, usePaymentDecision, type PaymentDecision } from '../../api/hooks'
import { PaymentLine } from '../../components/domain/payment-status'
import { PageHeader } from '../../components/layout/page-header'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Input, Textarea } from '../../components/ui/input'
import { Pagination } from '../../components/ui/pagination'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '../../components/ui/table'
import { Tabs } from '../../components/ui/tabs'
import { useToast } from '../../components/ui/toast'
import { PAGE_SIZE } from '../../lib/constants'
import { errorMessage } from '../../lib/errors'
import { formatCurrency, formatDateTime } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'
import type { AdminPayment, AdminPaymentView } from '../../types'

const VIEWS: AdminPaymentView[] = ['pending', 'refunds', 'all']

type Action = { payment: AdminPayment; kind: 'verify' | 'reject' | 'refund' }

/** Admins compare each transaction ID with the money received, and record refunds they send. */
export default function AdminPaymentsPage() {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const { params, set } = useUrlState()
  const view = (VIEWS as string[]).includes(params.get('view') ?? '') ? (params.get('view') as AdminPaymentView) : 'pending'
  const page = Math.max(1, Number(params.get('page')) || 1)
  const payments = useAdminPayments({ view, limit: PAGE_SIZE, offset: (page - 1) * PAGE_SIZE })
  const decide = usePaymentDecision()
  const [action, setAction] = useState<Action | null>(null)
  const [note, setNote] = useState('')
  const [refundId, setRefundId] = useState('')

  const money = (amount: number) => formatCurrency(amount, i18n.language)

  function open(payment: AdminPayment, kind: Action['kind']) {
    setNote('')
    setRefundId('')
    setAction({ payment, kind })
  }

  async function confirm() {
    if (!action) return
    const { payment, kind } = action
    const decision: PaymentDecision =
      kind === 'verify'
        ? { id: payment.id, action: 'verify', note }
        : kind === 'reject'
          ? { id: payment.id, action: 'reject', note }
          : { id: payment.id, action: 'refund', transactionId: refundId }
    try {
      await decide.mutateAsync(decision)
      toast(t(`adminPayments.done.${kind}`))
      setAction(null)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  const canConfirm =
    action?.kind === 'reject'
      ? note.trim().length >= 3
      : action?.kind === 'refund'
        ? /^[A-Za-z0-9]{6,20}$/.test(refundId.trim())
        : true

  return (
    <div className="page-gutter py-4 md:py-6">
      <PageHeader title={t('adminPayments.title')} description={t('adminPayments.lead')} />
      <Tabs
        value={view}
        onValueChange={(next) => set({ view: next === 'pending' ? undefined : next, page: undefined })}
        tabs={VIEWS.map((item) => ({ value: item, label: t(`adminPayments.view.${item}`) }))}
      >
        {payments.isPending ? (
          <Skeleton className="h-96" />
        ) : payments.isError ? (
          <ErrorState error={payments.error} onRetry={() => void payments.refetch()} />
        ) : payments.data.items.length === 0 ? (
          <EmptyState title={t(`adminPayments.empty.${view}.title`)} description={t(`adminPayments.empty.${view}.body`)} />
        ) : (
          <>
            <Table caption={t('adminPayments.title')}>
              <TableHead>
                <tr>
                  <TableHeader>{t('adminPayments.sent')}</TableHeader>
                  <TableHeader>{t('adminPayments.payer')}</TableHeader>
                  <TableHeader>{t('adminPayments.for')}</TableHeader>
                  <TableHeader>{t('adminPayments.amount')}</TableHeader>
                  <TableHeader>{t('adminPayments.transaction')}</TableHeader>
                  <TableHeader>{t('adminPayments.state')}</TableHeader>
                  <TableHeader>
                    <span className="sr-only">{t('adminPayments.actions')}</span>
                  </TableHeader>
                </tr>
              </TableHead>
              <TableBody>
                {payments.data.items.map((payment) => (
                  <TableRow key={payment.id}>
                    <TableCell className="whitespace-nowrap">{formatDateTime(payment.created_at, i18n.language)}</TableCell>
                    <TableCell>
                      <span className="block">{payment.payer_name ?? t('appointments.unknownPatient')}</span>
                      <span className="body-6 text-muted">{payment.payer_phone ?? ''}</span>
                    </TableCell>
                    <TableCell>
                      {payment.purpose === 'appointment_deposit' ? (
                        <>
                          <span className="block">{t('adminPayments.deposit', { doctor: payment.doctor_name ?? '' })}</span>
                          {payment.appointment_start && (
                            <span className="body-6 text-muted">{formatDateTime(payment.appointment_start, i18n.language)}</span>
                          )}
                        </>
                      ) : (
                        t('adminPayments.dues', { doctor: payment.doctor_name ?? '' })
                      )}
                    </TableCell>
                    <TableCell className="tabular">{money(payment.amount_bdt)}</TableCell>
                    <TableCell>
                      <span className="block tabular" translate="no">
                        {payment.transaction_id}
                      </span>
                      <span className="body-6 text-muted">
                        {t(`payment.method.${payment.method}`)} · {payment.sender_number}
                      </span>
                    </TableCell>
                    <TableCell className="min-w-56">
                      <PaymentLine payment={payment} />
                    </TableCell>
                    <TableCell>
                      <div className="flex flex-wrap gap-2">
                        {payment.status === 'pending' && (
                          <>
                            <Button size="sm" onClick={() => open(payment, 'verify')}>
                              {t('adminPayments.verify')}
                            </Button>
                            <Button size="sm" variant="secondary" onClick={() => open(payment, 'reject')}>
                              {t('adminPayments.reject')}
                            </Button>
                          </>
                        )}
                        {payment.refund_bdt && !payment.refunded_at && (
                          <Button size="sm" onClick={() => open(payment, 'refund')}>
                            {t('adminPayments.recordRefund')}
                          </Button>
                        )}
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
            <Pagination
              page={page}
              pageCount={Math.max(1, Math.ceil(payments.data.total / PAGE_SIZE))}
              total={payments.data.total}
              onPageChange={(next) => set({ page: next === 1 ? undefined : String(next) })}
            />
          </>
        )}
      </Tabs>

      <ConfirmDialog
        open={action !== null}
        onOpenChange={(isOpen) => !isOpen && setAction(null)}
        title={action ? t(`adminPayments.confirm.${action.kind}.title`) : ''}
        description={
          action
            ? t(`adminPayments.confirm.${action.kind}.body`, {
                amount: money(action.kind === 'refund' ? (action.payment.refund_bdt ?? 0) : action.payment.amount_bdt),
                id: action.payment.transaction_id,
                method: t(`payment.method.${action.payment.method}`),
                number: action.payment.sender_number,
              })
            : ''
        }
        confirmLabel={action ? t(`adminPayments.${action.kind === 'refund' ? 'recordRefund' : action.kind}`) : ''}
        cancelLabel={t('common.cancel')}
        destructive={action?.kind === 'reject'}
        loading={decide.isPending}
        onConfirm={() => canConfirm && void confirm()}
      >
        {action?.kind === 'reject' && (
          <Field label={t('adminPayments.reason')} hint={t('adminPayments.reasonHint')}>
            {(field) => <Textarea {...field} value={note} maxLength={500} onChange={(event) => setNote(event.target.value)} />}
          </Field>
        )}
        {action?.kind === 'verify' && (
          <Field label={t('adminPayments.note')} optional={t('common.optional')}>
            {(field) => <Input {...field} value={note} maxLength={500} onChange={(event) => setNote(event.target.value)} />}
          </Field>
        )}
        {action?.kind === 'refund' && (
          <Field label={t('adminPayments.refundId')} hint={t('adminPayments.refundIdHint')}>
            {(field) => (
              <Input
                {...field}
                value={refundId}
                className="uppercase tabular"
                onChange={(event) => setRefundId(event.target.value)}
              />
            )}
          </Field>
        )}
      </ConfirmDialog>
    </div>
  )
}
