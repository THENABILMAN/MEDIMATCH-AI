import { ArrowSquareOut, Minus, Plus } from '@phosphor-icons/react'
import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { useMedicineSearch, usePrescriptionPhoto } from '../../api/pharmacy-hooks'
import { formatPrice } from '../../lib/format'
import type { PharmacyMedicine } from '../../types'
import { Badge } from '../ui/badge'
import { Button } from '../ui/button'
import { Field } from '../ui/field'
import { IconButton } from '../ui/icon-button'
import { Input } from '../ui/input'
import { Skeleton } from '../ui/skeleton'
import { medicineDetail, medicineTitle } from './medicine-facts'

const MAX_QUANTITY = 500

interface QuantityPickerProps {
  name: string
  value: number
  onChange: (value: number) => void
  disabled?: boolean
}

/** Buttons for small changes and a box for a whole course. Typing is saved on leaving the box. */
export function QuantityPicker({ name, value, onChange, disabled }: QuantityPickerProps) {
  const { t } = useTranslation()
  // What is being typed. Null shows the saved value
  const [draft, setDraft] = useState<string | null>(null)
  const text = draft ?? String(value)

  function commit(next: number) {
    const safe = Math.min(MAX_QUANTITY, Math.max(1, Math.round(next) || value))
    setDraft(null)
    if (safe !== value) onChange(safe)
  }

  return (
    <div className="flex items-center gap-1">
      <IconButton
        variant="outline"
        label={t('medicines.fewer', { name })}
        disabled={disabled || value <= 1}
        onClick={() => commit(value - 1)}
      >
        <Minus aria-hidden className="size-4" />
      </IconButton>
      <Input
        type="text"
        inputMode="numeric"
        aria-label={t('medicines.quantityOf', { name })}
        className="w-16 text-center tabular"
        value={text}
        disabled={disabled}
        onChange={(event) => setDraft(event.target.value.replace(/\D/g, '').slice(0, 3))}
        onBlur={() => commit(Number(text))}
        onKeyDown={(event) => {
          if (event.key === 'Enter') {
            event.preventDefault()
            commit(Number(text))
          }
        }}
      />
      <IconButton
        variant="outline"
        label={t('medicines.more', { name })}
        disabled={disabled || value >= MAX_QUANTITY}
        onClick={() => commit(value + 1)}
      >
        <Plus aria-hidden className="size-4" />
      </IconButton>
    </div>
  )
}

/** A product's name, what is in it, and its price for one. */
export function MedicineLabel({ medicine }: { medicine: PharmacyMedicine }) {
  const { t, i18n } = useTranslation()
  return (
    <span className="min-w-0">
      <span className="flex flex-wrap items-center gap-2">
        <span className="body-1">{medicineTitle(medicine)}</span>
        {!medicine.in_stock && <Badge tone="warning">{t('medicines.check.outOfStock')}</Badge>}
      </span>
      <span className="block body-6 text-muted">{medicineDetail(medicine)}</span>
      <span className="block body-6 tabular">
        {t('medicines.check.each', { price: formatPrice(medicine.price_bdt, i18n.language) })}
      </span>
    </span>
  )
}

interface MedicineSearchProps {
  onAdd: (medicine: PharmacyMedicine) => void
  adding?: boolean
}

export function MedicineSearch({ onAdd, adding }: MedicineSearchProps) {
  const { t } = useTranslation()
  const [text, setText] = useState('')
  const [search, setSearch] = useState('')
  useEffect(() => {
    const timer = setTimeout(() => setSearch(text.trim()), 300)
    return () => clearTimeout(timer)
  }, [text])
  const results = useMedicineSearch(search)

  return (
    <div className="flex flex-col gap-3">
      <Field label={t('medicines.searchLabel')} hint={t('medicines.searchHint')}>
        {(control) => (
          <Input
            {...control}
            type="search"
            autoComplete="off"
            maxLength={100}
            value={text}
            onChange={(event) => setText(event.target.value)}
          />
        )}
      </Field>
      {search.length >= 2 &&
        (results.isPending ? (
          <Skeleton className="h-24" />
        ) : results.data?.length ? (
          <ul className="max-h-96 overflow-y-auto rounded-xl border border-border">
            {results.data.map((medicine) => (
              <li key={medicine.id} className="flex items-center justify-between gap-3 border-b border-border p-3 last:border-b-0">
                <MedicineLabel medicine={medicine} />
                <Button
                  size="sm"
                  variant="secondary"
                  disabled={!medicine.in_stock || adding}
                  aria-label={t('medicines.addNamed', { name: medicineTitle(medicine) })}
                  onClick={() => onAdd(medicine)}
                >
                  {t('medicines.add')}
                </Button>
              </li>
            ))}
          </ul>
        ) : (
          <p role="status" className="body-6 text-muted">
            {t('medicines.searchNone')}
          </p>
        ))}
    </div>
  )
}

interface PrescriptionPhotoProps {
  id: string
  alt: string
  openLabel: string
  failed: string
}

/** The photo itself, from a link that works for five minutes. */
export function PrescriptionPhoto({ id, alt, openLabel, failed }: PrescriptionPhotoProps) {
  const photo = usePrescriptionPhoto(id)
  if (photo.isPending) return <Skeleton className="h-96" />
  if (photo.isError) return <p className="body-6 text-muted">{failed}</p>
  return (
    <div className="flex flex-col gap-2">
      <img src={photo.data.url} alt={alt} className="max-h-[70dvh] w-full rounded-xl border border-border bg-canvas object-contain" />
      <a
        href={photo.data.url}
        target="_blank"
        rel="noreferrer"
        className="inline-flex items-center gap-1 self-start body-5 underline underline-offset-4"
      >
        {openLabel}
        <ArrowSquareOut aria-hidden className="size-4" />
      </a>
    </div>
  )
}
