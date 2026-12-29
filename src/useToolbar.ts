import { useEffect, useRef } from 'react'

/** What the extension's toolbar button shows. extension/popup.js reads it, so change both together. */
export type ToolbarCall = {
  /** When the meeting began, in milliseconds. */
  since: number
  reconnecting: boolean
  mic: boolean
  camera: boolean
  sharing: boolean
  cursors: boolean
  unread: number
  /** The last one, if it is someone else's. Not while sharing, because viewers could see it. */
  message?: { name: string; colour: string; text: string }
  /** Something that went wrong, for a few seconds. */
  problem: string
  /** When someone who is alone leaves by itself, once they are asked about it. */
  aloneUntil?: number
  people: {
    name: string
    colour: string
    me: boolean
    mic: boolean
    speaking: boolean
    sharing: boolean
    connection?: { strength: string; speed?: string }
  }[]
}

export type ToolbarActions = Record<
  'mic' | 'camera' | 'cursors' | 'stop' | 'chat' | 'hang-up',
  () => void
>

const send = (call: ToolbarCall | null) =>
  window.postMessage({ from: 'raza-page', type: 'call', call }, window.location.origin)

/**
 * A short message for whatever page the person is looking at, because Raza may be in another tab.
 * With `endsAt` it counts down and offers Stay and Leave. extension/overlay.js shows it.
 */
export const sendNotice = (text: string, endsAt?: number) =>
  window.postMessage({ from: 'raza-page', type: 'notice', text, endsAt }, window.location.origin)

/** Takes away the notice with the countdown. */
export const endCountdown = () =>
  window.postMessage({ from: 'raza-page', type: 'notice' }, window.location.origin)

/** Lets the presenter control the call from any tab, with the optional Chrome extension. */
export function useToolbar(call: ToolbarCall, actions: ToolbarActions) {
  const latest = useRef({ call, actions })
  useEffect(() => {
    latest.current = { call, actions }
  })

  const text = JSON.stringify(call)
  useEffect(() => send(JSON.parse(text)), [text])

  useEffect(() => {
    const onMessage = ({ source, data }: MessageEvent) => {
      if (source !== window || data?.from !== 'raza-extension') return
      if (data.type === 'ready') send(latest.current.call) // installed or updated during the call
      if (data.type !== 'command') return
      const { actions } = latest.current
      if (Object.hasOwn(actions, data.command)) actions[data.command as keyof ToolbarActions]()
    }
    window.addEventListener('message', onMessage)
    return () => {
      window.removeEventListener('message', onMessage)
      send(null)
    }
  }, [])
}
