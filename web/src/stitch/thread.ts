/*
 * Nakshi kantha, sewn one thread at a time on a canvas. These are the basic stitches.
 * Everything is drawn from a fixed seed, so the same scene always looks the same.
 */
export type Point = [number, number]
export type Surface = OffscreenCanvasRenderingContext2D

export const CLOTH = '#232c9c'
export const DEEP = '#181e70'
export const GOLD = '#ffb21a'
export const ROSE = '#ff6a9a'
export const WHITE = '#ffffff'
const NIGHT = '#101450'

let state = 1
export function seed(value: number) {
  state = value * 7919
}
function random(): number {
  state = (state + 0x6d2b79f5) | 0
  let t = Math.imul(state ^ (state >>> 15), 1 | state)
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296
}

export function mix(from: string, to: string, amount: number): string {
  const channels = (hex: string) => [1, 3, 5].map((start) => parseInt(hex.slice(start, start + 2), 16))
  const [a, b] = [channels(from), channels(to)]
  const t = Math.min(1, Math.max(0, amount))
  return `#${a
    .map((value, i) =>
      Math.round(value + (b[i] - value) * t)
        .toString(16)
        .padStart(2, '0')
    )
    .join('')}`
}

/** One thread: its shadow on the cloth, its body, then the light along its top. */
function thread(x: Surface, [ax, ay]: Point, [bx, by]: Point, colour: string, width = 2.6, shadow = 0.35) {
  const line = (dx: number, dy: number) => {
    x.beginPath()
    x.moveTo(ax + dx, ay + dy)
    x.lineTo(bx + dx, by + dy)
    x.stroke()
  }
  x.lineWidth = width
  x.strokeStyle = `rgba(8,10,50,${shadow})`
  line(0.5, 1.5)
  x.strokeStyle = colour
  line(0, 0)
  if (width > 1.6) {
    x.strokeStyle = 'rgba(255,255,255,.28)'
    x.lineWidth = width * 0.28
    line(0, -width * 0.2)
  }
}

/** Walks along a path by distance. */
export function sampler(path: Point[]) {
  const reached = [0]
  for (let i = 1; i < path.length; i++) {
    reached.push(reached[i - 1] + Math.hypot(path[i][0] - path[i - 1][0], path[i][1] - path[i - 1][1]))
  }
  let k = 1
  const at = (distance: number): Point => {
    while (k < path.length - 1 && reached[k] < distance) k++
    while (k > 1 && reached[k - 1] > distance) k--
    const t = (distance - reached[k - 1]) / (reached[k] - reached[k - 1] || 1)
    return [
      path[k - 1][0] + (path[k][0] - path[k - 1][0]) * t,
      path[k - 1][1] + (path[k][1] - path[k - 1][1]) * t,
    ]
  }
  return { length: reached[reached.length - 1], at }
}

interface RunningOptions {
  colour: string | ((x: number, y: number) => string)
  length?: number
  gap?: number
  width?: number
  shadow?: number
}

/** The kantha stitch: short dashes along a path, none quite the same length. */
export function running(
  x: Surface,
  path: Point[],
  { colour, length = 11, gap = 6, width = 2.6, shadow }: RunningOptions
) {
  if (path.length < 2) return
  const line = sampler(path)
  if (line.length < length) return
  let at = random() * (length + gap)
  while (at < line.length) {
    const size = length * (0.82 + random() * 0.36)
    const a = line.at(at)
    const b = line.at(Math.min(line.length, at + size))
    const shade = typeof colour === 'function' ? colour((a[0] + b[0]) / 2, (a[1] + b[1]) / 2) : colour
    thread(x, a, b, shade, width, shadow)
    at += size + gap * (0.8 + random() * 0.4)
  }
}

interface SatinOptions {
  colour: string
  angle?: number
  gap?: number
  /** The longest a thread runs before a new one starts */
  longest?: number
  /** How much the shade changes from thread to thread */
  vary?: number
}

/** The filling stitch: covers any drawn shape with close parallel threads. */
export function satin(
  x: Surface,
  draw: (mask: Surface) => void,
  W: number,
  H: number,
  { colour, angle = -0.35, gap = 2.3, longest = 34, vary = 0.12 }: SatinOptions
) {
  const R = 2
  const w = Math.ceil(W * R)
  const h = Math.ceil(H * R)
  if (w < 1 || h < 1) return
  const mask = new OffscreenCanvas(w, h).getContext('2d', { willReadFrequently: true })!
  mask.scale(R, R)
  draw(mask)
  const pixels = mask.getImageData(0, 0, w, h).data
  const inside = (px: number, py: number) => {
    const i = Math.round(px * R)
    const j = Math.round(py * R)
    return i >= 0 && j >= 0 && i < w && j < h && pixels[(j * w + i) * 4 + 3] > 127
  }

  const [dx, dy] = [Math.cos(angle), Math.sin(angle)]
  const reach = Math.hypot(W, H) / 2
  let row = 0
  for (let n = -reach; n < reach; n += gap, row++) {
    const point = (t: number): Point => [W / 2 - dy * n + dx * t, H / 2 + dx * n + dy * t]
    let start: number | null = null
    for (let t = -reach; t < reach; t += 0.5) {
      const on = inside(...point(t))
      if (on && start === null) start = t
      if (start === null || (on && t - start <= longest + ((row * 13) % 17))) continue
      if (t - start > 1.2) {
        const shade = mix(colour, random() > 0.5 ? WHITE : NIGHT, random() * vary)
        thread(x, point(start + 0.6), point(t - 1), shade, gap, 0.3)
      }
      start = on ? t : null
    }
  }
}

/** A smooth curve through a few points. */
export function spline(points: Point[], closed = true): Point[] {
  const n = points.length
  const get = (k: number) => (closed ? points[(k + n) % n] : points[Math.max(0, Math.min(n - 1, k))])
  const out: Point[] = []
  for (let i = 0; i < (closed ? n : n - 1); i++) {
    const [a, b, c, d] = [get(i - 1), get(i), get(i + 1), get(i + 2)]
    for (let step = 0; step < 20; step++) {
      const t = step / 20
      const axis = (k: 0 | 1) =>
        0.5 *
        (2 * b[k] +
          (c[k] - a[k]) * t +
          (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * t * t +
          (3 * b[k] - a[k] - 3 * c[k] + d[k]) * t * t * t)
      out.push([axis(0), axis(1)])
    }
  }
  if (!closed) out.push(points[n - 1])
  return out
}

export function polygon(x: Surface, points: Point[]) {
  x.beginPath()
  points.forEach(([px, py], i) => (i ? x.lineTo(px, py) : x.moveTo(px, py)))
  x.closePath()
  x.fill()
}

export function circle([cx, cy]: Point, r: number): Point[] {
  return Array.from({ length: 73 }, (_, i) => {
    const t = (i / 72) * 2 * Math.PI
    return [cx + Math.cos(t) * r, cy + Math.sin(t) * r]
  })
}

/** Satin stitch over one polygon, worked out only as large as the polygon is. */
export function satinShape(x: Surface, shape: Point[], options: SatinOptions) {
  const xs = shape.map((p) => p[0])
  const ys = shape.map((p) => p[1])
  const left = Math.floor(Math.min(...xs)) - 2
  const top = Math.floor(Math.min(...ys)) - 2
  x.save()
  x.translate(left, top)
  satin(
    x,
    (mask) => {
      mask.translate(-left, -top)
      polygon(mask, shape)
    },
    Math.ceil(Math.max(...xs)) + 2 - left,
    Math.ceil(Math.max(...ys)) + 2 - top,
    options
  )
  x.restore()
}
