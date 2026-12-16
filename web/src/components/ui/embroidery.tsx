import { useEffect, useRef, type ReactNode } from 'react'
import { cn } from '../../lib/cn'
import { sew } from '../../stitch/client'
import type { Motif, Piece } from '../../stitch/scene'

const SETTLE_MS = 120
const REVEAL_MS = 1400
const CHANGE_MS = 700
const CURVE = 'cubic-bezier(0.22, 1, 0.36, 1)'

const prefersStill = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false

function paint(canvas: HTMLCanvasElement, bitmap: ImageBitmap) {
  canvas.width = bitmap.width
  canvas.height = bitmap.height
  canvas.getContext('2d')?.drawImage(bitmap, 0, 0)
  bitmap.close()
}

/** The old stitches fade out over the new ones, so a petal seems to be sewn in. */
function fadeFrom(canvas: HTMLCanvasElement) {
  const old = canvas.cloneNode() as HTMLCanvasElement
  old.getContext('2d')?.drawImage(canvas, 0, 0)
  canvas.after(old)
  const fade = old.animate([{ opacity: 1 }, { opacity: 0 }], { duration: CHANGE_MS, easing: CURVE })
  fade.onfinish = () => old.remove()
  fade.oncancel = () => old.remove()
}

/** Marks where a motif goes. Put it on any element inside a Cloth. */
export function motif(piece: Motif) {
  return { 'data-motif': JSON.stringify(piece) }
}

function readPieces(root: HTMLElement): Piece[] {
  const origin = root.getBoundingClientRect()
  // A card that is scaled by its scroll effect still measures at its real size
  const scale = origin.width / root.offsetWidth || 1
  return [...root.querySelectorAll<HTMLElement>('[data-motif]')].flatMap((element) => {
    const box = element.getBoundingClientRect()
    if (box.width === 0 || box.height === 0) return []
    return {
      ...(JSON.parse(element.dataset.motif ?? '{}') as Motif),
      x: Math.round((box.left - origin.left) / scale),
      y: Math.round((box.top - origin.top) / scale),
      w: Math.round(box.width / scale),
      h: Math.round(box.height / scale),
    }
  })
}

/**
 * Indigo cloth, hand sewn around whatever it holds. Each child marked with `motif()` is measured on the page
 * and embroidered in its place, and kantha rounds echo out from all of them. It is decoration only.
 */
export function Cloth({ children, className }: { children?: ReactNode; className?: string }) {
  const root = useRef<HTMLDivElement>(null)
  const canvas = useRef<HTMLCanvasElement>(null)
  const refresh = useRef<() => void>(() => {})

  useEffect(() => {
    const element = root.current
    const surface = canvas.current
    if (!element || !surface || typeof ResizeObserver === 'undefined') return
    let timer = 0
    let latest = ''
    let drawn = ''
    let gone = false

    async function draw() {
      const pieces = readPieces(element!)
      const scene = { kind: 'cloth', W: element!.offsetWidth, H: element!.offsetHeight, pieces } as const
      const wanted = JSON.stringify(scene)
      if (wanted === latest) {
        if (latest === drawn) surface!.dataset.ready = ''
        return
      }
      latest = wanted
      const bitmap = await sew(scene)
      // A newer layout was asked for while this one was being sewn
      if (gone || wanted !== latest) return
      if (bitmap) {
        const first = surface!.dataset.sewn === undefined
        const still = prefersStill()
        if (!first && !still) fadeFrom(surface!)
        paint(surface!, bitmap)
        surface!.dataset.sewn = ''
        if (first && !still) {
          const heart = pieces.find((piece) => piece.kind !== 'quiet') ?? { x: 0, y: 0, w: scene.W, h: scene.H }
          const at = `at ${heart.x + heart.w / 2}px ${heart.y + heart.h / 2}px`
          const reach = Math.hypot(scene.W, scene.H)
          // Sewn outwards from the heart of the picture, the way a kantha is made
          surface!.animate([{ clipPath: `circle(0px ${at})` }, { clipPath: `circle(${reach}px ${at})` }], {
            duration: REVEAL_MS,
            easing: CURVE,
          })
        }
      }
      drawn = wanted
      surface!.dataset.ready = ''
    }

    refresh.current = () => {
      delete surface.dataset.ready
      window.clearTimeout(timer)
      timer = window.setTimeout(() => void draw(), SETTLE_MS)
    }
    const observer = new ResizeObserver(() => refresh.current())
    observer.observe(element)
    void document.fonts?.ready.then(() => refresh.current())
    return () => {
      gone = true
      window.clearTimeout(timer)
      observer.disconnect()
    }
  }, [])

  // What the cloth holds may have changed. Nothing is sewn again unless it has
  useEffect(() => refresh.current())

  return (
    <div ref={root} className={cn('relative isolate overflow-hidden bg-primary text-white', className)}>
      <div aria-hidden className="pointer-events-none absolute inset-0 -z-10 [&>canvas]:absolute [&>canvas]:inset-0 [&>canvas]:size-full">
        <canvas ref={canvas} data-stitches />
      </div>
      {children}
    </div>
  )
}

