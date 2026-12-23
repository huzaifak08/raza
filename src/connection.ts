import { useEffect } from 'react'
import { ConnectionQuality, ConnectionState, RoomEvent, type Participant, type Room } from 'livekit-client'

// Browsers do not tell how fast the internet is, so each person times a small download from our own
// site and shares the result. How steady the connection is comes from LiveKit, all the time.

const FIRST_AFTER = 3000 // joining itself needs the connection
const EVERY = 60_000
/** Later tests are smaller, so that a long call does not use up anyone's mobile data. */
const FIRST_SIZE = 2_000_000
const NEXT_SIZE = 500_000
const NOT_SOONER_THAN = 30_000
/** Long enough to be useful, short enough not to disturb the call. */
const STOP_AFTER = 2000
/** The file is too small to tell faster ones apart. */
const FASTEST = 50

/** Megabits per second that arrive here, or undefined if it could not be measured. */
async function measure(size: number) {
  const abort = new AbortController()
  const timer = setTimeout(() => abort.abort(), STOP_AFTER)
  const samples: { time: number; bytes: number }[] = []
  let bytes = 0
  try {
    const response = await fetch('/speed.bin', {
      cache: 'no-store',
      signal: abort.signal,
      headers: { Range: `bytes=0-${size - 1}` },
    })
    if (!response.ok || !response.body) return
    const reader = response.body.getReader()
    for (;;) {
      const { value, done } = await reader.read()
      if (done) break
      bytes += value.length
      samples.push({ time: performance.now(), bytes })
    }
  } catch {
    // Out of time or offline. What arrived until now still counts.
  } finally {
    clearTimeout(timer)
  }
  const [first, last] = [samples[0], samples.at(-1)]
  if (!first || !last || bytes < 20_000) return
  // Downloads start slowly, so leave out the beginning.
  const from = samples.find((s) => s.time >= first.time + (last.time - first.time) / 4) ?? first
  const seconds = (last.time - from.time) / 1000
  if (seconds < 0.01) return bytes >= size ? FASTEST : undefined
  return Math.min(FASTEST, ((last.bytes - from.bytes) * 8) / 1e6 / seconds)
}

/** Measures this person's speed now and then, and shares it with the others in the call. */
export function useSpeed(room: Room) {
  useEffect(() => {
    const me = room.localParticipant
    let stopped = false
    let measuredAt = -Infinity
    const run = async () => {
      if (room.state !== ConnectionState.Connected) return
      if (performance.now() - measuredAt < NOT_SOONER_THAN) return
      // Do not make a struggling call worse.
      if (me.connectionQuality === ConnectionQuality.Poor && me.attributes.speed) return
      measuredAt = performance.now()
      const before = Number(me.attributes.speed)
      let speed = await measure(before ? NEXT_SIZE : FIRST_SIZE)
      // A small test is less exact, so one odd result should not make the number jump.
      if (before && speed !== undefined) speed = (before + speed) / 2
      if (speed !== undefined && !stopped) {
        me.setAttributes({ speed: speed.toFixed(1) }).catch(() => {})
      }
    }
    const first = setTimeout(run, FIRST_AFTER)
    const timer = setInterval(run, EVERY)
    room.on(RoomEvent.Reconnected, run) // perhaps from Wi-Fi to mobile data
    return () => {
      stopped = true
      clearTimeout(first)
      clearInterval(timer)
      room.off(RoomEvent.Reconnected, run)
    }
  }, [room])
}

const STEADY: Partial<Record<ConnectionQuality, number>> = {
  [ConnectionQuality.Lost]: 1,
  [ConnectionQuality.Poor]: 1,
  [ConnectionQuality.Good]: 2,
  [ConnectionQuality.Excellent]: 3,
}

export function connectionOf(participant: Participant) {
  const number = Number.parseFloat(participant.attributes.speed ?? '')
  const mbps = number >= 0 && number <= FASTEST ? number : undefined
  // Video needs a few megabits, however steady the connection is.
  const enough = mbps === undefined || mbps >= 5 ? 3 : mbps >= 1.5 ? 2 : 1
  const steady = STEADY[participant.connectionQuality]
  if (steady === undefined && mbps === undefined) return undefined
  const strength = (['weak', 'normal', 'strong'] as const)[Math.min(steady ?? 3, enough) - 1]
  const speed =
    mbps === undefined
      ? undefined
      : `${mbps >= FASTEST ? `${FASTEST}+` : mbps < 10 ? mbps.toFixed(1) : Math.round(mbps)} Mbps`
  return { strength, speed }
}
