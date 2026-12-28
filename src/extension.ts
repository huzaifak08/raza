import { useEffect, useState } from 'react'

export const EXTENSION =
  'https://chromewebstore.google.com/detail/raza-cursors/iafbhjebeaoohdefmlcconhoidiefjmn'

/** Chrome or a browser built on it, on a computer. Only these can have the extension. */
export const isDesktopChrome =
  /Chrome\//.test(navigator.userAgent) && !/Android|Mobile/.test(navigator.userAgent)

/** The extension marks the page before Raza starts (raza-page.js). */
export const hasExtension = () => 'razaExtension' in document.documentElement.dataset

/** Older versions do not say which they are. Those cannot draw when the entire screen is shared. */
export const canDrawOnScreen = () => 'razaExtensionVersion' in document.documentElement.dataset

const installedVersion = () =>
  hasExtension() && (document.documentElement.dataset.razaExtensionVersion ?? 'old')

/** Its version, or false without it. Also notices when the extension is installed or updated while Raza is open. */
export function useExtension() {
  const [installed, setInstalled] = useState(installedVersion)
  useEffect(() => {
    const update = ({ source, data }: MessageEvent) => {
      if (source === window && data?.from === 'raza-extension') setInstalled(installedVersion())
    }
    window.addEventListener('message', update)
    return () => window.removeEventListener('message', update)
  }, [])
  return installed
}
