import { Link } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { formatDateTime } from '../../lib/format'
import type { DoctorRecommendation } from '../../types'
import { Avatar } from '../ui/avatar'
import { buttonVariants } from '../ui/button'
import { StitchEdge } from '../ui/stitch'
import { feeText } from './doctor-facts'
import { ListingBadge } from './verification-badge'

export function RecommendationList({ recommendations }: { recommendations: DoctorRecommendation[] }) {
  const { t, i18n } = useTranslation()
  return (
    <section aria-label={t('chat.shortlist')} className="mt-4">
      <h2 className="heading-5">{t('chat.shortlist')}</h2>
      <ol className="mt-3 flex flex-col gap-3">
        {recommendations.map((doctor, index) => (
          <li
            key={doctor.id}
            data-testid="recommendation"
            className="relative grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 rounded-2xl border border-border bg-surface p-4 md:p-6"
          >
            {index === 0 && <StitchEdge radius={12} />}
            <Avatar name={doctor.full_name ?? ''} stitched className="size-14 rounded-2xl heading-5 md:size-20 md:heading-4" />
            <div className="min-w-0">
              <h3 className="heading-5">{doctor.full_name}</h3>
              <div className="mt-1">
                <ListingBadge source={doctor.listing_source} />
              </div>
              <p className="mt-1 text-muted">
                {doctor.specialties.map((specialty) => specialty.name).join(', ')}
                {' · '}
                {[doctor.clinic_name, doctor.city].filter(Boolean).join(', ')}
              </p>
              <p className="mt-1 body-6">
                <span className="body-5">{t('chat.whyMatch')}</span> {doctor.match_explanation}
              </p>
            </div>
            <div className="relative col-span-2 mt-3 flex flex-wrap items-center justify-between gap-3 md:col-span-1 md:col-start-2">
              <p className="body-1 tabular">
                {doctor.online_booking === false
                  ? t('chat.contactToBook')
                  : doctor.soonest_slot
                    ? t('chat.soonest', { time: formatDateTime(doctor.soonest_slot, i18n.language) })
                    : doctor.available_slots_count > 0
                      ? t('chat.slotsAvailable', { count: doctor.available_slots_count })
                      : t('chat.noSerials')}
                {' · '}
                {feeText(doctor.consultation_fee, t, i18n.language)}
              </p>
              {/* Gold marks one action, so only the best match has it */}
              <Link
                to={`/doctors/${doctor.id}`}
                className={buttonVariants({ size: 'sm', variant: index === 0 ? 'primary' : 'secondary' })}
              >
                {t(doctor.online_booking === false ? 'chat.viewDetails' : 'chat.viewAndBook')}
              </Link>
            </div>
          </li>
        ))}
      </ol>
    </section>
  )
}
