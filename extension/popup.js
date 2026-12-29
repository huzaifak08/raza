// The toolbar button: controls the call in the Raza tab, like the desktop app's island
// (app/lib/island_view.dart).
// src/useToolbar.ts sends what is shown here, through raza-page.js. Change them together.

const ICONS = {
  micOn: 'M17.3,11C17.3,14 14.76,16.1 12,16.1C9.24,16.1 6.7,14 6.7,11H5C5,14.41 7.72,17.23 11,17.72V21H13V17.72C16.28,17.23 19,14.41 19,11M10.8,4.9C10.8,4.24 11.34,3.7 12,3.7C12.66,3.7 13.2,4.24 13.2,4.9L13.19,11.1C13.19,11.76 12.66,12.3 12,12.3C11.34,12.3 10.8,11.76 10.8,11.1M12,14A3,3 0 0,0 15,11V5A3,3 0 0,0 12,2A3,3 0 0,0 9,5V11A3,3 0 0,0 12,14Z',
  micOff: 'M19,11C19,12.19 18.66,13.3 18.1,14.28L16.87,13.05C17.14,12.43 17.3,11.74 17.3,11H19M15,11.16L9,5.18V5A3,3 0 0,1 12,2A3,3 0 0,1 15,5V11L15,11.16M4.27,3L21,19.73L19.73,21L15.54,16.81C14.77,17.27 13.91,17.58 13,17.72V21H11V17.72C7.72,17.23 5,14.41 5,11H6.7C6.7,14 9.24,16.1 12,16.1C12.81,16.1 13.6,15.91 14.31,15.58L12.65,13.92L12,14A3,3 0 0,1 9,11V10.28L3,4.27L4.27,3Z',
  cameraOn: 'M15,8V16H5V8H15M16,6H4A1,1 0 0,0 3,7V17A1,1 0 0,0 4,18H16A1,1 0 0,0 17,17V13.5L21,17.5V6.5L17,10.5V7A1,1 0 0,0 16,6Z',
  cameraOff: 'M3.41,1.86L2,3.27L4.73,6H4A1,1 0 0,0 3,7V17A1,1 0 0,0 4,18H16C16.21,18 16.39,17.92 16.55,17.82L19.73,21L21.14,19.59L12.28,10.73L3.41,1.86M5,16V8H6.73L14.73,16H5M15,8V10.61L21,16.61V6.5L17,10.5V7A1,1 0 0,0 16,6H10.39L12.39,8H15Z',
  cursors: 'M13.64,21.97C13.14,22.21 12.54,22 12.31,21.5L10.13,16.76L7.62,18.78C7.45,18.92 7.24,19 7,19A1,1 0 0,1 6,18V3A1,1 0 0,1 7,2C7.24,2 7.47,2.09 7.64,2.23L7.65,2.22L19.14,11.86C19.57,12.22 19.62,12.85 19.27,13.27C19.12,13.45 18.91,13.57 18.7,13.61L15.54,14.23L17.74,18.96C18,19.46 17.76,20.05 17.26,20.28L13.64,21.97Z',
  stop: 'M14,18V20H16V22H8V20H10V18H3A2,2 0 0,1 1,16V4L0,3L1.41,1.58L22.16,22.34L20.75,23.75L15,18H14M3,16H13L3,6V16M21,2A2,2 0 0,1 23,4V16A2,2 0 0,1 21,18H20.66L18.66,16H21V4H6.66L4.66,2H21Z',
  present: 'M23 4V16C23 17.11 22.11 18 21 18H15V16H21V4H3V16H9V18H3C1.9 18 1 17.11 1 16V4C1 2.89 1.89 2 3 2H21C22.1 2 23 2.89 23 4M13 13H16L12 9L8 13H11V20H8V22H16V20H13V13Z',
  chat: 'M20,2A2,2 0 0,1 22,4V16A2,2 0 0,1 20,18H6L2,22V4C2,2.89 2.9,2 4,2H20M4,4V17.17L5.17,16H20V4H4M6,7H18V9H6V7M6,11H15V13H6V11Z',
  open: 'M14,3V5H17.59L7.76,14.83L9.17,16.24L19,6.41V10H21V3M19,19H5V5H12V3H5C3.89,3 3,3.9 3,5V19A2,2 0 0,0 5,21H19A2,2 0 0,0 21,19V12H19V19Z',
  leave: 'M12,9C10.4,9 8.85,9.25 7.4,9.72V12.82C7.4,13.22 7.17,13.56 6.84,13.72C5.86,14.21 4.97,14.84 4.17,15.57C4,15.75 3.75,15.86 3.5,15.86C3.2,15.86 2.95,15.74 2.77,15.56L0.29,13.08C0.11,12.9 0,12.65 0,12.38C0,12.1 0.11,11.85 0.29,11.67C3.34,8.77 7.46,7 12,7C16.54,7 20.66,8.77 23.71,11.67C23.89,11.85 24,12.1 24,12.38C24,12.65 23.89,12.9 23.71,13.08L21.23,15.56C21.05,15.74 20.8,15.86 20.5,15.86C20.25,15.86 20,15.75 19.82,15.57C19.03,14.84 18.14,14.21 17.16,13.72C16.83,13.56 16.6,13.22 16.6,12.82V9.72C15.15,9.25 13.6,9 12,9Z',
  sure: 'M21,7L9,19L3.5,13.5L4.91,12.09L9,16.17L19.59,5.59L21,7Z',
  weak: 'M19.5,5.5V18.5H17.5V5.5H19.5M12.5,10.5V18.5H10.5V10.5H12.5M21,4H16V20H21V4M14,9H9V20H14V9M7,14H2V20H7V14Z',
  normal: 'M19.5,5.5V18.5H17.5V5.5H19.5M21,4H16V20H21V4M14,9H9V20H14V9M7,14H2V20H7V14Z',
  strong: 'M21,4H16V20H21V4M14,9H9V20H14V9M7,14H2V20H7V14Z',
}

