import type { ReactNode } from 'react'
import { cn } from '../../lib/cn'
import type { Motif } from '../../stitch/scene'
import { Cloth, motif } from './embroidery'

interface MastheadProps {
  title: string
  description?: string
  /** What is sewn beside the words. It says what the page is about, so each page has its own */
  art: Motif
  children?: ReactNode
  /** 'h2' where the page already has its title */
  as?: 'h1' | 'h2'
  className?: string
}

/** The top of a patient's main pages: the title and the first thing to do, on stitched cloth. */
export function Masthead({ title, description, art, children, as: Heading = 'h1', className }: MastheadProps) {
  return (
    <Cloth className={cn('mb-6 rounded-2xl p-6 md:p-10', className)}>
      <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-6 md:gap-x-12">
        <Heading className="heading-4 md:self-end md:heading-2" {...motif({ kind: 'quiet' })}>
          {title}
        </Heading>
        <div className="size-20 md:row-span-2 md:mr-6 md:size-40 lg:size-48" {...motif(art)} />
        <div className="col-span-2 md:col-span-1 md:self-start" {...motif({ kind: 'quiet' })}>
          {description && <p className="prose-width mt-4 body-7 md:mt-2">{description}</p>}
          {children && <div className="mt-6">{children}</div>}
        </div>
      </div>
    </Cloth>
  )
}

/** A small square of cloth with one picture on it. */
export function Patch({ art, className }: { art: Motif; className?: string }) {
  return (
    <Cloth className={cn('flex size-24 shrink-0 items-center justify-center rounded-2xl', className)}>
      <span className="block size-14" {...motif(art)} />
    </Cloth>
  )
}
