import type { TFunction } from 'i18next'
import type { MedicalRecord } from '../../types'

/** "1 tablet · 1+0+1 · 7 days": the parts of a medicine line the doctor filled in. */
export function medicineLine(medicine: { dose: string; frequency: string; duration: string }): string {
  return [medicine.dose, medicine.frequency, medicine.duration].filter((part) => part.trim()).join(' · ')
}

/** "2 medicines · 1 test · Advice" */
export function recordSummary(record: MedicalRecord, t: TFunction): string {
  const parts: string[] = []
  if (record.medicines.length) parts.push(t('records.medicineCount', { count: record.medicines.length }))
  if (record.tests.length) parts.push(t('records.testCount', { count: record.tests.length }))
  if (record.advice || record.diagnosis) parts.push(t('records.hasFeedback'))
  return parts.join(' · ')
}
