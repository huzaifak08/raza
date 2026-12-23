import { useCallback, useEffect, useRef, useState, type MouseEvent, type ReactNode } from 'react'
import { mdiFullscreen, mdiFullscreenExit, mdiScreenRotation } from '@mdi/js'
import { RoomEvent, Track, type Participant, type Room } from 'livekit-client'
import { IconButton } from './IconButton.tsx'
import { colourOf } from './media.ts'
import { VideoView } from './MediaViews.tsx'
import type { FullScreen } from './useFullScreen.ts'
import { isInside, overlayOf } from './useOverlay.ts'
import { POINTING_TOPIC, readPointing, sendPointing } from './pointing.ts'

const SEND_EVERY = 40
const IDLE_AFTER = 3000
const PING_LASTS = 1200

type Cursor = { x: number; y: number; idle: boolean }
type Ping = { id: number; identity: string; x: number; y: number }

export default function SharedScreen(props: {
  room: Room
  presenter: Participant
  cursorsOn: boolean
  /** Only for people watching. */
  fullScreen?: FullScreen
  /** More buttons for full screen, where the normal ones are hidden. */
  children?: ReactNode
}) {
  const { room, presenter, cursorsOn, fullScreen } = props
  const [ratio, setRatio] = useState(16 / 9)
  const publication = presenter.getTrackPublication(Track.Source.ScreenShare)
  const track = publication?.videoTrack
  const onSize = useCallback((width: number, height: number) => {
    if (width && height) setRatio(width / height)
  }, [])
  if (!track) return null
  return (
    <div className={fullScreen?.turned ? 'stage turned' : 'stage'}>
      {/* The box has exactly the shape of the picture, so its edges are the picture's edges. */}
      <div className="picture" style={{ '--ratio': ratio } as React.CSSProperties}>
        <VideoView track={track} onSize={onSize} />
        {/* A new share starts with no old cursors on it. */}
        {cursorsOn && (
          <Cursors
            key={publication.trackSid}
            room={room}
            presenter={presenter}
            turned={!!fullScreen?.turned}
          />
        )}
      </div>
      {fullScreen && (
        <div className="stage-buttons">
          {fullScreen.on && props.children}
          {fullScreen.canTurn && (
            <IconButton icon={mdiScreenRotation} label="Rotate" onClick={fullScreen.toggleTurn} />
          )}
          <IconButton
            icon={fullScreen.on ? mdiFullscreenExit : mdiFullscreen}
            label={fullScreen.on ? 'Exit full screen' : 'Full screen'}
            onClick={() => (fullScreen.on ? fullScreen.exit() : void fullScreen.enter(ratio > 1))}
          />
        </div>
      )}
    </div>
  )
}

