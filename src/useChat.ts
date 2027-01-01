import { useEffect, useState, useSyncExternalStore } from 'react'
import { RoomEvent, type ByteStreamHandler, type Participant, type Room } from 'livekit-client'
import {
  ASK_TOPIC,
  FETCH_BY_ITSELF,
  FILE_TOPIC,
  HISTORY_TOPIC,
  MAX_FILE,
  MAX_MESSAGE,
  TOO_LARGE,
  allowedSize,
  cleanName,
  isPicture,
  readAsk,
  readHistory,
  writeHistory,
  type Ask,
  type ChatFile,
} from './chatFiles.ts'
import { colourOf } from './media.ts'

const CHAT_TOPIC = 'chat'
const PEEK_LASTS = 6000
/** How long to wait for an answer before asking the next person. */
const ANSWER_WITHIN = 4000
const MAX_HISTORY_SIZE = 3_000_000

export type ChatMessage = {
  id: number
  from: string
  name: string
  colour: string
  mine: boolean
  /** Empty for a file. */
  text: string
  time: Date
  /** From before this person joined. */
  earlier?: boolean
  file?: ChatFile
}

type State = {
  messages: ChatMessage[]
  open: boolean
  seen: number
  draft: string
  /** Chosen, but not sent yet. */
  files: { id: string; file: File; url?: string }[]
  problem: string
  /** The newest message, for a few seconds. */
  peek?: number
}

/**
 * Messages and files go straight to the people in the call. No server stores them: people who join
 * later get them from the others, and they are gone when everyone has left.
 */
class ChatStore {
  state: State = { messages: [], open: false, seen: 0, draft: '', files: [], problem: '' }
  private room: Room
  private listeners = new Set<() => void>()
  private nextId = 0
  private peekTimer?: ReturnType<typeof setTimeout>
  /** Files go one after another, so that they do not slow each other down. */
  private sending: Promise<unknown> = Promise.resolve()
  private fetching: Promise<unknown> = Promise.resolve()
  /** Who was asked for the earlier messages, and what to do with the answer. */
  private history?: { from: string; answer: (messages: Omit<ChatMessage, 'id'>[]) => void }
  private askedHistory = false
  /** What to do when a file that was asked for begins to arrive. */
  private starts = new Map<string, () => void>()

  constructor(room: Room) {
    this.room = room
  }

  subscribe = (listener: () => void) => {
    this.listeners.add(listener)
    return () => this.listeners.delete(listener)
  }
  current = () => this.state

  set(change: Partial<State>) {
    this.state = { ...this.state, ...change }
    for (const listener of this.listeners) listener()
  }

  start() {
    const { room } = this
    room.on(RoomEvent.DataReceived, this.onData)
    room.registerByteStreamHandler(FILE_TOPIC, this.onFile)
    room.registerByteStreamHandler(HISTORY_TOPIC, this.onHistory)
    if (!this.askedHistory) void this.askHistory()
  }

  stop() {
    const { room } = this
    room.off(RoomEvent.DataReceived, this.onData)
    room.unregisterByteStreamHandler(FILE_TOPIC)
    room.unregisterByteStreamHandler(HISTORY_TOPIC)
    clearTimeout(this.peekTimer)
    for (const { url } of this.state.files) if (url) URL.revokeObjectURL(url)
    for (const { file } of this.state.messages) if (file?.url) URL.revokeObjectURL(file.url)
  }

  private onData = (data: Uint8Array, from?: Participant, _kind?: unknown, topic?: string) => {
    if (!from) return
    if (topic === CHAT_TOPIC) {
      const text = new TextDecoder().decode(data).trim().slice(0, MAX_MESSAGE)
      if (text) this.add(from, text)
    }
    if (topic === ASK_TOPIC) {
      const ask = readAsk(data)
      if (ask) void this.answer(ask, from.identity).catch(() => {})
    }
  }

  private add(from: Participant, text: string, file?: ChatFile) {
    const message: ChatMessage = {
      id: this.nextId++,
      from: from.identity,
      name: from.name ?? '',
      colour: colourOf(from),
      mine: from.isLocal,
      text,
      time: new Date(),
      file,
    }
    this.set({ messages: [...this.state.messages, message] })
    if (message.mine) return
    this.set({ peek: message.id })
    clearTimeout(this.peekTimer)
    this.peekTimer = setTimeout(() => this.set({ peek: undefined }), PEEK_LASTS)
  }

  async send(text: string) {
    await this.room.localParticipant.publishData(new TextEncoder().encode(text), {
      topic: CHAT_TOPIC,
      reliable: true,
    })
    this.add(this.room.localParticipant, text)
  }

