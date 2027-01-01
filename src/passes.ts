/**
 * With a pass, someone comes into a meeting without asking. It comes with an email invite, with making
 * the meeting, and with being let in. Kept on this device (public/api/join.php checks them).
 */
const KEY = 'raza-passes'
const MOST = 30

/** In case the browser does not keep anything. */
let passes = load()

function load(): Record<string, string> {
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(KEY) ?? '{}')
    return typeof saved === 'object' && saved ? (saved as Record<string, string>) : {}
  } catch {
    return {}
  }
}

export const passFor = (meeting: string) => passes[meeting] ?? ''

export function savePass(meeting: string, pass: string) {
  // Others may have been saved in another tab.
  const others = Object.entries({ ...passes, ...load() }).filter(([id]) => id !== meeting)
  passes = Object.fromEntries([...others, [meeting, pass]].slice(-MOST))
  try {
    localStorage.setItem(KEY, JSON.stringify(passes))
  } catch {
    // Then only until this page is closed.
  }
}

/** Takes the pass out of an invite's link, so that nobody passes it on with the address. */
export function takePass(meeting: string) {
  const pass = window.location.hash.slice(1)
  if (!pass) return
  if (/^\d{1,10}-[0-9a-f]{20}$/.test(pass)) savePass(meeting, pass)
  window.history.replaceState(null, '', window.location.pathname)
}
