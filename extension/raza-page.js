// Runs in the Raza tab. Passes messages between the page and background.js while sharing.

(() => {
  const someoneAlive = () =>
    !document.dispatchEvent(new CustomEvent('raza-extension-alive', { cancelable: true }))

  // Another copy is at work here already. Two would draw every cursor twice.
  const flags = document.documentElement.dataset
  if (someoneAlive()) return
  if (flags.razaExtension && flags.razaExtension !== chrome.runtime.id) return
  flags.razaExtension = chrome.runtime.id

  let port
  let keepAlive
  let startMessage
  let lastTarget
  let marking = false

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

  /** False once the extension is updated, turned off or removed. This script then stays behind. */
  const isAlive = () => !!chrome.runtime?.id

  function retire() {
    clearInterval(keepAlive)
    keepAlive = undefined
    window.removeEventListener('message', onMessage)
    window.removeEventListener('pagehide', stop)
    // After an update, the new version may have started here already.
    if (!someoneAlive()) delete flags.razaExtension
    toPage({ type: 'shown', shown: false }) // Raza draws the cursors itself again
  }

  function onMessage({ source, data }) {
    if (source !== window || data?.from !== 'raza-page') return
    if (!isAlive()) return retire()
    if (data.type === 'start') {
      startMessage = data
      clearInterval(keepAlive)
      keepAlive = setInterval(() => port?.postMessage({ type: 'ping' }), 20_000)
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
  window.addEventListener('pagehide', stop)
  document.addEventListener('raza-extension-alive', (event) => {
    if (isAlive()) event.preventDefault()
  })

  toPage({ type: 'ready' }) // after an update, a share that is running starts again with this
})()