  // Files

  choose(files: Iterable<File>) {
    const problems: string[] = []
    const chosen = [...files].flatMap((file) => {
      if (file.size > MAX_FILE) problems.push(`${file.name} ${TOO_LARGE}`)
      else if (!file.size) problems.push(`${file.name} is empty, or a folder.`)
      else {
        return [{ id: crypto.randomUUID(), file, url: isPicture(file) ? URL.createObjectURL(file) : undefined }]
      }
      return []
    })
    this.set({ files: [...this.state.files, ...chosen], problem: problems.join(' ') })
  }

  unchoose(id: string) {
    const gone = this.state.files.find((f) => f.id === id)
    if (gone?.url) URL.revokeObjectURL(gone.url)
    this.set({ files: this.state.files.filter((f) => f !== gone), problem: '' })
  }

  sendChosen() {
    const { files } = this.state
    this.set({ files: [], problem: '' })
    for (const { id, file, url } of files) {
      const { type, size } = file
      const sent = { id, name: cleanName(file.name), type, size, state: 'moving', progress: 0, blob: file, url } as const
      this.add(this.room.localParticipant, '', { ...sent, url: url ?? URL.createObjectURL(saveable(file)) })
      this.sendFile(id)
    }
  }

  private fileOf = (id: string) => this.state.messages.find((m) => m.file?.id === id)?.file

  private update(id: string, change: Partial<ChatFile>) {
    this.set({
      messages: this.state.messages.map((m) =>
        m.file?.id === id ? { ...m, file: { ...m.file, ...change } } : m,
      ),
    })
  }

  /** In steps, because each one draws the chat again. */
  private progress(id: string, progress: number) {
    const before = this.fileOf(id)?.progress ?? 0
    if (progress - before >= 0.04) this.update(id, { progress })
  }

  /** To everyone, or only to the person who asked. */
  private sendFile(id: string, to?: string) {
    this.sending = this.sending.then(async () => {
      const file = this.fileOf(id)
      if (!file?.blob) return
      try {
        await this.room.localParticipant.sendBytes(new Uint8Array(await file.blob.arrayBuffer()), {
          topic: FILE_TOPIC,
          name: file.name,
          mimeType: file.type || 'application/octet-stream',
          attributes: { id },
          destinationIdentities: to ? [to] : undefined,
          compress: false,
          onProgress: (progress) => to || this.progress(id, progress ?? 0),
        })
        if (!to) this.update(id, { state: 'ready' })
      } catch {
        if (!to) this.update(id, { state: 'failed' })
      }
    })
  }

  private onFile: ByteStreamHandler = async (reader, { identity }) => {
    const { info } = reader
    const id = info.attributes?.id
    const size = allowedSize(info.size)
    const from = this.room.remoteParticipants.get(identity)
    if (!id || size === undefined || !from) return
    const known = this.fileOf(id)
    const asked = this.starts.get(id)
    if (known && (known.blob || (known.state === 'moving' && !asked))) return
    if (known) this.update(id, { state: 'moving', progress: 0 })
    else {
      const file = { id, name: cleanName(info.name), type: info.mimeType, size }
      this.add(from, '', { ...file, state: 'moving', progress: 0 })
    }
    this.starts.delete(id)
    asked?.()
    try {
      const parts: Uint8Array<ArrayBuffer>[] = []
      let arrived = 0
      for await (const part of reader) {
        parts.push(part as Uint8Array<ArrayBuffer>)
        arrived += part.length
        if (arrived > size) throw new Error('more than announced')
        this.progress(id, arrived / size)
      }
      if (arrived < size) throw new Error('not complete')
      const type = this.fileOf(id)?.type ?? ''
      const blob = new Blob(parts, { type: isPicture({ type }) ? type : 'application/octet-stream' })
      this.update(id, { state: 'ready', blob, url: URL.createObjectURL(blob) })
    } catch {
      this.update(id, { state: 'failed' })
    }
  }

  /** Gets a file from someone who has it, or sends an own one again. */
  fetch(id: string) {
    const message = this.state.messages.find((m) => m.file?.id === id)
    if (!message?.file || message.file.state === 'moving') return
    this.update(id, { state: 'moving', progress: 0 })
    if (message.file.blob) return this.sendFile(id)
    this.fetching = this.fetching.then(async () => {
      const people = this.others().sort((a, b) => Number(b === message.from) - Number(a === message.from))
      for (const person of people) {
        const starts = new Promise<void>((resolve) => this.starts.set(id, resolve))
        if (await this.ask(person, { file: id }, starts)) return
      }
      this.starts.delete(id)
      this.update(id, { state: 'failed' })
    })
  }

