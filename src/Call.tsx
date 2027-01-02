import { useEffect, useRef, useState, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import {
  mdiAccountGroupOutline,
  mdiAccountPlusOutline,
  mdiCheck,
  mdiCursorDefault,
  mdiLinkVariant,
  mdiMessageTextOutline,
  mdiMicrophoneOutline,
  mdiMicrophoneOff,
  mdiMonitorOff,
  mdiMonitorShare,
  mdiPhoneHangup,
  mdiPictureInPictureBottomRight,
  mdiVideoOffOutline,
  mdiVideoOutline,
  mdiVolumeHigh,
} from '@mdi/js'
import {
  ConnectionState,
  RoomEvent,
  ScreenSharePresets,
  Track,
  type LocalTrack,
  type Participant,
  type Room,
} from 'livekit-client'
import ChatPanel from './ChatPanel.tsx'
import ConnectionMark from './ConnectionMark.tsx'
import { summaryOf } from './chatFiles.ts'
import { connectionOf, useSpeed } from './connection.ts'
import DeviceButton from './DeviceButton.tsx'
import Duration from './Duration.tsx'
import { EXTENSION, isDesktopChrome } from './extension.ts'
import AloneDialog from './AloneDialog.tsx'
import { Icon, IconButton } from './IconButton.tsx'
import InviteDialog from './InviteDialog.tsx'
import { COLOURS, colourOf, deviceErrorText, mirrorClass } from './media.ts'
import { encodeSimply, screenPublishOptions } from './screenQuality.ts'
import { AudioView, VideoView } from './MediaViews.tsx'
import type { Choices } from './choices.ts'
import PeoplePanel from './PeoplePanel.tsx'
import SharedScreen from './SharedScreen.tsx'
import { useChat } from './useChat.ts'
import { useFullScreen } from './useFullScreen.ts'
import { useRoom } from './useRoom.ts'
import { useCallIcon } from './useCallIcon.ts'
import { useDoor } from './useDoor.ts'
import { useStarted } from './useStarted.ts'
import { useNotices } from './useNotices.ts'
import { useSounds } from './useSounds.ts'
import { useToolbar } from './useToolbar.ts'
import { useHoldToTalk } from './useHoldToTalk.ts'
import { useFileDrop } from './useFileDrop.ts'
import { useOverlay, type OverlayProblem } from './useOverlay.ts'
import { useWakeLock } from './useWakeLock.ts'

const canFloat = 'documentPictureInPicture' in window

/** Safari takes these as the largest size. A phone's screen is tall, and can be turned. */
const PHONE_SCREEN = { width: 1920, height: 1920, frameRate: 15 }

const PROBLEMS: Record<OverlayProblem, ReactNode> = {
  screen:
    'To see them on Chrome pages while you share your entire screen, you need version 1.4 of the Raza cursors extension. Chrome updates it by itself.',
  'no-extension': (
    <>
      To see them on the page, <a href={EXTENSION} target="_blank" rel="noreferrer">install the Raza cursors extension</a>.
    </>
  ),
  blocked:
    'The Raza cursors extension was not allowed to draw there. In chrome://extensions, open its details and set “Site access” to “On all sites”. Then refresh this page and join again. Chrome’s own pages and other apps never work.',
}

export default function Call(props: {
  meeting: string
  room: Room
  choices: Choices
  onAloneTooLong: () => void
}) {
  const { meeting, room, choices } = props
  useRoom(room)
  useWakeLock()
  useSpeed(room)
  useCallIcon()
  const since = useStarted(room)
  const chat = useChat(room)
  const me = room.localParticipant
  const [notice, setNotice] = useState('')
  const door = useDoor(room, meeting, setNotice)
  const { asking } = door
  const sounds = useSounds(room, chat, asking)
  const [aloneUntil, setAloneUntil] = useState<number>()
  // Only one panel at a time.
  const [peopleAsked, setPeopleOpen] = useState(false)
  const peopleOpen = peopleAsked && !chat.open
  if (chat.open && peopleAsked) setPeopleOpen(false) // closing the chat does not bring the people back
  const [inviting, setInviting] = useState(false)
  const [copied, setCopied] = useState(false)
  const [sharing, setSharing] = useState(false)
  const [pip, setPip] = useState<Window>()
  const started = useRef(false)

  useEffect(() => {
    if (started.current) return
    started.current = true
    if (choices.mic) {
      me.setMicrophoneEnabled(true).catch((e) => setNotice(deviceErrorText(e, 'microphone')))
    }
    if (choices.camera) {
      me.setCameraEnabled(true).catch((e) => setNotice(deviceErrorText(e, 'camera')))
    }
  }, [me, choices])

  useEffect(() => {
    if (!notice) return
    const timer = setTimeout(() => setNotice(''), 6000)
    return () => clearTimeout(timer)
  }, [notice])

  useColour(room)

  const remotes = [...room.remoteParticipants.values()].sort(
    (a, b) => (a.joinedAt?.getTime() ?? 0) - (b.joinedAt?.getTime() ?? 0),
  )
  const people: Participant[] = [me, ...remotes]
  // Two people can press Share at the same moment. Everyone then agrees on the lowest identity.
  const presenter = people
    .filter((p) => p.getTrackPublication(Track.Source.ScreenShare)?.track)
    .sort((a, b) => (a.identity < b.identity ? -1 : 1))[0]
  const mine = presenter === me
  const lastMessage = chat.messages.at(-1)
  useNotices(room, presenter, lastMessage?.earlier ? undefined : lastMessage, asking)
  const cursorsOn = presenter?.attributes.cursors !== 'off'
  const call = useRef<HTMLDivElement>(null)
  const fullScreen = useFullScreen(call, !!presenter && !mine)
  const lostRace = !mine && !!me.getTrackPublication(Track.Source.ScreenShare)

  useEffect(() => {
    if (lostRace) void stopSharing(room)
  }, [room, lostRace])

  const sharedTrack = me.getTrackPublication(Track.Source.ScreenShare)?.track?.mediaStreamTrack
  const { onPage, problem, skippedPage } = useOverlay(room, mine && cursorsOn ? sharedTrack : undefined)

  // The floating preview only makes sense while presenting, and not when the cursors are already on
  // the shared page itself. With an entire screen, it stays for the times when another app is in use.
  const wholeScreen = sharedTrack?.getSettings().displaySurface === 'monitor'
  const previewHelps = !onPage || wholeScreen
  useEffect(() => {
    if (!previewHelps || (!mine && !sharing)) pip?.close()
  }, [mine, sharing, previewHelps, pip])
  useEffect(() => () => pip?.close(), [pip])

  async function toggle(device: 'camera' | 'microphone') {
    const on = device === 'camera' ? me.isCameraEnabled : me.isMicrophoneEnabled
    // The extension can press this from another tab, where nobody sees the browser's question.
    if (!on && document.hidden && (await mustAsk(device))) {
      setNotice(`Open Raza to allow your ${device}.`)
      return
    }
    try {
      if (device === 'camera') await me.setCameraEnabled(!me.isCameraEnabled)
      else await me.setMicrophoneEnabled(!me.isMicrophoneEnabled)
    } catch (e) {
      setNotice(deviceErrorText(e, device))
    }
  }

  const talking = useHoldToTalk(me, (error) => setNotice(deviceErrorText(error, 'microphone')))
  const dropping = useFileDrop((files) => {
    chat.choose(files)
    chat.setOpen(true)
  })

  const toggleCursors = () =>
    void me
      .setAttributes({ cursors: cursorsOn ? 'off' : 'on' })
      .catch(() => setNotice('Could not change cursors. Please try again.'))

  useToolbar(
    {
      since,
      reconnecting: room.state !== ConnectionState.Connected,
      mic: me.isMicrophoneEnabled,
      camera: me.isCameraEnabled,
      sharing: mine,
      cursors: cursorsOn,
      unread: chat.unread,
      message:
        lastMessage && !lastMessage.mine && !mine
          ? { name: lastMessage.name, colour: lastMessage.colour, text: summaryOf(lastMessage).slice(0, 200) }
          : undefined,
      problem: notice,
      aloneUntil,
      people: people.map((p) => ({
        name: p.name || 'Guest',
        colour: colourOf(p),
        me: p === me,
        mic: p.isMicrophoneEnabled,
        speaking: p.isSpeaking,
        connection: connectionOf(p),
        sharing: p === presenter,
      })),
    },
    {
      mic: () => void toggle('microphone'),
      camera: () => void toggle('camera'),
      cursors: () => mine && toggleCursors(),
      stop: () => mine && void stopSharing(room),
      chat: () => chat.setOpen(true),
      'hang-up': () => void room.disconnect(),
    },
  )

  async function share() {
    const isPhone = matchMedia('(pointer: coarse)').matches
    setSharing(true)
    let tracks: LocalTrack[] = []
    try {
      const capture = me.createScreenTracks({
        audio: true,
        systemAudio: 'exclude', // whole-computer sound would echo everyone's voice back
        selfBrowserSurface: 'exclude',
        surfaceSwitching: 'include',
        resolution: isPhone ? PHONE_SCREEN : ScreenSharePresets.h1080fps15.resolution,
        contentHint: 'detail',
      })
      // Browsers only open the preview during a click, so it cannot wait for the screen picker.
      // It matters because the presenter usually looks at the shared tab or app, not at Raza.
      if (canFloat) void floatPreview()
      tracks = await capture
      const taken = [...room.remoteParticipants.values()].some((p) => p.isScreenShareEnabled)
      if (taken) throw new Error('taken')
      await me.setAttributes({ cursors: 'on' })
      for (const track of tracks) {
        await me.publishTrack(track, await screenPublishOptions(track))
        await encodeSimply(track)
      }
    } catch (e) {
      for (const track of tracks) track.stop()
      await stopSharing(room)
      if (e instanceof Error && e.message === 'taken') {
        setNotice('Someone else started sharing first.')
      } else if (!(e instanceof Error && e.name === 'NotAllowedError')) {
        setNotice('Could not share your screen.')
      }
    } finally {
      setSharing(false)
    }
  }

  async function floatPreview() {
    try {
      const opened = await window.documentPictureInPicture.requestWindow({ width: 320, height: 180 })
      for (const node of document.querySelectorAll('style, link[rel="stylesheet"]')) {
        opened.document.head.append(node.cloneNode(true))
      }
      opened.document.title = 'Raza preview'
      opened.addEventListener('pagehide', () => setPip(undefined))
      setPip(opened)
    } catch {
      setNotice('Could not open the floating preview.')
    }
  }

  async function copyLink() {
    try {
      await navigator.clipboard.writeText(window.location.href)
      setCopied(true)
      setTimeout(() => setCopied(false), 2000)
    } catch {
      setNotice('Could not copy. Copy the address from the address bar instead.')
    }
  }

  function openPeople() {
    chat.setOpen(false)
    door.hidePeek()
    setPeopleOpen(true)
  }

  const chatButton = (
    <IconButton
      icon={mdiMessageTextOutline}
      label={chat.unread ? `Chat, ${chat.unread} new` : 'Chat'}
      title="Chat"
      aria-expanded={chat.open}
      data-unread={chat.unread || undefined}
      className={chat.open ? 'active' : ''}
      onClick={() => chat.setOpen(!chat.open)}
    />
  )
  const peopleButton = (
    <IconButton
      icon={mdiAccountGroupOutline}
      label={asking.length ? `People, ${asking.length} waiting` : 'People'}
      title="People"
      aria-expanded={peopleOpen}
      data-unread={asking.length || undefined}
      className={peopleOpen ? 'active' : ''}
      onClick={() => (peopleOpen ? setPeopleOpen(false) : openPeople())}
    />
  )
  const screen = presenter && (
    <SharedScreen
      room={room}
      presenter={presenter}
      cursorsOn={cursorsOn}
      fullScreen={mine ? undefined : fullScreen}
    >
      <IconButton
        icon={me.isMicrophoneEnabled ? mdiMicrophoneOutline : mdiMicrophoneOff}
        label={me.isMicrophoneEnabled ? 'Mute' : 'Unmute'}
        className={me.isMicrophoneEnabled ? '' : 'off'}
        onClick={() => toggle('microphone')}
      />
      {(asking.length > 0 || peopleOpen) && peopleButton}
      {chatButton}
    </SharedScreen>
  )

  const knock = !peopleOpen && door.peek
  const peek = (knock || chat.peek) && (
    <div className="peeks">
      {knock && (
        <div className="peek knock" role="alert" aria-label={`${knock.name} wants to join`}>
          <button type="button" onClick={openPeople}>
            <b dir="auto">{knock.name}</b> wants to join
          </button>
          <button type="button" className="primary" onClick={() => door.answer(knock.id, true)}>Let in</button>
        </div>
      )}
      {chat.peek && (
        <button type="button" className="peek" onClick={() => chat.setOpen(true)}>
          <b style={{ '--name': chat.peek.colour } as React.CSSProperties}>{chat.peek.name}</b> <span dir="auto">{summaryOf(chat.peek)}</span>
        </button>
      )}
    </div>
  )

  return (
    <div className={fullScreen.on ? 'call full' : 'call'} ref={call}>
      <Duration since={since} />
      {room.state !== ConnectionState.Connected && (
        <div className="banner" role="status">Connection lost. Reconnecting…</div>
      )}
      <div className={presenter ? 'content presenting' : 'content'}>
        {screen}
        <div className="tiles" data-count={people.length}>
          {people.map((p) => (
            <Tile key={p.identity} participant={p} me={p === me} sharing={p === presenter} />
          ))}
        </div>
        {chat.open && <ChatPanel chat={chat} />}
        {peopleOpen && (
          <PeoplePanel
            door={door}
            people={people}
            presenter={presenter}
            onAdd={() => setInviting(true)}
            onClose={() => setPeopleOpen(false)}
          />
        )}
      </div>
      {people.length === 1 && !presenter && (
        <p className="hint">You are the only one here. Add people by email, or copy the link and send it yourself.</p>
      )}
      {mine && onPage && cursorsOn && skippedPage && (
        <p className="hint">The cursors could not show on a page you opened. {PROBLEMS.blocked}</p>
      )}
      {mine && !onPage && cursorsOn && (!pip || problem) && (
        <p className="hint">
          Your team’s cursors show here in Raza, not on what you are sharing.
          {isDesktopChrome && problem && <> {PROBLEMS[problem]}</>}
          {canFloat && !pip && ' Use the small-window button to keep them in view.'}
        </p>
      )}
      {peek}
      {people.length === 1 && (
        <AloneDialog
          onLeave={(byItself) => (byItself ? props.onAloneTooLong() : void room.disconnect())}
          onAsk={setAloneUntil}
        />
      )}
      {notice && <div className="notice" role="alert">{notice}</div>}
      {talking && <div className="talking" role="status">You can talk now. Let go of Space to mute.</div>}
      {dropping && <div className="dropping">Drop it here to add it to the chat</div>}
      <div className="controls">
        <DeviceButton
          room={room}
          device="microphone"
          on={me.isMicrophoneEnabled}
          icon={me.isMicrophoneEnabled ? mdiMicrophoneOutline : mdiMicrophoneOff}
          label={me.isMicrophoneEnabled ? 'Mute' : 'Unmute'}
          title={me.isMicrophoneEnabled ? 'Mute' : 'Unmute, or hold Space to talk'}
          onToggle={() => toggle('microphone')}
          onError={setNotice}
        >
          <button type="button" className="extra" aria-pressed={sounds.on} onClick={sounds.toggle}>
            {sounds.on ? <Icon path={mdiCheck} /> : <span className="icon" />}
            Sounds for people and messages
          </button>
        </DeviceButton>
        <DeviceButton
          room={room}
          device="camera"
          on={me.isCameraEnabled}
          icon={me.isCameraEnabled ? mdiVideoOutline : mdiVideoOffOutline}
          label={me.isCameraEnabled ? 'Turn camera off' : 'Turn camera on'}
          onToggle={() => toggle('camera')}
          onError={setNotice}
        />
        {mine ? (
          <>
            <IconButton
              icon={mdiMonitorOff}
              label="Stop sharing"
              className="active"
              onClick={() => stopSharing(room)}
            />
            <IconButton
              icon={mdiCursorDefault}
              label={cursorsOn ? 'Turn cursors off' : 'Turn cursors on'}
              className={cursorsOn ? '' : 'off'}
              onClick={toggleCursors}
            />
            {canFloat && !pip && previewHelps && (
              <IconButton
                icon={mdiPictureInPictureBottomRight}
                label="Float preview"
                onClick={floatPreview}
              />
            )}
          </>
        ) : (
          'getDisplayMedia' in (navigator.mediaDevices ?? {}) && (
            <IconButton
              icon={mdiMonitorShare}
              label="Share screen"
              title={presenter ? `${presenter.name} is sharing` : 'Share screen'}
              disabled={sharing || !!presenter}
              onClick={share}
            />
          )
        )}
        {!room.canPlaybackAudio && (
          <IconButton
            icon={mdiVolumeHigh}
            label="Turn on sound"
            className="active"
            onClick={() => room.startAudio()}
          />
        )}
        <IconButton
          icon={mdiAccountPlusOutline}
          label="Add people"
          className={people.length > 1 ? 'add-people' : ''}
          onClick={() => setInviting(true)}
        />
        <IconButton
          icon={copied ? mdiCheck : mdiLinkVariant}
          label={copied ? 'Copied' : 'Copy link'}
          className="copy-link"
          onClick={copyLink}
        />
        {peopleButton}
        {chatButton}
        <IconButton
          icon={mdiPhoneHangup}
          label="Leave"
          className="leave"
          onClick={() => room.disconnect()}
        />
      </div>
      {inviting && (
        <InviteDialog
          meeting={meeting}
          name={me.name ?? ''}
          copied={copied}
          onCopyLink={copyLink}
          onClose={() => setInviting(false)}
        />
      )}
      {remotes.flatMap((p) =>
        [...p.audioTrackPublications.values()].map(
          (pub) => pub.audioTrack && <AudioView key={pub.trackSid} track={pub.audioTrack} />,
        ),
      )}
      {pip && createPortal(<div className="pip">{screen ?? <p className="hint">Choose what to share…</p>}{peek}</div>, pip.document.body)}
    </div>
  )
}

/** Whether the browser is going to ask for permission first. */
const mustAsk = (device: 'camera' | 'microphone') =>
  navigator.permissions?.query({ name: device }).then(
    ({ state }) => state === 'prompt',
    () => false,
  )

async function stopSharing(room: Room) {
  const me = room.localParticipant
  for (const source of [Track.Source.ScreenShare, Track.Source.ScreenShareAudio]) {
    const track = me.getTrackPublication(source)?.track
    if (track) await me.unpublishTrack(track).catch(() => {})
  }
}

/** Picks a colour nobody else has. If two people pick the same one, the higher identity moves. */
function useColour(room: Room) {
  useEffect(() => {
    const me = room.localParticipant
    let picked = me.attributes.colour
    const pick = () => {
      const others = [...room.remoteParticipants.values()]
      const clash = others.some((p) => p.attributes.colour === picked && p.identity < me.identity)
      if (picked && !clash) return
      picked = COLOURS.find((c) => others.every((p) => p.attributes.colour !== c)) ?? COLOURS[0]
      me.setAttributes({ colour: picked }).catch(() => {
        picked = '' // try again at the next change
      })
    }
    pick()
    room.on(RoomEvent.ParticipantAttributesChanged, pick)
    room.on(RoomEvent.ParticipantConnected, pick)
    return () => {
      room.off(RoomEvent.ParticipantAttributesChanged, pick)
      room.off(RoomEvent.ParticipantConnected, pick)
    }
  }, [room])
}

function Tile(props: { participant: Participant; me: boolean; sharing: boolean }) {
  const { participant, me, sharing } = props
  const camera = participant.getTrackPublication(Track.Source.Camera)
  const track = camera?.isMuted ? undefined : camera?.videoTrack
  const colour = colourOf(participant)
  return (
    <div className={participant.isSpeaking ? 'tile speaking' : 'tile'}>
      {track ? (
        <VideoView track={track} className={me ? mirrorClass(track) : ''} />
      ) : (
        <span className="avatar" style={{ background: colour }}>
          {[...(participant.name ?? '?')][0]?.toUpperCase()}
        </span>
      )}
      <div className="label">
        <span className="name">
          <i style={{ background: colour }} />
          {participant.name}
          {me && ' (you)'}
          {sharing && ' · sharing'}
        </span>
        <ConnectionMark participant={participant} />
      </div>
      {!participant.isMicrophoneEnabled && (
        <span className="muted-mark" role="img" aria-label={`${participant.name} is muted`}>
          <Icon path={mdiMicrophoneOff} />
        </span>
      )}
    </div>
  )
}
