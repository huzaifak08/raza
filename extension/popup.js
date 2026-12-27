// The toolbar button: controls the call in the Raza tab, so the presenter does not have to go there.
// src/useToolbar.ts sends what is shown here, through raza-page.js. Change them together.

const ICONS = {
  micOn: 'M17.3,11C17.3,14 14.76,16.1 12,16.1C9.24,16.1 6.7,14 6.7,11H5C5,14.41 7.72,17.23 11,17.72V21H13V17.72C16.28,17.23 19,14.41 19,11M10.8,4.9C10.8,4.24 11.34,3.7 12,3.7C12.66,3.7 13.2,4.24 13.2,4.9L13.19,11.1C13.19,11.76 12.66,12.3 12,12.3C11.34,12.3 10.8,11.76 10.8,11.1M12,14A3,3 0 0,0 15,11V5A3,3 0 0,0 12,2A3,3 0 0,0 9,5V11A3,3 0 0,0 12,14Z',
  micOff: 'M19,11C19,12.19 18.66,13.3 18.1,14.28L16.87,13.05C17.14,12.43 17.3,11.74 17.3,11H19M15,11.16L9,5.18V5A3,3 0 0,1 12,2A3,3 0 0,1 15,5V11L15,11.16M4.27,3L21,19.73L19.73,21L15.54,16.81C14.77,17.27 13.91,17.58 13,17.72V21H11V17.72C7.72,17.23 5,14.41 5,11H6.7C6.7,14 9.24,16.1 12,16.1C12.81,16.1 13.6,15.91 14.31,15.58L12.65,13.92L12,14A3,3 0 0,1 9,11V10.28L3,4.27L4.27,3Z',
  cursors: 'M13.64,21.97C13.14,22.21 12.54,22 12.31,21.5L10.13,16.76L7.62,18.78C7.45,18.92 7.24,19 7,19A1,1 0 0,1 6,18V3A1,1 0 0,1 7,2C7.24,2 7.47,2.09 7.64,2.23L7.65,2.22L19.14,11.86C19.57,12.22 19.62,12.85 19.27,13.27C19.12,13.45 18.91,13.57 18.7,13.61L15.54,14.23L17.74,18.96C18,19.46 17.76,20.05 17.26,20.28L13.64,21.97Z',
  stop: 'M14,18V20H16V22H8V20H10V18H3A2,2 0 0,1 1,16V4L0,3L1.41,1.58L22.16,22.34L20.75,23.75L15,18H14M3,16H13L3,6V16M21,2A2,2 0 0,1 23,4V16A2,2 0 0,1 21,18H20.66L18.66,16H21V4H6.66L4.66,2H21Z',
  chat: 'M20,2A2,2 0 0,1 22,4V16A2,2 0 0,1 20,18H6L2,22V4C2,2.89 2.9,2 4,2H20M4,4V17.17L5.17,16H20V4H4M6,7H18V9H6V7M6,11H15V13H6V11Z',
}

const RAZA = chrome.runtime.getManifest()
const $ = (id) => document.getElementById(id)

/** The Raza tab with the call. */
let tab
let port

function setButton(id, icon, label, off = false) {
  $(id).querySelector('path').setAttribute('d', icon)
  $(id).querySelector('span').textContent = label
  $(id).classList.toggle('off', off)
}

function show(call) {
  $('call').hidden = !call
  $('none').hidden = !!call
  if (!call) return
  setButton('mic', call.mic ? ICONS.micOn : ICONS.micOff, call.mic ? 'Mute' : 'Unmute', !call.mic)
  setButton('cursors', ICONS.cursors, call.cursors ? 'Turn cursors off' : 'Turn cursors on', !call.cursors)
  setButton('stop', ICONS.stop, 'Stop sharing')
  setButton('chat', ICONS.chat, 'Open chat')
  $('cursors').hidden = $('stop').hidden = !call.sharing
  $('unread').textContent = call.unread || ''
  $('unread').ariaLabel = `${call.unread} new`
  $('people').replaceChildren(
    ...call.people.map((person) => {
      const item = document.createElement('li')
      const name = document.createElement('span')
      name.className = 'name'
      name.textContent = person.me ? `${person.name} (you)` : person.name
      const state = document.createElement('span')
      state.className = 'state'
      state.textContent = [person.sharing && 'Sharing', !person.mic && 'Muted'].filter(Boolean).join(' · ')
      item.append(name, state)
      return item
    }),
  )
}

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
$('chat').onclick = async () => {
  command('chat')
  await chrome.tabs.update(tab.id, { active: true })
  await chrome.windows.update(tab.windowId, { focused: true })
  window.close()
}
$('open').onclick = async () => {
  await chrome.tabs.create({ url: RAZA.homepage_url })
  window.close()
}

const tabs = await chrome.tabs.query({ url: RAZA.content_scripts[0].matches })
const found = (await Promise.all(tabs.map(connect))).filter(Boolean)[0]
port = found?.port
tab = found?.tab
show(found?.call)
if (!found) void chrome.action.setBadgeText({ text: '' }) // left behind if the tab crashed

const { shortcut } = (await chrome.commands.getAll()).find(({ name }) => name === 'mute') ?? {}
$('shortcut').hidden = !shortcut
$('shortcut').textContent = `${shortcut} mutes and unmutes you in any Chrome tab.`
