// Runs in the Raza tab. Passes messages between the page and background.js while sharing.

(() => {
  const someoneAlive = () =>
    !document.dispatchEvent(new CustomEvent('raza-extension-alive', { cancelable: true }))

  // Another copy is at work here already. Two would draw every cursor twice.
  const flags = document.documentElement.dataset
  if (someoneAlive()) return
  if (flags.razaExtension && flags.razaExtension !== chrome.runtime.id) return
  flags.razaExtension = chrome.runtime.id
  flags.razaExtensionVersion = chrome.runtime.getManifest().version

  let port
  let keepAlive
  let startMessage
  let lastTarget
  let marking = false

  let call // what the toolbar button shows, or nothing outside a call
  let badge = ''
  let clock
  let badgeTimer
  let changing = false // showing for a moment that the microphone went on or off
  let countdown
  const popups = new Set()

  const toPage = (message) =>
    window.postMessage({ from: 'raza-extension', ...message }, location.origin)

  function connect() {
    port = chrome.runtime.connect({ name: 'raza' })
    port.onMessage.addListener((message) => {
      if (message.type === 'marked') marking = false
      toPage(message)
    })
    // Chrome may stop the background script at any time. Start again where it left off.
    port.onDisconnect.addListener(() => {
      port = undefined
      if (keepAlive) setTimeout(restart, 500)
    })
  }

  function start() {
    if (!port) connect()
    port.postMessage(startMessage)
  }

  function restart() {
    if (!keepAlive || port) return
    if (!isAlive()) return retire()
    start()
    if (lastTarget) port.postMessage(lastTarget)
    if (marking) port.postMessage({ type: 'mark' }) // the answer to the first one got lost
  }

  function stop() {
    clearInterval(keepAlive)
    keepAlive = undefined
    lastTarget = undefined
    marking = false
    port?.disconnect()
    port = undefined
  }

  /** The text on the toolbar button, its colour, and what it says under the mouse. */
  function setBadge(text, colour = '#dc362e') {
    const message = { type: 'badge', text, colour, inCall: !!call, title: describe() }
    if (JSON.stringify(message) === badge) return
    badge = JSON.stringify(message)
    chrome.runtime.sendMessage(message).catch(() => {})
  }

  const minutes = () => Math.max(0, Math.floor((Date.now() - call.since) / 60_000))

  function describe() {
    if (!call) return 'Raza'
    const presenter = call.people.find((person) => person.sharing)
    return [
      `In a Raza meeting, ${minutes()} min`,
      call.reconnecting && 'Connection lost. Reconnecting…',
      `Microphone ${call.mic ? 'on' : 'off'}, camera ${call.camera ? 'on' : 'off'}`,
      presenter && (presenter.me ? 'You are sharing your screen' : `${presenter.name} is presenting`),
      call.people.map((person) => (person.me ? 'You' : person.name)).join(', '),
    ].filter(Boolean).join('\n')
  }

  /** What matters most: new messages, being muted, or else how long the meeting is going on. */
  function showBadge() {
    if (!isAlive()) return clearInterval(clock)
    if (!call) return setBadge('')
    if (call.unread) return setBadge(String(call.unread), '#c2410c')
    if (!call.mic) return setBadge('off')
    const long = minutes()
    setBadge(long < 60 ? `${long}m` : `${Math.floor(long / 60)}:${String(long % 60).padStart(2, '0')}`, '#37353f')
  }

  function onCall(news) {
    const micChanged = call && news && call.mic !== news.mic
    call = news ?? undefined
    for (const popup of popups) popup.postMessage({ call })
    clearInterval(clock)
    if (call) clock = setInterval(() => !changing && showBadge(), 5000)
    if (micChanged) {
      clearTimeout(badgeTimer)
      changing = true
      // Show it for a moment, because the shortcut gives no other answer.
      setBadge(call.mic ? 'on' : 'off', call.mic ? '#15803d' : undefined)
      badgeTimer = setTimeout(() => {
        changing = false
        showBadge()
      }, 2000)
    } else if (!call || !changing) {
      clearTimeout(badgeTimer)
      changing = false
      showBadge()
    }
  }

  /** Shows a message on the page the person is looking at, or without text, ends the countdown. */
  function onNotice({ text, endsAt }) {
    clearInterval(countdown)
    const show = () => {
      if (!isAlive()) return clearInterval(countdown)
      chrome.runtime.sendMessage({ type: 'notice', text, endsAt }).catch(() => {})
    }
    show()
    // Again every second, so that it follows the person to other tabs. See overlay.js.
    if (endsAt) countdown = setInterval(show, 1000)
  }

  function command(name) {
    if (call) toPage({ type: 'command', command: name })
    return !!call
  }

  chrome.runtime.onMessage.addListener((message, _sender, reply) => {
    if (message.type === 'command') reply(command(message.command))
  })
  // popup.js asks for the call and gets every change until it closes.
  chrome.runtime.onConnect.addListener((popup) => {
    popups.add(popup)
    popup.onDisconnect.addListener(() => popups.delete(popup))
    popup.onMessage.addListener((message) => command(message.command))
    popup.postMessage({ call })
  })

  /** False once the extension is updated, turned off or removed. This script then stays behind. */
  const isAlive = () => !!chrome.runtime?.id

  function retire() {
    clearInterval(keepAlive)
    keepAlive = undefined
    window.removeEventListener('message', onMessage)
    window.removeEventListener('pagehide', onHide)
    clearTimeout(badgeTimer)
    clearInterval(clock)
    clearInterval(countdown)
    // After an update, the new version may have started here already.
    if (!someoneAlive()) {
      delete flags.razaExtension
      delete flags.razaExtensionVersion
    }
    toPage({ type: 'shown', shown: false }) // Raza draws the cursors itself again
  }

  function onMessage({ source, data }) {
    if (source !== window || data?.from !== 'raza-page') return
    if (!isAlive()) return retire()
    if (data.type === 'call') {
      onCall(data.call)
    } else if (data.type === 'notice') {
      onNotice(data)
    } else if (data.type === 'start') {
      startMessage = data
      clearInterval(keepAlive)
      // On a shared screen, it also makes background.js check which window is in use.
      const every = data.mode === 'screen' ? 1000 : 20_000
      keepAlive = setInterval(() => port?.postMessage({ type: 'ping' }), every)
      start()
    } else if (data.type === 'stop') {
      stop()
    } else if (keepAlive) {
      if (data.type === 'target' || data.type === 'window') lastTarget = data
      if (data.type === 'mark') marking = true
      port?.postMessage(data)
    }
  }
  window.addEventListener('message', onMessage)
  function onHide() {
    stop()
    clearInterval(countdown)
    if (isAlive()) onCall(null)
  }
  window.addEventListener('pagehide', onHide)
  document.addEventListener('raza-extension-alive', (event) => {
    if (isAlive()) event.preventDefault()
  })

  toPage({ type: 'ready' }) // after an update, a share that is running starts again with this
})()
