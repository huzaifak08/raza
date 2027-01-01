import { passFor, savePass } from './passes.ts'

const MESSAGES: Record<string, string> = {
  wrong_password: 'That is not the team password.',
  too_many_attempts: 'Too many wrong passwords. Please wait 15 minutes and try again.',
  unknown_meeting: 'This meeting link is not valid. Check that you copied all of it.',
  bad_name: 'Please enter a name of up to 40 characters.',
  bad_email: 'One of the email addresses is not valid.',
  bad_email_count: 'Enter between 1 and 5 email addresses.',
  too_many_invites: 'Too many invites were sent today. Copy the link and send it yourself.',
  email_not_set_up: 'Email is not set up on the server yet. Copy the link and send it yourself.',
  not_configured: 'Raza is not set up on the server yet.',
  declined: 'You were not let in.',
  full: 'This meeting is full. At most 3 people can join.',
}

/** Seconds are long for someone who waits, and short for the server. */
const ASK_EVERY = 2000
const GIVE_UP_AFTER = 5 * 60_000

/** Something that may work a moment later: no connection, or a server with a hiccup. */
class Hiccup extends Error {}

async function post<T>(endpoint: string, body: object, signal?: AbortSignal): Promise<T> {
  let response: Response
  try {
    response = await fetch(`/api/${endpoint}.php`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal,
    })
  } catch {
    throw new Hiccup('Could not reach Raza. Check your internet connection.')
  }
  const data = await response.json().catch(() => ({}))
  if (!response.ok) {
    const message = MESSAGES[data.error]
    throw message ? new Error(message) : new Hiccup('Something went wrong. Please try again.')
  }
  return data as T
}

export async function createMeeting(password: string) {
  const { meeting, pass } = await post<{ meeting: string; pass: string }>('create', { password })
  savePass(meeting, pass)
  return meeting
}

type Joined = { url: string; token: string; pass: string | null }

/** For someone without a pass, this takes until the people in the meeting let them in. */
export async function joinMeeting(
  meeting: string,
  name: string,
  { signal, onWaiting }: { signal: AbortSignal; onWaiting: () => void },
): Promise<Joined> {
  const giveUp = Date.now() + GIVE_UP_AFTER
  for (let waiting = false; ; ) {
    const body = { meeting, name, tab: tabId(), pass: passFor(meeting), waits: true }
    try {
      const answer = await post<Joined | { waiting: true }>('join', body, signal)
      if ('token' in answer) {
        if (answer.pass) savePass(meeting, answer.pass)
        return answer
      }
      waiting = true
      onWaiting()
    } catch (e) {
      if (!waiting || signal.aborted || !(e instanceof Hiccup)) throw e
    }
    if (Date.now() > giveUp) throw new Error('Nobody answered. You can ask again.')
    await new Promise((resolve) => setTimeout(resolve, ASK_EVERY))
    signal.throwIfAborted()
  }
}

export const answerPerson = (meeting: string, id: string, ok: boolean) =>
  post<object>('admit', { meeting, pass: passFor(meeting), id, ok })

export const sendInvites = (meeting: string, name: string, emails: string[]) =>
  post<{ failed: string[] }>('invite', { meeting, name, emails, pass: passFor(meeting) })

/** Stays the same when this tab is refreshed, so rejoining does not use up a second place. */
function tabId() {
  const saved = sessionStorage.getItem('raza-tab')
  if (saved) return saved
  const id = crypto.randomUUID()
  sessionStorage.setItem('raza-tab', id)
  return id
}

export const errorText = (error: unknown) =>
  error instanceof Error ? error.message : 'Something went wrong. Please try again.'
