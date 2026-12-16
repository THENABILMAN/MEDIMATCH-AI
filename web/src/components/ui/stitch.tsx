import { cn } from '../../lib/cn'

/*
 * Nakshi kantha stitching, drawn as plain SVG so it costs nothing to load and scales with its box.
 * It is decoration only: screen readers skip it and it never takes a click.
 */
const STITCH = { fill: 'none', stroke: 'currentColor', strokeWidth: 2, strokeLinecap: 'round' } as const

/** A running stitch just inside the edge of a `relative` parent. Set its colour with a text colour. */
export function StitchEdge({ className, radius = 8 }: { className?: string; radius?: number }) {
  return (
    <svg aria-hidden focusable="false" className={cn('pointer-events-none absolute inset-0 size-full text-thread', className)}>
      <rect
        x="6"
        y="6"
        rx={radius}
        strokeDasharray="7 6"
        style={{ width: 'calc(100% - 12px)', height: 'calc(100% - 12px)' }}
        {...STITCH}
      />
    </svg>
  )
}
