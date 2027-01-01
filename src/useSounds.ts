import { useEffect, useRef, useState } from 'react'
import { ConnectionState, RoomEvent, type RemoteParticipant, type Room } from 'livekit-client'
import joinSound from '../app/sounds/join.wav'
import leaveSound from '../app/sounds/leave.wav'
import messageSound from '../app/sounds/message.wav'
import type { Chat } from './useChat.ts'
import { useNewcomers, type Asking } from './useDoor.ts'

const KEY = 'raza-sounds'
const FILES = { join: joinSound, leave: leaveSound, message: messageSound }

function wanted() {
  try {
    return localStorage.getItem(KEY) !== 'off'
  } catch {
    return true
  }
}

/** Short sounds when someone joins, leaves, writes or wants to join, the same as in the Windows app. */
export function useSounds(room: Room, chat: Chat, asking: Asking[]) {
  const [on, setOn] = useState(wanted)
  const play = useRef<(sound: keyof typeof FILES) => void>(undefined)
  const latest = useRef({ on, chatOpen: chat.open })
  useEffect(() => {
    latest.current = { on, chatOpen: chat.open }
  })

  useEffect(() => {
    const audio = new AudioContext()
    // Safari only allows sound after a tap on the page, and stops it during a phone call.
    const wake = () => void (audio.state !== 'running' && audio.resume().catch(() => {}))
    wake()
    document.addEventListener('click', wake)
    // On the same speaker as the call. Not every browser can do this.
    const setSpeaker = (kind: MediaDeviceKind, id = '') => {
      if (kind !== 'audiooutput' || !('setSinkId' in audio)) return
      const setSinkId = audio.setSinkId as (id: string) => Promise<void>
      setSinkId.call(audio, id === 'default' ? '' : id).catch(() => {})
    }
    setSpeaker('audiooutput', room.getActiveDevice('audiooutput'))
    room.on(RoomEvent.ActiveDeviceChanged, setSpeaker)
    const loaded = Object.fromEntries(
      Object.entries(FILES).map(([name, url]) => [
        name,
        fetch(url)
          .then((response) => response.arrayBuffer())
          .then((data) => audio.decodeAudioData(data))
          .catch(() => undefined),
      ]),
    )
    play.current = async (sound) => {
      if (!latest.current.on) return
      const buffer = await loaded[sound]
      wake()
      // A sound that waits until audio is allowed would come much too late.
      if (!buffer || audio.state !== 'running') return
      const source = new AudioBufferSourceNode(audio, { buffer })
      source.connect(audio.destination)
      source.start()
    }

    const joined = (from: RemoteParticipant) => {
      // Not for the people who were here before.
      const mine = room.localParticipant.joinedAt
      if (mine && from.joinedAt && from.joinedAt > mine) play.current?.('join')
    }
    const left = () => {
      if (room.state === ConnectionState.Connected) play.current?.('leave')
    }
    room.on(RoomEvent.ParticipantConnected, joined)
    room.on(RoomEvent.ParticipantDisconnected, left)
    return () => {
      room.off(RoomEvent.ParticipantConnected, joined)
      room.off(RoomEvent.ParticipantDisconnected, left)
      room.off(RoomEvent.ActiveDeviceChanged, setSpeaker)
      document.removeEventListener('click', wake)
      play.current = undefined
      void audio.close()
    }
  }, [room])

  const last = chat.messages.at(-1)
  const id = last && !last.mine && !last.earlier ? last.id : undefined
  useEffect(() => {
    // Someone who is looking at the chat sees it.
    if (id !== undefined && (!latest.current.chatOpen || document.hidden)) play.current?.('message')
  }, [id])

  useNewcomers(asking, () => play.current?.('message'))

  function toggle() {
    setOn(!on)
    try {
      localStorage.setItem(KEY, on ? 'off' : 'on')
    } catch {
      // Not remembered for the next meeting, then.
    }
  }
  return { on, toggle }
}
