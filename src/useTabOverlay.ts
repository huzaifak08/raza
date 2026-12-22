import { useEffect, useState } from 'react'
import { RoomEvent, type Participant, type Room } from 'livekit-client'
import { colourOf } from './media.ts'
import { POINTING_TOPIC, readPointing } from './pointing.ts'

// Talks to the optional Chrome extension in /extension, which draws cursors on the shared tab.

/** Loading another page in the shared tab takes a moment. Do not switch back and forth for that. */
const GONE_AFTER = 3000

/** Chrome adds these to the track of a captured tab. */
type TabTrack = MediaStreamTrack & { getCaptureHandle?: () => { handle?: string } | null }

const send = (message: object) =>
  window.postMessage({ from: 'raza-page', ...message }, window.location.origin)

/** Returns whether the extension is drawing the cursors on the tab this person shares. */
export function useTabOverlay(room: Room, shared: MediaStreamTrack | undefined) {
  const [shown, setShown] = useState(false)

  useEffect(() => {
    const track = shared as TabTrack | undefined
    if (!track?.getCaptureHandle || !('razaExtension' in document.documentElement.dataset)) return
    if (track.getSettings().displaySurface !== 'browser') return

    let goneTimer: ReturnType<typeof setTimeout> | undefined
    const onReply = ({ source, data }: MessageEvent) => {
      if (source !== window || data?.from !== 'raza-extension' || data.type !== 'shown') return
      clearTimeout(goneTimer)
      if (data.shown) setShown(true)
      else goneTimer = setTimeout(() => setShown(false), GONE_AFTER)
    }
    const onLabel = () => send({ type: 'target', label: track.getCaptureHandle?.()?.handle })
    const point = (from: Participant, pointing: object) =>
      send({
        type: 'cursor',
        id: from.identity,
        name: from.name,
        colour: colourOf(from),
        pointing,
      })
    const onData = (payload: Uint8Array, from?: Participant, _kind?: unknown, topic?: string) => {
      const pointing = topic === POINTING_TOPIC ? readPointing(payload) : undefined
      if (from && pointing) point(from, pointing)
    }
    const onLeave = (from: Participant) => point(from, { type: 'leave' })

    window.addEventListener('message', onReply)
    track.addEventListener('capturehandlechange', onLabel)
    room.on(RoomEvent.DataReceived, onData)
    room.on(RoomEvent.ParticipantDisconnected, onLeave)
    send({ type: 'start' })
    return () => {
      clearTimeout(goneTimer)
      window.removeEventListener('message', onReply)
      track.removeEventListener('capturehandlechange', onLabel)
      room.off(RoomEvent.DataReceived, onData)
      room.off(RoomEvent.ParticipantDisconnected, onLeave)
      send({ type: 'stop' })
      setShown(false)
    }
  }, [room, shared])

  // Viewers must know, because the cursors are then already part of the picture they receive.
  useEffect(() => {
    if (!shown) return
    const me = room.localParticipant
    me.setAttributes({ overlay: 'on' }).catch(() => {})
    return () => void me.setAttributes({ overlay: 'off' }).catch(() => {})
  }, [room, shown])

  return shown
}
