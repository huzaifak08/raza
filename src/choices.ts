import { supportsAudioOutputSelection } from 'livekit-client'

/** What someone chose before joining, kept on this device for the next meeting. */
export type Choices = {
  name: string
  camera: boolean
  mic: boolean
  /** Empty for the default one, as for the others. */
  cameraId: string
  micId: string
  speakerId: string
}

const KEY = 'raza-choices'
const FIRST: Choices = { name: '', camera: false, mic: true, cameraId: '', micId: '', speakerId: '' }

export function loadChoices(): Choices {
  try {
    // The camera always starts off, whatever was chosen last time.
    return { ...FIRST, ...JSON.parse(localStorage.getItem(KEY) ?? '{}'), camera: false }
  } catch {
    return FIRST
  }
}

export function saveChoices(choices: Partial<Choices>) {
  try {
    localStorage.setItem(KEY, JSON.stringify({ ...loadChoices(), ...choices }))
  } catch {
    // Not remembered for the next meeting, then.
  }
}

/** Safari cannot play a call on another speaker. iPhones and iPads have their own switch for it. */
export const canChooseSpeaker = supportsAudioOutputSelection()