  // What was said before this person joined

  private others = () =>
    [...this.room.remoteParticipants.values()]
      .sort((a, b) => (a.joinedAt?.getTime() ?? 0) - (b.joinedAt?.getTime() ?? 0))
      .map((p) => p.identity)

  /** Resolves with the answer, or undefined if none comes. Older versions of Raza do not answer. */
  private async ask<T>(person: string, ask: Ask, answer: Promise<T>) {
    const publish = () =>
      this.room.localParticipant
        .publishData(new TextEncoder().encode(JSON.stringify(ask)), {
          topic: ASK_TOPIC,
          reliable: true,
          destinationIdentities: [person],
        })
        .catch(() => {})
    void publish()
    // Right after joining, the other side may not know yet who is asking, and then drops it.
    const again = 'history' in ask ? setInterval(publish, 700) : undefined
    const given = await Promise.race([
      answer.then((given) => given ?? true),
      new Promise<undefined>((resolve) => setTimeout(() => resolve(undefined), ANSWER_WITHIN)),
    ])
    clearInterval(again)
    return given
  }

  private async answer(ask: Ask, to: string) {
    if ('file' in ask) return this.sendFile(ask.file, to)
    const messages = this.state.messages.filter((m) => m.file?.state !== 'failed')
    await this.room.localParticipant.sendBytes(writeHistory(messages), {
      topic: HISTORY_TOPIC,
      destinationIdentities: [to],
    })
  }

  private async askHistory() {
    this.askedHistory = true
    const joined = Date.now()
    // The one who is here the longest knows the most.
    for (const person of this.others()) {
      const answer = new Promise<Omit<ChatMessage, 'id'>[]>((resolve) => {
        this.history = { from: person, answer: resolve }
      })
      const given = await this.ask(person, { history: true }, answer)
      if (Array.isArray(given) && given.length) return this.addEarlier(given, joined)
    }
  }

  private onHistory: ByteStreamHandler = async (reader, { identity }) => {
    const { history } = this
    if (history?.from !== identity || allowedSize(reader.info.size, MAX_HISTORY_SIZE) === undefined) return
    try {
      const data = new Blob((await reader.readAll()) as Uint8Array<ArrayBuffer>[])
      const bytes = new Uint8Array(await data.arrayBuffer())
      history.answer(readHistory(bytes, this.room.localParticipant.identity))
    } catch {
      // They left just now. The next person is asked.
    }
  }

  private addEarlier(given: Omit<ChatMessage, 'id'>[], joined: number) {
    // Those sent while this person was joining may have arrived here as well.
    const here = [...this.state.messages]
    const earlier = given.flatMap((message) => {
      if (message.time.getTime() > joined - 5000) {
        const same = here.findIndex((m) =>
          message.file ? m.file?.id === message.file.id : m.from === message.from && m.text === message.text,
        )
        if (same >= 0) {
          here.splice(same, 1)
          return []
        }
      }
      return [{ ...message, id: this.nextId++ }]
    })
    const { messages, seen, open } = this.state
    this.set({
      messages: [...earlier, ...messages],
      seen: open || seen ? seen + earlier.length : 0,
    })
    for (const { file } of earlier) {
      if (file && isPicture(file) && file.size <= FETCH_BY_ITSELF) this.fetch(file.id)
    }
  }
}

/** Other files must never open as a page of Raza, which could then act in its name. */
const saveable = (file: Blob) => (isPicture(file) ? file : new Blob([file], { type: 'application/octet-stream' }))

export function useChat(room: Room) {
  const [store] = useState(() => new ChatStore(room))
  const state = useSyncExternalStore(store.subscribe, store.current)
  useEffect(() => {
    store.start()
    return () => store.stop()
  }, [store])

  const { messages, open, draft, files, problem } = state
  return {
    messages,
    open,
    draft,
    files,
    problem,
    setDraft: (draft: string) => store.set({ draft }),
    send: (text: string) => store.send(text),
    choose: (files: Iterable<File>) => store.choose(files),
    unchoose: (id: string) => store.unchoose(id),
    sendChosen: () => store.sendChosen(),
    fetch: (id: string) => store.fetch(id),
    /** The newest message, for a few seconds, while the panel is closed. */
    peek: open ? undefined : messages.find((m) => m.id === state.peek),
    unread: open ? 0 : messages.slice(state.seen).filter((m) => !m.mine).length,
    setOpen: (next: boolean) =>
      store.set({ open: next, seen: store.state.messages.length, peek: undefined }),
  }
}

export type Chat = ReturnType<typeof useChat>
