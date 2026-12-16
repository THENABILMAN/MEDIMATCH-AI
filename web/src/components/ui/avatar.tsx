import { cn } from '../../lib/cn'
import { StitchedText } from './embroidery'

const HONORIFIC = /^(dr|prof|mr|mrs|ms)\.?\s+/i

function initials(name: string): string {
  const parts = name.replace(/\[[^\]]*\]/g, '').trim().replace(HONORIFIC, '').trim().split(/\s+/)
  return parts
    .slice(0, 2)
    .map((part) => Array.from(part)[0] ?? '')
    .join('')
    .toUpperCase()
}

interface AvatarProps {
  name: string
  /** Embroiders the initials. For lists of one page at most, because each is sewn on its own */
  stitched?: boolean
  className?: string
}

// Each name keeps its own cloth
const CLOTHS = ['bg-rose', 'bg-action', 'bg-thread']
const clothFor = (name: string) =>
  CLOTHS[Array.from(name).reduce((sum, letter) => sum + (letter.codePointAt(0) ?? 0), 0) % CLOTHS.length]

export function Avatar({ name, stitched, className }: AvatarProps) {
  return (
    <span
      aria-hidden
      className={cn(
        'inline-flex size-10 shrink-0 items-center justify-center rounded-xl bg-primary-tint body-4 text-primary',
        stitched && cn(clothFor(name), 'text-primary-pressed'),
        className
      )}
    >
      {stitched ? <StitchedText>{initials(name)}</StitchedText> : initials(name)}
    </span>
  )
}
