import type { UseFormReturn } from 'react-hook-form'
import { useTranslation } from 'react-i18next'
import type { DeliveryRegion } from '../../types'
import { Combobox } from '../ui/combobox'
import { Field } from '../ui/field'
import { Input, Textarea } from '../ui/input'

export interface DeliveryValues {
  recipient_name: string
  phone: string
  region: string
  district: string
  area: string
  address: string
  note: string
}

const asOptions = (places: { name: string }[]) => places.map(({ name }) => ({ value: name, label: name }))

/** Who receives the order and where. Each place chosen narrows the next list. */
export function DeliveryFields({ form, regions }: { form: UseFormReturn<DeliveryValues>; regions: DeliveryRegion[] }) {
  const { t } = useTranslation()
  const {
    register,
    setValue,
    trigger,
    watch,
    formState: { errors },
  } = form
  const [region, district, area] = watch(['region', 'district', 'area'])
  const districts = regions.find(({ name }) => name === region)?.districts ?? []
  const areas = districts.find(({ name }) => name === district)?.areas ?? []
  const list = { emptyMessage: t('medicines.checkout.noPlace'), clearLabel: t('medicines.checkout.clearPlace') }

  function chooseRegion(name: string) {
    const next = regions.find((each) => each.name === name)?.districts ?? []
    setValue('region', name, { shouldValidate: true })
    // Dhaka City has only one, so it is chosen already
    setValue('district', next.length === 1 ? next[0].name : '', { shouldValidate: next.length === 1 })
    setValue('area', '')
  }

  function chooseDistrict(name: string) {
    setValue('district', name, { shouldValidate: true })
    setValue('area', '')
  }

  return (
    <>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label={t('medicines.checkout.name')} error={errors.recipient_name?.message}>
          {(field) => <Input {...field} autoComplete="name" {...register('recipient_name')} />}
        </Field>
        <Field label={t('medicines.checkout.phone')} error={errors.phone?.message}>
          {(field) => (
            <Input {...field} type="tel" inputMode="tel" autoComplete="tel" placeholder="01712345678" {...register('phone')} />
          )}
        </Field>
      </div>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-1">
        <Field label={t('medicines.checkout.region')} error={errors.region?.message}>
          {(field) => (
            <Combobox
              {...field}
              {...list}
              value={region}
              onValueChange={chooseRegion}
              onBlur={() => void trigger('region')}
              options={asOptions(regions)}
            />
          )}
        </Field>
        <Field label={t('medicines.checkout.district')} error={errors.district?.message}>
          {(field) => (
            <Combobox
              {...field}
              {...list}
              emptyMessage={region ? list.emptyMessage : t('medicines.checkout.regionFirst')}
              value={district}
              onValueChange={chooseDistrict}
              onBlur={() => void trigger('district')}
              options={asOptions(districts)}
            />
          )}
        </Field>
      </div>
      <Field label={t('medicines.checkout.area')} optional={t('common.optional')}>
        {(field) =>
          areas.length ? (
            <Combobox
              {...field}
              {...list}
              value={area}
              onValueChange={(name) => setValue('area', name)}
              options={areas.map((name) => ({ value: name, label: name }))}
            />
          ) : (
            <Input {...field} maxLength={100} {...register('area')} />
          )
        }
      </Field>
      <Field label={t('medicines.checkout.address')} hint={t('medicines.checkout.addressHint')} error={errors.address?.message}>
        {(field) => <Textarea {...field} autoComplete="street-address" maxLength={300} {...register('address')} />}
      </Field>
      <Field label={t('medicines.checkout.note')} optional={t('common.optional')} error={errors.note?.message}>
        {(field) => <Textarea {...field} maxLength={300} placeholder={t('medicines.checkout.noteHint')} {...register('note')} />}
      </Field>
    </>
  )
}