function Cursors(props: { room: Room; presenter: Participant; turned: boolean }) {
  const { room, presenter, turned } = props
  // Where the presenter's extension draws the cursors, they are in the video already.
  const drawn = overlayOf(presenter)
  const inVideo = (at: { x: number; y: number }) => !!drawn && isInside(at, drawn)
  const [cursors, setCursors] = useState<Record<string, Cursor>>({})
  const [pings, setPings] = useState<Ping[]>([])
  const nextPing = useRef(0)
  const canPoint = !presenter.isLocal

  const addPing = useCallback((identity: string, x: number, y: number) => {
    const id = nextPing.current++
    setPings((old) => [...old.slice(-20), { id, identity, x, y }])
    setTimeout(() => setPings((old) => old.filter((p) => p.id !== id)), PING_LASTS)
  }, [])

  useEffect(() => {
    const idleTimers = new Map<string, ReturnType<typeof setTimeout>>()
    const remove = (identity: string) =>
      setCursors((old) => Object.fromEntries(Object.entries(old).filter(([id]) => id !== identity)))

    const onData = (payload: Uint8Array, from?: Participant, _kind?: unknown, topic?: string) => {
      if (topic !== POINTING_TOPIC || !from) return
      const message = readPointing(payload)
      if (!message) return
      const { identity } = from
      clearTimeout(idleTimers.get(identity))
      if (message.type === 'leave') return remove(identity)
      const { x, y } = message
      setCursors((old) => ({ ...old, [identity]: { x, y, idle: false } }))
      idleTimers.set(
        identity,
        setTimeout(
          () =>
            setCursors((old) =>
              old[identity] ? { ...old, [identity]: { ...old[identity], idle: true } } : old,
            ),
          IDLE_AFTER,
        ),
      )
      if (message.type === 'ping') addPing(identity, x, y)
    }
    const onLeave = (from: Participant) => remove(from.identity)

    room.on(RoomEvent.DataReceived, onData)
    room.on(RoomEvent.ParticipantDisconnected, onLeave)
    return () => {
      room.off(RoomEvent.DataReceived, onData)
      room.off(RoomEvent.ParticipantDisconnected, onLeave)
      for (const timer of idleTimers.values()) clearTimeout(timer)
    }
  }, [room, addPing])

  const at = (x: number, y: number) => ({ left: `${x * 100}%`, top: `${y * 100}%` })
  const person = (identity: string) =>
    identity === room.localParticipant.identity
      ? room.localParticipant
      : room.remoteParticipants.get(identity)

  return (
    <>
      {canPoint && <PointerArea room={room} turned={turned} onPing={addPing} />}
      <div className="cursors" aria-hidden>
        {pings.filter((ping) => !inVideo(ping)).map((ping) => {
          const from = person(ping.identity)
          return (
            from && (
              <span
                key={ping.id}
                className="ping"
                style={{ ...at(ping.x, ping.y), borderColor: colourOf(from) }}
              />
            )
          )
        })}
        {Object.entries(cursors).filter(([, cursor]) => !inVideo(cursor)).map(([identity, cursor]) => {
          const from = person(identity)
          return (
            from && (
              <div
                key={identity}
                className={cursor.idle ? 'cursor idle' : 'cursor'}
                style={at(cursor.x, cursor.y)}
              >
                <svg width="20" height="22" viewBox="0 0 20 22">
                  <path
                    d="M1 1v17l4.6-4.2L8.7 21l3.2-1.4-3-6.8H16z"
                    fill={colourOf(from)}
                    stroke="#fff"
                    strokeWidth="1.5"
                  />
                </svg>
                <span style={{ background: colourOf(from) }}>{from.name}</span>
              </div>
            )
          )
        })}
      </div>
    </>
  )
}

/** Covers the shared picture and tells the others where this person is pointing. */
function PointerArea(props: {
  room: Room
  turned: boolean
  onPing: (identity: string, x: number, y: number) => void
}) {
  const { room, turned, onPing } = props
  const pending = useRef<{ x: number; y: number }>(undefined)
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined)

  function stop() {
    clearTimeout(timer.current)
    timer.current = undefined
    pending.current = undefined
  }
  useEffect(() => stop, [])

  function leave() {
    stop()
    sendPointing(room, { type: 'leave' })
  }

  function position(event: MouseEvent) {
    const box = event.currentTarget.getBoundingClientRect()
    const fraction = (n: number) => Math.round(Math.min(1, Math.max(0, n)) * 1e4) / 1e4
    if (turned) {
      // A quarter turn to the right: the picture's left edge is at the top of the phone.
      return {
        x: fraction((event.clientY - box.top) / box.height),
        y: fraction((box.right - event.clientX) / box.width),
      }
    }
    return {
      x: fraction((event.clientX - box.left) / box.width),
      y: fraction((event.clientY - box.top) / box.height),
    }
  }

  // Sends at most 25 times a second, and always sends the final resting position.
  function flush() {
    timer.current = undefined
    if (!pending.current) return
    sendPointing(room, { type: 'move', ...pending.current })
    pending.current = undefined
    timer.current = setTimeout(flush, SEND_EVERY)
  }

  return (
    <div
      className="pointer-area"
      onPointerMove={(event) => {
        if (!event.isPrimary) return
        pending.current = position(event)
        if (!timer.current) flush()
      }}
      // A click, not a press, so that starting to zoom with two fingers does not ping.
      onClick={(event) => {
        const { x, y } = position(event)
        sendPointing(room, { type: 'ping', x, y })
        onPing(room.localParticipant.identity, x, y)
      }}
      onPointerLeave={(event) => {
        // After lifting a finger, the cursor stays for a moment and then fades by itself.
        if (event.pointerType !== 'touch') leave()
      }}
      onPointerCancel={leave} // two fingers: the browser is zooming now
    />
  )
}
