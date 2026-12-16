import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { usePricing } from '../api/hooks'
import { Button } from '../components/ui/button'
import { Cloth, motif } from '../components/ui/embroidery'
import { Patch } from '../components/ui/masthead'
import { formatCurrency } from '../lib/format'

const STEPS = ['profile', 'review', 'plan'] as const

function Price({ amount, unit }: { amount: number | null | undefined; unit: string }) {
  const { t, i18n } = useTranslation()
  if (!amount) return <p className="body-6 mt-3 text-muted">{t('billing.priceLater')}</p>
  return (
    <p className="heading-5 mt-3 tabular">
      {formatCurrency(amount, i18n.language)} <span className="body-6 text-muted">{unit}</span>
    </p>
  )
}

export default function ForDoctorsPage() {
  const { t } = useTranslation()
  // Prices are extra detail here, so the page still reads well if they fail to load
  const { data: pricing } = usePricing()
  return (
    <div className="page-gutter py-6 md:py-8">
      <title>{`${t('forDoctors.title')} | Chikitsync`}</title>
      <Cloth className="grid gap-8 rounded-2xl p-6 md:p-10 lg:grid-cols-[minmax(0,1fr)_minmax(0,1fr)] lg:items-center lg:gap-12">
        <div {...motif({ kind: 'quiet' })}>
          <h1 className="heading-3 md:heading-2">{t('forDoctors.title')}</h1>
          <p className="body-7 mt-4">{t('forDoctors.lead')}</p>
          <Button asChild size="lg" className="mt-6">
            <Link to="/register?role=doctor">{t('forDoctors.action')}</Link>
          </Button>
        </div>
        <div className="h-80 lg:h-96" {...motif({ kind: 'queue', now: 4, you: 7, ahead: 3 })} />
      </Cloth>

      <section aria-labelledby="plans-title" className="mt-16">
        <h2 id="plans-title" className="heading-4">
          {t('forDoctors.plansTitle')}
        </h2>
        <p className="body-3 mt-2 text-muted">{t('forDoctors.plansLead')}</p>
        <div className="mt-6 grid gap-4 md:grid-cols-2">
          <article className="rounded-2xl border border-border bg-surface p-6 md:p-8">
            <h3 className="heading-5">{t('billing.plan.booking_fee.title')}</h3>
            <p className="body-3 mt-2 text-muted">{t('billing.plan.booking_fee.body')}</p>
            <Price amount={pricing?.booking_fee_bdt} unit={t('billing.perAppointment')} />
          </article>
          <article className="rounded-2xl border border-border bg-surface p-6 md:p-8">
            <h3 className="heading-5">{t('billing.plan.subscription.title')}</h3>
            <p className="body-3 mt-2 text-muted">{t('billing.plan.subscription.body')}</p>
            <Price amount={pricing?.subscription_monthly_bdt} unit={t('billing.perMonth')} />
          </article>
        </div>
      </section>

      <section aria-labelledby="join-title" className="mt-16">
        <h2 id="join-title" className="heading-4">
          {t('forDoctors.joinTitle')}
        </h2>
        <ol className="mt-6 grid gap-6 md:grid-cols-3">
          {STEPS.map((step, index) => (
            <li key={step}>
              <Patch art={{ kind: 'numeral', text: String(index + 1) }} />
              <h3 className="heading-5 mt-4">{t(`forDoctors.steps.${step}.title`)}</h3>
              <p className="body-3 mt-1 text-muted">{t(`forDoctors.steps.${step}.body`)}</p>
            </li>
          ))}
        </ol>
      </section>
    </div>
  )
}
