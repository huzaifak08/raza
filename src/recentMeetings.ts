/** The app keeps the same (app/lib/recent_meetings.dart). Times are in milliseconds. */
export type RecentMeeting = {
  id: string
  /** Given by the person, only on this device. */
  name: string
  pinned: boolean
  /** When they joined, and for how long they were in it. */
  at: number
  lasted: number
  people: string[]
}

const KEY = 'raza-recent-meetings'
const MOST = 5 // besides the pinned ones
/** Someone who comes back this soon is in the same meeting, and is offered to rejoin. */
const SOON = 10 * 60_000

const leftAt = (m: RecentMeeting) => m.at + m.lasted
export const isRecent = (m: RecentMeeting, now = Date.now()) => now - leftAt(m) < SOON

function isMeeting(value: unknown): value is RecentMeeting {
  const m = value as RecentMeeting | null
  return (
    typeof m === 'object' && m !== null &&
    typeof m.id === 'string' && /^[0-9a-f]{40}$/.test(m.id) &&
    typeof m.name === 'string' && typeof m.pinned === 'boolean' &&
    Number.isFinite(m.at) && Number.isFinite(m.lasted) &&
    Array.isArray(m.people) && m.people.every((p) => typeof p === 'string')
  )
}

/** Pinned ones first, then the latest. */
export function recentMeetings(): RecentMeeting[] {
  try {
    const list: unknown = JSON.parse(localStorage.getItem(KEY) ?? '[]')
    return Array.isArray(list) ? list.filter(isMeeting) : []
  } catch {
    return []
  }
}

function save(list: RecentMeeting[]) {
  const latest = [...list].sort((a, b) => b.at - a.at)
  const kept = [...latest.filter((m) => m.pinned), ...latest.filter((m) => !m.pinned).slice(0, MOST)]
  try {
    localStorage.setItem(KEY, JSON.stringify(kept))
  } catch {
    // Then there is no list.
  }
  return kept
}

/** Puts how a call goes in the list. It may have been named, pinned or removed in another tab. */
export function rememberMeeting(id: string, call: Pick<RecentMeeting, 'at' | 'lasted' | 'people'>) {
  const list = recentMeetings()
  const { name = '', pinned = false } = list.find((m) => m.id === id) ?? {}
  save([{ id, name, pinned, ...call }, ...list.filter((m) => m.id !== id)])
}

export const changeMeeting = (id: string, part: Partial<Pick<RecentMeeting, 'name' | 'pinned'>>) =>
  save(recentMeetings().map((m) => (m.id === id ? { ...m, ...part } : m)))

export const forgetMeeting = (id: string) => save(recentMeetings().filter((m) => m.id !== id))

export const forgetUnpinned = () => save(recentMeetings().filter((m) => m.pinned))

/** The meeting someone was in a moment ago, perhaps until the browser crashed. */
export const toRejoin = (list: RecentMeeting[], now = Date.now()) =>
  [...list].sort((a, b) => leftAt(b) - leftAt(a)).find((m) => isRecent(m, now))

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

/** Like “Today 14:05”. */
function dayAndTime(time: number, now: number) {
  const date = new Date(time)
  const today = new Date(now)
  const yesterday = new Date(today.getFullYear(), today.getMonth(), today.getDate() - 1)
  const clock = [date.getHours(), date.getMinutes()].map((n) => String(n).padStart(2, '0')).join(':')
  const day =
    date.toDateString() === today.toDateString() ? 'Today'
    : date.toDateString() === yesterday.toDateString() ? 'Yesterday'
    : `${date.getDate()} ${MONTHS[date.getMonth()]}`
  return `${day} ${clock}`
}

function lengthText(lasted: number) {
  const minutes = Math.floor(lasted / 60_000)
  if (minutes < 1) return 'under 1 min'
  return minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} h ${minutes % 60} min`
}

/** What to call a meeting, and the line below that. */
export function describeMeeting(m: RecentMeeting, now = Date.now()) {
  const people = m.people.join(', ')
  return {
    title: m.name || (people ? `With ${people}` : 'Meeting'),
    details: [dayAndTime(m.at, now), lengthText(m.lasted), m.name && people].filter(Boolean).join(' · '),
  }
}
