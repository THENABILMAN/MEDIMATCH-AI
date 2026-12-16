import { ArrowRight, SealCheck } from '@phosphor-icons/react'
import { useState, type FormEvent } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useNavigate } from 'react-router-dom'
import { useNextBookable } from '../../api/hooks'
import { EMERGENCY_NUMBER } from '../../lib/constants'
import { saveDraft } from '../../lib/draft'
import { formatShortDate, formatTime } from '../../lib/format'
import type { Motif } from '../../stitch/scene'
import { Button } from '../ui/button'
import { Cloth, motif, StitchedText } from '../ui/embroidery'
import { Textarea } from '../ui/input'
import { StitchEdge } from '../ui/stitch'
import { Reveal, useScrollProgress } from './reveal'
import { ListingBadge } from './verification-badge'

/** The one message box on the page. What is typed here opens the chat. */
export function Composer({ id }: { id: string }) {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const [text, setText] = useState('')

  function submit(event: FormEvent) {
    event.preventDefault()
    if (text.trim()) saveDraft(text.trim())
    navigate('/chat')
  }

  return (
    <form onSubmit={submit} className="relative rounded-2xl bg-surface p-4 text-ink shadow-overlay">
      <StitchEdge radius={12} />
      <label htmlFor={id} className="title-1 relative block px-2 pt-1">
        {t('home.inputLabel')}
      </label>
      <Textarea
        id={id}
        rows={2}
        value={text}
        onChange={(event) => setText(event.target.value)}
        placeholder={t('home.inputPlaceholder')}
        autoComplete="off"
        className="relative mt-1 min-h-16 resize-none border-transparent bg-transparent px-2"
      />
      <div className="relative mt-2 flex justify-end">
        <Button type="submit" size="lg" className="w-full sm:w-auto">
          {t('home.startChat')}
          <ArrowRight aria-hidden className="size-4" />
        </Button>
      </div>
    </form>
  )
}

/** A real doctor from the register with the next serial, where the gold thread ends. */
function Ticket() {
  const { t, i18n } = useTranslation()
  const next = useNextBookable()
  if (!next) return null
  const { doctor, day } = next
  return (
    <Link
      to={`/doctors/${doctor.id}`}
      className="relative block rounded-2xl bg-surface p-6 text-ink shadow-overlay transition-transform hover:-translate-y-1"
    >
      <StitchEdge radius={12} />
      <ListingBadge source={doctor.listing_source} />
      <span className="heading-5 mt-2 block">{doctor.full_name}</span>
      <span className="block text-muted">
        {[doctor.specialties[0]?.name, doctor.clinic_name, doctor.city].filter(Boolean).join(', ')}
      </span>
      <span className="mt-3 flex items-end justify-between gap-4">
        <span>
          <span className="body-6 block text-muted">{t('home.nextChamber')}</span>
          <span className="body-1 block tabular">
            {formatShortDate(day.session_start, i18n.language)}, {formatTime(day.session_start, i18n.language)}
          </span>
        </span>
        <span className="text-right">
          <span className="body-6 block text-muted">{t('home.nextSerial')}</span>
          <StitchedText className="heading-2 text-primary">{String(day.next_serial)}</StitchedText>
        </span>
      </span>
    </Link>
  )
}

// Read from a box that does not move with the animation
const throughHero = (box: DOMRect) => -box.top / box.height