const RAZA = chrome.runtime.getManifest()
const $ = (id) => document.getElementById(id)

/** The Raza tab with the call. */
let tab
let port

/** What is shown now, or nothing outside a call. */
let current
let sureTimer

function setIcon(element, icon) {
  element.querySelector('path').setAttribute('d', icon)
}

function setButton(id, icon, label, off = false) {
  setIcon($(id), icon)
  $(id).querySelector('span').textContent = label
  $(id).classList.toggle('off', off)
}

function element(tag, className, text = '') {
  const made = document.createElement(tag)
  made.className = className
  made.textContent = text
  return made
}

function iconElement(icon) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.append(document.createElementNS('http://www.w3.org/2000/svg', 'path'))
  setIcon(svg, icon)
  return svg
}

function personElement(person) {
  const item = document.createElement('li')
  const dot = element('i', '')
  dot.style.background = person.colour
  item.append(dot, element('span', 'name', person.me ? `${person.name} (you)` : person.name))
  if (person.connection) {
    const { strength, speed } = person.connection
    const signal = element('span', `signal ${strength}`)
    signal.title = `${strength[0].toUpperCase()}${strength.slice(1)} connection`
    signal.append(iconElement(ICONS[strength]), speed ?? strength)
    item.append(signal)
  }
  const mic = element('span', !person.mic ? 'muted' : person.speaking ? 'speaking' : '')
  mic.role = 'img'
  mic.title = mic.ariaLabel = !person.mic ? 'Muted' : person.speaking ? 'Speaking' : 'Microphone on'
  mic.append(iconElement(person.mic ? ICONS.micOn : ICONS.micOff))
  item.append(mic)
  return item
}

function showTimes() {
  if (!current) return
  const seconds = Math.max(0, Math.floor((Date.now() - current.since) / 1000))
  const two = (n) => String(n).padStart(2, '0')
  const [h, m, s] = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
  $('time').textContent = h ? `${h}:${two(m)}:${two(s)}` : `${two(m)}:${two(s)}`
  const left = Math.max(0, Math.ceil((current.aloneUntil - Date.now()) / 1000))
  $('left').textContent = `Leaving in ${left} ${left === 1 ? 'second' : 'seconds'}`
}
setInterval(showTimes, 250)

/** Leaving needs two presses, so that nobody leaves by accident. */
function askToLeave(sure) {
  clearTimeout(sureTimer)
  $('leave').dataset.sure = sure ? 'yes' : ''
  setButton('leave', sure ? ICONS.sure : ICONS.leave, sure ? 'Sure?' : 'Leave')
  if (sure) sureTimer = setTimeout(askToLeave, 3000)
}

