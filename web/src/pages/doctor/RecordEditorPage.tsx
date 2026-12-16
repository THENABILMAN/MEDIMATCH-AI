import { ArrowLeft, PaperPlaneRight, Plus, Printer, Trash } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { ApiError } from '../../api/client'
import { useCorrectRecord, useDeleteRecord, usePatient, useRecord, useSaveRecord, useSendRecord } from '../../api/hooks'
import { RecordDocument, ReportList } from '../../components/domain/record-document'
import { PageHeader } from '../../components/layout/page-header'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { Field } from '../../components/ui/field'
import { IconButton } from '../../components/ui/icon-button'
import { Input, Textarea } from '../../components/ui/input'
import { ErrorState } from '../../components/ui/query-state'
import { Select } from '../../components/ui/select'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { errorMessage } from '../../lib/errors'
import { formatDateTime } from '../../lib/format'
import type { LabTest, MedicalRecord, Medicine, PatientDetail, RecordInput } from '../../types'

const NO_VISIT = 'none'
// Tests doctors in Bangladesh order most, one tap each
const COMMON_TESTS = ['CBC', 'RBS', 'FBS', 'HbA1c', 'Lipid profile', 'S. creatinine', 'SGPT', 'Urine R/E', 'Chest X-ray', 'ECG', 'USG of whole abdomen', 'TSH']

const blankMedicine = (): Medicine => ({ name: '', dose: '', frequency: '', duration: '', instructions: '' })
const blankTest = (): LabTest => ({ name: '', note: '' })

function hasAny(values: object): boolean {
  return Object.values(values).some((value) => String(value).trim())
}

function toInput(record?: MedicalRecord): RecordInput {
  return {
    diagnosis: record?.diagnosis ?? '',
    medicines: record?.medicines.length ? record.medicines : [blankMedicine()],
    tests: record?.tests ?? [],
    advice: record?.advice ?? '',
    follow_up_date: record?.follow_up_date ?? null,
    private_note: record?.private_note ?? '',
  }
}

