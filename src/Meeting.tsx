import { useState } from 'react'
import {
  ConnectionError,
  DisconnectReason,
  Room,
  RoomEvent,
  ScreenSharePresets,
} from 'livekit-client'
import { errorText, joinMeeting } from './api.ts'
import Call from './Call.tsx'
import Page from './Page.tsx'
import PreJoin, { type Choices } from './PreJoin.tsx'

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

  async function join(choices: Choices) {
    const { url, token } = await joinMeeting(id, choices.name)
    const room = new Room({
      adaptiveStream: true,
      dynacast: true,
      videoCaptureDefaults: { deviceId: choices.cameraId || undefined },
      audioCaptureDefaults: { deviceId: choices.micId || undefined },
      publishDefaults: { screenShareEncoding: ScreenSharePresets.h1080fps15.encoding },
    })
    try {
      await room.connect(url, token)
    } catch (e) {
      throw new Error(connectErrorText(e), { cause: e })
    }
    room.once(RoomEvent.Disconnected, (reason) => {
      const message = reason === undefined ? undefined : LEFT_MESSAGES[reason]
      setPhase({ name: 'left', message: message ?? 'You lost connection to the meeting.' })
    })
    setPhase({ name: 'call', room, choices })
  }

  if (phase.name === 'call') return <Call meeting={id} room={phase.room} choices={phase.choices} />
  if (phase.name === 'prejoin') return <PreJoin onJoin={join} />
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
