import { useEffect, useRef } from 'react'
import { mdiAccountPlusOutline, mdiClose, mdiMicrophoneOff, mdiMicrophoneOutline } from '@mdi/js'
import type { Participant } from 'livekit-client'
import ConnectionMark from './ConnectionMark.tsx'
import { Icon, IconButton } from './IconButton.tsx'
import { colourOf } from './media.ts'
import type { Door } from './useDoor.ts'

/** Who waits to be let in, and who is in the call. The app has the same (app/lib/people.dart). */
export default function PeoplePanel(props: {
  door: Door
  people: Participant[]
  presenter: Participant | undefined
  onAdd: () => void
  onClose: () => void
}) {
  const { door, people, presenter, onAdd, onClose } = props
  const panel = useRef<HTMLElement>(null)
  useEffect(() => panel.current?.focus(), []) // so that Escape closes it

  return (
    <aside
      className="chat people"
      aria-label="People"
      tabIndex={-1}
      ref={panel}
      onKeyDown={(event) => event.key === 'Escape' && onClose()}
    >
      <header>
        <h2>People</h2>
        <IconButton icon={mdiClose} label="Close people" onClick={onClose} />
      </header>
      <button type="button" className="add" onClick={onAdd}>
        <Icon path={mdiAccountPlusOutline} /> Add people
      </button>
      <div className="lists">
        {door.asking.length > 0 && (
          <section>
            <h3>Waiting to join</h3>
            <ul>
              {door.asking.map(({ id, name }) => (
                <li key={id} className="waiting" aria-label={`${name} is waiting`}>
                  <span className="who" dir="auto">{name}</span>
                  <button type="button" onClick={() => door.answer(id, false)}>Decline</button>
                  <button type="button" className="primary" onClick={() => door.answer(id, true)}>Let in</button>
                </li>
              ))}
            </ul>
          </section>
        )}
        <section>
          <h3>In the call</h3>
          <ul>
            {people.map((p) => (
              <li key={p.identity}>
                <i style={{ background: colourOf(p) }} />
                <span className="who">
                  <span dir="auto">{p.name || 'Guest'}</span>
                  {p.isLocal && ' (you)'}
                  {p === presenter && ' · sharing'}
                </span>
                <ConnectionMark participant={p} />
                <span
                  className={p.isMicrophoneEnabled ? 'mic' : 'mic muted'}
                  role="img"
                  aria-label={p.isMicrophoneEnabled ? 'Microphone on' : 'Muted'}
                >
                  <Icon path={p.isMicrophoneEnabled ? mdiMicrophoneOutline : mdiMicrophoneOff} />
                </span>
              </li>
            ))}
          </ul>
        </section>
      </div>
    </aside>
  )
}
