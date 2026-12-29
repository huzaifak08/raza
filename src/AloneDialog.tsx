import { useEffect, useRef, useState } from 'react'
import { endCountdown, sendNotice } from './useToolbar.ts'

const ASK_AFTER = 3 * 60_000
const LEAVE_AFTER = 30_000

/** Someone may have forgotten to leave. Show this while they are the only one in the meeting. */
export default function AloneDialog({ onLeave, onAsk }: {
  onLeave: (byItself: boolean) => void
  /** Tells when they leave by itself, or nothing when the question is gone. */
  onAsk: (until?: number) => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  // Compares times instead of counting, because browsers slow down timers in hidden tabs.
  const [since, setSince] = useState(() => Date.now())
  const [now, setNow] = useState(since)
  const left = Math.ceil((since + ASK_AFTER + LEAVE_AFTER - now) / 1000)
  const asking = now - since >= ASK_AFTER
  const over = left <= 0

  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 500)
    return () => clearInterval(timer)
  }, [])

  useEffect(() => {
    if (asking && !dialog.current?.open) dialog.current?.showModal()
  }, [asking])

  const leave = useRef(onLeave)
  useEffect(() => {
    leave.current = onLeave
  })
  useEffect(() => {
    if (over) leave.current(true)
  }, [over])

  function stay() {
    const time = Date.now()
    setSince(time)
    setNow(time)
  }

  // They may be looking at another tab. The extension shows the same question there.
  useEffect(() => {
    if (!asking) return
    const onMessage = ({ source, data }: MessageEvent) => {
      if (source !== window || data?.from !== 'raza-extension' || data.type !== 'command') return
      if (data.command === 'stay') dialog.current?.close()
      if (data.command === 'leave') leave.current(false)
    }
    window.addEventListener('message', onMessage)
    const until = since + ASK_AFTER + LEAVE_AFTER
    sendNotice('You are the only one in this meeting.', until)
    onAsk(until)
    return () => {
      window.removeEventListener('message', onMessage)
      endCountdown()
      onAsk()
    }
  }, [asking, since, onAsk])

  if (!asking) return null

  return (
    <dialog ref={dialog} className="card" aria-labelledby="alone-title" onClose={stay}>
      <h2 id="alone-title">Are you still there?</h2>
      <p>You are the only one in this meeting.</p>
      <p role="timer">
        Leaving automatically in <strong>{Math.max(0, left)} {left === 1 ? 'second' : 'seconds'}</strong>
      </p>
      <div className="dialog-buttons">
        <button type="button" onClick={() => onLeave(false)}>Leave</button>
        <button type="button" className="primary" autoFocus onClick={() => dialog.current?.close()}>Stay</button>
      </div>
    </dialog>
  )
}
