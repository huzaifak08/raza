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
}

async function post<T>(endpoint: string, body: object): Promise<T> {
  let response: Response
  try {
    response = await fetch(`/api/${endpoint}.php`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    })
  } catch {
    throw new Error('Could not reach Raza. Check your internet connection.')
  }
  const data = await response.json().catch(() => ({}))
  if (!response.ok) {
    throw new Error(MESSAGES[data.error] ?? 'Something went wrong. Please try again.')
  }
  return data as T
}

export const createMeeting = (password: string) => post<{ meeting: string }>('create', { password })

export const joinMeeting = (meeting: string, name: string) =>
  post<{ url: string; token: string }>('join', { meeting, name, tab: tabId() })

export const sendInvites = (meeting: string, name: string, emails: string[]) =>
  post<{ failed: string[] }>('invite', { meeting, name, emails })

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
