import { RoomEvent, type Room } from 'livekit-client'
import { isRecent, recentMeetings, rememberMeeting } from './recentMeetings.ts'

const SAVE_EVERY = 30_000 // so that it is also right after a crash

/** Keeps the list of recent meetings up to date during a call. */
export function followMeeting(id: string, room: Room) {
  const before = recentMeetings().find((m) => m.id === id)
  const goesOn = before && isRecent(before)
  const at = goesOn ? before.at : Date.now()
  const people = new Set(goesOn ? before.people : [])
  const update = () => {
    for (const p of room.remoteParticipants.values()) if (p.name) people.add(p.name)
    rememberMeeting(id, { at, lasted: Math.max(0, Date.now() - at), people: [...people] })
  }
  update()
  const timer = setInterval(update, SAVE_EVERY)
  room.on(RoomEvent.ParticipantConnected, update)
  window.addEventListener('pagehide', update)
  room.once(RoomEvent.Disconnected, () => {
    update()
    clearInterval(timer)
    room.off(RoomEvent.ParticipantConnected, update)
    window.removeEventListener('pagehide', update)
  })
}
