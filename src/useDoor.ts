import { useEffect, useRef, useState } from 'react'
import { RoomEvent, type RemoteParticipant, type Room } from 'livekit-client'
import { answerPerson } from './api.ts'

/** The app uses the same (app/lib/door.dart). Comes from the server (public/api/join.php). */
const TOPIC = 'door'
/** People who wait ask again every two seconds, until they give up. */
const GONE_AFTER = 8000
/** A question that was on its way when someone answered. */
const ANSWERED_FOR = 5000

export type Asking = { id: string; name: string; seen: number }

/** The people who want to join. Anyone in the call can let them in. */
export function useDoor(room: Room, meeting: string, onError: (message: string) => void) {
  const [asking, setAsking] = useState<Asking[]>([])
  const [answered] = useState(() => new Map<string, number>())

  const remove = (id: string) => {
    answered.set(id, Date.now())
    setAsking((old) => old.filter((p) => p.id !== id))
  }

  useEffect(() => {
    const onData = (data: Uint8Array, from?: RemoteParticipant, _kind?: unknown, topic?: string) => {
      if (topic !== TOPIC || from) return // only the server can ask
      const { id, name, done } = read(data)
      if (!id) return
      if (done) answered.set(id, Date.now())
      const ignore = done || Date.now() - (answered.get(id) ?? 0) < ANSWERED_FOR
      setAsking((old) => {
        if (ignore) return old.filter((p) => p.id !== id)
        const now = { id, name, seen: Date.now() }
        return old.some((p) => p.id === id) ? old.map((p) => (p.id === id ? now : p)) : [...old, now]
      })
    }
    const timer = setInterval(() => {
      const gone = (p: Asking) => Date.now() - p.seen > GONE_AFTER
      setAsking((old) => (old.some(gone) ? old.filter((p) => !gone(p)) : old))
    }, 1000)
    room.on(RoomEvent.DataReceived, onData)
    return () => {
      room.off(RoomEvent.DataReceived, onData)
      clearInterval(timer)
    }
  }, [room, answered])

  async function answer(id: string, ok: boolean) {
    remove(id)
    try {
      await answerPerson(meeting, id, ok)
    } catch {
      answered.delete(id) // they ask again in a moment
      onError('Could not answer. Please try again.')
    }
  }
  return { asking, answer }
}

function read(data: Uint8Array): { id?: string; name: string; done: boolean } {
  try {
    const { id, name, done } = JSON.parse(new TextDecoder().decode(data))
    return { id: String(id), name: typeof name === 'string' ? name : 'Guest', done: done === true }
  } catch {
    return { name: '', done: false }
  }
}

/** Does something once for each person who comes to the door. */
export function useNewcomers(asking: Asking[], onNew: (name: string) => void) {
  const known = useRef<string[]>([])
  useEffect(() => {
    for (const { id, name } of asking) if (!known.current.includes(id)) onNew(name)
    known.current = asking.map((p) => p.id)
  })
}
