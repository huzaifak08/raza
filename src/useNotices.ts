import { useEffect, useRef } from 'react'
import { RoomEvent, type Participant, type RemoteParticipant, type Room } from 'livekit-client'
import type { ChatMessage } from './useChat.ts'
import { useNewcomers, type Asking } from './useDoor.ts'
import { sendNotice } from './useToolbar.ts'

/** Tells people who are looking at another tab what happens in the call, with the extension. */
export function useNotices(
  room: Room,
  presenter: Participant | undefined,
  message: ChatMessage | undefined,
  asking: Asking[],
) {
  useNewcomers(asking, ({ name }) => sendNotice(`${name} wants to join. Open Raza to let them in.`))

  useEffect(() => {
    const joined = (from: RemoteParticipant) => sendNotice(`${from.name || 'Guest'} joined`)
    const left = (from: RemoteParticipant) => sendNotice(`${from.name || 'Guest'} left`)
    const lost = () => sendNotice('Connection lost. Reconnecting…')
    const back = () => sendNotice('Connected again')
    room.on(RoomEvent.ParticipantConnected, joined)
    room.on(RoomEvent.ParticipantDisconnected, left)
    room.on(RoomEvent.Reconnecting, lost)
    room.on(RoomEvent.Reconnected, back)
    return () => {
      room.off(RoomEvent.ParticipantConnected, joined)
      room.off(RoomEvent.ParticipantDisconnected, left)
      room.off(RoomEvent.Reconnecting, lost)
      room.off(RoomEvent.Reconnected, back)
    }
  }, [room])

  const before = useRef<Participant>(undefined)
  useEffect(() => {
    const last = before.current
    before.current = presenter
    if (presenter && !presenter.isLocal) sendNotice(`${presenter.name || 'Guest'} is presenting`)
    // Someone who left is mentioned already.
    else if (!presenter && last && room.remoteParticipants.has(last.identity)) {
      sendNotice(`${last.name || 'Guest'} stopped presenting`)
    }
  }, [room, presenter])

  // Never what it says: the notice is on someone else's page, and viewers may see that.
  const [id, from] = message && !message.mine ? [message.id, message.name || 'Guest'] : []
  useEffect(() => {
    if (id !== undefined) sendNotice(`New message from ${from}`)
  }, [id, from])
}
