import { ArrowSquareOut, FileText, LockSimple, Pill, TestTube } from '@phosphor-icons/react'
import { useRef, useState, type ChangeEvent, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { api } from '../../api/client'
import { useUploadReport } from '../../api/hooks'
import { errorMessage } from '../../lib/errors'
import { formatDate } from '../../lib/format'
import type { LabReport, MedicalRecord } from '../../types'
import { Avatar } from '../ui/avatar'
import { Badge } from '../ui/badge'
import { Banner } from '../ui/banner'
import { Button } from '../ui/button'
import { Field } from '../ui/field'
import { Input } from '../ui/input'
import { StitchEdge } from '../ui/stitch'
import { useToast } from '../ui/toast'
import { medicineLine } from './record-facts'

const ACCEPTED_TYPES = ['application/pdf', 'image/png', 'image/jpeg', 'image/webp']
const MAX_BYTES = 10 * 1024 * 1024


function Section({ title, icon, children }: { title: string; icon?: ReactNode; children: ReactNode }) {
  return (
    <section className="border-t border-border pt-4">
      <h2 className="flex items-center gap-2 heading-6">
        {icon}
        {title}
      </h2>
      <div className="mt-2">{children}</div>
    </section>
  )
}

/** A record laid out like a printed prescription, for the patient and the doctor alike. */
export function RecordDocument({ record, recordPath }: { record: MedicalRecord; recordPath: (id: string) => string }) {
  const { t, i18n } = useTranslation()
  const doctor = record.doctor
  const credentials = [doctor.qualifications.join(', '), doctor.specialties.join(', ')].filter(Boolean)
  const place = [doctor.clinic_name, doctor.city].filter(Boolean).join(', ')

  return (
    <article className="relative flex flex-col gap-4 rounded-2xl bg-surface p-6 md:p-10 print:p-0">
      <StitchEdge radius={12} className="print:hidden" />
      {record.replaced_by_id && (
        <Banner tone="warning" className="print:hidden">
          {t('records.replaced')}{' '}
          <Link to={recordPath(record.replaced_by_id)} className="underline underline-offset-4">
            {t('records.openNewer')}
          </Link>
        </Banner>
      )}

      <header className="flex flex-col gap-3 md:flex-row md:items-start md:justify-between">
        <div className="flex min-w-0 gap-4">
          <Avatar name={doctor.full_name} stitched className="size-16 rounded-2xl heading-5 print:hidden" />
          <div className="min-w-0">
            <p className="heading-4">{doctor.full_name}</p>
            {credentials.map((line) => (
              <p key={line} className="body-6 text-muted">
                {line}
              </p>
            ))}
            {place && <p className="body-6 text-muted">{place}</p>}
            {doctor.bmdc_number && <p className="body-6 text-muted">{t('records.bmdc', { number: doctor.bmdc_number })}</p>}
          </div>
        </div>
        <dl className="grid shrink-0 grid-cols-[auto_1fr] gap-x-3 gap-y-1 body-6 md:text-right">
          <dt className="text-muted">{t('records.patient')}</dt>
          <dd className="body-5">{record.patient.full_name}</dd>
          <dt className="text-muted">{t('records.date')}</dt>
          <dd className="tabular">
            {record.sent_at ? formatDate(record.sent_at, i18n.language) : <Badge tone="warning">{t('records.draft')}</Badge>}
          </dd>
          {record.visit_time && (
            <>
              <dt className="text-muted">{t('records.visit')}</dt>
              <dd className="tabular">{formatDate(record.visit_time, i18n.language)}</dd>
            </>
          )}
        </dl>
      </header>

      {record.replaces_id && (
        <p className="body-6 text-muted">
          {t('records.corrects')}{' '}
          <Link to={recordPath(record.replaces_id)} className="underline underline-offset-4 print:no-underline">
            {t('records.openOlder')}
          </Link>
        </p>
      )}

      {record.diagnosis && (
        <Section title={t('records.findings')}>
          <p className="body-3 whitespace-pre-line">{record.diagnosis}</p>
        </Section>
      )}

      {record.medicines.length > 0 && (
        <Section title={t('records.medicines')} icon={<Pill aria-hidden className="size-5 text-muted print:hidden" />}>
          <ol className="flex flex-col gap-3">
            {record.medicines.map((medicine, index) => (
              <li key={index} className="flex gap-3">
                <span className="body-5 tabular text-muted">{index + 1}.</span>
                <div className="min-w-0">
                  <p className="body-1">{medicine.name}</p>
                  {medicineLine(medicine) && <p className="body-3 tabular">{medicineLine(medicine)}</p>}
                  {medicine.instructions && <p className="body-6 text-muted">{medicine.instructions}</p>}
                </div>
              </li>
            ))}
          </ol>
        </Section>
      )}

      {record.tests.length > 0 && (
        <Section title={t('records.tests')} icon={<TestTube aria-hidden className="size-5 text-muted print:hidden" />}>
          <ul className="flex flex-col gap-2">
            {record.tests.map((test, index) => (
              <li key={index}>
                <p className="body-2">{test.name}</p>
                {test.note && <p className="body-6 text-muted">{test.note}</p>}
              </li>
            ))}
          </ul>
        </Section>
      )}

      {record.advice && (
        <Section title={t('records.advice')}>
          <p className="body-3 whitespace-pre-line">{record.advice}</p>
        </Section>
      )}

      {record.follow_up_date && (
        <Section title={t('records.followUp')}>
          <p className="body-3">{formatDate(record.follow_up_date, i18n.language)}</p>
        </Section>
      )}

      {record.private_note && (
        <div className="rounded-lg bg-canvas p-3 print:hidden">
          <p className="flex items-center gap-1 body-5">
            <LockSimple aria-hidden className="size-4" />
            {t('records.privateNote')}
          </p>
          <p className="mt-1 body-3 whitespace-pre-line">{record.private_note}</p>
        </div>
      )}

      <p className="body-6 text-muted">{t('records.footer')}</p>
    </article>
  )
}

/** Test reports on a record. The doctor sees which ones are new. */
export function ReportList({ reports, forDoctor = false }: { reports: LabReport[]; forDoctor?: boolean }) {
  const { t, i18n } = useTranslation()
  const { toast } = useToast()
  const [openingId, setOpeningId] = useState<string | null>(null)

  async function open(report: LabReport) {
    setOpeningId(report.id)
    // Opened before the await so that mobile browsers don't treat it as a popup
    const tab = window.open('', '_blank')
    try {
      const { url } = await api.records.reportUrl(report.id)
      if (tab) {
        tab.opener = null
        tab.location.href = url
      } else {
        window.location.assign(url)
      }
    } catch (error) {
      tab?.close()
      toast(errorMessage(error, t), 'error')
    } finally {
      setOpeningId(null)
    }
  }

  return (
    <ul className="rounded-2xl border border-border bg-surface">
      {reports.map((report) => (
        <li key={report.id} className="flex items-center gap-3 border-b border-border p-3 last:border-b-0">
          <FileText aria-hidden className="size-5 shrink-0 text-muted" />
          <div className="min-w-0 flex-1">
            <p className="flex items-center gap-2 body-2">
              <span className="truncate">{report.file_name}</span>
              {forDoctor && !report.seen_at && <Badge tone="primary">{t('records.new')}</Badge>}
            </p>
            <p className="truncate body-6 text-muted">
              {[report.note, formatDate(report.created_at, i18n.language)].filter(Boolean).join(' · ')}
            </p>
          </div>
          <Button
            variant="secondary"
            size="sm"
            loading={openingId === report.id}
            onClick={() => void open(report)}
            aria-label={t('records.openReport', { name: report.file_name })}
          >
            {openingId !== report.id && <ArrowSquareOut aria-hidden className="size-4" />}
            {t('credentials.open')}
          </Button>
        </li>
      ))}
    </ul>
  )
}

/** The patient sends a photo or PDF of a test result back to the doctor. */
export function ReportUploader({ recordId }: { recordId: string }) {
  const { t } = useTranslation()
  const { toast } = useToast()
  const upload = useUploadReport(recordId)
  const inputRef = useRef<HTMLInputElement>(null)
  const [note, setNote] = useState('')
  const [problem, setProblem] = useState<string | null>(null)

  async function onFile(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0]
    event.target.value = ''
    if (!file) return
    if (!ACCEPTED_TYPES.includes(file.type)) return setProblem(t('credentials.wrongType'))
    if (file.size > MAX_BYTES) return setProblem(t('credentials.tooLarge'))

    setProblem(null)
    try {
      await upload.mutateAsync({ file, note })
      setNote('')
      toast(t('records.reportSent'))
    } catch (error) {
      setProblem(errorMessage(error, t))
    }
  }

  return (
    <div className="flex flex-col gap-3 rounded-2xl border border-border bg-surface p-4 print:hidden">
      <Field label={t('records.reportNote')} optional={t('common.optional')}>
        {(control) => (
          <Input
            {...control}
            value={note}
            maxLength={500}
            placeholder={t('records.reportNotePlaceholder')}
            onChange={(event) => setNote(event.target.value)}
          />
        )}
      </Field>
      <input
        ref={inputRef}
        type="file"
        aria-label={t('records.chooseReport')}
        accept={ACCEPTED_TYPES.join(',')}
        onChange={(event) => void onFile(event)}
        className="sr-only"
        tabIndex={-1}
      />
      <div>
        <Button variant="secondary" loading={upload.isPending} onClick={() => inputRef.current?.click()}>
          {t('records.chooseReport')}
        </Button>
        <p className="mt-1 body-6 text-muted">{t('credentials.requirements')}</p>
      </div>
      {problem && <Banner tone="warning">{problem}</Banner>}
    </div>
  )
}
