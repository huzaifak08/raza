import { useEffect, useRef, useState } from 'react'
import { RoomEvent, type Participant, type Room } from 'livekit-client'
import { canDrawOnScreen, hasExtension, useExtension } from './extension.ts'
import { findPage, type Box, type PageSize } from './findPage.ts'
import { colourOf } from './media.ts'
import { POINTING_TOPIC, readPointing, type Pointing } from './pointing.ts'

// Talks to the optional Chrome extension in /extension, which draws cursors on the shared page.

/** Loading another page or switching tabs takes a moment. Do not switch back and forth for that. */
const GONE_AFTER = 3000
/** When the entire screen is shared, the presenter also goes to other apps, where nothing is drawn. */
const GONE_FROM_SCREEN_AFTER = 1000

/** The first look can fail while a window is opening, closing or being resized. */
const TRIES = 3
const TRY_AGAIN_AFTER = 1500

/**
 * After that, look only while someone is pointing, and not more often than this. The shared window
 * may have been covered by another one until now, and looking makes small colour codes flash.
 */
const LOOK_WHILE_POINTING_EVERY = 5000

/** The extension's answer can get lost when Chrome stops its background script. */
const NO_ANSWER_AFTER = 8000

const WHOLE_PICTURE: Box = { x: 0, y: 0, width: 1, height: 1 }

/** Chrome adds this to the track of a captured tab. */
type SharedTrack = MediaStreamTrack & { getCaptureHandle?: () => { handle?: string } | null }

const send = (message: object) =>
  window.postMessage({ from: 'raza-page', ...message }, window.location.origin)

/** Why the cursors are not on the shared page itself. */
export type OverlayProblem = 'screen' | 'no-extension' | 'blocked'

/** Finding the shared window can take a few tries. Do not complain before that. */
const COMPLAIN_AFTER = 6000

