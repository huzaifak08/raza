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
  const css = (styles) =>
    Object.entries({
      all: 'initial',
      display: 'block',
      position: 'fixed',
      margin: '0',
      'z-index': '2147483647',
      ...styles,
    })
      .map(([name, value]) => `${name}: ${value} !important`)
      .join(';')
  host.style.cssText = css({
    inset: '0 auto auto 0',
    // vw and vh include the scrollbars, exactly like the captured picture.
    width: '100vw',
    height: '100vh',
    overflow: 'hidden',
    'pointer-events': 'none',
  })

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
    .mark { position: absolute; display: flex; }
    .mark i { width: 8px; height: 8px; }
    @keyframes ping { from { transform: scale(0.1); } to { transform: scale(1); opacity: 0; } }
  `)
  root.adoptedStyleSheets = [sheet]

  function show() {
    if (!host.isConnected) document.documentElement.append(host)
    if (!host.matches(':popover-open')) host.showPopover()
  }

  // The page's own dialogs and full-screen elements are placed above us when they open.
  function toFront() {
    if (!host.isConnected) return
    if (host.matches(':popover-open')) host.hidePopover()
    host.showPopover()
  }
  document.addEventListener('fullscreenchange', toFront)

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
    return { element, path, name, timer: undefined, idle: true }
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

  // Sizes in CSS pixels, except device, which does not change with the page's zoom level.
  const size = () => ({
    width: innerWidth,
    height: innerHeight,
    withoutScrollbars: [document.documentElement.clientWidth, document.documentElement.clientHeight],
    device: [Math.round(innerWidth * devicePixelRatio), Math.round(innerHeight * devicePixelRatio)],
  })

  // A small colour code in two corners, shown for a moment. Raza looks for it in the picture of a
  // shared window. src/findPage.ts reads it, so change both together.
  let marks = []
  let marksTimer
  function mark(code, screen) {
    unmark()
    show()
    const cells = ['#f0f', ...[4, 2, 1].map((bit) => (code & bit ? '#ff0' : '#00f')), '#0ff']
    const [width, height] = size().withoutScrollbars
    // On a shared screen, Raza's floating preview often covers the bottom right corner.
    const markBottom = screen ? Math.round(height / 2) : height
    marks = [
      [0, 0],
      [width - 8 * cells.length, markBottom - 8],
    ].map(([left, top]) => {
      const element = document.createElement('div')
      element.className = 'mark'
      element.style.left = `${left}px`
      element.style.top = `${top}px`
      for (const colour of cells) {
        const cell = document.createElement('i')
        cell.style.background = colour
        element.append(cell)
      }
      root.append(element)
      return element
    })
    marksTimer = setTimeout(tidy, 3000)
    return { ...size(), markBottom }
  }
  function unmark() {
    clearTimeout(marksTimer)
    for (const element of marks) element.remove()
    marks = []
  }

  /** Leaves nothing behind in windows that turn out not to be shared. */
  function tidy() {
    unmark()
    if (!cursors.size) host.remove()
  }

  // Messages from Raza, for when the person is in another tab. src/useToolbar.ts sends them.
  const NOTICE_LASTS = 5000
  /** Raza repeats a countdown every second. Without that, the person is in another tab by now. */
  const COUNTDOWN_LASTS = 2500
  let notice

  function createNotice() {
    const box = document.createElement('div')
    box.popover = 'manual'
    box.style.cssText = css({ inset: '16px 16px auto auto' })
    const root = box.attachShadow({ mode: 'closed' })
    const sheet = new CSSStyleSheet()
    sheet.replaceSync(`
      .card {
        box-sizing: border-box; max-width: 320px; padding: 12px 16px; border-radius: 16px;
        border: 1px solid #ffffff26; background: #1a1821; color: #fafafa;
        box-shadow: 0 8px 32px #0006; font: 14px/1.45 system-ui, sans-serif;
      }
      p { margin: 0; overflow-wrap: anywhere; }
      b { color: #ff9e69; }
      .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 12px; }
      .buttons[hidden] { display: none; }
      button {
        padding: 6px 16px; border: 0; border-radius: 99px; background: #37353f; color: #fafafa;
        font: inherit; font-weight: 600; cursor: pointer;
      }
      button.primary { background: #f25d0d; color: #190e08; }
      button:focus-visible { outline: 2px solid #ff9e69; outline-offset: 2px; }
    `)
    root.adoptedStyleSheets = [sheet]
    const card = document.createElement('div')
    card.className = 'card'
    card.setAttribute('role', 'status')
    const raza = document.createElement('b')
    raza.textContent = 'Raza'
    const text = document.createElement('p')
    const left = document.createElement('p')
    const buttons = document.createElement('div')
    buttons.className = 'buttons'
    for (const [label, command] of [['Leave', 'leave'], ['Stay', 'stay']]) {
      const button = document.createElement('button')
      button.textContent = label
      button.className = command === 'stay' ? 'primary' : ''
      button.onclick = (event) => {
        if (!event.isTrusted) return
        const { razaTab } = notice
        hideNotice()
        chrome.runtime?.sendMessage?.({ type: 'answer', command, razaTab }).catch(() => {})
      }
      buttons.append(button)
    }
    card.append(raza, text, left, buttons)
    root.append(card)
    return { box, text, left, buttons }
  }

  function hideNotice() {
    clearTimeout(notice?.timer)
    notice?.box.remove()
    notice = undefined
  }

  function showNotice({ text, endsAt, razaTab }) {
    if (!text) {
      if (notice?.endsAt) hideNotice()
      return
    }
    notice ??= createNotice()
    clearTimeout(notice.timer)
    Object.assign(notice, { endsAt, razaTab })
    notice.timer = setTimeout(hideNotice, endsAt ? COUNTDOWN_LASTS : NOTICE_LASTS)
    // Only on a change, because screen readers read it out.
    if (notice.text.textContent !== text) notice.text.textContent = text
    const seconds = Math.max(0, Math.ceil((endsAt - Date.now()) / 1000))
    notice.left.textContent = endsAt
      ? `Leaving automatically in ${seconds} ${seconds === 1 ? 'second' : 'seconds'}`
      : ''
    notice.buttons.hidden = !endsAt
    if (!notice.box.isConnected) document.documentElement.append(notice.box)
    if (!notice.box.matches(':popover-open')) notice.box.showPopover()
  }

  let resizeTimer
  addEventListener('resize', () => {
    clearTimeout(resizeTimer)
    resizeTimer = setTimeout(() => {
      // The runtime is gone once the extension is updated or removed.
      chrome.runtime?.sendMessage?.({ type: 'resized' }).catch(() => {})
    }, 400)
  })

  chrome.runtime.onMessage.addListener((message, _sender, reply) => {
    if (message.type === 'size') return void reply(size())
    if (message.type === 'mark') {
      return void reply(mark(message.code, message.screen))
    }
    if (message.type === 'notice') return showNotice(message)
    if (message.type === 'unmark') return tidy()
    if (message.type === 'clear') {
      unmark()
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
    if (cursor.idle) toFront() // a dialog may have opened since the last time
    cursor.idle = false
    cursor.name.textContent = name
    cursor.name.style.background = colour
    cursor.path.setAttribute('fill', colour)
    place(cursor.element, pointing.x, pointing.y)
    cursor.element.classList.remove('idle')
    clearTimeout(cursor.timer)
    cursor.timer = setTimeout(() => {
      cursor.idle = true
      cursor.element.classList.add('idle')
      if (!chrome.runtime?.id) host.remove() // updated or removed: nobody else will clean up
    }, IDLE_AFTER)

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
