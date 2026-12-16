import { CELL, contours, distance, inverse, maskOf, soften } from './field'
import {
  circle,
  CLOTH,
  DEEP,
  GOLD,
  mix,
  polygon,
  ROSE,
  running,
  sampler,
  satin,
  satinShape,
  seed,
  spline,
  WHITE,
  type Point,
  type Surface,
} from './thread'

export interface Box {
  x: number
  y: number
  w: number
  h: number
}

export type Picture = 'record' | 'capsule' | 'calendar' | 'chat' | 'search' | 'parcel' | 'person'

/** What a piece of cloth holds. */
export type Motif =
  | { kind: 'quiet' } // Kept free of stitches, so text on it can be read
  | { kind: 'face' }
  | { kind: 'end' } // Where the gold thread that leaves the face is tied off
  | { kind: 'lotus'; done: number }
  | { kind: 'numeral'; text: string }
  | { kind: 'queue'; now: number; you: number; ahead: number }
  | { kind: 'steps'; done: number; total: number } // A thread running down past each step of a job
  | { kind: Picture }
/** Each motif sits where its element is on the page, and the rounds echo around it. */
export type Piece = Box & Motif

export interface ClothScene {
  kind: 'cloth'
  W: number
  H: number
  pieces: Piece[]
}

/** Words embroidered over a real line of text, which stays on the page for anyone who cannot see a canvas. */
export interface WordsScene {
  kind: 'words'
  W: number
  H: number
  pad: number
  text: string
  size: number
  spacing: number
  weight: string
  colour: string
}
export type Scene = ClothScene | WordsScene

export const PETALS = 8

const FONT = '"Anek Latin", "Anek Bangla", sans-serif'
const THREAD = '#8e97ff'
const FAR_THREAD = '#3640b4'

/** A face in profile, looking left, in a 640 by 800 box. */
const FACE_WIDTH = 640
const FACE = [
  335, 28, 250, 38, 180, 74, 138, 128, 122, 180, 113, 214, 121, 240, 112, 268, 94, 300, 66, 334, 64, 350, 88, 360, 106,
  368, 99, 384, 88, 397, 96, 410, 103, 414, 93, 425, 95, 440, 109, 452, 106, 472, 110, 498, 132, 520, 172, 526, 214,
  530, 244, 556, 254, 600, 244, 648, 196, 692, 110, 730, 40, 790, 10, 900, 660, 900, 645, 800, 600, 730, 520, 690, 478,
  640, 468, 580, 486, 520, 524, 452, 548, 370, 552, 280, 532, 190, 488, 110, 418, 50,
]
const FACE_ROUNDS = [WHITE, WHITE, ROSE, GOLD, '#c9cefc', '#8e97ff', '#7a84f5', '#6a74ec', '#5a64dc']

function pairs(flat: number[]): Point[] {
  return Array.from({ length: flat.length / 2 }, (_, i) => [flat[i * 2], flat[i * 2 + 1]])
}

function facePlace(box: Box) {
  const scale = box.w / FACE_WIDTH
  return {
    scale,
    outline: spline(pairs(FACE)).map(([a, b]): Point => [box.x + a * scale, box.y + b * scale]),
    centre: [box.x + 345 * scale, box.y + 228 * scale] as Point,
    bloom: 112 * scale,
  }
}

