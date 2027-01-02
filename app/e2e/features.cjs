// The app as a member of a call, on Windows: installs it, then checks the camera, watching someone's
// screen, pointing at it with the real mouse, full screen, chat, and updating over a running app.
// Usage: node app/e2e/features.cjs <raza-setup.exe or signed raza-store.msix> <livekit-server.exe>, from the repository root, with
// `dist` built, Playwright installed and OBS's virtual camera registered.
const { execFileSync, execSync, spawn } = require('node:child_process')
const assert = require('node:assert')
const fs = require('node:fs')
const path = require('node:path')
const { chromium } = require('playwright')
const { sleep, until, startServers, test, createMeeting, joinOnWebsite, startApp } = require('./setup.cjs')

const [, , setup, livekit] = process.argv
const fromStore = setup.endsWith('.msix')
let app = path.join(process.env.LOCALAPPDATA, 'Programs', 'Raza', 'raza.exe')
const ok = (text) => console.log(`ok   ${text}`)

const powershell = (script) =>
  execFileSync('powershell', ['-NoProfile', '-c', `
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    Add-Type -Name U -Namespace W -MemberDefinition '
      [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
      [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
      [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, System.UIntPtr e);
      [DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr w);
      [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern System.IntPtr FindWindow(string c, string n);
      [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr w, int how);
      [DllImport("user32.dll")] public static extern bool IsIconic(System.IntPtr w);
      [DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr w);
      [DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
      [DllImport("user32.dll")] public static extern bool GetWindowRect(System.IntPtr w, out System.Drawing.Rectangle r);
    ' -ReferencedAssemblies System.Drawing
    [void][W.U]::SetProcessDPIAware()
    $w = [W.U]::FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'Raza')
    $island = [W.U]::FindWindow('RazaIsland', 'Raza')
    ${script}`]).toString().trim()

/** The real screen, also printed into the log. */
const picture = (name) => {
  const file = path.resolve(`viewer-${name}.jpg`)
  powershell(`
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    [System.Drawing.Graphics]::FromImage($i).CopyFromScreen(0, 0, 0, 0, $i.Size)
    $i.Save('${file}', [System.Drawing.Imaging.ImageFormat]::Jpeg)`)
  console.log(`picture: ${fs.readFileSync(file).toString('base64')}`)
}
/** The app's window: left, top, right, bottom. */
const place = () => {
  const [left, top, right, bottom] = powershell(
    `$r = New-Object System.Drawing.Rectangle; [void][W.U]::GetWindowRect($w, [ref]$r); "$($r.X) $($r.Y) $($r.Width) $($r.Height)"`,
  ).split(' ').map(Number)
  return { left, top, right, bottom }
}
const click = (x, y) =>
  powershell(`
    [void][W.U]::SetForegroundWindow($w); [void][W.U]::SetCursorPos(${Math.round(x) - 6}, ${Math.round(y)}); Start-Sleep -Milliseconds 150
    [void][W.U]::SetCursorPos(${Math.round(x)}, ${Math.round(y)}); Start-Sleep -Milliseconds 150
    [W.U]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60; [W.U]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)`)
/** Moves the real mouse, and clicks, without bringing the app to the front. */
const mouse = (x, y, press = false, hold = 60) =>
  powershell(`
    [void][W.U]::SetCursorPos(${Math.round(x) - 6}, ${Math.round(y)}); Start-Sleep -Milliseconds 100
    [void][W.U]::SetCursorPos(${Math.round(x)}, ${Math.round(y)}); Start-Sleep -Milliseconds 150
    ${press ? `[W.U]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds ${hold}; [W.U]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)` : ''}`)
const keys = (text) =>
  powershell(`[void][W.U]::SetForegroundWindow($w); Start-Sleep -Milliseconds 150; [System.Windows.Forms.SendKeys]::SendWait('${text}')`)
const running = () => execSync('tasklist /FI "IMAGENAME eq raza.exe"').toString().includes('raza.exe')

