import { useRef, useState } from 'react'
import {
  ConnectionError,
  DisconnectReason,
  Room,
  RoomEvent,
} from 'livekit-client'
import { errorText, joinMeeting } from './api.ts'
import Call from './Call.tsx'
import { followMeeting } from './followMeeting.ts'
import Page from './Page.tsx'
import type { Choices } from './choices.ts'
import PreJoin, { type Waiting } from './PreJoin.tsx'
import { sendNotice } from './useToolbar.ts'

type Phase =
  | { name: 'prejoin' }
  | { name: 'call'; room: Room; choices: Choices }
  | { name: 'left'; message: string }

const LEFT_MESSAGES: Partial<Record<DisconnectReason, string>> = {
  [DisconnectReason.CLIENT_INITIATED]: 'You left the meeting.',
  [DisconnectReason.DUPLICATE_IDENTITY]: 'You joined this meeting from another tab.',
  [DisconnectReason.ROOM_DELETED]: 'The meeting has ended.',
}

export default function Meeting({ id }: { id: string }) {
  const [phase, setPhase] = useState<Phase>({ name: 'prejoin' })
  const aloneTooLong = useRef(false)

  async function join(choices: Choices, waiting: Waiting) {
    const { url, token } = await joinMeeting(id, choices.name, waiting)
    const room = new Room({
      adaptiveStream: true,
      dynacast: true,
      videoCaptureDefaults: { deviceId: choices.cameraId || undefined },
      audioCaptureDefaults: { deviceId: choices.micId || undefined },
      audioOutput: choices.speakerId ? { deviceId: choices.speakerId } : undefined,
    })
    try {
      await room.connect(url, token)
    } catch (e) {
      throw new Error(connectErrorText(e), { cause: e })
    }
    room.once(RoomEvent.Disconnected, (reason) => {
      const message = aloneTooLong.current
        ? 'You were alone, so you left the meeting automatically.'
        : (reason === undefined ? undefined : LEFT_MESSAGES[reason]) ?? 'You lost connection to the meeting.'
      if (aloneTooLong.current || reason !== DisconnectReason.CLIENT_INITIATED) sendNotice(message)
      setPhase({ name: 'left', message })
    })
    followMeeting(id, room)
    aloneTooLong.current = false
    setPhase({ name: 'call', room, choices })
  }

  if (phase.name === 'call') {
    const { room, choices } = phase
    const leaveAlone = () => {
      aloneTooLong.current = true
      void room.disconnect()
    }
    return <Call meeting={id} room={room} choices={choices} onAloneTooLong={leaveAlone} />
  }
  if (phase.name === 'prejoin') return <PreJoin meeting={id} onJoin={join} />
  return (
    <Page>
      <div className="card centred">
        <h1>{phase.message}</h1>
        <button className="primary" onClick={() => setPhase({ name: 'prejoin' })}>Rejoin</button>
        <a href="/">Back to home</a>
      </div>
    </Page>
  )
}

function connectErrorText(error: unknown) {
  console.error(error)
  // LiveKit refuses a 4th person, but the browser cannot tell that apart from a failed connection.
  if (error instanceof ConnectionError) {
    return 'Could not join. The meeting may be full (3 people at most), or your connection dropped.'
  }
  return errorText(error)
}
