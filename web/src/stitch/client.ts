import type { Scene } from './scene'
import type { Job, Sewn } from './worker'

let worker: Worker | null = null
let next = 0
const waiting = new Map<number, (bitmap: ImageBitmap | null) => void>()

const supported =
  typeof Worker !== 'undefined' &&
  typeof OffscreenCanvas !== 'undefined' &&
  typeof CanvasRenderingContext2D !== 'undefined' &&
  'fontStretch' in CanvasRenderingContext2D.prototype

function start(): Worker {
  const created = new Worker(new URL('./worker.ts', import.meta.url), { type: 'module' })
  created.onmessage = ({ data }: MessageEvent<Sewn>) => {
    waiting.get(data.id)?.(data.bitmap)
    waiting.delete(data.id)
  }
  created.onerror = () => {
    waiting.forEach((done) => done(null))
    waiting.clear()
  }
  return created
}

/** Sews a scene in the background. Gives null where the browser cannot, and the plain cloth stays. */
export function sew(scene: Scene): Promise<ImageBitmap | null> {
  if (!supported || scene.W < 1 || scene.H < 1) return Promise.resolve(null)
  worker ??= start()
  const job: Job = { id: next++, scene, scale: Math.min(2, window.devicePixelRatio || 1) }
  return new Promise((resolve) => {
    waiting.set(job.id, resolve)
    worker!.postMessage(job)
  })
}