/** Installs the installer's version, then updates it: installs over the app while it runs. */
async function installAndUpdate() {
  execFileSync(setup, ['/SILENT'])
  assert(fs.existsSync(app))
  await until('the installer opens the app', running)
  await sleep(4000)
  picture('home')
  execFileSync(setup, ['/SILENT'])
  await until('it opens again', running)
  ok('installs, updates and opens')
  await sleep(2000)
  execSync('taskkill /F /IM raza.exe')
  await updateFromTheApp()
  execFileSync(setup, ['/SILENT']) // back to the version to test
  await sleep(4000)
  const { right, top } = place()
  click(right - 48, top + 67) // the icon in the corner
  await sleep(2500)
  picture('check-for-updates')
  execSync('taskkill /F /IM raza.exe')
}

/** Presses "Update now". That installs the newest release, which is older than the version to test. */
async function updateFromTheApp() {
  const { version } = await (
    await fetch('https://github.com/huzaifak08/raza/releases/latest/download/update.json')
  ).json()
  const installed = () => powershell(`(Get-Item '${app}').VersionInfo.ProductVersion`)
  assert.notStrictEqual(installed(), version)
  spawn(app, ['--pretend-version=1.0.1'], { detached: true, stdio: 'ignore' }).unref()
  await until('the app opens', running)
  await sleep(8000)
  picture('update')
  const { left, top, right, bottom } = place()
  click((left + right) / 2 + 124, (top + bottom) / 2 + 65)
  const updated = () => {
    try {
      return installed().startsWith(version)
    } catch {
      return false // the installer is replacing it right now
    }
  }
  await until('the new version is installed', updated, 120_000)
  await until('the new version opens', running)
  await sleep(4000)
  picture('updated')
  ok(`the app updates itself to ${version}`)
  execSync('taskkill /F /IM raza.exe')
}

/** Installs the Store's version and opens it as the Start menu does. */
async function installStoreVersion() {
  const [folder, family] = powershell(`
    Add-AppxPackage '${path.resolve(setup)}' -ErrorAction Stop
    $p = Get-AppxPackage huzaifak08.RazaMeet; $p.InstallLocation; $p.PackageFamilyName`).split(/\r?\n/)
  app = path.join(folder, 'raza.exe')
  // Otherwise Windows Firewall asks in the first call after every update.
  const rules = powershell(`
    $all = Get-NetFirewallApplicationFilter -PolicyStore ActiveStore | Where-Object { [Environment]::ExpandEnvironmentVariables($_.Program) -eq '${app}' }
    $all | ForEach-Object { $r = $_ | Get-NetFirewallRule; $p = $r | Get-NetFirewallPortFilter; "$($r.Direction) $($r.Action) $($r.Enabled) $($r.Profile) $($p.Protocol)" }`)
  console.log('firewall:', rules.replace(/\r?\n/g, ' | '))
  assert(/Inbound Allow True Any UDP/.test(rules) && /Inbound Allow True Any TCP/.test(rules), 'no firewall rules')
  ok('the firewall lets calls through without asking')
  powershell(`Start-Process 'shell:AppsFolder\\${family}!Raza'`)
  await until('it opens', running)
  await sleep(4000)
  picture('home')
  const apps = execSync('tasklist /APPS').toString()
  assert(/raza\.exe.*huzaifak08/i.test(apps), apps)
  ok('installs and opens as a Store app')
  execSync('taskkill /F /IM raza.exe')
}

