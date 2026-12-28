import { useEffect } from 'react'
import { RoomEvent, type RemoteParticipant, type Room } from 'livekit-client'
import { sendNotice } from './useToolbar.ts'

/** Tells people who are looking at another tab what happens in the call, with the extension. */
export function useNotices(room: Room) {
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
}
