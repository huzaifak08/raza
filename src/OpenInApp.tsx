import { useState } from 'react'
import { mdiMicrosoftWindows } from '@mdi/js'
import { Icon } from './IconButton.tsx'
import { passFor } from './passes.ts'

/** The Microsoft Store: signed, so Windows shows no warning, and it installs updates. */
export const WINDOWS_APP = 'https://apps.microsoft.com/detail/9P3VDC75N1V5'

/** Opens this meeting in the Windows app. A website cannot find out whether that is installed. */
export default function OpenInApp({ meeting }: { meeting: string }) {
  const [pressed, setPressed] = useState(false)
  if (!/Windows/.test(navigator.userAgent)) return null
  const pass = passFor(meeting)
  return (
    <div className="windows-app">
      <a className="button" href={`raza://m/${meeting}${pass && `#${pass}`}`} onClick={() => setPressed(true)}>
        <Icon path={mdiMicrosoftWindows} />
        Open in the app
      </a>
      {pressed && (
        <p className="small" role="status">
          Nothing happened? <a href={WINDOWS_APP}>Get or update the app</a>, or join here.
        </p>
      )}
    </div>
  )
}
