// Runs in the shared tab. Draws the cursors above the page without touching the page itself.

if (!globalThis.razaOverlay) {
  globalThis.razaOverlay = true

  const IDLE_AFTER = 3000
  const PING_LASTS = 1200
  const cursors = new Map()

  const host = document.createElement('div')
  host.popover = 'manual' // popovers sit above everything else on the page
  host.setAttribute('aria-hidden', 'true')
  // The page's own CSS must not be able to change this box.
  host.style.cssText = Object.entries({
    all: 'initial',
    display: 'block',
    position: 'fixed',
    inset: '0 auto auto 0',
    // vw and vh include the scrollbars, exactly like the captured picture.
    width: '100vw',
    height: '100vh',
    margin: '0',
    overflow: 'hidden',
    'pointer-events': 'none',
    'z-index': '2147483647',
  })
    .map(([name, value]) => `${name}: ${value} !important`)
    .join(';')

  const root = host.attachShadow({ mode: 'closed' })
  const sheet = new CSSStyleSheet()
  sheet.replaceSync(`
    .cursor { position: absolute; transition: left 60ms linear, top 60ms linear, opacity 300ms; }
    .cursor.idle { opacity: 0; }
    .cursor svg { display: block; margin: -1px 0 0 -1px; }
    .cursor span {
      position: absolute; left: 14px; top: 18px; padding: 2px 6px; border-radius: 6px;
      white-space: nowrap; color: #fff; font: 13px system-ui, sans-serif;
    }
    .ping {
      position: absolute; box-sizing: border-box; width: 64px; height: 64px; margin: -32px;
      border: 4px solid; border-radius: 50%; animation: ping 600ms ease-out 2 both;
    }
    @keyframes ping { from { transform: scale(0.1); } to { transform: scale(1); opacity: 0; } }
  `)
  root.adoptedStyleSheets = [sheet]

  function show() {
    if (!host.isConnected) document.documentElement.append(host)
    if (!host.matches(':popover-open')) host.showPopover()
  }

  // Something that goes full screen is placed above us, so move back to the front.
  document.addEventListener('fullscreenchange', () => {
    if (!host.isConnected) return
    host.hidePopover()
    host.showPopover()
  })

  function createCursor() {
    const element = document.createElement('div')
    element.className = 'cursor'
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
    svg.setAttribute('width', '20')
    svg.setAttribute('height', '22')
    svg.setAttribute('viewBox', '0 0 20 22')
    const path = document.createElementNS('http://www.w3.org/2000/svg', 'path')
    path.setAttribute('d', 'M1 1v17l4.6-4.2L8.7 21l3.2-1.4-3-6.8H16z')
    path.setAttribute('stroke', '#fff')
    path.setAttribute('stroke-width', '1.5')
    svg.append(path)
    const name = document.createElement('span')
    element.append(svg, name)
    root.append(element)
    return { element, path, name, timer: undefined }
  }

  function remove(id) {
    const cursor = cursors.get(id)
    if (!cursor) return
    clearTimeout(cursor.timer)
    cursor.element.remove()
    cursors.delete(id)
  }

  function place(element, x, y) {
    element.style.left = `${x * 100}%`
    element.style.top = `${y * 100}%`
  }

  chrome.runtime.onMessage.addListener((message) => {
    if (message.type === 'clear') {
      for (const id of [...cursors.keys()]) remove(id)
      host.remove()
      return
    }
    if (message.type !== 'cursor') return
    const { id, name, colour, pointing } = message
    if (pointing.type === 'leave') return remove(id)

    show()
    let cursor = cursors.get(id)
    if (!cursor) cursors.set(id, (cursor = createCursor()))
    cursor.name.textContent = name
    cursor.name.style.background = colour
    cursor.path.setAttribute('fill', colour)
    place(cursor.element, pointing.x, pointing.y)
    cursor.element.classList.remove('idle')
    clearTimeout(cursor.timer)
    cursor.timer = setTimeout(() => cursor.element.classList.add('idle'), IDLE_AFTER)

    if (pointing.type === 'ping') {
      const ping = document.createElement('div')
      ping.className = 'ping'
      ping.style.borderColor = colour
      place(ping, pointing.x, pointing.y)
      root.append(ping)
      setTimeout(() => ping.remove(), PING_LASTS)
    }
  })
}
