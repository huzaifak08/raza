import { useState } from 'react'
import { mdiClose, mdiPencilOutline, mdiPin, mdiPinOutline } from '@mdi/js'
import { Icon } from './IconButton.tsx'
import {
  changeMeeting,
  describeMeeting,
  forgetMeeting,
  forgetUnpinned,
  recentMeetings,
  toRejoin,
  type RecentMeeting,
} from './recentMeetings.ts'

/** Offers the meeting this person was in a moment ago. */
export function Rejoin() {
  const [meeting] = useState(() => toRejoin(recentMeetings()))
  if (!meeting) return null
  const people = meeting.people.join(', ')
  return (
    <div className="rejoin">
      <p>
        You just left <b>{meeting.name || (people ? `a meeting with ${people}` : 'a meeting')}</b>
      </p>
      <a className="button primary" href={`/m/${meeting.id}`}>Rejoin</a>
    </div>
  )
}

/** The last meetings on this device. Nothing before the first one. */
export default function RecentMeetings() {
  const [list, setList] = useState(recentMeetings)
  if (!list.length) return null
  const pinned = list.some((m) => m.pinned)
  return (
    <section className="card recent-meetings" aria-labelledby="recent-title">
      <h2 id="recent-title">Recent meetings</h2>
      <ul>
        {list.map((m) => (
          <Item key={m.id} meeting={m} onChange={setList} />
        ))}
      </ul>
      <div className="recent-end">
        <p className="muted small">Only saved on this device.</p>
        {list.some((m) => !m.pinned) && (
          <button className="small" onClick={() => setList(forgetUnpinned())}>
            {pinned ? 'Clear all but pinned' : 'Clear all'}
          </button>
        )}
      </div>
    </section>
  )
}

function Item({ meeting, onChange }: {
  meeting: RecentMeeting
  onChange: (list: RecentMeeting[]) => void
}) {
  const [naming, setNaming] = useState(false)
  const { id, name, pinned } = meeting
  const { title, details } = describeMeeting(meeting)

  if (naming) {
    const done = (text: string) => {
      setNaming(false)
      onChange(changeMeeting(id, { name: text.trim() }))
    }
    return (
      <li>
        <input
          autoFocus
          aria-label="Meeting name"
          placeholder="Name, like Daily standup"
          maxLength={40}
          defaultValue={name}
          onBlur={(e) => done(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter') e.currentTarget.blur()
            if (e.key === 'Escape') setNaming(false)
          }}
        />
      </li>
    )
  }
  return (
    <li>
      <a href={`/m/${id}`}>
        <b>{title}</b>
        <span className="muted small">{details}</span>
      </a>
      <Small icon={mdiPencilOutline} label="Name" about={title} onClick={() => setNaming(true)} />
      <Small
        icon={pinned ? mdiPin : mdiPinOutline}
        label={pinned ? 'Unpin' : 'Pin'}
        about={title}
        onClick={() => onChange(changeMeeting(id, { pinned: !pinned }))}
      />
      {/* A pinned one cannot be removed by accident: its link may not be anywhere else. */}
      {!pinned && (
        <Small icon={mdiClose} label="Remove" about={title} onClick={() => onChange(forgetMeeting(id))} />
      )}
    </li>
  )
}

function Small(props: { icon: string; label: string; about: string; onClick: () => void }) {
  return (
    <button
      className={props.label === 'Unpin' ? 'pinned' : ''}
      title={props.label}
      aria-label={`${props.label} ${props.about}`}
      onClick={props.onClick}
    >
      <Icon path={props.icon} />
    </button>
  )
}