/** The form a doctor writes a record in. Saved as a draft until it is sent. */
function RecordForm({
  record,
  patient,
  initialVisit,
}: {
  record?: MedicalRecord
  patient: PatientDetail
  initialVisit: string | null
}) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const navigate = useNavigate()
  const save = useSaveRecord()
  const send = useSendRecord()
  const remove = useDeleteRecord()
  const [form, setForm] = useState<RecordInput>(() => toInput(record))
  const [visit, setVisit] = useState(record?.appointment_id ?? initialVisit ?? NO_VISIT)
  const [confirmSend, setConfirmSend] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [problem, setProblem] = useState<string | null>(null)

  const patientPath = `/doctor/patients/${patient.patient.id}`
  const busy = save.isPending || send.isPending

  function update<K extends keyof RecordInput>(key: K, value: RecordInput[K]) {
    setForm((current) => ({ ...current, [key]: value }))
  }

  function updateRow<K extends 'medicines' | 'tests'>(key: K, index: number, changes: Partial<RecordInput[K][number]>) {
    setForm((current) => ({
      ...current,
      [key]: current[key].map((row, at) => (at === index ? { ...row, ...changes } : row)),
    }))
  }

  /** Blank rows are dropped. A row with details but no name is a mistake to point out. */
  function cleaned(): RecordInput | null {
    const medicines = form.medicines.filter(hasAny)
    const tests = form.tests.filter(hasAny)
    if (medicines.some((row) => !row.name.trim())) {
      setProblem(t('records.medicineNeedsName'))
      return null
    }
    if (tests.some((row) => !row.name.trim())) {
      setProblem(t('records.testNeedsName'))
      return null
    }
    setProblem(null)
    return { ...form, medicines, tests, follow_up_date: form.follow_up_date || null }
  }

  async function persist(): Promise<MedicalRecord | null> {
    const data = cleaned()
    if (!data) return null
    return save.mutateAsync({
      id: record?.id,
      data,
      patientId: patient.patient.id,
      appointmentId: visit === NO_VISIT ? null : visit,
    })
  }

  async function saveDraft() {
    try {
      const saved = await persist()
      if (!saved) return
      toast(t('records.saved'))
      if (!record) navigate(`/doctor/records/${saved.id}`, { replace: true })
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  async function saveAndSend() {
    try {
      const saved = await persist()
      if (!saved) return setConfirmSend(false)
      await send.mutateAsync(saved.id)
      toast(t('records.sent', { patient: patient.patient.full_name }))
      navigate(patientPath)
    } catch (error) {
      setConfirmSend(false)
      toast(errorMessage(error, t), 'error')
    }
  }

  async function deleteDraft() {
    if (!record) return
    try {
      await remove.mutateAsync(record.id)
      toast(t('records.deleted'))
      navigate(patientPath)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  const unusedTests = COMMON_TESTS.filter((name) => !form.tests.some((test) => test.name === name))

  return (
    <form
      className="flex flex-col gap-6"
      onSubmit={(event) => {
        event.preventDefault()
        if (cleaned()) setConfirmSend(true)
      }}
    >
      {record?.replaces_id && <Banner tone="info">{t('records.correctingLead')}</Banner>}

      <section className="flex flex-col gap-4 rounded-2xl border border-border bg-surface p-4 md:p-6">
        <Field label={t('records.visitField')}>
          {(control) => (
            <Select
              id={control.id}
              value={visit}
              onValueChange={setVisit}
              disabled={Boolean(record?.replaces_id)}
              options={[
                { value: NO_VISIT, label: t('records.noVisit') },
                ...patient.visits.map((item) => ({
                  value: item.appointment_id,
                  label: item.start_time
                    ? `${formatDateTime(item.start_time, i18n.language)} · ${t(`appointments.status.${item.status}`)}`
                    : t('myPatients.noTime'),
                })),
              ]}
            />
          )}
        </Field>
        <Field label={t('records.findings')} hint={t('records.findingsHint')} optional={t('common.optional')}>
          {(control) => (
            <Textarea
              {...control}
              rows={3}
              maxLength={2000}
              value={form.diagnosis}
              onChange={(event) => update('diagnosis', event.target.value)}
            />
          )}
        </Field>
      </section>

      <section className="flex flex-col gap-3 rounded-2xl border border-border bg-surface p-4 md:p-6">
        <div>
          <h2 className="heading-6">{t('records.medicines')}</h2>
          <p className="body-6 text-muted">{t('records.medicinesHint')}</p>
        </div>
        {form.medicines.map((medicine, index) => (
          <fieldset key={index} className="grid gap-3 rounded-lg border border-border p-3 md:grid-cols-6">
            <legend className="sr-only">{t('records.medicineNumber', { number: index + 1 })}</legend>
            <Field label={t('records.medicineName')} className="md:col-span-3">
              {(control) => (
                <Input
                  {...control}
                  maxLength={120}
                  placeholder={t('records.medicineNamePlaceholder')}
                  value={medicine.name}
                  onChange={(event) => updateRow('medicines', index, { name: event.target.value })}
                />
              )}
            </Field>
            <Field label={t('records.dose')}>
              {(control) => (
                <Input
                  {...control}
                  maxLength={60}
                  placeholder={t('records.dosePlaceholder')}
                  value={medicine.dose}
                  onChange={(event) => updateRow('medicines', index, { dose: event.target.value })}
                />
              )}
            </Field>
            <Field label={t('records.frequency')}>
              {(control) => (
                <Input
                  {...control}
                  maxLength={60}
                  placeholder="1+0+1"
                  value={medicine.frequency}
                  onChange={(event) => updateRow('medicines', index, { frequency: event.target.value })}
                />
              )}
            </Field>
            <Field label={t('records.duration')}>
              {(control) => (
                <Input
                  {...control}
                  maxLength={60}
                  placeholder={t('records.durationPlaceholder')}
                  value={medicine.duration}
                  onChange={(event) => updateRow('medicines', index, { duration: event.target.value })}
                />
              )}
            </Field>
            <div className="flex items-end gap-2 md:col-span-6">
              <Field label={t('records.instructions')} className="flex-1">
                {(control) => (
                  <Input
                    {...control}
                    maxLength={200}
                    placeholder={t('records.instructionsPlaceholder')}
                    value={medicine.instructions}
                    onChange={(event) => updateRow('medicines', index, { instructions: event.target.value })}
                  />
                )}
              </Field>
              <IconButton
                variant="danger"
                label={t('records.removeMedicine', { number: index + 1 })}
                onClick={() => update('medicines', form.medicines.filter((_, at) => at !== index))}
              >
                <Trash aria-hidden className="size-5" />
              </IconButton>
            </div>
          </fieldset>
        ))}
        <div>
          <Button variant="secondary" size="sm" onClick={() => update('medicines', [...form.medicines, blankMedicine()])}>
            <Plus aria-hidden className="size-4" />
            {t('records.addMedicine')}
          </Button>
        </div>
      </section>

      <section className="flex flex-col gap-3 rounded-2xl border border-border bg-surface p-4 md:p-6">
        <div>
          <h2 className="heading-6">{t('records.tests')}</h2>
          <p className="body-6 text-muted">{t('records.testsHint')}</p>
        </div>
        {form.tests.map((test, index) => (
          <fieldset key={index} className="flex flex-col gap-3 rounded-lg border border-border p-3 md:flex-row md:items-end">
            <legend className="sr-only">{t('records.testNumber', { number: index + 1 })}</legend>
            <Field label={t('records.testName')} className="md:flex-1">
              {(control) => (
                <Input
                  {...control}
                  maxLength={120}
                  value={test.name}
                  onChange={(event) => updateRow('tests', index, { name: event.target.value })}
                />
              )}
            </Field>
            <Field label={t('records.testNote')} optional={t('common.optional')} className="md:flex-1">
              {(control) => (
                <Input
                  {...control}
                  maxLength={200}
                  placeholder={t('records.testNotePlaceholder')}
                  value={test.note}
                  onChange={(event) => updateRow('tests', index, { note: event.target.value })}
                />
              )}
            </Field>
            <IconButton
              variant="danger"
              label={t('records.removeTest', { number: index + 1 })}
              onClick={() => update('tests', form.tests.filter((_, at) => at !== index))}
            >
              <Trash aria-hidden className="size-5" />
            </IconButton>
          </fieldset>
        ))}
        <div className="flex flex-wrap gap-2">
          {unusedTests.map((name) => (
            <Button key={name} variant="secondary" size="sm" onClick={() => update('tests', [...form.tests, { name, note: '' }])}>
              <Plus aria-hidden className="size-4" />
              {name}
            </Button>
          ))}
          <Button variant="ghost" size="sm" onClick={() => update('tests', [...form.tests, blankTest()])}>
            <Plus aria-hidden className="size-4" />
            {t('records.addOtherTest')}
          </Button>
        </div>
      </section>

      <section className="flex flex-col gap-4 rounded-2xl border border-border bg-surface p-4 md:p-6">
        <Field label={t('records.advice')} hint={t('records.adviceHint')} optional={t('common.optional')}>
          {(control) => (
            <Textarea
              {...control}
              rows={4}
              maxLength={4000}
              value={form.advice}
              onChange={(event) => update('advice', event.target.value)}
            />
          )}
        </Field>
        <Field label={t('records.followUp')} optional={t('common.optional')} className="md:max-w-xs">
          {(control) => (
            <Input
              {...control}
              type="date"
              value={form.follow_up_date ?? ''}
              onChange={(event) => update('follow_up_date', event.target.value || null)}
            />
          )}
        </Field>
        <Field label={t('records.privateNote')} hint={t('records.privateNoteHint')} optional={t('common.optional')}>
          {(control) => (
            <Textarea
              {...control}
              rows={2}
              maxLength={4000}
              value={form.private_note}
              onChange={(event) => update('private_note', event.target.value)}
            />
          )}
        </Field>
      </section>

      {problem && <Banner tone="warning">{problem}</Banner>}

      <div className="flex flex-col gap-2 md:flex-row md:items-center">
        <Button type="submit" loading={send.isPending}>
          <PaperPlaneRight aria-hidden className="size-4" />
          {t('records.send')}
        </Button>
        <Button variant="secondary" loading={save.isPending && !send.isPending} disabled={busy} onClick={() => void saveDraft()}>
          {t('records.saveDraft')}
        </Button>
        {record && (
          <Button variant="ghost" className="md:ml-auto" disabled={busy} onClick={() => setConfirmDelete(true)}>
            <Trash aria-hidden className="size-4" />
            {t('records.deleteDraft')}
          </Button>
        )}
      </div>

      <ConfirmDialog
        open={confirmSend}
        onOpenChange={setConfirmSend}
        title={t('records.sendTitle', { patient: patient.patient.full_name })}
        description={t('records.sendBody')}
        confirmLabel={t('records.send')}
        cancelLabel={t('records.keepEditing')}
        destructive={false}
        loading={busy}
        onConfirm={() => void saveAndSend()}
      />
      <ConfirmDialog
        open={confirmDelete}
        onOpenChange={setConfirmDelete}
        title={t('records.deleteTitle')}
        description={t('records.deleteBody')}
        confirmLabel={t('records.deleteDraft')}
        cancelLabel={t('records.keepEditing')}
        loading={remove.isPending}
        onConfirm={() => void deleteDraft()}
      />
    </form>
  )
}

/** A record that was sent: read only, with its reports and a way to correct it. */
function SentRecord({ record }: { record: MedicalRecord }) {
  const { t } = useTranslation()
  const { toast } = useToast()
  const navigate = useNavigate()
  const correct = useCorrectRecord()

  async function startCorrection() {
    try {
      const draft = await correct.mutateAsync(record.id)
      navigate(`/doctor/records/${draft.id}`)
    } catch (error) {
      toast(errorMessage(error, t), 'error')
    }
  }

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <RecordDocument record={record} recordPath={(id) => `/doctor/records/${id}`} />
      <aside className="flex flex-col gap-4 print:hidden">
        <p className="body-6 text-muted">
          {record.read_at ? t('records.readByPatient') : t('records.notOpenedYet')}
        </p>
        <Button variant="secondary" onClick={() => window.print()}>
          <Printer aria-hidden className="size-4" />
          {t('records.print')}
        </Button>
        {!record.replaced_by_id && (
          <Button variant="secondary" loading={correct.isPending} onClick={() => void startCorrection()}>
            {t('records.correct')}
          </Button>
        )}
        <section className="flex flex-col gap-3">
          <h2 className="heading-6">{t('records.reportsTitle')}</h2>
          {record.reports.length > 0 ? (
            <ReportList reports={record.reports} forDoctor />
          ) : (
            <p className="body-6 text-muted">{t('records.noReports')}</p>
          )}
        </section>
      </aside>
    </div>
  )
}

/** /doctor/records/new?patient=…&appointment=… writes a new record; /doctor/records/:id opens one. */
export default function RecordEditorPage() {
  const { t } = useTranslation()
  const { id } = useParams()
  const [search] = useSearchParams()
  const record = useRecord(id)
  const patientId = record.data?.patient.id ?? search.get('patient') ?? ''
  const patient = usePatient(patientId)

  const backTo = patientId ? `/doctor/patients/${patientId}` : '/doctor/patients'
  const back = (
    <Button asChild variant="ghost" size="sm" className="print:hidden">
      <Link to={backTo}>
        <ArrowLeft aria-hidden className="size-4" />
        {patient.data?.patient.full_name ?? t('myPatients.backToList')}
      </Link>
    </Button>
  )

  let title = t('records.newTitle')
  let body
  if ((id && record.isPending) || (patientId && patient.isPending)) {
    body = <Skeleton className="h-96" />
  } else if (id && record.isError) {
    body =
      record.error instanceof ApiError && record.error.status === 404 ? (
        <EmptyState title={t('records.notFoundTitle')} description={t('records.notFoundBody')} />
      ) : (
        <ErrorState error={record.error} onRetry={() => void record.refetch()} />
      )
  } else if (!patientId || patient.isError) {
    body =
      !patientId || (patient.error instanceof ApiError && patient.error.status === 404) ? (
        <EmptyState title={t('myPatients.notFoundTitle')} description={t('myPatients.notFoundBody')} />
      ) : (
        <ErrorState error={patient.error} onRetry={() => void patient.refetch()} />
      )
  } else if (record.data?.status === 'sent') {
    title = t('records.sentTitle')
    body = <SentRecord record={record.data} />
  } else if (patient.data) {
    title = record.data ? t('records.draftTitle') : t('records.newTitle')
    body = (
      <RecordForm
        key={record.data?.id ?? 'new'}
        record={record.data}
        patient={patient.data}
        initialVisit={search.get('appointment')}
      />
    )
  }

  return (
    <div className="page-gutter py-6 md:py-8">
      <div className="mb-4">{back}</div>
      <div className="print:hidden">
        <PageHeader
          title={title}
          description={patient.data ? t('records.forPatient', { patient: patient.data.patient.full_name }) : undefined}
        />
      </div>
      {body}
    </div>
  )
}
