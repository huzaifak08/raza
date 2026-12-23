import type { Participant, Track } from 'livekit-client'

export function deviceErrorText(error: unknown, device: 'camera' | 'microphone') {
  const name = error instanceof Error ? error.name : ''
  if (name === 'NotAllowedError') {
    return `Raza is not allowed to use your ${device}. Allow it from the icon next to the address bar.`
  }
  if (name === 'NotFoundError' || name === 'OverconstrainedError') return `No ${device} was found.`
  if (name === 'NotReadableError') return `Your ${device} is in use by another app.`
  return `Could not start your ${device}.`
}

export const COLOURS = ['#e5484d', '#0b8bd9', '#2b9a66', '#c2570c', '#8e4ec6']

/** Each person picks a free colour when they join and publishes it as an attribute. */
export const colourOf = (participant: Participant) =>
  COLOURS.find((c) => c === participant.attributes.colour) ?? '#6b7280'

/** Your own picture is mirrored, except from a phone's back camera, where text must stay readable. */
export const mirrorClass = (track: Track) =>
  track.mediaStreamTrack.getSettings().facingMode === 'environment' ? '' : 'mirror'