/** Opens meeting links as a browser does, with the app open and closed. */
async function links(events) {
  const count = () => execSync('tasklist /FI "IMAGENAME eq raza.exe" /NH').toString().match(/raza\.exe/g)?.length ?? 0
  const open = (link) => powershell(`Start-Process '${link}'`)
  const front = () => powershell('"$([W.U]::GetForegroundWindow() -eq $w)"') === 'True'
  assert.equal(count(), 1)
  open(`raza://m/${'ab'.repeat(20)}`)
  const { valid } = await until('the link arrives', () => events().find((e) => e.event === 'link'))
  assert(valid)
  await sleep(1500)
  picture('link-in-call') // asks before it leaves the call
  assert(front(), 'the app comes to the front')
  assert.equal(count(), 1, 'still one Raza')
  ok('a link opens in the app that is in a call')

  execSync('taskkill /F /IM raza.exe')
  await sleep(1000)
  open(`raza://m/${'ab'.repeat(20)}`)
  await until('the link starts the app', running)
  await sleep(4000)
  picture('link-start') // ready to join
  // Opened from the Start menu: only comes to the front, on the page where it was.
  powershell('[void][W.U]::ShowWindow($w, 6)')
  spawn(app, [], { detached: true, stdio: 'ignore' }).unref()
  await until('it comes to the front', front)
  await sleep(1000)
  assert.equal(count(), 1, 'only one Raza')
  open(`raza://m/${'ab'.repeat(20)}`)
  await sleep(2500)
  assert.equal(count(), 1, 'only one Raza')
  execSync('taskkill /F /IM raza.exe')
  await sleep(1000)
  if (fromStore) powershell('$p = Get-AppxPackage huzaifak08.RazaMeet; Start-Process ("shell:AppsFolder\\" + $p.PackageFamilyName + "!Raza")')
  else spawn(app, [], { detached: true, stdio: 'ignore' }).unref()
  await until('it opens', running)
  await sleep(4000)
  picture('recent') // the test meeting is in the list, and can be rejoined
  execSync('taskkill /F /IM raza.exe')
  ok('links start the app, there is only one Raza, and it knows the last meeting')
}

/** Presses keys like a real keyboard, with their hardware codes: [virtual key, scan code]. */
const KEYBOARD = `Add-Type -Name K -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, System.UIntPtr e);'`
const paste = () =>
  console.log('pasted:', powershell(`
    ${KEYBOARD}
    [void][W.U]::SetForegroundWindow($w); Start-Sleep -Milliseconds 200
    [W.K]::keybd_event(0x11, 0x1D, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 50
    [W.K]::keybd_event(0x56, 0x2F, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 50
    [W.K]::keybd_event(0x56, 0x2F, 2, [UIntPtr]::Zero); [W.K]::keybd_event(0x11, 0x1D, 2, [UIntPtr]::Zero)
    [System.Windows.Forms.Clipboard]::GetDataObject().GetFormats() -join ', '`))

/** Files from the website, and pasted ones from the app. The chat is open. */
async function files(events, website, write) {
  const big = Buffer.alloc(6_000_000, 'Raza')
  fs.writeFileSync('big.bin', big)
  const from = Date.now()
  await write(website, '', 'big.bin')
  const arrived = await until('the file arrives', () => events().find((e) => e.event === 'file' && e.name === 'big.bin'))
  assert.equal(arrived.size, big.length)
  console.log(`files: 6 MB to the app took ${Date.now() - from} ms`)

  powershell(`
    $i = New-Object System.Drawing.Bitmap 800, 450
    $g = [System.Drawing.Graphics]::FromImage($i); $g.Clear([System.Drawing.Color]::SteelBlue)
    $g.DrawString('Pasted in the app', (New-Object System.Drawing.Font 'Arial', 48), [System.Drawing.Brushes]::White, 60, 180)
    [System.Windows.Forms.Clipboard]::SetImage($i)`)
  paste()
  await sleep(1500)
  powershell(`
    $l = New-Object System.Collections.Specialized.StringCollection; [void]$l.Add('${path.resolve('big.bin')}')
    [System.Windows.Forms.Clipboard]::SetFileDropList($l)`)
  paste()
  await sleep(1500)
  picture('pasted')
  console.log('clipboard:', JSON.stringify(events().filter((e) => e.event === 'clipboard')))
  const sent = Date.now()
  keys('{ENTER}')
  const shown = website.locator('.message:not(.mine) .picture-message button img')
  await shown.waitFor()
  assert.equal(await shown.evaluate((i) => i.decode().then(() => i.naturalWidth)), 800)
  const save = website.locator('.message:not(.mine)').getByRole('link', { name: 'Save big.bin' })
  await save.waitFor()
  console.log(`files: 6 MB from the app took ${Date.now() - sent} ms`)
  const [download] = await Promise.all([website.waitForEvent('download'), save.click()])
  assert(big.equals(fs.readFileSync(await download.path())), 'the file is damaged')
  await sleep(1000)
  picture('files')
  ok('files and pictures go both ways')
}

