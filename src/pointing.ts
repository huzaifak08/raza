import type { Room } from 'livekit-client'

// Positions are fractions of the shared picture (0 to 1), so they match on every screen size.
export type Pointing = { type: 'move' | 'ping'; x: number; y: number } | { type: 'leave' }

export const POINTING_TOPIC = 'pointing'

const inPicture = (n: unknown) => typeof n === 'number' && n >= 0 && n <= 1

export function sendPointing(room: Room, message: Pointing) {
  // Moves may be dropped on a bad connection because the next one replaces them.
  room.localParticipant
    .publishData(new TextEncoder().encode(JSON.stringify(message)), {
      topic: POINTING_TOPIC,
      reliable: message.type !== 'move',
    })
    .catch(() => {})
}

export function readPointing(payload: Uint8Array): Pointing | undefined {
  try {
    const m = JSON.parse(new TextDecoder().decode(payload))
    if (m?.type === 'leave') return { type: 'leave' }
    if ((m?.type === 'move' || m?.type === 'ping') && inPicture(m.x) && inPicture(m.y)) {
      return { type: m.type, x: m.x, y: m.y }
    }
  } catch {
    // Not one of ours.
  }
}
