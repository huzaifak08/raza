// Finds the page being shared and draws the team's cursors on it.
//
// Chrome does not tell a website which tab or window was picked, so Raza has to recognise it:
// - Shared tab: every open tab gets a random label that only Raza can read, and only from the tab
//   it is capturing. Raza sends that label back.
// - Shared window: the visible tab of each window shows a small colour code for a moment. Raza
//   looks for it in the picture and sends back the window it belongs to.
// - Entire screen: the same, but only for the Chrome window in use, because that one is never
//   covered by another. While another app is in use, nothing is drawn.
// Nothing on the pages is read.

/** The colour code has room for this many windows. */
const MAX_WINDOWS = 8

const [RAZA] = chrome.runtime.getManifest().content_scripts

/** One entry per Raza tab that is sharing. `wanted` is the tab to draw on, `target` once it works. */
const sessions = new Map()

// Works right after installing or updating, without refreshing Raza first.
chrome.runtime.onInstalled.addListener(async () => {
  for (const tab of await chrome.tabs.query({ url: RAZA.matches })) {
    chrome.scripting
      .executeScript({ target: { tabId: tab.id }, files: RAZA.js })
      .catch(() => {}) // For example a tab that is showing an error page.
  }
})

// The shortcut works in every tab. Only the Raza tab with a call answers with true.
chrome.commands.onCommand.addListener(async (command) => {
  if (command !== 'mute') return
  for (const tab of await chrome.tabs.query({ url: RAZA.matches })) {
    if (await send(tab.id, { type: 'command', command: 'mic' })) return
  }
})

chrome.runtime.onConnect.addListener((port) => {
  const session = {
    origin: port.sender.origin,
    razaTab: port.sender.tab.id,
    mode: undefined, // 'tab', 'window' or 'screen'
    labels: new Map(),
    windowId: undefined,
    marked: [],
    tried: undefined, // on a shared screen, the window that was marked last
    wanted: undefined,
    target: undefined,
  }
  sessions.set(port, session)

  port.onMessage.addListener(async (message) => {
    if (message.type === 'start') {
      session.mode = message.mode
      if (session.mode !== 'tab') return
      for (const tab of await chrome.tabs.query({})) {
        if (!tab.discarded) void label(session, tab.id)
      }
    } else if (message.type === 'target') {
      session.wanted = session.labels.get(message.label)
      void draw(port, session)
    } else if (message.type === 'mark') {
      void markWindows(port, session)
    } else if (message.type === 'window') {
      for (const tabId of session.marked) send(tabId, { type: 'unmark' })
      session.marked = []
      session.windowId = message.windowId
      if (session.mode === 'screen' && session.windowId !== undefined) return void follow(port, session)
      const [tab] =
        session.windowId === undefined
          ? []
          : await chrome.tabs.query({ active: true, windowId: session.windowId }).catch(() => [])
      session.wanted = tab?.id
      void draw(port, session)
    } else if (message.type === 'ping' && session.mode === 'screen') {
      void checkInUse(port, session)
    } else if (message.type === 'cursor' && session.target !== undefined) {
      send(session.target, message)
    }
  })

  port.onDisconnect.addListener(() => {
    sessions.delete(port)
    for (const tabId of session.marked) send(tabId, { type: 'unmark' })
    if (session.target !== undefined) send(session.target, { type: 'clear' })
    removeLabels(session)
  })
})

chrome.tabs.onUpdated.addListener((tabId, { status }, tab) => {
  if (!status) return
  for (const [port, session] of sessions) {
    // New tabs and newly opened pages need a label too, because the presenter can switch to them.
    if (session.mode === 'tab') void label(session, tabId)
    if (tabId === session.wanted) void draw(port, session)
    else if (tab.active && status === 'complete') lookAgain(port, session)
  }
})

// In a shared window, follow the presenter from tab to tab.
chrome.tabs.onActivated.addListener(({ tabId, windowId }) => {
  for (const [port, session] of sessions) {
    if (session.mode === 'screen') void follow(port, session)
    if (session.mode !== 'window') continue
    if (session.windowId === windowId) {
      session.wanted = tabId
      void draw(port, session)
    } else {
      lookAgain(port, session)
    }
  }
})

// On a shared screen, follow the presenter from window to window.
chrome.windows.onFocusChanged.addListener(() => {
  for (const [port, session] of sessions) {
    if (session.mode === 'screen') void follow(port, session)
  }
})
chrome.windows.onBoundsChanged.addListener(({ id, focused }) => {
  for (const [port, session] of sessions) {
    if (session.mode === 'screen' && (focused || id === session.windowId)) {
      port.postMessage({ type: 'look-again' })
    }
  }
})

