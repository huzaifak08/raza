import { useEffect, useReducer } from 'react'
import { RoomEvent, type Room } from 'livekit-client'

const EVENTS = [
  RoomEvent.ParticipantConnected,
  RoomEvent.ParticipantDisconnected,
  RoomEvent.ParticipantAttributesChanged,
  RoomEvent.ParticipantNameChanged,
  RoomEvent.TrackSubscribed,
  RoomEvent.TrackUnsubscribed,
  RoomEvent.TrackUnpublished,
  RoomEvent.LocalTrackPublished,
  RoomEvent.LocalTrackUnpublished,
  RoomEvent.TrackMuted,
  RoomEvent.TrackUnmuted,
  RoomEvent.ActiveSpeakersChanged,
  RoomEvent.ConnectionStateChanged,
  RoomEvent.ConnectionQualityChanged,
  RoomEvent.AudioPlaybackStatusChanged,
  RoomEvent.ActiveDeviceChanged,
] as const

/** Re-renders the component whenever something visible in the room changes. */
export function useRoom(room: Room) {
  const [, update] = useReducer((n: number) => n + 1, 0)
  useEffect(() => {
    for (const event of EVENTS) room.on(event, update)
    update() // catch anything that changed before the listeners were added
    return () => {
      for (const event of EVENTS) room.off(event, update)
    }
  }, [room])
}
