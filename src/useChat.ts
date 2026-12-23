import { useEffect, useRef, useState } from 'react'
import { RoomEvent, type Participant, type Room } from 'livekit-client'
import { colourOf } from './media.ts'

const CHAT_TOPIC = 'chat'
const PEEK_LASTS = 6000

/** Keeps a message well under LiveKit's size limit for one packet. */
export const MAX_MESSAGE = 2000

export type ChatMessage = {
  id: number
  from: string
  name: string
  colour: string
  mine: boolean
  text: string
  time: Date
}

/** Messages go straight to the people in the call. They are stored nowhere and end with the call. */
export function useChat(room: Room) {
  const [messages, setMessages] = useState<ChatMessage[]>([])
  const [open, setOpen] = useState(false)
  const [seen, setSeen] = useState(0)
  const [draft, setDraft] = useState('')
  const [peek, setPeek] = useState<ChatMessage>()
  const nextId = useRef(0)

  function add(from: Participant, text: string) {
    const message: ChatMessage = {
      id: nextId.current++,
      from: from.identity,
      name: from.name ?? '',
      colour: colourOf(from),
      mine: from.isLocal,
      text,
      time: new Date(),
    }
    setMessages((old) => [...old, message])
    if (!message.mine) setPeek(message)
  }

  useEffect(() => {
    const onData = (payload: Uint8Array, from?: Participant, _kind?: unknown, topic?: string) => {
      if (topic !== CHAT_TOPIC || !from) return
      const text = new TextDecoder().decode(payload).trim().slice(0, MAX_MESSAGE)
      if (text) add(from, text)
    }
    room.on(RoomEvent.DataReceived, onData)
    return () => void room.off(RoomEvent.DataReceived, onData)
  }, [room])

  useEffect(() => {
    if (!peek) return
    const timer = setTimeout(() => setPeek(undefined), PEEK_LASTS)
    return () => clearTimeout(timer)
  }, [peek])

  async function send(text: string) {
    await room.localParticipant.publishData(new TextEncoder().encode(text), {
      topic: CHAT_TOPIC,
      reliable: true,
    })
    add(room.localParticipant, text)
  }

  return {
    messages,
    open,
    draft,
    setDraft,
    send,
    /** The newest message, for a few seconds, while the panel is closed. */
    peek: open ? undefined : peek,
    unread: open ? 0 : messages.slice(seen).filter((m) => !m.mine).length,
    setOpen(next: boolean) {
      setOpen(next)
      setSeen(messages.length)
      setPeek(undefined)
    },
  }
}

export type Chat = ReturnType<typeof useChat>
