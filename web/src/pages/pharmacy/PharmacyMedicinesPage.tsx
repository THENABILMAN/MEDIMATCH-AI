import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { usePharmacyMedicines, useSaveMedicine } from '../../api/pharmacy-hooks'
import { medicineDetail, medicineTitle } from '../../components/domain/medicine-facts'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Button } from '../../components/ui/button'
import { Switch } from '../../components/ui/choice'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { Input } from '../../components/ui/input'
import { Pagination } from '../../components/ui/pagination'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '../../components/ui/table'
import { useToast } from '../../components/ui/toast'
import { PAGE_SIZE } from '../../lib/constants'
import { errorMessage } from '../../lib/errors'
import { formatPrice } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'
import type { PharmacyMedicine } from '../../types'

function EditDialog({ medicine, onClose }: { medicine: PharmacyMedicine; onClose: () => void }) {
  const { t } = useTranslation()
  const { toast } = useToast()
  const save = useSaveMedicine()
  const [price, setPrice] = useState(String(medicine.price_bdt))
  const [inStock, setInStock] = useState(medicine.in_stock)
  const [error, setError] = useState<string | undefined>()

  async function submit() {
    const amount = Number(price)
    if (!price.trim() || !Number.isFinite(amount) || amount < 0.01) return setError(t('pharmacy.priceError'))
    try {
      await save.mutateAsync({ id: medicine.id, price_bdt: amount, in_stock: inStock })
      toast(t('pharmacy.saved'))
      onClose()
    } catch (failure) {
      setError(errorMessage(failure, t))
    }
  }

  return (
    <ConfirmDialog
      open
      onOpenChange={(open) => !open && onClose()}
      title={medicineTitle(medicine)}
      description={medicineDetail(medicine)}
      confirmLabel={t('pharmacy.save')}
      cancelLabel={t('common.cancel')}
      destructive={false}
      loading={save.isPending}
      onConfirm={() => void submit()}
    >
      <Field label={t('pharmacy.price')} error={error}>
        {(control) => (
          <Input {...control} inputMode="decimal" className="tabular" value={price} onChange={(event) => setPrice(event.target.value)} />
        )}
      </Field>
      <Switch label={t('pharmacy.inStock')} checked={inStock} onCheckedChange={setInStock} className="mt-2" />
    </ConfirmDialog>
  )
}

/** Prices and stock, exactly as patients see them. */
export default function PharmacyMedicinesPage() {
  const { t, i18n } = useTranslation()
  const { params, set } = useUrlState()
  const search = params.get('search') ?? ''
  const page = Math.max(1, Number(params.get('page')) || 1)
  const [text, setText] = useState(search)
  const [editing, setEditing] = useState<PharmacyMedicine | null>(null)
  const medicines = usePharmacyMedicines({ search: search || undefined, limit: PAGE_SIZE, offset: (page - 1) * PAGE_SIZE })

  useEffect(() => {
    if (text.trim() === search) return
    const timer = setTimeout(() => set({ search: text.trim(), page: undefined }, { replace: true }), 300)
    return () => clearTimeout(timer)
  }, [text, search, set])

  return (
    <div className="page-gutter py-6 md:py-8">
      <PageHeader title={t('pharmacy.medicinesTitle')} description={t('pharmacy.medicinesLead')} />
      <Field label={t('pharmacy.search')} className="mb-4 max-w-md">
        {(control) => <Input {...control} type="search" maxLength={100} value={text} onChange={(event) => setText(event.target.value)} />}
      </Field>
      {medicines.isPending ? (
        <Skeleton className="h-96" />
      ) : medicines.isError ? (
        <ErrorState error={medicines.error} onRetry={() => void medicines.refetch()} />
      ) : medicines.data.items.length === 0 ? (
        <EmptyState title={t('pharmacy.noMedicinesTitle')} description={t('pharmacy.noMedicinesBody')} />
      ) : (
        <div className="flex flex-col gap-4">
          <Table caption={t('pharmacy.medicinesTitle')}>
            <TableHead>
              <tr>
                <TableHeader>{t('pharmacy.name')}</TableHeader>
                <TableHeader>{t('pharmacy.price')}</TableHeader>
                <TableHeader>{t('pharmacy.stock')}</TableHeader>
                <TableHeader>
                  <span className="sr-only">{t('pharmacy.actions')}</span>
                </TableHeader>
              </tr>
            </TableHead>
            <TableBody>
              {medicines.data.items.map((medicine) => (
                <TableRow key={medicine.id}>
                  <TableCell>
                    <span className="block body-1">{medicineTitle(medicine)}</span>
                    <span className="text-muted">{medicineDetail(medicine)}</span>
                  </TableCell>
                  <TableCell className="tabular">{formatPrice(medicine.price_bdt, i18n.language)}</TableCell>
                  <TableCell>
                    <Badge tone={medicine.in_stock ? 'success' : 'warning'}>
                      {t(medicine.in_stock ? 'pharmacy.inStock' : 'pharmacy.outOfStock')}
                    </Badge>
                  </TableCell>
                  <TableCell>
                    <Button
                      size="sm"
                      variant="secondary"
                      aria-label={t('pharmacy.editNamed', { name: medicineTitle(medicine) })}
                      onClick={() => setEditing(medicine)}
                    >
                      {t('pharmacy.edit')}
                    </Button>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
          <Pagination
            page={page}
            pageCount={Math.ceil(medicines.data.total / PAGE_SIZE)}
            total={medicines.data.total}
            onPageChange={(next) => set({ page: next })}
          />
        </div>
      )}
      {editing && <EditDialog medicine={editing} onClose={() => setEditing(null)} />}
    </div>
  )
}
