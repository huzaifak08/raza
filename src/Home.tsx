import { mdiMicrosoftWindows } from '@mdi/js'
import { useState, type FormEvent } from 'react'
import { createMeeting, errorText } from './api.ts'
import { Icon } from './IconButton.tsx'
import Page from './Page.tsx'

/** The Microsoft Store: signed, so Windows shows no warning, and it installs updates. */
const WINDOWS_APP = 'https://apps.microsoft.com/detail/9P3VDC75N1V5'
/** Needs no Store or Microsoft account, but is not signed (.github/workflows/windows.yml). */
const INSTALLER = 'https://github.com/huzaifak08/raza/releases/latest/download/raza-setup.exe'

export default function Home() {
  const [password, setPassword] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [downloaded, setDownloaded] = useState(false)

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

  const windowsApp = (
    <div className="windows-app">
      <a className="button" href={WINDOWS_APP}>
        <Icon path={mdiMicrosoftWindows} />
        Download for Windows
      </a>
      <a className="small" href={INSTALLER} onClick={() => setDownloaded(true)}>
        Store not working? Download directly
      </a>
      {downloaded && (
        <p className="small" role="status">If Windows warns you, choose “More info”, then “Run anyway”.</p>
      )}
    </div>
  )

  return (
    <Page corner={windowsApp}>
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
