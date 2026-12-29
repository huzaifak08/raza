import { useEffect } from 'react'

/** Makes the tab easy to find among others during a call: a red icon, and it says so. */
export function useCallIcon() {
  useEffect(() => {
    const icon = document.querySelector<HTMLLinkElement>('link[rel="icon"]')
    const before = { icon: icon?.href, title: document.title }
    if (icon) icon.href = '/favicon-call.svg'
    document.title = 'In a meeting · Raza'
    return () => {
      if (icon && before.icon) icon.href = before.icon
      document.title = before.title
    }
  }, [])
}
