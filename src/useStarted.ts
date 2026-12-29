import { useEffect, useState } from 'react'
import type { Room } from 'livekit-client'

const LONGEST = 24 * 60 * 60_000

/** When the meeting began, in this computer's time: the same moment for everyone, also for people who join late. */
export function useStarted(room: Room) {
  const me = room.localParticipant
  // Join times come from the server, so compare them with the server's clock, not this computer's.
  const [behind] = useState(() => (me.joinedAt?.getTime() ?? Date.now()) - Date.now())
  const [joined] = useState(() => Date.now() + behind)

  // Everyone passes on the earliest time they know, so it survives the first person leaving.
  const start = Math.min(
    joined,
    ...[me, ...room.remoteParticipants.values()]
      .flatMap((p) => [p.joinedAt?.getTime(), Number(p.attributes.started)])
      .filter((time): time is number => !!time && time > joined - LONGEST),
  )
  const known = Number(me.attributes.started)
  const news = known && known <= start ? undefined : start
  useEffect(() => {
    if (news) me.setAttributes({ started: String(news) }).catch(() => {})
  }, [me, news])
  return start - behind
}
