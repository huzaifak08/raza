// What website and app users send each other for the chat, besides plain messages (topic "chat").
// Must stay the same as in app/lib/chat_files.dart.
//
// - A file goes to everyone as a byte stream. Its id stays the same when it is sent again.
// - Someone who joins asks one person after another for the earlier messages. Files are only named
//   there, and asked for one by one.

import { COLOURS } from './media.ts'
import type { ChatMessage } from './useChat.ts'

export const ASK_TOPIC = 'chat-ask'
export const FILE_TOPIC = 'chat-file'
export const HISTORY_TOPIC = 'chat-history'

export const MAX_FILE = 10_000_000
export const TOO_LARGE = 'is too large. Files can have 10 MB at most.'
/** Keeps a message well under LiveKit's size limit for one packet. */
export const MAX_MESSAGE = 2000
const MAX_HISTORY = 200
/** Pictures up to this size from before someone joined are fetched without asking. */
export const FETCH_BY_ITSELF = 2_000_000

export type Ask = { history: true } | { file: string }

export type ChatFile = {
  id: string
  name: string
  type: string
  size: number
  /** offered: someone in the call has it. moving: on its way, in or out. */
  state: 'offered' | 'moving' | 'ready' | 'failed'
  /** From 0 to 1, while moving. */
  progress: number
  blob?: Blob
  url?: string
}

/** Only these are shown. Others, like SVG or HTML, could run code in Raza's name. */
const PICTURES = ['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/bmp']
export const isPicture = (file: { type: string }) => PICTURES.includes(file.type)

/** A name that is safe to save, and cannot hide what kind of file it is. */
export function cleanName(name: string) {
  // eslint-disable-next-line no-control-regex
  const clean = name.replace(/[\\/:*?"<>|\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '_').trim()
  const end = /\.[^.]{1,10}$/.exec(clean)?.[0] ?? ''
  return clean.slice(0, clean.length - end.length).slice(0, 100) + end || 'file'
}

export const sizeText = (bytes: number) =>
  bytes < 1000 ? `${bytes} B` : bytes < 1e6 ? `${Math.round(bytes / 1000)} KB` : `${(bytes / 1e6).toFixed(1)} MB`

/** One line for a message, where there is no room for a picture. */
export const summaryOf = ({ text, file }: ChatMessage) =>
  file ? (isPicture(file) ? 'sent a picture' : `sent ${file.name}`) : text

/** The size of something that arrives, or undefined if it is not allowed. */
export const allowedSize = (size: number | undefined, most = MAX_FILE) =>
  size !== undefined && size >= 0 && size <= most ? size : undefined

export function readAsk(data: Uint8Array): Ask | undefined {
  try {
    const ask: unknown = JSON.parse(new TextDecoder().decode(data))
    if (typeof ask !== 'object' || !ask) return
    if ('history' in ask && ask.history === true) return { history: true }
    if ('file' in ask && typeof ask.file === 'string') return { file: ask.file }
  } catch {
    // Not from Raza.
  }
}

/** Says how long ago each message was, because clocks differ. */
export const writeHistory = (messages: ChatMessage[], now = Date.now()) =>
  new TextEncoder().encode(
    JSON.stringify(
      messages.slice(-MAX_HISTORY).map(({ from, name, colour, text, time, file }) => ({
        from,
        name,
        colour,
        text,
        ago: now - time.getTime(),
        file: file && { id: file.id, name: file.name, type: file.type, size: file.size },
      })),
    ),
  )

export function readHistory(data: Uint8Array, me: string, now = Date.now()): Omit<ChatMessage, 'id'>[] {
  let list: unknown
  try {
    list = JSON.parse(new TextDecoder().decode(data))
  } catch {
    return []
  }
  if (!Array.isArray(list)) return []
  return list.slice(-MAX_HISTORY).flatMap((item: Record<string, unknown> | null) => {
    const { from, name, colour, text, ago, file } = item ?? {}
    if (typeof from !== 'string' || typeof text !== 'string') return []
    const given = file as Partial<ChatFile> | undefined
    const size = allowedSize(typeof given?.size === 'number' ? given.size : undefined)
    const named =
      given && size !== undefined && typeof given.id === 'string' && typeof given.name === 'string'
        ? {
            id: given.id,
            name: cleanName(given.name),
            type: String(given.type),
            size,
            state: 'offered' as const,
            progress: 0,
          }
        : undefined
    if (!named && !text.trim()) return []
    return [
      {
        from,
        name: typeof name === 'string' ? name.slice(0, 100) : '',
        colour: COLOURS.find((c) => c === colour) ?? '#6b7280',
        mine: from === me,
        text: text.slice(0, MAX_MESSAGE),
        time: new Date(now - (typeof ago === 'number' && ago > 0 ? ago : 0)),
        earlier: true,
        file: named,
      },
    ]
  })
}
