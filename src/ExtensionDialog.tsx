import { useEffect, useRef, useState } from 'react'
import { EXTENSION, isDesktopChrome, useExtension } from './extension.ts'

const DECLINED = 'raza-extension-declined'
const ASK_AGAIN_AFTER = 7 * 24 * 60 * 60 * 1000

function declinedRecently() {
  try {
    return Date.now() - Number(localStorage.getItem(DECLINED)) < ASK_AGAIN_AFTER
  } catch {
    return false
  }
}

/** Offers the extension before joining. It closes by itself once the extension is installed. */
export default function ExtensionDialog() {
  const installed = useExtension()
  const [declined, setDeclined] = useState(declinedRecently)
  const [opened, setOpened] = useState(false)
  const dialog = useRef<HTMLDialogElement>(null)
  const install = useRef<HTMLAnchorElement>(null)
  const show = isDesktopChrome && !installed && !declined

  useEffect(() => {
    if (!show || dialog.current?.open) return
    dialog.current?.showModal()
    install.current?.focus()
  }, [show])

  if (!show) return null

  function decline() {
    setDeclined(true)
    try {
      localStorage.setItem(DECLINED, String(Date.now()))
    } catch {
      // Then it asks again next time.
    }
  }

  return (
    <dialog ref={dialog} className="card" aria-labelledby="extension-title" onClose={decline}>
      <h2 id="extension-title">Better screen sharing and pointing</h2>
      <p>
        Install the free Raza cursors extension. When you share a Chrome tab or window, your team’s
        cursors then appear right on the page, so you see exactly what they point at.
      </p>
      <p className="muted small" role="status">
        {opened
          ? 'Press “Add to Chrome” in the new tab, then come back here. This box closes by itself.'
          : 'You only need it to share your screen, not to watch.'}
      </p>
      <div className="dialog-buttons">
        <button type="button" onClick={() => dialog.current?.close()}>Not now</button>
        <a
          ref={install}
          className="button primary"
          href={EXTENSION}
          target="_blank"
          rel="noreferrer"
          onClick={() => setOpened(true)}
        >
          Install extension
        </a>
      </div>
    </dialog>
  )
}