/** The lotus at the heart of most kanthas. Petals still to come are only outlined. */
function lotus(
  x: Surface,
  centre: Point,
  r: number,
  options: { petals?: number; done?: number; outer?: string } = {}
) {
  const { petals = PETALS, outer = ROSE } = options
  const done = options.done ?? petals
  const [cx, cy] = centre
  const petal = (angle: number, from: number, to: number, wide: number): Point[] => {
    const side = Array.from({ length: 41 }, (_, i): Point => {
      const t = i / 40
      return [from + (to - from) * t, 4.36 * Math.pow(t, 0.7) * Math.pow(1 - t, 1.5) * wide]
    })
    const both = [...side, ...[...side].reverse().map(([u, v]): Point => [u, -v])]
    return both.map(([u, v]) => [
      cx + u * Math.cos(angle) - v * Math.sin(angle),
      cy + u * Math.sin(angle) + v * Math.cos(angle),
    ])
  }
  // A small flower needs finer thread
  const fine = Math.min(1, Math.max(0.5, r / 90))
  const sew = (shape: Point[], angle: number, colour: string) =>
    satinShape(x, shape, { colour, angle: angle + Math.PI / 2 + 0.25, gap: 2.3 * fine, longest: 60 })

  for (let k = 0; k < petals; k++) {
    const angle = -Math.PI / 2 + (k * 2 * Math.PI) / petals
    const shape = petal(angle, r * 0.36, r, r * Math.min(0.27, 2.1 / petals))
    if (k < done) sew(shape, angle, outer)
    running(x, [...shape, shape[0]], {
      length: r * 0.05 + 2,
      gap: r * 0.03 + 2,
      width: 1.9 * fine,
      colour: k < done ? '#ffd9e6' : THREAD,
      shadow: 0.15,
    })
  }
  for (let k = 0; k < petals; k++) {
    const angle = -Math.PI / 2 + ((k + 0.5) * 2 * Math.PI) / petals
    const shape = petal(angle, r * 0.16, r * 0.58, r * 0.13)
    if (k < done) sew(shape, angle, GOLD)
    else running(x, [...shape, shape[0]], { length: 4, gap: 4, width: 1.6 * fine, colour: THREAD, shadow: 0.1 })
  }
  if (done > 0) satinShape(x, circle(centre, r * 0.15), { colour: WHITE, angle: 0.25, gap: 2.3 * fine })
}

function setFont(x: Surface, size: number, weight: string, stretch: CanvasFontStretch) {
  x.font = `${weight} ${size}px ${FONT}`
  x.fontStretch = stretch
}

/** The largest size at which the text fits its box, and where it starts. */
function fitText(x: Surface, text: string, box: Box) {
  setFont(x, 100, '800', 'expanded')
  const ink = x.measureText(text)
  const wide = ink.actualBoundingBoxLeft + ink.actualBoundingBoxRight
  const tall = ink.actualBoundingBoxAscent + ink.actualBoundingBoxDescent
  const scale = Math.min(box.w / wide, box.h / tall)
  return {
    size: scale * 100,
    left: box.x + (box.w - wide * scale) / 2 + ink.actualBoundingBoxLeft * scale,
    base: box.y + (box.h - tall * scale) / 2 + ink.actualBoundingBoxAscent * scale,
  }
}

function drawText(x: Surface, text: string, box: Box) {
  const { size, left, base } = fitText(x, text, box)
  setFont(x, size, '800', 'expanded')
  x.fillText(text, left, base)
}

function numeral(x: Surface, text: string, box: Box, colour: string) {
  const { size } = fitText(x, text, box)
  x.save()
  x.translate(box.x - 4, box.y - 4)
  satin(x, (mask) => drawText(mask, text, { ...box, x: 4, y: 4 }), box.w + 8, box.h + 8, {
    colour,
    gap: Math.max(1.4, Math.min(3.8, size * 0.022)),
    angle: -0.5,
    longest: Math.max(12, size * 0.3),
    vary: 0.14,
  })
  x.restore()
}

function roundedRect(x0: number, y0: number, w: number, h: number, r: number): Point[] {
  const corner = (cx: number, cy: number, from: number) =>
    Array.from({ length: 11 }, (_, i): Point => {
      const t = from + (i / 10) * (Math.PI / 2)
      return [cx + Math.cos(t) * r, cy + Math.sin(t) * r]
    })
  return [
    ...corner(x0 + w - r, y0 + r, -Math.PI / 2),
    ...corner(x0 + w - r, y0 + h - r, 0),
    ...corner(x0 + r, y0 + h - r, Math.PI / 2),
    ...corner(x0 + r, y0 + r, Math.PI),
  ]
}

const TILT = -0.7
const tilted = (points: Point[]): Point[] =>
  points.map(([a, b]) => [
    50 + (a - 50) * Math.cos(TILT) - (b - 50) * Math.sin(TILT),
    50 + (a - 50) * Math.sin(TILT) + (b - 50) * Math.cos(TILT),
  ])

