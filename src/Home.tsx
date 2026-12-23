import { useState, type FormEvent } from 'react'
import { createMeeting, errorText } from './api.ts'
import Page from './Page.tsx'

export default function Home() {
  const [password, setPassword] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')

  async function submit(event: FormEvent) {
    event.preventDefault()
    setBusy(true)
    setError('')
    try {
      const { meeting } = await createMeeting(password)
      window.location.assign(`/m/${meeting}`)
    } catch (e) {
      setError(errorText(e))
      setBusy(false)
    }
  }

  return (
    <Page>
      <p className="badge">Team meetings</p>
      <h1 className="headline">
        Meet, share and point at things <em>together</em>
      </h1>
      <p className="lead">Share your screen and see everyone’s cursor on it, each with a name.</p>
      <form className="card" onSubmit={submit}>
        <label>
          Team password
          <input
            type="password"
            autoComplete="current-password"
            required
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        </label>
        {error && <p className="error" role="alert">{error}</p>}
        <button className="primary" disabled={busy}>{busy ? 'Creating…' : 'New meeting'}</button>
        <p className="muted small">Joining someone else’s meeting? Just open the link they sent you.</p>
      </form>
    </Page>
  )
}
