import { useState, type FormEvent } from 'react'
import { createMeeting, errorText } from './api.ts'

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
    <main className="page">
      <form className="card" onSubmit={submit}>
        <h1>
          Raza <span lang="ps" dir="rtl">راځه</span>
        </h1>
        <p className="muted">Meet, share your screen, and point at things together.</p>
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
    </main>
  )
}