/** Small pictures in satin stitch, each in a 100 by 100 box. */
const PICTURES: Record<Picture, { shape: Point[]; colour: string; angle: number }[]> = {
  record: [
    { shape: roundedRect(18, 4, 64, 92, 8), colour: WHITE, angle: -0.4 },
    { shape: roundedRect(44, 17, 12, 36, 2), colour: ROSE, angle: 0.5 },
    { shape: roundedRect(32, 29, 36, 12, 2), colour: ROSE, angle: 0.5 },
    { shape: roundedRect(30, 65, 40, 6, 2), colour: CLOTH, angle: 0.2 },
    { shape: roundedRect(30, 77, 26, 6, 2), colour: CLOTH, angle: 0.2 },
  ],
  capsule: [
    { shape: tilted(roundedRect(2, 28, 96, 44, 22)), colour: WHITE, angle: 0.9 },
    // The two left corners of the same capsule, closed straight down the middle
    { shape: tilted([...roundedRect(2, 28, 96, 44, 22).slice(22), [50, 28], [50, 72]]), colour: GOLD, angle: 0.9 },
  ],
  calendar: [
    { shape: roundedRect(8, 14, 84, 80, 10), colour: WHITE, angle: -0.4 },
    { shape: roundedRect(8, 14, 84, 24, 9), colour: ROSE, angle: 0.5 },
    { shape: roundedRect(24, 4, 10, 20, 4), colour: GOLD, angle: 0.2 },
    { shape: roundedRect(66, 4, 10, 20, 4), colour: GOLD, angle: 0.2 },
    { shape: roundedRect(50, 56, 26, 24, 4), colour: GOLD, angle: 0.9 },
  ],
  chat: [
    { shape: roundedRect(24, 6, 74, 54, 18), colour: ROSE, angle: 0.5 },
    { shape: [[10, 66], [40, 66], [12, 98]], colour: WHITE, angle: -0.4 },
    { shape: roundedRect(2, 32, 74, 50, 17), colour: WHITE, angle: -0.4 },
    { shape: circle([21, 57], 6), colour: CLOTH, angle: 0.2 },
    { shape: circle([39, 57], 6), colour: CLOTH, angle: 0.2 },
    { shape: circle([57, 57], 6), colour: CLOTH, angle: 0.2 },
  ],
  search: [
    { shape: [[58, 70], [70, 58], [98, 86], [86, 98]], colour: GOLD, angle: -0.2 },
    { shape: circle([40, 40], 38), colour: WHITE, angle: -0.4 },
    { shape: circle([40, 40], 25), colour: DEEP, angle: 0.5 },
    { shape: roundedRect(34, 25, 12, 30, 2), colour: ROSE, angle: 0.5 },
    { shape: roundedRect(25, 34, 30, 12, 2), colour: ROSE, angle: 0.5 },
  ],
  parcel: [
    { shape: roundedRect(6, 26, 88, 68, 6), colour: GOLD, angle: -0.4 },
    { shape: roundedRect(2, 10, 96, 24, 6), colour: ROSE, angle: 0.5 },
    { shape: roundedRect(42, 10, 16, 84, 2), colour: WHITE, angle: 0.2 },
  ],
  person: [
    { shape: roundedRect(10, 56, 80, 42, 21), colour: ROSE, angle: 0.5 },
    { shape: circle([50, 29], 25), colour: WHITE, angle: -0.4 },
  ],
}
const inBox = (points: Point[], box: Box): Point[] =>
  points.map(([a, b]) => [box.x + (a / 100) * box.w, box.y + (b / 100) * box.h])

const MOST_KNOTS = 7
const ACROSS = [-0.1, 0.1, 0.06, 0.28, 0.2, 0.72, 0.34, 0.78, 0.48, 0.5, 0.62, 0.26, 0.76, 0.46, 0.88, 0.7, 1.1, 0.3]
const DOWN = [0.1, -0.12, 0.3, 0.06, 0.7, 0.2, 0.72, 0.36, 0.36, 0.52, 0.3, 0.68, 0.66, 0.84, 0.95, 1.12]

