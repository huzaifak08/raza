import { useEffect, useRef, useState } from 'react'
import type { LocalParticipant } from 'livekit-client'

const TYPING = 'input, textarea, select, [contenteditable], dialog'

/** While someone who is muted holds the space bar, the microphone is on. Returns whether it is held. */
export function useHoldToTalk(me: LocalParticipant, onError: (error: unknown) => void) {
  const [talking, setTalking] = useState(false)
  const fail = useRef(onError)
  useEffect(() => {
    fail.current = onError
  })

  useEffect(() => {
    let held = false
    let withMouse = true
    // One after another, also if the key is only tapped.
    let busy = Promise.resolve()
    const turn = (on: boolean) => {
      held = on
      setTalking(on)
      busy = busy
        .then(() => me.setMicrophoneEnabled(on))
        .then(
          () => {},
          (error) => {
            if (on) fail.current(error)
          },
        )
    }

    const onDown = (event: KeyboardEvent) => {
      if (event.key === 'Tab') withMouse = false
      if (event.code !== 'Space') return
      if (held) return event.preventDefault()
      const at = event.target instanceof Element ? event.target : undefined
      if (event.repeat || event.ctrlKey || event.altKey || event.metaKey || me.isMicrophoneEnabled) return
      if (at?.closest(TYPING) || document.querySelector('dialog[open]')) return
      // People who use the keyboard press buttons with it. After a click, a button only looks idle.
      if (!withMouse && at?.closest('button, a')) return
      event.preventDefault()
      turn(true)
    }
    const release = () => {
      if (held) turn(false)
    }
    const onUp = (event: KeyboardEvent) => {
      if (event.code !== 'Space' || !held) return
      event.preventDefault() // Firefox would press the button now
      release()
    }
    const onPointer = () => {
      withMouse = true
    }
    document.addEventListener('keydown', onDown)
    document.addEventListener('keyup', onUp)
    document.addEventListener('pointerdown', onPointer, true)
    window.addEventListener('blur', release)
    document.addEventListener('visibilitychange', release)
    return () => {
      document.removeEventListener('keydown', onDown)
      document.removeEventListener('keyup', onUp)
      document.removeEventListener('pointerdown', onPointer, true)
      window.removeEventListener('blur', release)
      document.removeEventListener('visibilitychange', release)
    }
  }, [me])
  return talking
}
