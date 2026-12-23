import { useEffect, useRef, useState } from 'react'
import { errorText, sendInvites } from './api.ts'

/** The box for emailing the meeting link to people. */
export default function InviteDialog(props: {
  meeting: string
  name: string
  copied: boolean
  onCopyLink: () => void
  onClose: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [emails, setEmails] = useState('')
  const [busy, setBusy] = useState(false)
  const [sent, setSent] = useState('')
  const [error, setError] = useState('')

  useEffect(() => {
    if (!dialog.current?.open) dialog.current?.showModal()
  }, [])

  async function submit(event: React.FormEvent) {
    event.preventDefault()
    const list = emails.split(',').map((e) => e.trim()).filter(Boolean)
    setBusy(true)
    setSent('')
    setError('')
    try {
      const { failed } = await sendInvites(props.meeting, props.name, list)
      const done = list.filter((e) => !failed.includes(e))
      if (done.length) setSent(`Invite sent to ${done.join(', ')}.`)
      if (failed.length) setError(`Could not send to ${failed.join(', ')}. Copy the link instead.`)
      setEmails(failed.join(', '))
    } catch (e) {
      setError(errorText(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <dialog ref={dialog} className="card" aria-labelledby="invite-title" onClose={props.onClose}>
      <form onSubmit={submit}>
        <h2 id="invite-title">Add people</h2>
        <label>
          Email addresses
          <input
            type="email"
            multiple
            required
            autoFocus
            autoComplete="email"
            placeholder="name@example.com"
            value={emails}
            onChange={(e) => setEmails(e.target.value)}
          />
        </label>
        <p className="muted small">
          They get an email with a button to join. For more than one person, put a comma between
          addresses.
        </p>
        {sent && <p role="status">{sent}</p>}
        {error && <p className="error" role="alert">{error}</p>}
        <div className="dialog-buttons">
          <button type="button" className="copy" onClick={props.onCopyLink}>
            {props.copied ? 'Copied' : 'Copy link'}
          </button>
          <button type="button" onClick={() => dialog.current?.close()}>Close</button>
          <button className="primary" disabled={busy || !emails.trim()}>
            {busy ? 'Sending…' : 'Send invite'}
          </button>
        </div>
      </form>
    </dialog>
  )
}
