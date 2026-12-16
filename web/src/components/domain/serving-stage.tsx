import { useTranslation } from 'react-i18next'
import { Cloth, motif } from '../ui/embroidery'

interface ServingStageProps {
  serial: number
  patient: string
  next?: { serial: number; patient: string }
  /** How many are still to be seen after this patient */
  after: number
}

/** Who is with the doctor now and who comes next, large enough to read from across the chamber. */
export function ServingStage({ serial, patient, next, after }: ServingStageProps) {
  const { t } = useTranslation()
  return (
    <Cloth className="mb-6 rounded-2xl p-6 md:p-10">
      <section aria-label={t('desk.serving')} data-testid="serving" className="flex items-center justify-between gap-8">
        <div {...motif({ kind: 'quiet' })}>
          <p className="body-7">{t('desk.serving')}</p>
          <p className="heading-4 md:heading-2">{patient}</p>
          <p className="mt-4 body-7">
            {next ? t('desk.nextUp', { serial: next.serial, patient: next.patient }) : t('desk.lastOne')}
          </p>
          {after > 0 && <p className="body-3">{t('desk.afterThis', { count: after })}</p>}
        </div>
        <div className="mr-4 h-28 w-24 shrink-0 md:mr-16 md:h-40 md:w-52" {...motif({ kind: 'numeral', text: String(serial) })}>
          <span className="sr-only">{t('appointments.serial', { serial })}</span>
        </div>
      </section>
    </Cloth>
  )
}