/** The page in the Chrome window in use, or nothing while another app is in use. */
async function tabInUse() {
  const window = await chrome.windows.getLastFocused({ populate: true }).catch(() => undefined)
  return window?.focused ? window.tabs.find((tab) => tab.active) : undefined
}

/** Chrome does not always say that another app is in use now. */
async function checkInUse(port, session) {
  const tab = await tabInUse()
  const notFound = tab && tab.windowId !== session.windowId && tab.windowId === session.tried
  if (tab?.id !== session.wanted && !notFound) void follow(port, session)
}

async function follow(port, session) {
  const tab = await tabInUse()
  if (!sessions.has(port)) return
  if (tab && tab.windowId !== session.windowId) {
    port.postMessage({ type: 'look-again' })
  } else {
    session.wanted = tab?.id
    void draw(port, session)
  }
}

/** Shows a message from Raza on the page the person is looking at, unless that is Raza itself. */
async function showNotice(message, razaTab) {
  const window = await chrome.windows.getLastFocused({ populate: true }).catch(() => undefined)
  const tab = window?.tabs.find((tab) => tab.active)
  if (!tab || tab.id === razaTab) return
  await addOverlay(tab.id).catch(() => {}) // Not allowed on this page.
  send(tab.id, { ...message, razaTab })
}

chrome.runtime.onMessage.addListener((message, sender) => {
  if (message.type === 'notice') return void showNotice(message, sender.tab.id)
  if (message.type === 'answer') {
    return void send(message.razaTab, { type: 'command', command: message.command })
  }
  if (message.type === 'badge') {
    void chrome.action.setBadgeText({ text: message.text })
    void chrome.action.setTitle({ title: message.title })
    // Red during a call, like the icon of the Raza tab.
    const name = message.inCall ? 'call-' : ''
    void chrome.action.setIcon({
      path: Object.fromEntries([16, 32, 48].map((size) => [size, `icons/${name}${size}.png`])),
    })
    void chrome.action.setBadgeTextColor({ color: '#fff' })
    void chrome.action.setBadgeBackgroundColor({ color: message.colour })
    return
  }
  if (message.type !== 'resized') return
  for (const [port, session] of sessions) {
    if (sender.tab?.id === session.target) void draw(port, session)
  }
})

const send = (tabId, message) => chrome.tabs.sendMessage(tabId, message).catch(() => {})

const addOverlay = (tabId) =>
  chrome.scripting.executeScript({
    target: { tabId },
    injectImmediately: true,
    files: ['overlay.js'],
  })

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

function removeLabels(session) {
  // Another Raza tab may be sharing too, and then its labels are on the same pages.
  if ([...sessions.values()].some(({ mode }) => mode === 'tab')) return
  for (const tabId of session.labels.values()) {
    chrome.scripting
      .executeScript({
        target: { tabId },
        world: 'MAIN',
        func: () => navigator.mediaDevices?.setCaptureHandleConfig?.({}),
      })
      .catch(() => {}) // The tab may be closed by now.
  }
}

async function markWindows(port, session) {
  const screen = session.mode === 'screen'
  const tabs = screen
    ? [await tabInUse()].filter(Boolean)
    : (await chrome.tabs.query({ active: true })).slice(0, MAX_WINDOWS)
  session.tried = screen ? tabs[0]?.windowId : undefined
  const windows = await Promise.all(
    tabs.map(async (tab, code) => {
      try {
        await addOverlay(tab.id)
        const size = await chrome.tabs.sendMessage(tab.id, { type: 'mark', code, screen })
        session.marked.push(tab.id)
        return { code, windowId: tab.windowId, size }
      } catch {
        return undefined // Not allowed on this page.
      }
    }),
  )
  if (!sessions.has(port)) {
    // Sharing stopped while we were waiting.
    for (const tabId of session.marked) send(tabId, { type: 'unmark' })
    return
  }
  // If the shared window was showing a page we cannot draw on, try again when that changes.
  session.someBlocked = windows.includes(undefined)
  port.postMessage({ type: 'marked', windows: windows.filter(Boolean) })
}

function lookAgain(port, session) {
  if (session.mode === 'tab' || session.windowId !== undefined || !session.someBlocked) return
  port.postMessage({ type: 'look-again' })
}

async function draw(port, session) {
  const tabId = session.wanted
  if (session.target !== undefined && session.target !== tabId) {
    send(session.target, { type: 'clear' })
    session.target = undefined
  }
  let size
  if (tabId !== undefined) {
    try {
      await addOverlay(tabId)
      size = await chrome.tabs.sendMessage(tabId, { type: 'size' })
    } catch {
      // Not allowed on this page. Raza keeps showing cursors itself.
    }
  }
  if (session.wanted !== tabId || !sessions.has(port)) return // changed while we were waiting
  session.target = size ? tabId : undefined
  port.postMessage({ type: 'shown', shown: !!size, size })
}
