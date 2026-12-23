import { useEffect, useRef, useState } from 'react'
import { mdiAlertCircleOutline, mdiCheck, mdiClose, mdiContentCopy, mdiSend } from '@mdi/js'
import { IconButton } from './IconButton.tsx'
import { MAX_MESSAGE, type Chat } from './useChat.ts'

const GROUP_WITHIN = 60_000

export default function ChatPanel({ chat }: { chat: Chat }) {
  const { messages, draft } = chat
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)
  const list = useRef<HTMLDivElement>(null)
  const input = useRef<HTMLTextAreaElement>(null)
  const atEnd = useRef(true)

  useEffect(() => {
    // On a phone this would open the keyboard over the messages.
    if (matchMedia('(hover: hover)').matches) input.current?.focus()
  }, [])

  // Follows new messages, unless you scrolled up to read older ones.
  useEffect(() => {
    if (atEnd.current || messages.at(-1)?.mine) list.current?.scrollTo(0, list.current.scrollHeight)
  }, [messages])

  async function submit() {
    const text = draft.trim()
    if (!text || busy) return
    setBusy(true)
    setFailed(false)
    try {
      await chat.send(text)
      chat.setDraft('')
    } catch {
      setFailed(true)
    } finally {
      setBusy(false)
    }
  }

  return (
    <aside
      className="chat"
      aria-label="Chat"
      onKeyDown={(event) => event.key === 'Escape' && chat.setOpen(false)}
    >
      <header>
        <h2>Chat</h2>
        <IconButton icon={mdiClose} label="Close chat" onClick={() => chat.setOpen(false)} />
      </header>
      <div
        className="messages"
        role="log"
        ref={list}
        onScroll={({ currentTarget: e }) => {
          atEnd.current = e.scrollHeight - e.scrollTop - e.clientHeight < 60
        }}
      >
        <p className="muted small">
          Only people in the call now can see new messages. The chat is gone when you leave.
        </p>
        {messages.map((m, i) => {
          const before = messages[i - 1]
          const grouped =
            before?.from === m.from && m.time.getTime() - before.time.getTime() < GROUP_WITHIN
          return (
            <div
              key={m.id}
              className={`message ${m.mine ? 'mine' : ''} ${grouped ? '' : 'first'}`}
            >
              <CopyButton text={m.text} />
              {!grouped && !m.mine && (
                <p className="from">
                  <i style={{ background: m.colour }} />
                  <b>{m.name}</b>
                </p>
              )}
              {m.mine && <span className="sr-only">You:</span>}
              <p className="text" dir="auto">{withLinks(m.text)}</p>
              <time>{m.time.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}</time>
            </div>
          )
        })}
      </div>
      {failed && <p className="error small" role="alert">Not sent. Check your connection and try again.</p>}
      <form
        onSubmit={(event) => {
          event.preventDefault()
          void submit()
        }}
      >
        <textarea
          ref={input}
          aria-label="Message"
          placeholder="Send a message"
          rows={1}
          dir="auto"
          maxLength={MAX_MESSAGE}
          enterKeyHint="send"
          value={draft}
          onChange={(event) => chat.setDraft(event.target.value)}
          onKeyDown={(event) => {
            if (event.key !== 'Enter' || event.shiftKey || event.nativeEvent.isComposing) return
            event.preventDefault()
            void submit()
          }}
        />
        <IconButton
          type="submit"
          icon={mdiSend}
          label="Send message"
          className="active"
          disabled={busy || !draft.trim()}
        />
      </form>
    </aside>
  )
}

function CopyButton({ text }: { text: string }) {
  const [result, setResult] = useState<'copied' | 'failed'>()

  useEffect(() => {
    if (!result) return
    const timer = setTimeout(() => setResult(undefined), 2000)
    return () => clearTimeout(timer)
  }, [result])

  async function copy() {
    try {
      await navigator.clipboard.writeText(text)
      setResult('copied')
    } catch {
      setResult('failed')
    }
  }

  const [icon, label] =
    result === 'copied'
      ? [mdiCheck, 'Copied']
      : result === 'failed'
        ? [mdiAlertCircleOutline, 'Could not copy']
        : [mdiContentCopy, 'Copy message']
  return <IconButton icon={icon} label={label} className={`copy ${result ?? ''}`} onClick={copy} />
}

/** Splitting on a captured group puts the links at the odd positions. */
const LINK = /(https?:\/\/[^\s<>"]*[^\s<>".,;:!?)\]'])/i

const withLinks = (text: string) =>
  text.split(LINK).map((part, i) =>
    i % 2 ? (
      <a key={i} href={part} target="_blank" rel="noopener noreferrer">{part}</a>
    ) : (
      part
    ),
  )