/** Where everyone in the queue sits. The thread runs across a wide box and down a narrow one. */
function queuePlace(box: Box, ahead: number) {
  const wide = box.w > box.h * 1.4
  const path = spline(
    pairs(wide ? ACROSS : DOWN).map(([a, b]): Point => [box.x + a * box.w, box.y + b * box.h]),
    false
  )
  const line = sampler(path)
  const size = wide ? Math.min(box.h * 0.26, box.w * 0.075, 96) : Math.min(box.w * 0.2, box.h * 0.13, 84)
  const nowAt = line.length * 0.25
  const youAt = line.length * (ahead === 0 ? 0.5 : 0.71)
  const from = nowAt + size * 0.84
  const to = youAt - size
  const between = Math.min(MOST_KNOTS, Math.max(0, ahead - 1))
  const tail = (line.length - youAt - size) / 5
  return {
    path,
    size,
    now: line.at(nowAt),
    you: line.at(youAt),
    // The patients between the one being seen and you. Their numbers are not ours to show
    between: Array.from({ length: between }, (_, i) => line.at(from + ((to - from) * (i + 1)) / (between + 1))),
    after: [1, 2, 3].map((i) => line.at(youAt + size + tail * i)),
  }
}

function disc(x: Surface, [cx, cy]: Point, r: number, colour: string) {
  x.save()
  x.shadowColor = 'rgba(6,8,44,.5)'
  x.shadowBlur = 20
  x.shadowOffsetY = 8
  x.fillStyle = colour
  x.beginPath()
  x.arc(cx, cy, r, 0, 7)
  x.fill()
  x.restore()
}

function sewQueue(x: Surface, box: Box, { now: serving, you: mine, ahead }: Extract<Motif, { kind: 'queue' }>) {
  const { path, size, now, you, between, after } = queuePlace(box, ahead)
  const around = ([cx, cy]: Point, r: number): Box => ({ x: cx - r, y: cy - r, w: r * 2, h: r * 2 })
  const reached = ahead === 0 ? you : now
  const steps = path.map(([a, b]) => Math.hypot(a - reached[0], b - reached[1]))
  const here = steps.indexOf(Math.min(...steps))

  seed(2)
  // The gold thread has been pulled through as far as the serial being seen
  running(x, path.slice(0, here + 1), { length: 22, gap: 9, width: 6, colour: GOLD, shadow: 0.45 })
  running(x, path.slice(here), { length: 12, gap: 12, width: 3, colour: THREAD })

  const knot = Math.max(9, size * 0.22)
  for (const point of between) disc(x, point, knot, WHITE)
  for (const point of after) disc(x, point, knot * 0.8, '#4a54d0')
  if (ahead > 0) {
    seed(12)
    lotus(x, now, size * 0.84, { petals: 10, outer: WHITE })
    disc(x, now, size * 0.38, DEEP)
    numeral(x, String(serving), around(now, size * 0.2), WHITE)
  }
  disc(x, you, size, ROSE)
  seed(4)
  running(x, circle(you, size * 0.9), { length: 8, gap: 5, width: 2.4, colour: WHITE })
  numeral(x, String(mine), around(you, size * 0.5), DEEP)
}

/** The middle of each step, down a thread that sways a little. */
function stepsPlace(box: Box, total: number) {
  const middle = (i: number): Point => [
    box.x + box.w / 2 + (i % 2 ? 1 : -1) * box.w * 0.12,
    box.y + ((i + 0.5) / total) * box.h,
  ]
  const knots = Array.from({ length: total }, (_, i) => middle(i))
  return { knots, path: total > 1 ? spline(knots, false) : knots, size: Math.min(box.w * 0.3, (box.h / total) * 0.34) }
}

function sewSteps(x: Surface, box: Box, { done, total }: Extract<Motif, { kind: 'steps' }>) {
  const { knots, path, size } = stepsPlace(box, total)
  const reached = knots[Math.max(0, done - 1)]
  const here = done === 0 ? 0 : path.findIndex(([, b]) => b >= reached[1] - 0.5)
  seed(6)
  running(x, path.slice(here), { length: 8, gap: 8, width: 2.6, colour: THREAD })
  if (here > 0) running(x, path.slice(0, here + 1), { length: 14, gap: 6, width: 4.5, colour: GOLD, shadow: 0.4 })
  knots.forEach((knot, i) => {
    if (i < done - 1) disc(x, knot, size * 0.6, GOLD)
    else if (i === done - 1) lotus(x, knot, size * 1.25)
    else {
      disc(x, knot, size * 0.62, CLOTH)
      running(x, circle(knot, size * 0.62), { length: 4, gap: 3.5, width: 2, colour: THREAD, shadow: 0.1 })
    }
  })
}

