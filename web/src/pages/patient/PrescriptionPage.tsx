import { ArrowLeft } from '@phosphor-icons/react'
import { RadioGroup as RadioPrimitive } from 'radix-ui'
import { useId, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useAddToCart, useCart, usePrescription, useRecordMedicines } from '../../api/pharmacy-hooks'
import { medicineTitle } from '../../components/domain/medicine-facts'
import { MedicineLabel, MedicineSearch, PrescriptionPhoto, QuantityPicker } from '../../components/domain/medicine-parts'
import { PageHeader } from '../../components/layout/page-header'
import { Badge } from '../../components/ui/badge'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { ApiError } from '../../api/client'
import { cn } from '../../lib/cn'
import { errorMessage } from '../../lib/errors'
import type { PharmacyMedicine, ReadLine } from '../../types'

const LEAVE_OUT = 'leave-out'
const TONES = { sure: 'success', check: 'warning', none: 'neutral' } as const

interface Choice {
  /** A product, LEAVE_OUT, or null while the patient has not decided */
  medicineId: string | null
  quantity: number
}

/** Only an exact match that is in stock is chosen for the patient. Everything else is theirs to pick. */
function firstChoice(line: ReadLine): Choice {
  const best = line.options[0]
  return {
    medicineId: line.match === 'none' ? LEAVE_OUT : line.match === 'sure' && best.in_stock ? best.id : null,
    quantity: line.quantity ?? 1,
  }
}

function ReadLineCard({ line, choice, onChange }: { line: ReadLine; choice: Choice; onChange: (choice: Choice) => void }) {
  const { t } = useTranslation()
  const id = useId()
  const title = [line.form, line.name, line.strength].filter(Boolean).join(' ')
  const taking = choice.medicineId && choice.medicineId !== LEAVE_OUT

  return (
    <li className="rounded-2xl border border-border bg-surface p-4">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <h3 id={id} className="heading-6">
            {title}
          </h3>
          <p className="body-6 text-muted">{[line.dose, line.duration].filter(Boolean).join(' · ')}</p>
        </div>
        <Badge tone={TONES[line.match]}>{t(`medicines.check.match.${line.match}`)}</Badge>
      </div>

      {line.match === 'check' && <p className="mt-2 body-6">{t(line.suggestion ? 'medicines.check.suggestedHint' : 'medicines.check.checkHint')}</p>}
      {line.match === 'none' ? (
        <p className="mt-2 body-6">{t('medicines.check.noneHint', { pharmacy: 'Lazz Pharma' })}</p>
      ) : (
        <RadioPrimitive.Root
          aria-labelledby={id}
          value={choice.medicineId ?? ''}
          onValueChange={(medicineId) => onChange({ ...choice, medicineId })}
          className="mt-3 flex flex-col gap-2"
        >
          {[...line.options, null].map((option, index) => {
            const value = option?.id ?? LEAVE_OUT
            const suggestion = index === 0 ? line.suggestion : null
            return (
              <label
                key={value}
                className={cn(
                  'flex cursor-pointer items-start gap-3 rounded-xl border border-border p-3 transition-colors hover:bg-canvas has-data-[state=checked]:border-primary has-disabled:cursor-not-allowed',
                  suggestion && 'bg-primary-tint'
                )}
              >
                <RadioPrimitive.Item
                  value={value}
                  disabled={option ? !option.in_stock : false}
                  className="mt-0.5 flex size-5 shrink-0 items-center justify-center rounded-full border border-control bg-surface transition-colors hover:border-ink disabled:opacity-50 data-[state=checked]:border-primary"
                >
                  <RadioPrimitive.Indicator className="size-2.5 rounded-full bg-primary" />
                </RadioPrimitive.Item>
                {option ? (
                  <div className="flex min-w-0 flex-1 flex-col gap-2 sm:flex-row sm:justify-between">
                    <MedicineLabel medicine={option} />
                    {suggestion && (
                      <div className="flex shrink-0 flex-col items-start gap-1 sm:max-w-48 sm:items-end sm:text-right">
                        <Badge tone={suggestion === 'closest' ? 'warning' : 'success'}>
                          {t(`medicines.check.suggestion.${suggestion}`)}
                        </Badge>
                        <p className="body-6">{t(`medicines.check.suggestionWhy.${suggestion}`)}</p>
                      </div>
                    )}
                  </div>
                ) : (
                  <span className="body-3">{t('medicines.check.leaveOut')}</span>
                )}
              </label>
            )
          })}
        </RadioPrimitive.Root>
      )}

      {taking && (
        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <div>
            <p className="body-5">{t('medicines.check.quantity')}</p>
            <p className="body-6 text-muted">
              {line.quantity ? t('medicines.check.quantityHint') : t('medicines.check.quantityUnclear')}
            </p>
          </div>
          <QuantityPicker name={title} value={choice.quantity} onChange={(quantity) => onChange({ ...choice, quantity })} />
        </div>
      )}
    </li>
  )
}

