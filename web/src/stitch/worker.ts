import { drawScene, type Scene } from './scene'

/* Sewing a screen takes thousands of threads, so it happens here and the page stays quick. */
export interface Job {
  id: number
  scene: Scene
  scale: number
}

export interface Sewn {
  id: number
  bitmap: ImageBitmap | null
}

// The parts of a worker this file uses. TypeScript is set up for the browser window only
const scope = self as unknown as {
  fonts: FontFaceSet
  onmessage: ((event: MessageEvent<Job>) => void) | null
  postMessage: (message: Sewn, transfer: Transferable[]) => void
}

const FACES: [string, string][] = [
  ['Anek Latin', '/fonts/anek-latin-latin.woff2'],
  ['Anek Bangla', '/fonts/anek-bangla-bengali.woff2'],
]

const fonts = Promise.allSettled(
  FACES.map(async ([family, file]) => {
    const face = new FontFace(family, `url(${new URL(file, self.location.origin).href})`, {
      weight: '400 800',
      stretch: '100% 110%',
    })
    scope.fonts.add(await face.load())
  })
)

scope.onmessage = async ({ data: { id, scene, scale } }) => {
  await fonts
  let bitmap: ImageBitmap | null = null
  try {
    bitmap = drawScene(scene, scale)
  } catch {
    // Stitches are decoration. Without them the plain cloth shows
  }
  scope.postMessage({ id, bitmap }, bitmap ? [bitmap] : [])
}