/** Holds the space bar. This machine has no microphone, so only what the app tries can be seen. */
async function holdSpace(events) {
  const talk = () => events().filter((e) => e.event === 'talk').map((e) => e.on)
  const space = (up) =>
    powershell(`
      ${KEYBOARD}
      [W.K]::keybd_event(0x20, 0x39, ${up ? 2 : 0}, [UIntPtr]::Zero)`)
  space(false) // in the chat's text field
  space(true)
  await sleep(500)
  assert.deepEqual(talk(), [])
  keys('{BACKSPACE}{ESC}')
  await sleep(500)
  space(false)
  await until('the microphone is asked for', () => talk().length === 1)
  picture('talking')
  space(true)
  await until('it is let go', () => talk().length === 2)
  assert.deepEqual(talk(), [true, false])
  ok('holding Space talks, except while writing')
}

/** Someone with only the link has to be let in, here from the island. */
async function door(events, website, link, width, height) {
  const from = events().length
  await website.evaluate(() => (localStorage.clear(), sessionStorage.clear()))
  await website.goto(link.split('#')[0])
  await website.getByRole('button', { name: 'Not now' }).click()
  await website.getByLabel('Your name').fill('Sara')
  await website.getByRole('button', { name: 'Join meeting' }).click()
  await website.getByText('Waiting for someone in the meeting').waitFor()
  powershell('[void][W.U]::ShowWindow($w, 6)')
  const shown = await until('the island asks', () =>
    events().slice(from).find((e) => e.event === 'island' && e.view === 'door' && e.about === 'Sara'),
  )
  const button = shown.buttons.find((b) => b.id === 'let-in')
  const at = [(width - shown.width) / 2 + button.x + button.width / 2, 6 + button.y + button.height / 2]
  mouse(...at) // it stays while the mouse is on it
  await sleep(600)
  picture('door')
  mouse(...at, true)
  await website.getByRole('button', { name: 'Leave' }).waitFor()
  mouse(width / 2, height - 200)
  ok('the app lets someone in from the island')
}

/** Mutes with the keyboard while another app is in front, and tells about people and messages. */
async function shortcutAndSounds(events, bina, cem) {
  const sounds = () => events().filter((e) => e.event === 'play').map((e) => e.sound)
  // Bina and Cem were there before the app, so they did not just join.
  assert(!sounds().includes('join') && !sounds().includes('leave'), sounds().join())
  assert(sounds().includes('message'), 'no sound for the messages')
  const { works } = events().find((e) => e.event === 'shortcut')
  assert(works, 'the shortcut is taken')
  const press = () =>
    powershell(`
      ${KEYBOARD}
      [void][W.U]::ShowWindow($w, 6); Start-Sleep -Milliseconds 500
      foreach ($k in 0x11, 0x12, 0x4D) { [W.K]::keybd_event($k, 0, 0, [UIntPtr]::Zero) }
      Start-Sleep -Milliseconds 100
      foreach ($k in 0x4D, 0x12, 0x11) { [W.K]::keybd_event($k, 0, 2, [UIntPtr]::Zero) }`)
  press()
  await until('the shortcut arrives', () => events().find((e) => e.event === 'mute-shortcut'))
  await sleep(1500)
  picture('shortcut')
  const muted = await bina.locator('.tile', { hasText: 'App' }).innerText()
  console.log('after Ctrl+Alt+M:', JSON.stringify(muted), JSON.stringify(events().filter((e) => e.event === 'mic-problem')))

  await cem.getByRole('button', { name: 'Leave' }).click()
  await until('a sound for leaving', () => sounds().includes('leave'))
  const again = await until('Windows answers', () => events().findLast((e) => e.event === 'sound'))
  console.log('sounds:', sounds().join(', '), '| played:', again.played, '(GitHub has no speaker)')
  ok('Ctrl+Alt+M arrives from another app, and there are sounds for messages and leaving')
}

