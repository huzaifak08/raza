import { useEffect, useRef, useState, type ReactNode } from 'react'
import { mdiCheck, mdiChevronUp } from '@mdi/js'
import { Room, Track } from 'livekit-client'
import { Icon, IconButton } from './IconButton.tsx'
import { deviceErrorText } from './media.ts'

/** A mic or camera button, with an arrow that opens the list of devices to use. */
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
  const group = useRef<HTMLDivElement>(null)
  const open = !!devices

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
    const found = await Room.getLocalDevices(kind, false).catch(() => [])
    // Without permission, browsers list devices with no ID and no name.
    setDevices(found.filter((d) => d.deviceId))
  }

  async function choose(id: string) {
    setDevices(undefined)
    try {
      await room.switchActiveDevice(kind, id)
    } catch (e) {
      props.onError(deviceErrorText(e, device))
    }
  }

  const source = device === 'camera' ? Track.Source.Camera : Track.Source.Microphone
  const inUse = room.localParticipant.getTrackPublication(source)?.track?.mediaStreamTrack
  const active = inUse?.getSettings().deviceId ?? room.getActiveDevice(kind) ?? 'default'
  const known = devices?.some((d) => d.deviceId === active)
  return (
    <div className={on ? 'device' : 'device is-off'} ref={group}>
      <button
        type="button"
        className="arrow"
        aria-label={`Choose ${device}`}
        title={`Choose ${device}`}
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
        <div className="device-list" role="group" aria-label={`Choose ${device}`}>
          {devices.length === 0 && <p>Turn your {device} on first to see the list.</p>}
          {devices.map((d, i) => {
            const selected = known ? d.deviceId === active : i === 0
            return (
              <button
                key={d.deviceId}
                type="button"
                aria-pressed={selected}
                onClick={() => choose(d.deviceId)}
              >
                {selected ? <Icon path={mdiCheck} /> : <span className="icon" />}
                {d.label || `${device === 'camera' ? 'Camera' : 'Microphone'} ${i + 1}`}
              </button>
            )
          })}
          {props.children}
        </div>
      )}
    </div>
  )
}
