import { useEffect } from 'react'

/** Keeps a phone's screen on during the call. Phones drop the lock when the tab is hidden. */
export function useWakeLock() {
  useEffect(() => {
    let lock: WakeLockSentinel | undefined
    let ended = false
    const request = async () => {
      if (document.visibilityState !== 'visible') return
      try {
        const got = await navigator.wakeLock?.request('screen')
        if (ended) void got?.release()
        else lock = got
      } catch {
        // Refused, for example when the battery is low. The call works without it.
      }
    }
    void request()
    document.addEventListener('visibilitychange', request)
    return () => {
      ended = true
      document.removeEventListener('visibilitychange', request)
      void lock?.release()
    }
  }, [])
}
