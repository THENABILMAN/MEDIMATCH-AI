import { useTranslation } from 'react-i18next'
import { PETALS } from '../../stitch/scene'
import type { ChatNotes } from '../../types'
import { Cloth, motif } from '../ui/embroidery'

// The backend's word for "any city", in backend/app/ai/graph.py
const ANYWHERE = 'Bangladesh'
const MOST_SHOWN = 6

/** One petal for each thing Medi has noted, and the whole flower once it has an answer. */
function petalsSewn(notes: ChatNotes | null | undefined): number {
  if (!notes) return 0
  if (notes.likely) return PETALS
  return Math.min(PETALS - 1, notes.findings.length + (notes.city ? 1 : 0))
}

/** Beside the chat on a wide screen: what Medi has understood so far, so the patient can correct it. */
export function MediNotes({ notes }: { notes?: ChatNotes | null }) {
  const { t } = useTranslation()
  const findings = notes?.findings.slice(-MOST_SHOWN) ?? []
  const empty = findings.length === 0 && !notes?.city
  return (
    <Cloth className="flex h-full flex-col items-center justify-center gap-12 p-12">
      <div className="size-60 shrink-0" {...motif({ kind: 'lotus', done: petalsSewn(notes) })} />
      <section aria-labelledby="notes-title" className="w-full" {...motif({ kind: 'quiet' })}>
        <h2 id="notes-title" className="heading-5">
          {t('chat.notes.title')}
        </h2>
        <p className="mt-1">{t(empty ? 'chat.notes.empty' : 'chat.notes.lead')}</p>
        {!empty && (
          <ul className="mt-4 flex flex-col gap-2">
            {findings.map((finding) => (
              <li key={finding} className="flex gap-3 body-2">
                <span aria-hidden className="mt-2.5 h-1 w-4 shrink-0 rounded-full bg-rose" />
                <span className="first-letter:uppercase">{finding}</span>
              </li>
            ))}
            {notes?.city && (
              <li className="flex gap-3 body-2">
                <span aria-hidden className="mt-2.5 h-1 w-4 shrink-0 rounded-full bg-action" />
                {notes.city === ANYWHERE ? t('chat.notes.anywhere') : t('chat.notes.city', { city: notes.city })}
              </li>
            )}
          </ul>
        )}
        {notes?.likely && (
          <div className="mt-6 rounded-xl bg-surface p-4 text-ink">
            <p className="heading-6">{t('chat.notes.likely', { condition: notes.likely })}</p>
            <p className="mt-1 text-muted">{t('chat.notes.confirm')}</p>
          </div>
        )}
      </section>
    </Cloth>
  )
}

/** The same flower beside the title, where a small screen has no room for the notes. */
export function MediFlower({ notes }: { notes?: ChatNotes | null }) {
  return (
    <Cloth className="size-10 shrink-0 rounded-xl p-1">
      <div className="size-8" {...motif({ kind: 'lotus', done: petalsSewn(notes) })} />
    </Cloth>
  )
}
