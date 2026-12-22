// Finds the tab being shared and draws the team's cursors on it.
//
// Chrome does not tell a website which tab was picked. So while someone is sharing, every open tab
// gets a random label that only Raza can read, and only from the tab it is capturing. Raza sends
// that label back, which tells us where to draw. Nothing on the pages is read.

/** One entry per Raza tab that is sharing: { origin, razaTab, labels: Map(label, tabId), target } */
const sessions = new Map()

chrome.runtime.onConnect.addListener((port) => {
  const session = {
    origin: port.sender.origin,
    razaTab: port.sender.tab.id,
    labels: new Map(),
    target: undefined,
    wanted: undefined,
  }
  sessions.set(port, session)

  port.onMessage.addListener(async (message) => {
    if (message.type === 'start') {
      for (const tab of await chrome.tabs.query({})) {
        if (!tab.discarded) void label(session, tab.id)
      }
    } else if (message.type === 'target') {
      session.wanted = session.labels.get(message.label)
      void draw(port, session)
    } else if (message.type === 'cursor' && session.target !== undefined) {
      send(session.target, message)
    }
  })

  port.onDisconnect.addListener(() => {
    sessions.delete(port)
    if (session.target !== undefined) send(session.target, { type: 'clear' })
  })
})

// New tabs and newly opened pages need a label too, because the presenter can switch to them.
chrome.tabs.onUpdated.addListener((tabId, { status }) => {
  if (!status) return
  for (const [port, session] of sessions) {
    void label(session, tabId)
    if (tabId === session.wanted) void draw(port, session)
  }
})

const send = (tabId, message) => chrome.tabs.sendMessage(tabId, message).catch(() => {})

async function label(session, tabId) {
  if (tabId === session.razaTab) return
  let text = [...session.labels].find(([, id]) => id === tabId)?.[0]
  if (!text) {
    text = `raza-${crypto.randomUUID()}`
    session.labels.set(text, tabId)
  }
  await chrome.scripting
    .executeScript({
      target: { tabId },
      world: 'MAIN',
      injectImmediately: true,
      args: [text, session.origin],
      func: (handle, origin) =>
        navigator.mediaDevices?.setCaptureHandleConfig?.({ handle, permittedOrigins: [origin] }),
    })
    .catch(() => {}) // Chrome's own pages do not allow this.
}

async function draw(port, session) {
  const tabId = session.wanted
  if (session.target !== undefined && session.target !== tabId) {
    send(session.target, { type: 'clear' })
  }
  session.target = undefined
  let shown = false
  if (tabId !== undefined) {
    try {
      await chrome.scripting.executeScript({
        target: { tabId },
        injectImmediately: true,
        files: ['overlay.js'],
      })
      shown = true
    } catch {
      // Not allowed on this page. Raza keeps showing cursors itself.
    }
  }
  if (session.wanted !== tabId || !sessions.has(port)) return // changed while we were waiting
  if (shown) session.target = tabId
  port.postMessage({ type: 'shown', shown })
}