interface CheckProps {
  lines: ReadLine[]
  prescriptionId?: string
  recordId?: string
}

function CheckLines({ lines, prescriptionId, recordId }: CheckProps) {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const { toast } = useToast()
  const add = useAddToCart()
  const cart = useCart()
  const [choices, setChoices] = useState(() => lines.map(firstChoice))
  const source = { prescription_id: prescriptionId, record_id: recordId }

  const undecided = choices.filter((choice) => choice.medicineId === null).length
  const taking = choices.filter((choice) => choice.medicineId && choice.medicineId !== LEAVE_OUT)

  async function addAll() {
    // Two lines can be the same product, such as one for the morning and one for the night
    const totals = new Map<string, number>()
    for (const { medicineId, quantity } of taking) {
      if (medicineId) totals.set(medicineId, Math.min(500, (totals.get(medicineId) ?? 0) + quantity))
    }
    try {
      await add.mutateAsync([...totals].map(([medicine_id, quantity]) => ({ medicine_id, quantity, ...source })))
      navigate('/medicines/cart')
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  async function addFound(medicine: PharmacyMedicine) {
    try {
      await add.mutateAsync([{ medicine_id: medicine.id, quantity: 1, ...source }])
      toast(t('medicines.added', { name: medicineTitle(medicine) }))
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="flex flex-col gap-4">
      {lines.length > 0 && (
        <ul className="flex flex-col gap-4">
          {lines.map((line, index) => (
            <ReadLineCard
              key={index}
              line={line}
              choice={choices[index]}
              onChange={(choice) => setChoices((all) => all.map((old, at) => (at === index ? choice : old)))}
            />
          ))}
        </ul>
      )}
      <section className="rounded-2xl border border-border bg-surface p-4">
        <h2 className="heading-6">{t('medicines.check.missing')}</h2>
        <p className="mb-3 body-6 text-muted">{t('medicines.check.missingBody')}</p>
        <MedicineSearch onAdd={(medicine) => void addFound(medicine)} adding={add.isPending} />
      </section>
      <div className="sticky bottom-0 flex flex-col gap-2 rounded-2xl border border-border bg-surface p-4">
        {undecided > 0 && (
          <p role="status" className="body-6">
            {t('medicines.check.undecided', { count: undecided })}
          </p>
        )}
        {taking.length === 0 && (cart.data?.items.length ?? 0) > 0 ? (
          <Button asChild size="lg">
            <Link to="/medicines/cart">{t('medicines.check.goToCart')}</Link>
          </Button>
        ) : (
          <Button size="lg" loading={add.isPending} disabled={undecided > 0 || taking.length === 0} onClick={() => void addAll()}>
            {taking.length ? t('medicines.check.add', { count: taking.length }) : t('medicines.check.nothing')}
          </Button>
        )}
      </div>
    </div>
  )
}

/** The patient compares what was read with their prescription, then chooses what joins the cart. */
export default function PrescriptionPage() {
  const { t } = useTranslation()
  const { prescriptionId, recordId } = useParams()
  const prescription = usePrescription(prescriptionId)
  const record = useRecordMedicines(recordId)
  const query = prescriptionId ? prescription : record
  const lines = prescriptionId ? prescription.data?.lines : record.data

  let body
  if (query.isPending) {
    body = <Skeleton className="h-96" />
  } else if (query.isError || !lines) {
    body =
      query.error instanceof ApiError && query.error.status === 404 ? (
        <EmptyState title={t('medicines.check.notFoundTitle')} description={t('medicines.check.notFoundBody')} />
      ) : (
        <ErrorState error={query.error} onRetry={() => void query.refetch()} />
      )
  } else if (prescriptionId) {
    body = (
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <section className="flex flex-col gap-3 lg:sticky lg:top-20 lg:self-start">
          <h2 className="heading-6">{t('medicines.check.photo')}</h2>
          <PrescriptionPhoto
            id={prescriptionId}
            alt={t('medicines.check.photoAlt')}
            openLabel={t('medicines.check.photoOpen')}
            failed={t('pharmacy.photoFailed')}
          />
        </section>
        <div className="flex flex-col gap-4">
          {lines.length === 0 && (
            <Banner tone="warning" title={t('medicines.check.unreadTitle')}>
              {t('medicines.check.unreadBody')}
            </Banner>
          )}
          <CheckLines lines={lines} prescriptionId={prescriptionId} />
        </div>
      </div>
    )
  } else {
    body = (
      <div className="max-w-3xl">
        <CheckLines lines={lines} recordId={recordId} />
      </div>
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <Button asChild variant="ghost" size="sm" className="mb-4">
        <Link to={recordId ? `/records/${recordId}` : '/medicines'}>
          <ArrowLeft aria-hidden className="size-4" />
          {t('common.back')}
        </Link>
      </Button>
      <PageHeader
        title={t(recordId ? 'medicines.check.recordTitle' : 'medicines.check.title')}
        description={t(recordId ? 'medicines.check.recordLead' : 'medicines.check.lead')}
      />
      {body}
    </div>
  )
}