function show(call) {
  current = call
  $('call').hidden = !call
  $('none').hidden = !!call
  if (!call) return
  showTimes()
  $('reconnecting').hidden = !call.reconnecting
  $('alone').hidden = !call.aloneUntil
  $('people').replaceChildren(...call.people.map(personElement))

  const presenter = call.people.find((person) => person.sharing)
  $('presenting').className = !presenter ? '' : call.sharing ? 'on mine' : 'on'
  $('presenting').querySelector('span').textContent = !presenter
    ? 'Nobody is presenting'
    : call.sharing
      ? `You are sharing your screen${call.cursors ? '' : ', cursors off'}`
      : `${presenter.name} is presenting`

  const { message } = call
  if (message) {
    const name = element('b', '', message.name)
    name.style.color = `color-mix(in srgb, ${message.colour} 70%, white)`
    $('message').replaceChildren(name, `  ${message.text}`)
  } else {
    // While sharing, viewers may see this too.
    $('message').textContent = call.unread ? 'New messages' : 'Open chat'
  }
  $('unread').textContent = call.unread || ''
  $('unread').ariaLabel = `${call.unread} new`
  $('problem').hidden = !call.problem
  $('problem').textContent = call.problem ?? ''

  setButton('mic', call.mic ? ICONS.micOn : ICONS.micOff, call.mic ? 'Mute' : 'Unmute', !call.mic)
  setButton('camera', call.camera ? ICONS.cameraOn : ICONS.cameraOff, call.camera ? 'Camera on' : 'Camera off', !call.camera)
  setButton('cursors', ICONS.cursors, 'Cursors', !call.cursors)
  $('cursors').ariaLabel = call.cursors ? 'Turn cursors off' : 'Turn cursors on'
  $('camera').ariaLabel = call.camera ? 'Turn camera off' : 'Turn camera on'
  $('cursors').hidden = $('stop').hidden = !call.sharing
}

setIcon($('presenting'), ICONS.present)
setIcon($('chat'), ICONS.chat)
setButton('stop', ICONS.stop, 'Stop')
$('stop').ariaLabel = 'Stop sharing'
setButton('open', ICONS.open, 'Open')
askToLeave(false)

/** Connects to a Raza tab and resolves with its call, if it has one. */
function connect(candidate) {
  return new Promise((resolve) => {
    const candidatePort = chrome.tabs.connect(candidate.id)
    candidatePort.onDisconnect.addListener(() => {
      void chrome.runtime.lastError // the tab has no Raza page in it now
      resolve(undefined)
      if (candidatePort === port) show(undefined)
    })
    candidatePort.onMessage.addListener(({ call }) => {
      if (candidatePort === port) return show(call)
      resolve(call && { port: candidatePort, tab: candidate, call })
      if (!call) candidatePort.disconnect()
    })
  })
}

const command = (name) => port?.postMessage({ command: name })
$('mic').onclick = () => command('mic')
$('cursors').onclick = () => command('cursors')
$('stop').onclick = () => command('stop')
$('camera').onclick = () => command('camera')
$('stay').onclick = () => command('stay')
$('alone-leave').onclick = () => command('leave')
$('leave').onclick = () => {
  if (!$('leave').dataset.sure) return askToLeave(true)
  askToLeave(false)
  command('hang-up')
}
async function openCall() {
  await chrome.tabs.update(tab.id, { active: true })
  await chrome.windows.update(tab.windowId, { focused: true })
  window.close()
}
$('open').onclick = openCall
$('chat').onclick = () => {
  command('chat')
  return openCall()
}
$('home').onclick = async () => {
  await chrome.tabs.create({ url: RAZA.homepage_url })
  window.close()
}

const tabs = await chrome.tabs.query({ url: RAZA.content_scripts[0].matches })
const found = (await Promise.all(tabs.map(connect))).filter(Boolean)[0]
port = found?.port
tab = found?.tab
show(found?.call)
if (!found) {
  // Left behind if the tab crashed.
  void chrome.runtime.sendMessage({ type: 'badge', text: '', colour: '#dc362e', title: 'Raza' })
}

const { shortcut } = (await chrome.commands.getAll()).find(({ name }) => name === 'mute') ?? {}
$('shortcut').hidden = !shortcut
$('shortcut').textContent = `${shortcut} mutes and unmutes you in any Chrome tab.`
