import { useEffect, useRef, useState, type ReactNode } from 'react'
import { mdiCheck, mdiChevronUp } from '@mdi/js'
import { Room, Track } from 'livekit-client'
import { canChooseSpeaker, saveChoices } from './choices.ts'
import { Icon, IconButton } from './IconButton.tsx'
import { deviceErrorText } from './media.ts'

type Kind = 'videoinput' | 'audioinput' | 'audiooutput'
const KINDS = {
  videoinput: { name: 'Camera', choice: 'cameraId' },
  audioinput: { name: 'Microphone', choice: 'micId' },
  audiooutput: { name: 'Speaker', choice: 'speakerId' },
} as const

/** A mic or camera button, with an arrow that opens the list of devices to use. Speakers are with the mics. */
export default function DeviceButton(props: {
  room: Room
  device: 'camera' | 'microphone'
  on: boolean
  icon: string
  label: string
  title?: string
  onToggle: () => void
  onError: (message: string) => void
  /** More choices below the devices. */
  children?: ReactNode
}) {
  const { room, device, on } = props
  const kind = device === 'camera' ? 'videoinput' : 'audioinput'
  const [devices, setDevices] = useState<MediaDeviceInfo[]>()
  const [speakers, setSpeakers] = useState<MediaDeviceInfo[]>([])
  const group = useRef<HTMLDivElement>(null)
  const open = !!devices
  const withSpeakers = device === 'microphone' && canChooseSpeaker
  const chooseLabel = `Choose ${device}${withSpeakers ? ' and speaker' : ''}`

  useEffect(() => {
    if (!open) return
    const onPointer = (event: PointerEvent) => {
      if (!group.current?.contains(event.target as Node)) setDevices(undefined)
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return
      setDevices(undefined)
      group.current?.querySelector('button')?.focus()
    }
    document.addEventListener('pointerdown', onPointer)
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('pointerdown', onPointer)
      document.removeEventListener('keydown', onKey)
    }
  }, [open])

  async function toggleList() {
    if (open) return setDevices(undefined)
    // false: opening the list must not ask for permission or switch the camera on.
    // Without permission, browsers list devices with no ID and no name.
    const find = async (kind: Kind) =>
      (await Room.getLocalDevices(kind, false).catch(() => [])).filter((d) => d.deviceId)
    if (withSpeakers) setSpeakers(await find('audiooutput'))
    setDevices(await find(kind))
  }

  async function choose(kind: Kind, id: string) {
    setDevices(undefined)
    try {
      await room.switchActiveDevice(kind, id)
      saveChoices({ [KINDS[kind].choice]: id === 'default' ? '' : id })
    } catch (e) {
      props.onError(
        kind === 'audiooutput'
          ? 'Could not use that speaker. Is it plugged in?'
          : deviceErrorText(e, device),
      )
    }
  }

  const source = device === 'camera' ? Track.Source.Camera : Track.Source.Microphone
  const inUse = room.localParticipant.getTrackPublication(source)?.track?.mediaStreamTrack
  const list = (kind: Kind, devices: MediaDeviceInfo[], active = room.getActiveDevice(kind)) => {
    const known = devices.some((d) => d.deviceId === active)
    return devices.map((d, i) => {
      const selected = known ? d.deviceId === active : i === 0
      return (
        <button
          key={d.deviceId}
          type="button"
          aria-pressed={selected}
          onClick={() => choose(kind, d.deviceId)}
        >
          {selected ? <Icon path={mdiCheck} /> : <span className="icon" />}
          {d.label || `${KINDS[kind].name} ${i + 1}`}
        </button>
      )
    })
  }
  return (
    <div className={on ? 'device' : 'device is-off'} ref={group}>
      <button
        type="button"
        className="arrow"
        aria-label={chooseLabel}
        title={chooseLabel}
        aria-expanded={open}
        onClick={toggleList}
      >
        <Icon path={mdiChevronUp} />
      </button>
      <IconButton
        icon={props.icon}
        label={props.label}
        title={props.title ?? props.label}
        className={on ? '' : 'off'}
        onClick={props.onToggle}
      />
      {devices && (
        <div className="device-list" role="group" aria-label={chooseLabel}>
          {devices.length === 0 && <p>Turn your {device} on first to see the list.</p>}
          {speakers.length > 0 && <h3>Microphone</h3>}
          {list(kind, devices, inUse?.getSettings().deviceId)}
          {speakers.length > 0 && (
            <div role="group" aria-label="Choose speaker">
              <h3>Speaker</h3>
              {list('audiooutput', speakers)}
            </div>
          )}
          {props.children}
        </div>
      )}
    </div>
  )
}