/** Draws what the rounds echo around. */
function outline(m: Surface, piece: Piece) {
  const { x, y, w, h } = piece
  m.beginPath()
  switch (piece.kind) {
    case 'quiet':
      m.roundRect(x - 20, y - 14, w + 40, h + 28, 36)
      m.fill()
      break
    case 'face':
      polygon(m, facePlace(piece).outline)
      break
    case 'lotus':
      m.arc(x + w / 2, y + h / 2, Math.min(w, h) / 2 + 6, 0, 7)
      m.fill()
      break
    case 'numeral':
      drawText(m, piece.text, piece)
      break
    case 'queue': {
      const { path, size, now, you } = queuePlace(piece, piece.ahead)
      m.lineWidth = size
      m.lineCap = 'round'
      m.lineJoin = 'round'
      path.forEach(([px, py], i) => (i ? m.lineTo(px, py) : m.moveTo(px, py)))
      m.stroke()
      polygon(m, circle(you, size * 1.16))
      if (piece.ahead > 0) polygon(m, circle(now, size * 0.96))
      break
    }
    case 'steps': {
      const { path, size } = stepsPlace(piece, piece.total)
      m.lineWidth = size * 2.6
      m.lineCap = 'round'
      m.lineJoin = 'round'
      path.forEach(([px, py], i) => (i ? m.lineTo(px, py) : m.moveTo(px, py)))
      m.stroke()
      break
    }
    case 'end':
      break
    default:
      for (const { shape } of PICTURES[piece.kind]) polygon(m, inBox(shape, piece))
  }
}

function sewFace(x: Surface, W: number, H: number, box: Box) {
  const { outline: face, centre, bloom, scale } = facePlace(box)
  x.save()
  // A darker cloth laid on top, with its own shadow
  x.shadowColor = 'rgba(6,8,44,.55)'
  x.shadowBlur = 40
  x.shadowOffsetY = 14
  x.fillStyle = DEEP
  polygon(x, face)
  x.restore()

  const head = maskOf((mask) => polygon(mask, face), W, H)
  const { w, h } = head
  // Rounds that start as the face and end as the circle of the flower
  const rounds = distance(inverse(head)).map((edge, index) => {
    if (!head.cells[index]) return -5
    const px = (index % w) * CELL - centre[0]
    const py = Math.floor(index / w) * CELL - centre[1]
    const toFlower = Math.max(0, Math.hypot(px, py) - bloom) / CELL
    const close = Math.max(0, 1 - Math.abs(edge - toFlower) / 14)
    return Math.min(edge, toFlower) - close * close * 3.5
  })
  const field = soften(rounds, w, h, 3)
  const step = 9.5 * Math.min(1, Math.max(0.7, scale))
  seed(9)
  for (let round = 0, level = 5; level < 320; level += step, round++) {
    const colour = FACE_ROUNDS[Math.min(FACE_ROUNDS.length - 1, round)]
    for (const path of contours(field, w, h, level / CELL)) {
      running(x, path, { length: 10, gap: 5.5, width: scale < 0.7 ? 2 : 2.5, colour })
    }
  }
  seed(33)
  lotus(x, centre, bloom * 0.97, { petals: 10 })
}

function sewPiece(x: Surface, W: number, H: number, piece: Piece) {
  switch (piece.kind) {
    case 'quiet':
    case 'end':
      break
    case 'face':
      sewFace(x, W, H, piece)
      break
    case 'lotus':
      seed(8)
      lotus(x, [piece.x + piece.w / 2, piece.y + piece.h / 2], Math.min(piece.w, piece.h) / 2, {
        done: Math.min(PETALS, piece.done),
      })
      break
    case 'numeral':
      seed(11)
      numeral(x, piece.text, piece, GOLD)
      break
    case 'queue':
      sewQueue(x, piece, piece)
      break
    case 'steps':
      sewSteps(x, piece, piece)
      break
    default:
      seed(17)
      for (const { shape, colour, angle } of PICTURES[piece.kind]) {
        satinShape(x, inBox(shape, piece), {
          colour,
          angle,
          gap: Math.max(1.5, Math.min(2.4, piece.w / 60)),
          longest: piece.w * 0.3,
        })
      }
  }
}