export function Hero() {
  const { t } = useTranslation()
  const root = useScrollProgress<HTMLDivElement>('--hero', throughHero)
  return (
    <div ref={root} className="bg-primary-pressed">
      <section aria-labelledby="home-title" className="hero-scroll">
        <Cloth className="pt-20">
          <div className="home-gutter grid gap-12 pt-8 pb-12 lg:min-h-[calc(100dvh-var(--header-height))] lg:grid-cols-[minmax(0,500px)_minmax(0,1fr)] lg:items-center lg:gap-12 lg:py-8 xl:grid-cols-[minmax(0,620px)_minmax(0,1fr)] xl:gap-16">
            <div className="flex flex-col gap-6" {...motif({ kind: 'quiet' })}>
              <h1 id="home-title" className="heading-3 sm:heading-1 md:display-1 lg:heading-1 xl:display-1">
                <span className="block">
                  <StitchedText>{t('home.titleFirst')}</StitchedText>
                </span>
                <span className="block text-action">
                  <StitchedText>{t('home.titleSecond')}</StitchedText>
                </span>
              </h1>
              <p className="body-7 max-w-[52ch] lg:body-8">{t('home.lead')}</p>
              <Composer id="home-input" />
              <div className="flex flex-col gap-2">
                <p className="body-5 flex items-start gap-2">
                  <SealCheck aria-hidden weight="fill" className="mt-0.5 size-4 shrink-0 text-action" />
                  {t('home.proof')}
                </p>
                <p className="body-6">{t('home.emergency', { number: EMERGENCY_NUMBER })}</p>
              </div>
            </div>
            <div className="relative mx-auto w-full max-w-[440px] lg:static lg:max-w-none">
              <div
                className="aspect-[4/5] w-full lg:absolute lg:top-20 lg:right-0 lg:w-[min(46vw,720px)] xl:w-[min(50vw,720px)]"
                {...motif({ kind: 'face' })}
              />
              <div className="relative -mt-20 flex justify-end lg:absolute lg:right-12 lg:bottom-12 lg:mt-0 lg:w-72 xl:w-80">
                <div className="w-full max-w-80" {...motif({ kind: 'end' })}>
                  <Ticket />
                </div>
              </div>
            </div>
          </div>
        </Cloth>
      </section>
    </div>
  )
}

const PARTS: { key: string; to: string; art: Motif }[] = [
  { key: 'medi', to: '/chat', art: { kind: 'lotus', done: 8 } },
  { key: 'serial', to: '/doctors', art: { kind: 'numeral', text: '7' } },
  { key: 'records', to: '/records', art: { kind: 'record' } },
  { key: 'medicines', to: '/medicines', art: { kind: 'capsule' } },
]

/** The whole treatment, from the first message to the medicines, tied together by one gold thread. */
export function OneThread() {
  const { t } = useTranslation()
  return (
    <section aria-labelledby="thread-title" className="bg-surface py-16 md:py-24">
      <Reveal className="home-gutter">
        <h2 id="thread-title" className="heading-3 max-w-[20ch] md:heading-2">
          {t('home.thread.title')}
        </h2>
        <p className="body-7 mt-4 max-w-[56ch] text-muted">{t('home.thread.lead')}</p>
        <ol className="relative mt-10 grid gap-x-6 gap-y-10 sm:grid-cols-2 lg:gap-x-16 lg:grid-cols-4">
          <svg
            aria-hidden
            focusable="false"
            viewBox="0 0 1200 60"
            preserveAspectRatio="none"
            className="pointer-events-none absolute top-20 left-0 hidden overflow-visible h-16 w-full text-action lg:block"
          >
            <path
              d="M0 30C150 -20 250 80 400 30S650 -20 800 30S1050 80 1200 30"
              fill="none"
              stroke="currentColor"
              strokeWidth="5"
              strokeLinecap="round"
              strokeDasharray="18 11"
              vectorEffect="non-scaling-stroke"
            />
          </svg>
          {PARTS.map(({ key, to, art }) => (
            <li key={key} className="relative">
              <Link to={to} className="group block rounded-2xl">
                <Cloth className="flex h-56 items-center justify-center rounded-2xl">
                  <span
                    className={art.kind === 'numeral' ? 'block h-28 w-24' : 'block size-32'}
                    {...motif(art)}
                  />
                </Cloth>
                <span className="heading-5 mt-4 block underline-offset-4 group-hover:underline">
                  {t(`home.thread.${key}.title`)}
                </span>
                <span className="body-3 mt-1 block text-muted">{t(`home.thread.${key}.body`)}</span>
              </Link>
            </li>
          ))}
        </ol>
      </Reveal>
    </section>
  )
}

export function Closing() {
  const { t } = useTranslation()
  return (
    <section aria-labelledby="start-title">
      <Cloth className="py-20 md:py-24">
        <div className="home-gutter grid items-center gap-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,560px)] lg:gap-24">
          <div className="flex items-center gap-12">
            <div className="hidden size-48 shrink-0 xl:block" {...motif({ kind: 'lotus', done: 8 })} />
            <div {...motif({ kind: 'quiet' })}>
              <h2 id="start-title" className="heading-3 md:heading-2">
                {t('home.startTitle')}
              </h2>
              <p className="body-7 mt-3 max-w-[40ch]">{t('home.startLead')}</p>
            </div>
          </div>
          <div {...motif({ kind: 'quiet' })}>
            <Composer id="closing-input" />
          </div>
        </div>
      </Cloth>
    </section>
  )
}
