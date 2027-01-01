import { useEffect, useRef, useState } from 'react'
import {
  mdiAlertCircleOutline,
  mdiCheck,
  mdiClose,
  mdiContentCopy,
  mdiDownload,
  mdiFileOutline,
  mdiPaperclip,
  mdiRefresh,
  mdiSend,
} from '@mdi/js'
import { MAX_MESSAGE, isPicture, sizeText, type ChatFile } from './chatFiles.ts'
import { Icon, IconButton } from './IconButton.tsx'
import type { Chat } from './useChat.ts'

const GROUP_WITHIN = 60_000

export default function ChatPanel({ chat }: { chat: Chat }) {
  const { messages, draft } = chat
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)
  const list = useRef<HTMLDivElement>(null)
  const input = useRef<HTMLTextAreaElement>(null)
  const picker = useRef<HTMLInputElement>(null)
  const atEnd = useRef(true)

  useEffect(() => {
    // On a phone this would open the keyboard over the messages.
    if (matchMedia('(hover: hover)').matches) input.current?.focus()
  }, [])

  // Follows new messages, unless you scrolled up to read older ones.
  useEffect(() => {
    if (atEnd.current || messages.at(-1)?.mine) list.current?.scrollTo(0, list.current.scrollHeight)
  }, [messages])
  const follow = () => {
    if (atEnd.current) list.current?.scrollTo(0, list.current.scrollHeight)
  }

  async function submit() {
    const text = draft.trim()
    if (busy || (!text && !chat.files.length)) return
    if (!text) return chat.sendChosen()
    setBusy(true)
    setFailed(false)
    try {
      await chat.send(text)
      chat.setDraft('')
      chat.sendChosen()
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
          People who join later can read this chat too. Nothing is stored: it is gone when everyone has left.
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
              {m.file ? <FileButton file={m.file} onFetch={() => chat.fetch(m.file!.id)} /> : <CopyButton text={m.text} />}
              {!grouped && !m.mine && (
                <p className="from">
                  <i style={{ background: m.colour }} />
                  <b>{m.name}</b>
                </p>
              )}
              {m.mine && <span className="sr-only">You:</span>}
              {m.file ? (
                <FileView file={m.file} mine={m.mine} onSize={follow} />
              ) : (
                <p className="text" dir="auto">{withLinks(m.text)}</p>
              )}
              <time>{m.time.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}</time>
            </div>
          )
        })}
      </div>
      {failed && <p className="error small" role="alert">Not sent. Check your connection and try again.</p>}
      {chat.problem && <p className="error small" role="alert">{chat.problem}</p>}
      {chat.files.length > 0 && (
        <ul className="chosen" aria-label="Files to send">
          {chat.files.map(({ id, file, url }) => (
            <li key={id}>
              {url ? <img src={url} alt="" /> : <Icon path={mdiFileOutline} />}
              <span>{file.name}<small>{sizeText(file.size)}</small></span>
              <IconButton icon={mdiClose} label={`Remove ${file.name}`} onClick={() => chat.unchoose(id)} />
            </li>
          ))}
        </ul>
      )}
      <form
        onSubmit={(event) => {
          event.preventDefault()
          void submit()
        }}
      >
        <input
          ref={picker}
          type="file"
          multiple
          hidden
          onChange={({ currentTarget }) => {
            chat.choose(currentTarget.files ?? [])
            currentTarget.value = '' // so that the same file can be chosen again
            input.current?.focus()
          }}
        />
        <IconButton
          icon={mdiPaperclip}
          label="Add pictures or files"
          onClick={() => picker.current?.click()}
        />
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
          onPaste={(event) => {
            const { files, types } = event.clipboardData
            // Word and Excel add a picture of the text that was copied.
            if (!files.length || types.includes('text/plain')) return
            event.preventDefault()
            chat.choose(files)
          }}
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
          disabled={busy || (!draft.trim() && !chat.files.length)}
        />
      </form>
    </aside>
  )
}

/** Saves the file, or gets it if it is not here. */
function FileButton({ file, onFetch }: { file: ChatFile; onFetch: () => void }) {
  if (file.state === 'moving') return null
  if (file.state === 'ready' && file.url) {
    return (
      <a className="round copy" href={file.url} download={file.name} title="Save" aria-label={`Save ${file.name}`}>
        <Icon path={mdiDownload} />
      </a>
    )
  }
  const failed = file.state === 'failed'
  return (
    <IconButton
      icon={failed ? mdiRefresh : mdiDownload}
      label={failed ? 'Try again' : 'Download'}
      className="copy"
      onClick={onFetch}
    />
  )
}

function FileView({ file, mine, onSize }: { file: ChatFile; mine: boolean; onSize: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [broken, setBroken] = useState(false)
  const { state, url, name } = file
  const percent = `${Math.round(file.progress * 100)}%`
  const status =
    state === 'moving'
      ? `${mine ? 'Sending' : 'Receiving'}… ${percent}`
      : state === 'failed'
        ? mine ? 'Not sent' : 'Could not get it'
        : sizeText(file.size)
  if (url && isPicture(file) && !broken) {
    const picture = <img src={url} alt={name} onLoad={onSize} onError={() => setBroken(true)} />
    return (
      <div className="picture-message">
        <button type="button" title="Show larger" onClick={() => dialog.current?.showModal()}>{picture}</button>
        {state !== 'ready' && <small role="status">{status}</small>}
        <dialog
          ref={dialog}
          className="viewer"
          aria-label={name}
          onKeyDown={(event) => event.stopPropagation()} // Escape closes only this, not the chat
          onClick={() => dialog.current?.close()}
        >
          <img src={url} alt={name} />
          <IconButton icon={mdiClose} label="Close" />
        </dialog>
      </div>
    )
  }
  return (
    <div className="file">
      <Icon path={mdiFileOutline} />
      <span>{name}<small role="status">{status}</small></span>
      {state === 'moving' && <i style={{ width: percent }} />}
    </div>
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
