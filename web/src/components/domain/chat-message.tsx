import { Sparkle } from '@phosphor-icons/react'
import { useTranslation } from 'react-i18next'
import { formatTime } from '../../lib/format'
import type { ChatMessage as ChatMessageType } from '../../types'
import { CrisisNotice } from './crisis-notice'
import { EmergencyNotice } from './emergency-notice'
import { RecommendationList } from './recommendation-list'

export function ChatMessage({ message }: { message: ChatMessageType }) {
  const { t, i18n } = useTranslation()
  const time = formatTime(message.created_at, i18n.language)

  if (message.sender === 'patient') {
    return (
      <article aria-label={t('chat.youSaid')} className="ml-auto max-w-[85%]">
        <p className="rounded-2xl rounded-br-md bg-primary px-4 py-3 whitespace-pre-line text-white">{message.content}</p>
        <p className="mt-1 text-right caption-5 text-muted tabular">{time}</p>
      </article>
    )
  }

  if (message.metadata?.safety_kind === 'self_harm') return <CrisisNotice message={message.content} />
  if (message.metadata?.is_emergency) return <EmergencyNotice message={message.content} />

  const recommendations = message.metadata?.recommendations ?? []

  return (
    <article aria-label={t('chat.assistantSaid')}>
      <div className="max-w-[60ch]">
        <p className="flex items-center gap-1 body-5 text-ai">
          <Sparkle aria-hidden weight="fill" className="size-4" />
          <span>Medi</span>
          <span aria-hidden>·</span>
          <span>{t('chat.aiLabel')}</span>
        </p>
        <p className="mt-1 whitespace-pre-line body-7">{message.content.replaceAll('**', '')}</p>
      </div>
      {recommendations.length > 0 && <RecommendationList recommendations={recommendations} />}
      <p className="mt-1 caption-5 text-muted tabular">{time}</p>
    </article>
  )
}
