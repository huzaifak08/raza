import { type LocalTrack, LocalVideoTrack, type TrackPublishOptions, VideoPreset } from 'livekit-client'

/**
 * Must stay the same as in app/lib/meeting.dart. Keeps a scrolling page smooth: the usual 2.5 Mbps in
 * layered mode left only 3 to 5 pictures per second. There is a second, half-size copy, because
 * viewers on slow internet get a frozen picture without one. Its frame rate must differ from the
 * main one: otherwise the browser ties the two together and both skip pictures.
 */
const MAIN = { maxBitrate: 4_000_000, maxFramerate: 15 }
const SMALL = { maxBitrate: 700_000, maxFramerate: 12 }

export function screenPublishOptions(track: LocalTrack): TrackPublishOptions | undefined {
  if (!(track instanceof LocalVideoTrack)) return
  const { width = 1920, height = 1080 } = track.mediaStreamTrack.getSettings()
  const small = new VideoPreset(
    Math.round(width / 2),
    Math.round(height / 2),
    SMALL.maxBitrate,
    SMALL.maxFramerate,
  )
  return { screenShareEncoding: MAIN, screenShareSimulcastLayers: [small] }
}

/** Turns off the layered mode, which LiveKit has no option for. Older browsers may refuse: no harm. */
export async function encodeSimply(track: LocalTrack) {
  const sender = track instanceof LocalVideoTrack ? track.sender : undefined
  if (!sender) return
  try {
    const parameters = sender.getParameters()
    for (const encoding of parameters.encodings) {
      Object.assign(encoding, { scalabilityMode: 'L1T1' })
    }
    await sender.setParameters(parameters)
  } catch (error) {
    console.warn('Could not change how the screen is encoded', error)
  }
}
