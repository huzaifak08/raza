import { useEffect, useRef, useState } from 'react'
import { mdiClose } from '@mdi/js'
import { errorText, sendInvites } from './api.ts'
import { Icon } from './IconButton.tsx'
import { forgetEmail, recentEmails, rememberEmails, suggest } from './recentEmails.ts'

/** The box for emailing the meeting link to people. */
export default function InviteDialog(props: {
  meeting: string
  name: string
  copied: boolean
  onCopyLink: () => void
  onClose: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const input = useRef<HTMLInputElement>(null)
  const [emails, setEmails] = useState('')
  const [recent, setRecent] = useState(recentEmails)
  const suggested = suggest(emails, recent)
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
      if (done.length) {
        setSent(`Invite sent to ${done.join(', ')}.`)
        setRecent(rememberEmails(done))
      }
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
            ref={input}
            type="email"
            multiple
            required
            autoFocus
            autoComplete="off" // the suggestions below take its place
            placeholder="name@example.com"
            value={emails}
            onChange={(e) => setEmails(e.target.value)}
          />
        </label>
        {suggested.emails.length > 0 && (
          <div className="recent" role="group" aria-label="Recently invited">
            <span className="muted small">Recent</span>
            {suggested.emails.map((email) => (
              <span key={email} className="recent-email">
                <button
                  type="button"
                  title={`Add ${email}`}
                  onClick={() => {
                    setEmails(suggested.pick(email))
                    input.current?.focus()
                  }}
                >
                  {email}
                </button>
                <button
                  type="button"
                  aria-label={`Remove ${email} from recent`}
                  title="Remove from recent"
                  onClick={() => setRecent(forgetEmail(email))}
                >
                  <Icon path={mdiClose} />
                </button>
              </span>
            ))}
          </div>
        )}
        <p className="muted small">
          They get an email with a button to join, and come in directly. People with only the link ask
          first. For more than one person, put a comma between addresses.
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
