// Runs in the Raza tab. Passes messages between the page and background.js while sharing.

let port
let keepAlive
let startMessage
let lastTarget

function connect() {
  port = chrome.runtime.connect({ name: 'raza' })
  port.onMessage.addListener((message) =>
    window.postMessage({ from: 'raza-extension', ...message }, location.origin),
  )
  // Chrome may stop the background script at any time. Start again where it left off.
  port.onDisconnect.addListener(() => {
    port = undefined
    if (keepAlive) setTimeout(start, 500)
  })
}

function start() {
  if (!port) connect()
  port.postMessage(startMessage)
  if (lastTarget) port.postMessage(lastTarget)
}

function stop() {
  clearInterval(keepAlive)
  keepAlive = undefined
  lastTarget = undefined
  port?.disconnect()
  port = undefined
}

window.addEventListener('message', ({ source, data }) => {
  if (source !== window || data?.from !== 'raza-page') return
  if (data.type === 'start') {
    startMessage = data
    clearInterval(keepAlive)
    keepAlive = setInterval(() => port?.postMessage({ type: 'ping' }), 20_000)
    start()
  } else if (data.type === 'stop') {
    stop()
  } else if (keepAlive) {
    if (data.type === 'target' || data.type === 'window') lastTarget = data
    port?.postMessage(data)
  }
})
window.addEventListener('pagehide', stop)

document.documentElement.dataset.razaExtension = 'on'