/** The small meeting window above other apps, while the app is minimized. */
async function island(events, website, width, height) {
  let from = events().length
  const shows = (view, about = '') =>
    until(`the island shows ${view} ${about}`, () =>
      events().slice(from).find((e) => e.event === 'island' && e.view === view && e.about.includes(about)),
    )
  mouse(width / 2, height - 200)
  powershell('[void][W.U]::ShowWindow($w, 6)')
  const small = await shows('small')
  assert(small.shown && !small.hiddenFromVideo, JSON.stringify(small))
  await sleep(1500)
  picture('island')

  await website.getByLabel('Message', { exact: true }).fill('Are you still with us?')
  await website.keyboard.press('Enter')
  const news = await shows('news', 'Bina: Are you still with us?')
  const chat = events().slice(from).find((e) => e.event === 'chat')
  console.log(`island: the first one took ${small.took} ms, a message ${news.at - chat.at} ms`)
  await sleep(500)
  picture('island-news')

  from = events().length
  mouse(width / 2, 24)
  const open = await shows('open')
  await sleep(600)
  picture('island-open')
  const press = (id, hold) => {
    const button = open.buttons.find((b) => b.id === id)
    const scale = open.width / 372
    mouse((width - open.width) / 2 + button.x + button.width / 2, 6 * scale + button.y + button.height / 2, true, hold)
  }
  press('camera')
  await website.waitForFunction(() => {
    const tile = [...document.querySelectorAll('.tile')].find((t) => t.innerText.includes('App'))
    return tile && !tile.querySelector('video')
  })
  press('leave') // only asks
  await sleep(500)
  picture('island-leave')
  const [app, front] = powershell('"$([W.U]::IsIconic($w)) $([W.U]::GetForegroundWindow() -eq $island)"').split(' ')
  assert.deepEqual([app, front], ['True', 'False'], 'the app stays minimized, the island never gets the keyboard')

  from = events().length
  mouse(width / 2, height - 200)
  await shows('small')
  from = events().length
  mouse(width / 2, 24)
  await shows('open')
  await sleep(600)
  const pressed = Date.now()
  press('open', 1300) // the clock changes while the button is held
  const look = () =>
    powershell('"$([W.U]::IsIconic($w)) $([W.U]::GetForegroundWindow() -eq $w) $([W.U]::IsWindowVisible($island))"')
  let state = look()
  while (state !== 'False True False' && Date.now() - pressed < 10_000) state = look()
  const received = events().slice(from).find((e) => e.event === 'island-press' && e.button === 'open')
  console.log(`island: Open took ${Date.now() - pressed} ms in all, the click ${received ? `arrived after ${received.at - pressed} ms` : 'never arrived'}`)
  assert.equal(state, 'False True False', 'the app is back in front and the island is gone')
  // The videos are back.
  await website.getByRole('button', { name: 'Turn camera off' }).waitFor()
  picture('island-gone')

  // Not minimized, but behind a window that covers the whole screen. The videos go on there.
  from = events().length
  const cover = await chromium.launch({ headless: false })
  try {
    const page = await (await cover.newContext({ viewport: null })).newPage()
    await page.goto('data:text/html,<body style="background:%23cde"><h1>Another app')
    const session = await page.context().newCDPSession(page)
    const { windowId } = await session.send('Browser.getWindowForTarget')
    for (const windowState of ['minimized', 'normal', 'maximized']) {
      await session.send('Browser.setWindowBounds', { windowId, bounds: { windowState } })
      await sleep(400)
    }
    await shows('small')
    await sleep(3000)
    from = events().length
    await website.getByLabel('Message', { exact: true }).fill('And behind another app?')
    await website.keyboard.press('Enter')
    const covered = await shows('news', 'behind another app')
    const sent = events().slice(from).find((e) => e.event === 'chat')
    console.log(`island: behind another app, a message took ${covered.at - sent.at} ms`)
    await sleep(400)
    picture('island-covered')
    assert(covered.at - sent.at < 1000, 'the island is slow behind another app')
  } finally {
    await cover.close()
  }
  const all = events().filter((e) => e.event === 'island')
  console.log('island: ms to draw', all.map((e) => `${e.view} ${e.took}`).join(', '))
  // The first one waits for the videos to stop, up to a second here without a graphics card.
  assert(small.took < 3000 && all.slice(1).every((e) => e.took < 1000), 'the island is slow')
  assert(news.at - chat.at < 1000, 'news is slow')
  ok('the island shows the meeting while the app is minimized, and its buttons work')
}

