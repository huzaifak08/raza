import { useEffect, useState } from 'react'
import type { Room } from 'livekit-client'

const LONGEST = 24 * 60 * 60_000

/** How long the meeting has been going on: the same for everyone, also for people who join late. */
export default function Duration({ room }: { room: Room }) {
  const me = room.localParticipant
  // Join times come from the server, so compare them with the server's clock, not this computer's.
  const [behind] = useState(() => (me.joinedAt?.getTime() ?? Date.now()) - Date.now())
  const [now, setNow] = useState(() => Date.now())

  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1000)
    return () => clearInterval(timer)
  }, [])

  // Everyone passes on the earliest time they know, so it survives the first person leaving.
  const serverNow = now + behind
  const start = Math.min(
    serverNow,
    ...[me, ...room.remoteParticipants.values()]
      .flatMap((p) => [p.joinedAt?.getTime(), Number(p.attributes.started)])
      .filter((time): time is number => !!time && time > serverNow - LONGEST),
  )
  const known = Number(me.attributes.started)
  const news = known && known <= start ? undefined : start
  useEffect(() => {
    if (news) me.setAttributes({ started: String(news) }).catch(() => {})
  }, [me, news])

  const seconds = Math.floor((serverNow - start) / 1000)
  const two = (n: number) => String(n).padStart(2, '0')
  const [h, m, s] = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
  return (
    <div className="duration" role="timer" aria-label="Meeting duration" title="Meeting duration">
      {h ? `${h}:${two(m)}:${two(s)}` : `${two(m)}:${two(s)}`}
    </div>
  )
}