/** The rounds that echo out from everything the cloth holds, until they fill it. */
function quilt(x: Surface, W: number, H: number, pieces: Piece[]) {
  const art = pieces.filter((piece) => piece.kind !== 'quiet' && piece.kind !== 'end')
  const all = maskOf((mask) => pieces.forEach((piece) => outline(mask, piece)), W, H)
  const toArt = distance(art.length ? maskOf((mask) => art.forEach((piece) => outline(mask, piece)), W, H) : all)
  const field = soften(distance(all), all.w, all.h, 4)

  const colour = (px: number, py: number) => {
    const i = Math.min(all.w - 1, Math.max(0, Math.round(px / CELL)))
    const j = Math.min(all.h - 1, Math.max(0, Math.round(py / CELL)))
    const away = toArt[j * all.w + i] * CELL
    // The rounds nearest the art are brightest, and the rest sink into the cloth
    return art.length && away < 24 ? '#dfe2ff' : mix(THREAD, FAR_THREAD, Math.sqrt(Math.min(1, away / 330)))
  }

  let furthest = 0
  for (const value of field) if (value > furthest) furthest = value
  seed(21)
  const step = W < 480 ? 11 : 13
  for (let level = 10; level < furthest * CELL; level += step) {
    for (const path of contours(field, all.w, all.h, level / CELL)) {
      running(x, path, { length: 12, gap: 7, width: 2.3, shadow: 0.2, colour })
    }
  }
}

function drawCloth(x: Surface, { W, H, pieces }: ClothScene) {
  x.fillStyle = CLOTH
  x.fillRect(0, 0, W, H)
  // The weave
  x.globalAlpha = 0.05
  x.fillStyle = WHITE
  for (let row = 0; row < H; row += 3) x.fillRect(0, row, W, 1)
  x.fillStyle = '#000000'
  for (let column = 0; column < W; column += 3) x.fillRect(column, 0, 1, H)
  x.globalAlpha = 1

  if (pieces.length > 0) quilt(x, W, H, pieces)
  for (const piece of pieces) sewPiece(x, W, H, piece)

  const face = pieces.find((piece) => piece.kind === 'face')
  const end = pieces.find((piece) => piece.kind === 'end')
  if (face && end) sewThread(x, W, face, end)
}

/** From the heart of the flower, out past the back of the head, to the doctor who can help. */
function sewThread(x: Surface, W: number, face: Box, end: Box) {
  const { centre, bloom } = facePlace(face)
  const to: Point = [end.x + end.w * 0.6, end.y + 6]
  const out = Math.min(W - 24, centre[0] + bloom * 2.5)
  const points: Point[] = [
    [centre[0] + bloom * 0.2, centre[1]],
    [centre[0] + bloom * 1.3, centre[1] - bloom * 0.45],
  ]
  const low = centre[1] + (to[1] - centre[1]) * 0.6
  const high = centre[1] + bloom * 0.6
  // On a short screen the two bends would meet in a sharp corner, so there is only one
  if (low - high > bloom * 0.5) points.push([out - bloom * 0.1, high], [out, low])
  else points.push([out, (centre[1] + to[1]) / 2])
  const path = spline([...points, to], false)
  seed(5)
  running(x, path, { length: 20, gap: 8, width: 5, colour: GOLD, shadow: 0.5 })
}

function drawWords(x: Surface, { W, H, pad, text, size, spacing, weight, colour }: WordsScene) {
  seed(11)
  satin(
    x,
    (mask) => {
      setFont(mask, size, weight, 'normal')
      mask.letterSpacing = `${spacing}px`
      const { fontBoundingBoxAscent: up, fontBoundingBoxDescent: down } = mask.measureText(text)
      mask.fillText(text, pad, (H + up - down) / 2)
    },
    W,
    H,
    { colour, gap: Math.max(1.2, size * 0.022), angle: -0.5, longest: size * 0.3, vary: 0.14 }
  )
}

export function drawScene(scene: Scene, scale: number): ImageBitmap {
  const canvas = new OffscreenCanvas(Math.round(scene.W * scale), Math.round(scene.H * scale))
  const x = canvas.getContext('2d')!
  x.scale(scale, scale)
  x.lineCap = 'round'
  x.lineJoin = 'round'
  if (scene.kind === 'cloth') drawCloth(x, scene)
  else drawWords(x, scene)
  return canvas.transferToImageBitmap()
}