test(async () => {
  await (fromStore ? installStoreVersion() : installAndUpdate())

  await startServers(livekit)
  const browser = await chromium.launch({
    args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'],
  })
  const link = await createMeeting()
  const [bina, cem] = await Promise.all(
    ['Bina', 'Cem'].map(async (name) => {
      const page = await (await browser.newContext({ viewport: { width: 1300, height: 900 } })).newPage()
      // A picture of its own instead of a screen, because this browser has no window.
      await page.addInitScript(() => {
        navigator.mediaDevices.getDisplayMedia = async () => {
          const canvas = Object.assign(document.createElement('canvas'), { width: 1600, height: 900 })
          const g = canvas.getContext('2d')
          setInterval(() => {
            g.fillStyle = '#fff'
            g.fillRect(0, 0, 1600, 900)
            g.fillStyle = '#123'
            g.font = '60px sans-serif'
            g.fillText(`Shared by the website ${new Date().toLocaleTimeString()}`, 200, 450)
          }, 100)
          return canvas.captureStream(10)
        }
      })
      await joinOnWebsite(page, link, name)
      return page
    }),
  )
  // From before the app joins.
  const write = async (page, text, ...files) => {
    if (!(await page.locator('.chat').isVisible())) await page.getByRole('button', { name: /^Chat/ }).click()
    if (files.length) await page.locator('.chat input[type=file]').setInputFiles(files)
    await page.getByLabel('Message', { exact: true }).fill(text)
    await page.keyboard.press('Enter')
  }
  await bina.screenshot({ path: 'early.png' })
  await write(bina, 'Before the app came', 'early.png')
  await cem.getByRole('button', { name: /^Chat, 2 new/ }).waitFor()
  await sleep(500)
  const { child, events } = await startApp(app, link, ['--camera'])
  try {
    if (fromStore) {
      // This machine did not get the app from the Store, so any answer will do.
      const answer = await until('the Store answers', () => events().find((e) => e.event === 'store-update'))
      console.log('store:', JSON.stringify(answer))
      ok('asks the Store for updates')
      const install = await until('the Store answers', () => events().find((e) => e.event === 'store-install'))
      console.log('store:', JSON.stringify(install))
      assert.equal(install.result, 'failed') // nothing to install, and no crash or error
      ok('asks the Store to install them')
    }
    const camera = await until('the camera starts or fails', () => events().find((e) => /^camera/.test(e.event)))
    assert(camera.on, JSON.stringify(camera))
    await bina.waitForFunction(() => {
      const tile = [...document.querySelectorAll('.tile')].find((t) => t.innerText.includes('App'))
      return tile?.querySelector('video')?.videoWidth > 0
    })
    ok('the website shows the app’s camera')
    await bina.getByRole('button', { name: 'Turn camera on' }).click()
    await sleep(3000)
    picture('camera')
    await bina.screenshot({ path: 'viewer-camera-website.png' })

    const early = await until('the earlier messages arrive', () => events().find((e) => e.event === 'history'))
    assert.equal(early.messages, 2)
    await until('the earlier picture arrives', () => events().find((e) => e.event === 'file' && e.name === 'early.png'))
    ok('someone who joins later gets the earlier messages and pictures')
    await bina.getByLabel('Message', { exact: true }).fill('Hello from the website')
    await bina.keyboard.press('Enter')
    await until('the message arrives', () => events().find((e) => e.event === 'chat')).catch(async (error) => {
      // Rarely it does not (January 2027). Is one message lost, or does nothing arrive any more?
      await write(bina, 'A second one')
      await write(cem, 'One from Cem')
      await sleep(3000)
      console.log('later:', JSON.stringify(events().filter((e) => e.event === 'chat')))
      throw error
    })
    let at = place()
    const [middle, buttons] = [(at.left + at.right) / 2, at.bottom - 56]
    click(middle + 186, buttons) // the chat button
    await sleep(1000)
    keys('Hi from the app{ENTER}')
    await bina.locator('.message', { hasText: 'Hi from the app' }).waitFor()
    picture('chat')
    ok('chat works both ways')
    await files(events, bina, write)
    await holdSpace(events)
    click(middle - 282, buttons) // the arrow next to the microphone
    await sleep(1000)
    picture('devices')
    keys('{ESC}')
    await sleep(500)

    await cem.getByRole('button', { name: 'Share screen' }).click()
    const watching = await until('the app shows the screen', () => events().find((e) => e.event === 'watching'))
    assert(Math.abs(watching.width / watching.height - 16 / 9) < 0.02)
    const point = async (x, y) => {
      const box = await bina.locator('.picture').boundingBox()
      await bina.mouse.move(box.x + box.width * x, box.y + box.height * y, { steps: 3 })
    }
    await point(0.3, 0.4)
    await until('Bina’s cursor is drawn', () =>
      events().find((e) => e.event === 'drawn' && Math.abs(e.x - 0.3) < 0.01 && Math.abs(e.y - 0.4) < 0.01),
    )
    keys('{F11}')
    await sleep(1500)
    const full = place()
    const screen = powershell('$b = [System.Windows.Forms.SystemInformation]::VirtualScreen; "$($b.Width) $($b.Height)"').split(' ').map(Number)
    assert.deepEqual([full.left, full.top, full.right, full.bottom], [0, 0, ...screen])
    // The picture is as large as fits, in the middle.
    const [w, h] = screen
    const [pw, ph] = w / h > 16 / 9 ? [(h * 16) / 9, h] : [w, (w * 9) / 16]
    click((w - pw) / 2 + pw * 0.6, (h - ph) / 2 + ph * 0.7)
    const cursor = bina.locator('.cursor', { hasText: 'App' })
    await cursor.waitFor()
    await sleep(300)
    const seen = await cursor.evaluate((e) => [parseFloat(e.style.left), parseFloat(e.style.top)])
    console.log('the app points at 60, 70 %, the website shows', seen.join(', '))
    assert(Math.abs(seen[0] - 60) < 0.5 && Math.abs(seen[1] - 70) < 0.5)
    await point(0.31, 0.41)
    await sleep(300)
    picture('full')
    keys('{ESC}')
    await sleep(1000)
    at = place()
    assert(at.right - at.left < w || at.bottom - at.top < h || screen[0] < 1100, 'the window is back')
    picture('watching')
    ok('watching, pointing and full screen')

    await island(events, bina, w, h)
    const problems = events().filter((e) => /problem|failed/.test(e.event))
    assert.deepEqual(problems, [])

    await shortcutAndSounds(events, bina, cem)
    await door(events, cem, link, w, h)
    await links(events)
  } catch (error) {
    console.log('app log:', JSON.stringify(events().slice(-15)))
    console.log('website:', await bina.locator('.chat').innerText({ timeout: 1000 }).catch(() => 'no chat'))
    picture('failed')
    throw error
  } finally {
    child.kill()
    await browser.close()
  }
})