/** Tells whether the extension draws the cursors on the page this person shares, and if not, why. */
export function useOverlay(room: Room, shared: MediaStreamTrack | undefined) {
  /** The part of the picture where the extension draws. */
  const [box, setBox] = useState<Box>()
  const installed = useExtension()

  useEffect(() => {
    if (!shared || !installed) return
    const track = shared as SharedTrack
    const surface = track.getSettings().displaySurface
    // On an entire screen, the extension draws on the Chrome window in use, which is never covered.
    const onScreen = surface === 'monitor' && canDrawOnScreen()
    const mode = surface === 'browser' ? 'tab' : surface === 'window' ? 'window' : onScreen ? 'screen' : undefined
    if (!mode) return

    let stopped = false
    let goneTimer: ReturnType<typeof setTimeout> | undefined
    let page: Box | undefined = mode === 'tab' ? WHOLE_PICTURE : undefined
    let measured = '' // the page and picture size that `page` was measured for
    let searching = false
    let again = false // something changed during the search
    let lookedAt = 0
    let failures = 0
    let retryTimer: ReturnType<typeof setTimeout> | undefined

    const sizes = (size: PageSize) => {
      const { width, height } = track.getSettings()
      return [...size.device, width, height].join()
    }
    const mark = () => {
      if (searching && Date.now() - lookedAt < NO_ANSWER_AFTER) return
      searching = true
      lookedAt = Date.now()
      clearTimeout(retryTimer)
      send({ type: 'mark' })
    }

    const onReply = async ({ source, data }: MessageEvent) => {
      if (source !== window || data?.from !== 'raza-extension') return
      if (data.type === 'ready') begin()
      if (data.type === 'look-again') {
        failures = 0
        if (mode === 'screen') {
          page = undefined
          again = searching
        }
        mark()
      }
      if (data.type === 'marked') {
        const found = data.windows.length
          ? await findPage(track, data.windows).catch(() => undefined)
          : undefined
        searching = false
        if (stopped) return
        if (again) {
          again = false
          return mark()
        }
        page = found?.box
        failures = found ? 0 : failures + 1
        if (failures && failures < TRIES && data.windows.length) retryTimer = setTimeout(mark, TRY_AGAIN_AFTER)
        const size = data.windows.find((w: { windowId: number }) => w.windowId === found?.windowId)
        measured = size ? sizes(size.size) : ''
        send({ type: 'window', windowId: found?.windowId })
      }
      if (data.type === 'shown') {
        clearTimeout(goneTimer)
        if (data.shown && page) {
          setBox(page)
          if (mode !== 'tab' && sizes(data.size) !== measured) mark()
        } else {
          goneTimer = setTimeout(
            () => setBox(undefined),
            mode === 'screen' ? GONE_FROM_SCREEN_AFTER : GONE_AFTER,
          )
        }
      }
    }
    const onLabel = () => send({ type: 'target', label: track.getCaptureHandle?.()?.handle })
    const point = (from: Participant, pointing: Pointing) =>
      send({
        type: 'cursor',
        id: from.identity,
        name: from.name,
        colour: colourOf(from),
        pointing: page ? toPage(pointing, page) : { type: 'leave' },
      })
    const onData = (payload: Uint8Array, from?: Participant, _kind?: unknown, topic?: string) => {
      const pointing = topic === POINTING_TOPIC ? readPointing(payload) : undefined
      if (!from || !pointing) return
      point(from, pointing)
      const lost = mode === 'window' && !page && pointing.type !== 'leave'
      if (lost && Date.now() - lookedAt > LOOK_WHILE_POINTING_EVERY) mark()
    }
    const onLeave = (from: Participant) => point(from, { type: 'leave' })

    // Also runs again when the extension was updated during the share.
    const begin = () => {
      searching = false
      send({ type: 'start', mode })
      if (mode !== 'tab') mark()
    }

    window.addEventListener('message', onReply)
    room.on(RoomEvent.DataReceived, onData)
    room.on(RoomEvent.ParticipantDisconnected, onLeave)
    if (mode === 'tab') track.addEventListener('capturehandlechange', onLabel)
    begin()
    return () => {
      stopped = true
      clearTimeout(retryTimer)
      clearTimeout(goneTimer)
      window.removeEventListener('message', onReply)
      track.removeEventListener('capturehandlechange', onLabel)
      room.off(RoomEvent.DataReceived, onData)
      room.off(RoomEvent.ParticipantDisconnected, onLeave)
      send({ type: 'stop' })
      setBox(undefined)
    }
  }, [room, shared, installed])

  // Viewers must know, because the cursors are then already part of the picture they receive.
  const overlay = box ? [box.x, box.y, box.width, box.height].map((n) => n.toFixed(4)).join() : 'off'
  useEffect(() => {
    if (overlay === 'off') return
    const me = room.localParticipant
    me.setAttributes({ overlay }).catch(() => {})
    return () => void me.setAttributes({ overlay: 'off' }).catch(() => {})
  }, [room, overlay])

  // The extension cannot say that it was refused, only never succeed.
  const [failed, setFailed] = useState<MediaStreamTrack>()
  const worked = useRef<MediaStreamTrack>(undefined)
  // In a shared window, it can work on the Raza tab and nowhere else. The presenter reads this on
  // the Raza tab, so it has to stay after coming back.
  const [skipped, setSkipped] = useState<MediaStreamTrack>()
  useEffect(() => {
    if (box) worked.current = shared
    // With an entire screen, it comes and goes with the app in use.
    if (!shared || box || shared.getSettings().displaySurface === 'monitor') return
    // It worked and then stopped, so there is nothing left to wait for.
    const stopped = worked.current === shared
    const timer = setTimeout(
      () => {
        setFailed(shared)
        if (stopped) setSkipped(shared)
      },
      stopped ? 0 : COMPLAIN_AFTER,
    )
    return () => {
      clearTimeout(timer)
      setFailed(undefined)
    }
  }, [shared, box, installed])

  return {
    onPage: !!box,
    problem: box || !shared ? undefined : problemOf(shared, failed === shared),
    skippedPage: !!shared && skipped === shared,
  }
}

function problemOf(shared: MediaStreamTrack, failed: boolean): OverlayProblem | undefined {
  if (!hasExtension()) return 'no-extension'
  if (shared.getSettings().displaySurface === 'monitor') return canDrawOnScreen() ? undefined : 'screen'
  return failed ? 'blocked' : undefined
}

/** Converts a position in the picture to a position in the page that is visible in it. */
function toPage(pointing: Pointing, page: Box): Pointing {
  if (pointing.type === 'leave' || !isInside(pointing, page)) return { type: 'leave' }
  return {
    type: pointing.type,
    x: (pointing.x - page.x) / page.width,
    y: (pointing.y - page.y) / page.height,
  }
}

export const isInside = (at: { x: number; y: number }, box: Box) =>
  at.x >= box.x && at.x <= box.x + box.width && at.y >= box.y && at.y <= box.y + box.height

/** The part of the presenter's picture that already contains the cursors, if any. */
export function overlayOf(presenter: Participant): Box | undefined {
  const [x, y, width, height] = (presenter.attributes.overlay ?? '').split(',').map(Number)
  if (![x, y, width, height].every(Number.isFinite)) return undefined
  return { x, y, width, height }
}
