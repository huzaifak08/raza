import { useEffect, useState, useSyncExternalStore, type RefObject } from 'react'

const PORTRAIT = matchMedia('(orientation: portrait)')
const watchPortrait = (update: () => void) => {
  PORTRAIT.addEventListener('change', update)
  return () => PORTRAIT.removeEventListener('change', update)
}

/** TypeScript does not know these, because not every browser has them. */
type LockableOrientation = ScreenOrientation & { lock?: (to: 'landscape') => Promise<void> }

/**
 * Shows the shared screen as large as possible. iPhones allow real full screen for plain videos only,
 * which would lose the cursors, so there it fills the page instead.
 *
 * On a phone it can also be shown sideways: by turning the phone's display where that is allowed
 * ('display'), or else by turning only the picture ('picture').
 */
export function useFullScreen(element: RefObject<HTMLElement | null>, available: boolean) {
  const [wanted, setWanted] = useState(false)
  const [sideways, setSideways] = useState<'display' | 'picture'>()
  const portrait = useSyncExternalStore(watchPortrait, () => PORTRAIT.matches)
  // A new share must not start in full screen because the last one did.
  if (wanted && !available) {
    setWanted(false)
    setSideways(undefined)
  }
  const on = wanted && available
  const isPhone = matchMedia('(pointer: coarse)').matches

  async function turn() {
    try {
      await (screen.orientation as LockableOrientation).lock!('landscape')
      setSideways('display')
    } catch {
      setSideways('picture')
    }
  }

  function turnBack() {
    if (sideways === 'display') screen.orientation.unlock()
    setSideways(undefined)
  }

  async function enter(wide: boolean) {
    setWanted(true)
    try {
      await element.current?.requestFullscreen({ navigationUI: 'hide' })
    } catch {
      // Not allowed here. Filling the page still works.
    }
    if (isPhone && wide && PORTRAIT.matches) await turn()
  }

  // Leaving real full screen, also with Escape or the phone's back button, ends all of it.
  useEffect(() => {
    const onChange = () => {
      if (document.fullscreenElement) return
      setWanted(false)
      setSideways(undefined) // the browser turns the display back by itself
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && !document.fullscreenElement) onChange()
    }
    document.addEventListener('fullscreenchange', onChange)
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('fullscreenchange', onChange)
      document.removeEventListener('keydown', onKey)
    }
  }, [])

  function exit() {
    turnBack()
    setWanted(false)
    if (document.fullscreenElement) void document.exitFullscreen().catch(() => {})
  }

  // The share ended, so there is nothing left to show.
  useEffect(() => {
    if (!available && document.fullscreenElement) void document.exitFullscreen().catch(() => {})
  }, [available])

  return {
    on,
    enter,
    exit,
    /** The picture itself is turned a quarter. Not needed once the phone is held sideways. */
    turned: on && sideways === 'picture' && portrait,
    canTurn: on && isPhone && (portrait || sideways === 'display'),
    toggleTurn: () => (sideways ? turnBack() : void turn()),
  }
}

export type FullScreen = ReturnType<typeof useFullScreen>
