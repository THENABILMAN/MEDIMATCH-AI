import type { ReactNode } from 'react'
import { cn } from '../../lib/cn'
import type { Picture } from '../../stitch/scene'
import { StitchEdge } from './stitch'
import { Patch } from './masthead'

interface EmptyStateProps {
  title: string
  description: string
  action?: ReactNode
  illustration?: Picture
  className?: string
}

export function EmptyState({ title, description, action, illustration, className }: EmptyStateProps) {
  return (
    <div className={cn('relative flex flex-col gap-6 rounded-2xl bg-surface p-6 sm:flex-row sm:items-center md:p-8', className)}>
      <StitchEdge />
      {illustration && <Patch art={{ kind: illustration }} />}
      <div className="min-w-0">
        <h2 className="heading-5">{title}</h2>
        <p className="prose-width mt-1 text-muted">{description}</p>
        {action && <div className="mt-4">{action}</div>}
      </div>
    </div>
  )
}
