import type { Point, Surface } from './thread'

/*
 * Kantha rounds echo outwards from a shape. The distance to the shape is worked out for every cell of a
 * coarse grid, and each round is the line where that distance is the same.
 */
export const CELL = 2

export interface Mask {
  cells: Uint8Array
  w: number
  h: number
}

export function maskOf(draw: (surface: Surface) => void, W: number, H: number): Mask {
  const w = Math.ceil(W / CELL)
  const h = Math.ceil(H / CELL)
  const x = new OffscreenCanvas(w, h).getContext('2d', { willReadFrequently: true })!
  x.scale(1 / CELL, 1 / CELL)
  draw(x)
  const pixels = x.getImageData(0, 0, w, h).data
  const cells = new Uint8Array(w * h)
  for (let i = 0; i < cells.length; i++) cells[i] = pixels[i * 4 + 3] > 127 ? 1 : 0
  return { cells, w, h }
}

export function inverse({ cells, w, h }: Mask): Mask {
  return { cells: cells.map((cell) => (cell ? 0 : 1)), w, h }
}

const FAR = 1e12

/** Squared distances along one line of cells (Felzenszwalb and Huttenlocher). */
function distanceLine(f: Float64Array): Float64Array {
  const n = f.length
  const out = new Float64Array(n)
  const v = new Int32Array(n)
  const z = new Float64Array(n + 1)
  let k = 0
  z[0] = -FAR
  z[1] = FAR
  for (let q = 1; q < n; q++) {
    const meet = () => (f[q] + q * q - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k])
    let s = meet()
    while (k > 0 && s <= z[k]) {
      k--
      s = meet()
    }
    k++
    v[k] = q
    z[k] = s
    z[k + 1] = FAR
  }
  k = 0
  for (let q = 0; q < n; q++) {
    while (z[k + 1] < q) k++
    out[q] = (q - v[k]) ** 2 + f[v[k]]
  }
  return out
}

/** How many cells each cell is from the shape. */
export function distance({ cells, w, h }: Mask): Float32Array {
  const f = new Float64Array(w * h)
  for (let i = 0; i < f.length; i++) f[i] = cells[i] ? 0 : FAR
  const column = new Float64Array(h)
  for (let i = 0; i < w; i++) {
    for (let j = 0; j < h; j++) column[j] = f[j * w + i]
    const done = distanceLine(column)
    for (let j = 0; j < h; j++) f[j * w + i] = done[j]
  }
  for (let j = 0; j < h; j++) f.set(distanceLine(f.slice(j * w, j * w + w)), j * w)
  return Float32Array.from(f, Math.sqrt)
}

/** Averages every line of cells over a window of `r` either side. */
function average(from: Float32Array, n: number, lines: number, step: number, next: number, r: number): Float32Array {
  const out = new Float32Array(from.length)
  for (let line = 0; line < lines; line++) {
    const start = line * next
    let sum = 0
    let count = 0
    for (let i = 0; i < Math.min(r, n); i++) {
      sum += from[start + i * step]
      count++
    }
    for (let i = 0; i < n; i++) {
      if (i + r < n) {
        sum += from[start + (i + r) * step]
        count++
      }
      if (i - r - 1 >= 0) {
        sum -= from[start + (i - r - 1) * step]
        count--
      }
      out[start + i * step] = sum / count
    }
  }
  return out
}

/** Softens corners, so the rounds bend the way thread does. */
export function soften(field: Float32Array, w: number, h: number, r: number): Float32Array {
  let out = field
  for (let k = 0; k < 2; k++) out = average(average(out, w, h, 1, w, r), h, w, w, 1, r)
  return out
}

/** The lines where the field crosses a level, as paths in page units. */
export function contours(field: Float32Array, w: number, h: number, level: number): Point[][] {
  const links = new Map<number, number[]>()
  const points = new Map<number, Point>()

  const join = (from: number, to: number) => {
    const known = links.get(from)
    if (known) known.push(to)
    else links.set(from, [to])
  }
  const link = (a: number, b: number) => {
    join(a, b)
    join(b, a)
  }
  // Where the line crosses the side of a cell that runs right or down from (i, j)
  const crossing = (i: number, j: number, down: 0 | 1) => {
    const key = (j * w + i) * 2 + down
    if (!points.has(key)) {
      const a = field[j * w + i]
      const b = down ? field[(j + 1) * w + i] : field[j * w + i + 1]
      const t = (level - a) / (b - a)
      points.set(key, down ? [i * CELL, (j + t) * CELL] : [(i + t) * CELL, j * CELL])
    }
    return key
  }

  for (let j = 0; j < h - 1; j++) {
    for (let i = 0; i < w - 1; i++) {
      const a = field[j * w + i] > level
      const b = field[j * w + i + 1] > level
      const c = field[(j + 1) * w + i + 1] > level
      const d = field[(j + 1) * w + i] > level
      if (a === b && b === c && c === d) continue
      const crossed: number[] = []
      if (a !== b) crossed.push(crossing(i, j, 0))
      if (b !== c) crossed.push(crossing(i + 1, j, 1))
      if (c !== d) crossed.push(crossing(i, j + 1, 0))
      if (d !== a) crossed.push(crossing(i, j, 1))
      link(crossed[0], crossed[1])
      if (crossed.length === 4) link(crossed[2], crossed[3])
    }
  }

  const used = new Set<number>()
  const walk = (start: number): Point[] => {
    const path = [start]
    used.add(start)
    let current = start
    for (;;) {
      const next = links.get(current)!.find((key) => !used.has(key))
      if (next === undefined) break
      used.add(next)
      path.push(next)
      current = next
    }
    if (path.length > 3 && links.get(current)!.includes(start)) path.push(start)
    return path.map((key) => points.get(key)!)
  }
  const paths: Point[][] = []
  // Open lines start at their loose end, then the closed ones
  for (const [key, joined] of links) if (joined.length === 1 && !used.has(key)) paths.push(walk(key))
  for (const key of links.keys()) if (!used.has(key)) paths.push(walk(key))
  return paths
}