/** One line of text in satin stitch. The real text stays underneath for search, selection and screen readers. */
export function StitchedText({ children, className }: { children: string; className?: string }) {
  const root = useRef<HTMLSpanElement>(null)
  const canvas = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const element = root.current
    const surface = canvas.current
    if (!element || !surface || typeof ResizeObserver === 'undefined') return
    let timer = 0
    let latest = ''
    let gone = false

    async function draw() {
      delete element!.dataset.sewn
      const style = getComputedStyle(element!)
      const size = parseFloat(style.fontSize)
      const pad = Math.ceil(size * 0.2)
      const scene = {
        kind: 'words',
        W: element!.offsetWidth + pad * 2,
        H: element!.offsetHeight + pad * 2,
        pad,
        text: children,
        size,
        spacing: parseFloat(style.letterSpacing) || 0,
        weight: style.fontWeight,
        colour: hex(style.getPropertyValue('--stitch').trim() || style.color),
      } as const
      const wanted = JSON.stringify(scene)
      if (wanted !== latest) {
        latest = wanted
        const bitmap = await sew(scene)
        if (gone || wanted !== latest) return
        if (bitmap) {
          Object.assign(surface!.style, { inset: `-${pad}px`, width: `${scene.W}px`, height: `${scene.H}px` })
          paint(surface!, bitmap)
          surface!.dataset.sewn = ''
        }
      }
      if (surface!.dataset.sewn !== undefined) element!.dataset.sewn = ''
      surface!.dataset.ready = ''
    }

    const schedule = () => {
      window.clearTimeout(timer)
      timer = window.setTimeout(() => void draw(), SETTLE_MS)
    }
    const observer = new ResizeObserver(schedule)
    observer.observe(element)
    void document.fonts?.ready.then(schedule)
    return () => {
      gone = true
      window.clearTimeout(timer)
      observer.disconnect()
    }
  }, [children])

  return (
    <span ref={root} className={cn('group/words relative inline-block whitespace-nowrap [font-stretch:100%]', className)}>
      <span className="group-data-[sewn]/words:opacity-0">{children}</span>
      <canvas ref={canvas} data-stitches aria-hidden className="pointer-events-none absolute max-w-none" />
    </span>
  )
}

/** `rgb(35, 44, 156)` as `#232c9c`, which is what the stitches take. */
function hex(colour: string): string {
  if (colour.startsWith('#')) return colour
  const parts = colour.match(/[\d.]+/g)?.slice(0, 3) ?? []
  return parts.length === 3 ? `#${parts.map((part) => Math.round(Number(part)).toString(16).padStart(2, '0')).join('')}` : '#ffffff'
}
