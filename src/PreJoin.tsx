import { useEffect, useRef, useState, type FormEvent } from 'react'
import {
  createAudioAnalyser,
  createLocalAudioTrack,
  createLocalVideoTrack,
  type LocalAudioTrack,
  type LocalVideoTrack,
} from 'livekit-client'
import {
  mdiMicrophoneOff,
  mdiMicrophoneOutline,
  mdiVideoOffOutline,
  mdiVideoOutline,
  mdiVolumeHigh,
} from '@mdi/js'
import { errorText } from './api.ts'
import { canChooseSpeaker, loadChoices, saveChoices, type Choices } from './choices.ts'
import ExtensionDialog from './ExtensionDialog.tsx'
import { Icon, IconButton } from './IconButton.tsx'
import { deviceErrorText, mirrorClass } from './media.ts'
import OpenInApp from './OpenInApp.tsx'
import Page from './Page.tsx'

/** For someone who has to be let in. */
export type Waiting = { signal: AbortSignal; onWaiting: () => void }

export default function PreJoin({ meeting, onJoin }: {
  meeting: string
  onJoin: (choices: Choices, waiting: Waiting) => Promise<void>
}) {
  const [choices, setChoices] = useState(loadChoices)
  const [devices, setDevices] = useState<MediaDeviceInfo[]>([])
  const [cameraTrack, setCameraTrack] = useState<LocalVideoTrack>()
  const [micTrack, setMicTrack] = useState<LocalAudioTrack>()
  const [cameraError, setCameraError] = useState('')
  const [micError, setMicError] = useState('')
  const [busy, setBusy] = useState(false)
  const [waiting, setWaiting] = useState<AbortController>()
  const [error, setError] = useState('')
  const video = useRef<HTMLVideoElement>(null)
  const meter = useRef<HTMLDivElement>(null)

  const change = (part: Partial<Choices>) => setChoices((old) => ({ ...old, ...part }))
  const { camera, cameraId, mic, micId } = choices

  // Device names are only visible after permission is given, so this also runs once a track opens.
  useEffect(() => {
    const update = () => navigator.mediaDevices?.enumerateDevices().then(setDevices, () => {})
    update()
    navigator.mediaDevices?.addEventListener('devicechange', update)
    return () => navigator.mediaDevices?.removeEventListener('devicechange', update)
  }, [cameraTrack, micTrack])

  useEffect(() => {
    if (!camera) return
    return openTrack(
      () => createLocalVideoTrack({ deviceId: cameraId || undefined }),
      setCameraTrack,
      (e) => setCameraError(deviceErrorText(e, 'camera')),
    )
  }, [camera, cameraId])

  useEffect(() => {
    if (!mic) return
    return openTrack(
      () => createLocalAudioTrack({ deviceId: micId || undefined }),
      setMicTrack,
      (e) => setMicError(deviceErrorText(e, 'microphone')),
    )
  }, [mic, micId])

  useEffect(() => {
    const element = video.current
    if (!cameraTrack || !element) return
    cameraTrack.attach(element)
    return () => void cameraTrack.detach(element)
  }, [cameraTrack])

  useEffect(() => {
    if (!micTrack) return
    const { calculateVolume, cleanup } = createAudioAnalyser(micTrack)
    const timer = setInterval(() => {
      meter.current?.style.setProperty('--level', String(Math.min(1, calculateVolume() * 1.5)))
    }, 80)
    return () => {
      clearInterval(timer)
      void cleanup()
    }
  }, [micTrack])

  async function submit(event: FormEvent) {
    event.preventDefault()
    setBusy(true)
    setError('')
    const stop = new AbortController()
    try {
      saveChoices(choices)
      // A speaker that is not plugged in now would only fail.
      const speakerId = speakers.some((d) => d.deviceId === choices.speakerId) ? choices.speakerId : ''
      await onJoin(
        { ...choices, name: choices.name.trim(), speakerId },
        { signal: stop.signal, onWaiting: () => setWaiting(stop) },
      )
    } catch (e) {
      if (!stop.signal.aborted) setError(errorText(e))
      setWaiting(undefined)
      setBusy(false)
    }
  }

  const list = (kind: MediaDeviceKind) => devices.filter((d) => d.kind === kind && d.deviceId)
  const speakers = canChooseSpeaker ? list('audiooutput') : []

  return (
    <Page corner={<OpenInApp meeting={meeting} />}>
      <form className="card wide" onSubmit={submit}>
        <div className="preview">
          {camera && !cameraError ? (
            <video
              ref={video}
              className={cameraTrack && mirrorClass(cameraTrack)}
              autoPlay
              playsInline
              muted
            />
          ) : (
            <span>{cameraError || 'Camera is off'}</span>
          )}
          <div className="preview-controls">
            <IconButton
              icon={mic ? mdiMicrophoneOutline : mdiMicrophoneOff}
              label={mic ? 'Mute' : 'Unmute'}
              className={mic ? '' : 'off'}
              onClick={() => {
                setMicError('')
                change({ mic: !mic })
              }}
            />
            <IconButton
              icon={camera ? mdiVideoOutline : mdiVideoOffOutline}
              label={camera ? 'Turn camera off' : 'Turn camera on'}
              className={camera ? '' : 'off'}
              onClick={() => {
                setCameraError('')
                change({ camera: !camera })
              }}
            />
          </div>
        </div>
        <div className="join">
          <h1>Ready to join?</h1>
          <div className="devices">
            <Icon path={mdiMicrophoneOutline} />
            <DeviceSelect
              label="Microphone to use"
              devices={list('audioinput')}
              value={micId}
              onChange={(id) => {
                setMicError('')
                change({ micId: id })
              }}
            />
            {speakers.length > 0 && (
              <>
                <Icon path={mdiVolumeHigh} />
                <DeviceSelect
                  label="Speaker to use"
                  devices={speakers}
                  value={choices.speakerId}
                  onChange={(id) => change({ speakerId: id })}
                />
              </>
            )}
            <Icon path={mdiVideoOutline} />
            <DeviceSelect
              label="Camera to use"
              devices={list('videoinput')}
              value={cameraId}
              onChange={(id) => {
                setCameraError('')
                change({ cameraId: id })
              }}
            />
          </div>
          {mic && !micError && <div className="meter" ref={meter} title="Microphone level" />}
          {micError && <p className="error">{micError}</p>}
          <label>
            Your name
            <input
              required
              maxLength={40}
              autoComplete="name"
              readOnly={busy}
              value={choices.name}
              onChange={(e) => change({ name: e.target.value })}
            />
          </label>
          {error && <p className="error" role="alert">{error}</p>}
          {waiting ? (
            <>
              <p role="status">Waiting for someone in the meeting to let you in…</p>
              <button type="button" onClick={() => waiting.abort()}>Cancel</button>
            </>
          ) : (
            <button className="primary" disabled={busy || !choices.name.trim()}>
              {busy ? 'Joining…' : 'Join meeting'}
            </button>
          )}
        </div>
      </form>
      <ExtensionDialog />
    </Page>
  )
}

/** Opens a camera or microphone and returns the function that closes it again. */
function openTrack<T extends LocalVideoTrack | LocalAudioTrack>(
  create: () => Promise<T>,
  onTrack: (track: T | undefined) => void,
  onError: (error: unknown) => void,
) {
  let closed = false
  let track: T | undefined
  create().then(
    (created) => {
      if (closed) return created.stop()
      track = created
      onTrack(created)
    },
    (e) => {
      if (!closed) onError(e)
    },
  )
  return () => {
    closed = true
    track?.stop()
    onTrack(undefined)
  }
}

function DeviceSelect(props: {
  label: string
  devices: MediaDeviceInfo[]
  value: string
  onChange: (id: string) => void
}) {
  const known = props.devices.some((d) => d.deviceId === props.value)
  return (
    <select
      aria-label={props.label}
      value={known ? props.value : ''}
      onChange={(e) => props.onChange(e.target.value)}
    >
      <option value="">Default</option>
      {props.devices
        .filter((d) => d.deviceId !== 'default')
        .map((d, i) => (
          <option key={d.deviceId} value={d.deviceId}>{d.label || `Device ${i + 1}`}</option>
        ))}
    </select>
  )
}
