const KEY = 'raza-recent-emails'
const MOST = 8

const same = (a: string) => (b: string) => a.toLowerCase() === b.toLowerCase()

/** The people this browser invited, latest first. */
export function recentEmails(): string[] {
  try {
    const list: unknown = JSON.parse(localStorage.getItem(KEY) ?? '[]')
    return Array.isArray(list) ? list.filter((e) => typeof e === 'string').slice(0, MOST) : []
  } catch {
    return []
  }
}

function save(list: string[]) {
  try {
    localStorage.setItem(KEY, JSON.stringify(list))
  } catch {
    // Then they are only suggested until the page closes.
  }
  return list
}

export const rememberEmails = (invited: string[]) =>
  save([...invited, ...recentEmails()].filter((e, i, all) => all.findIndex(same(e)) === i).slice(0, MOST))

export const forgetEmail = (email: string) => save(recentEmails().filter((e) => !same(email)(e)))

/**
 * What to suggest while someone types addresses with commas between them. The unfinished last one
 * filters the suggestions, and picking one completes it.
 */
export function suggest(typed: string, recent: string[]) {
  const parts = typed.split(',').map((e) => e.trim())
  const last = parts.at(-1)!.toLowerCase()
  const left = recent.filter((e) => !parts.some(same(e)))
  const matches = last ? left.filter((e) => e.toLowerCase().startsWith(last)) : []
  const kept = matches.length ? parts.slice(0, -1) : parts
  return {
    emails: matches.length ? matches : left,
    pick: (email: string) => [...kept.filter(Boolean), email].join(', '),
  }
}
