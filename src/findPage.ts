// Finds a Chrome page inside the picture of a shared window, using the colour code that the
// extension shows in two corners of the page (see mark() in extension/overlay.js).

/** A box inside the shared picture, as fractions of the picture's size. */
export type Box = { x: number; y: number; width: number; height: number }

export type PageSize = {
  width: number
  height: number
  withoutScrollbars: [number, number]
  device: [number, number]
  /** Where the second code ends. Older extensions always show it at the bottom. */
  markBottom?: number
}
export type MarkedWindow = { code: number; windowId: number; size: PageSize }

const CELLS = 5
const CODE_WIDTH = 8 * CELLS // in the page's own pixels
const GIVE_UP_AFTER = 2500

// Chrome only, like the extension itself, so TypeScript does not know it.
declare const MediaStreamTrackProcessor: new (init: { track: MediaStreamTrack }) => {
  readable: ReadableStream<VideoFrame>
}

export async function findPage(track: MediaStreamTrack, windows: MarkedWindow[]) {
  const reader = new MediaStreamTrackProcessor({ track }).readable.getReader()
  // Reads frames directly, because videos stand still while the Raza tab is in the background.
  const timer = setTimeout(() => void reader.cancel(), GIVE_UP_AFTER)
  try {
    for (;;) {
      const { value: frame, done } = await reader.read()
      if (done) return undefined
      const { displayWidth: width, displayHeight: height } = frame
      const context = new OffscreenCanvas(width, height).getContext('2d')!
      context.drawImage(frame, 0, 0, width, height)
      frame.close()
      const found = findMarks(context.getImageData(0, 0, width, height), windows)
      if (found) return found
    }
  } finally {
    clearTimeout(timer)
    reader.cancel().catch(() => {})
  }
}

type Match = { code: number; left: number; right: number; row: number }

function findMarks({ data, width, height }: ImageData, windows: MarkedWindow[]) {
  const matches: Match[] = []
  for (let row = 0; row < height; row++) {
    for (let x = 0; x < width; x++) {
      if (colourAt(data, row * width + x) !== 'magenta') continue
      const left = x
      while (x < width && colourAt(data, row * width + x) === 'magenta') x++
      const match = readCode(data, row, left, x, width)
      if (match) matches.push(match)
    }
  }
  for (const { code, windowId, size } of windows) {
    const own = matches.filter((m) => m.code === code)
    // The two codes sit left and right, at known heights, so they give the page's position and
    // its scale. Raza's own preview can show a smaller copy of them, so take the largest pair.
    let best: { first: Match; scaleX: number; scaleY: number } | undefined
    for (const first of own) {
      for (const last of own) {
        if (last.left <= first.left || last.row - first.row < 50) continue
        const scaleX = (last.right - first.left) / size.withoutScrollbars[0]
        const scaleY = (last.row + 1 - first.row) / (size.markBottom ?? size.withoutScrollbars[1])
        if (Math.abs(scaleX / scaleY - 1) > 0.05) continue
        const expected = CODE_WIDTH * scaleX
        const fits = [first, last].every(
          ({ left, right }) => Math.abs(right - left - expected) < 3 + expected / 5,
        )
        if (fits && (!best || scaleX + scaleY > best.scaleX + best.scaleY)) {
          best = { first, scaleX, scaleY }
        }
      }
    }
    if (!best) continue
    const { first, scaleX, scaleY } = best
    const box: Box = {
      x: first.left / width,
      y: first.row / height,
      width: (size.width * scaleX) / width,
      height: (size.height * scaleY) / height,
    }
    return { windowId, box }
  }
}

/** Reads one row of a code. `x` is just after its magenta cell, which started at `left`. */
function readCode(
  data: Uint8ClampedArray,
  row: number,
  left: number,
  x: number,
  width: number,
): Match | undefined {
  const at = (column: number) => colourAt(data, row * width + column)
  // Video blurs colours sideways, so a few pixels between cells can be of no known colour, and a
  // single cell cannot be measured exactly. Measure all cells together.
  const limit = Math.min(width, left + (x - left + 2) * (CELLS + 1))
  if (x - left < 3) return
  for (let unknown = 0; at(x) !== 'cyan'; x++) {
    const colour = at(x)
    unknown = colour === 'blue' || colour === 'yellow' ? 0 : unknown + 1
    if (unknown > 3 || x >= limit) return
  }
  while (x < width && at(x) === 'cyan') x++
  const cell = (x - left) / CELLS
  let code = 0
  for (const n of [1, 2, 3]) {
    const colour = at(Math.floor(left + cell * (n + 0.5)))
    if (colour !== 'yellow' && colour !== 'blue') return
    code = code * 2 + (colour === 'yellow' ? 1 : 0)
  }
  return { code, left, right: x, row }
}

function colourAt(data: Uint8ClampedArray, pixel: number) {
  const [r, g, b] = [data[pixel * 4], data[pixel * 4 + 1], data[pixel * 4 + 2]]
  const high = (n: number) => n > 185
  const low = (n: number) => n < 70
  if (high(r) && low(g) && high(b)) return 'magenta'
  if (low(r) && high(g) && high(b)) return 'cyan'
  if (high(r) && high(g) && low(b)) return 'yellow'
  if (low(r) && low(g) && high(b)) return 'blue'
}
