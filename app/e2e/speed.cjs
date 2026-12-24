// How smooth and how late the shared screen is for viewers: a scrolling page that contains the time is
// shared by the app, and read back from the video on the website. Chrome sharing on the
// website is measured too, and the app once more on a single processor core.
// Usage: node app/e2e/speed.cjs <raza.exe> <livekit-server.exe>
const os = require('node:os')
const assert = require('node:assert')
const { execFileSync } = require('node:child_process')
const { chromium } = require('playwright')
const { sleep, startServers, test, createMeeting, joinOnWebsite, startApp } = require('./setup.cjs')

const [, , app, livekit] = process.argv
const BITS = 20
const media = ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream']

// The time as black and white blocks at the top, moving text below.
const MOVING = `<body style="margin:0;overflow:hidden;background:#fff;font:15px Segoe UI"><canvas id=c height=48 style="display:block;position:relative;z-index:1"></canvas><div id=t style="will-change:transform;columns:3"></div><script>
t.textContent = Array.from({ length: 6000 }, (_, i) => 'word' + (i * 7919) % 9973).join(' ')
const g = c.getContext('2d')
;(function draw() {
  if (c.width !== innerWidth) c.width = innerWidth
  const now = Date.now(), w = innerWidth / ${BITS}
  for (let i = 0; i < ${BITS}; i++) { g.fillStyle = (now >> i) & 1 ? '#fff' : '#000'; g.fillRect(i * w, 0, w + 1, 48) }
  if (!window.still) t.style.transform = 'translateY(' + (-(now / 4) % 600) + 'px)'
  window.drawn = (window.drawn || 0) + 1
  requestAnimationFrame(draw)
})()</script>`

const watch = (viewer, ms, height) =>
  viewer.evaluate(
    ([ms, BITS, height]) =>
      new Promise((resolve) => {
        const video = document.querySelector('.picture video')
        const canvas = document.createElement('canvas')
        const context = canvas.getContext('2d', { willReadFrequently: true })
        const frames = []
        const end = performance.now() + ms
        const onFrame = () => {
          const now = Date.now()
          canvas.width = video.videoWidth
          canvas.height = 1
          context.drawImage(video, 0, Math.round((24 / height) * video.videoHeight), video.videoWidth, 1, 0, 0, video.videoWidth, 1)
          let sent = 0
          for (let i = 0; i < BITS; i++) {
            const x = Math.floor(((i + 0.5) * video.videoWidth) / BITS)
            if (context.getImageData(x, 0, 1, 1).data[0] > 127) sent |= 1 << i
          }
          const late = ((now & ((1 << BITS) - 1)) - sent + (1 << BITS)) % (1 << BITS)
          frames.push({ now, sent, late })
          if (performance.now() < end) video.requestVideoFrameCallback(onFrame)
        }
        video.requestVideoFrameCallback(onFrame)
        setTimeout(() => {
          const real = frames.filter((f, i) => f.late < 20000 && f.sent !== frames[i - 1]?.sent)
          const late = real.map((f) => f.late).sort((a, b) => a - b)
          const gaps = real.slice(1).map((f, i) => f.now - real[i].now).sort((a, b) => a - b)
          resolve({
            size: `${video.videoWidth}x${video.videoHeight}`,
            fps: +(real.length / (ms / 1000)).toFixed(1),
            late: late[late.length >> 1],
            late95: late[Math.floor(late.length * 0.95)],
            longestStop: gaps.at(-1),
            unreadable: frames.filter((f) => f.late >= 20000).length,
          })
        }, ms + 200)
      }),
    [ms, BITS, height],
  )

test(async () => {
  await startServers(livekit)
  const browser = await chromium.launch({ args: media })
  const screen = await chromium.launch({
    headless: false,
    args: ['--auto-select-desktop-capture-source=Entire screen', '--start-fullscreen', '--disable-backgrounding-occluded-windows', '--disable-renderer-backgrounding'],
  })
  const moving = await (await screen.newContext({ viewport: null })).newPage()
  await moving.goto(`data:text/html;charset=utf-8,${encodeURIComponent(MOVING)}`)

  // Several times, because a share can start badly now and then.
  for (const who of ['app 1', 'app 2', 'app 3', 'app 4', 'app 5', 'app 6', 'app 7', 'app 8']) {
    const link = await createMeeting()
    const viewer = await (await browser.newContext({ viewport: { width: 1920, height: 1200 } })).newPage()
    await joinOnWebsite(viewer, link, 'Bina')
    // From Chrome, a small window gets the half-size copy, like a viewer on slow internet.
    const small = await (await browser.newContext({ viewport: { width: 640, height: 480 } })).newPage()
    await joinOnWebsite(small, link, 'Small')
    let sharer, pid
    try {
      if (who === 'chrome') {
        const page = await (await screen.newContext({ viewport: null })).newPage()
        await joinOnWebsite(page, link, 'Chrome')
        await page.getByRole('button', { name: 'Share screen' }).click()
        sharer = { stop: () => page.context().close() }
      } else {
        const started = await startApp(app, link)
        pid = started.child.pid
        if (who.includes('one core')) {
          const cores = os.cpus().length
          const others = who.includes('own') ? 2 ** cores - 2 : 2 ** cores - 1
          execFileSync('powershell', ['-NoProfile', '-c', `Get-Process chrome*,headless*,livekit*,php,node -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessorAffinity = ${others} }; (Get-Process -Id ${started.child.pid}).ProcessorAffinity = 1`])
        }
        sharer = {
          stop: () => {
            for (const e of started.events().filter((e) => /stats|measure/.test(e.event))) console.log(`\nstats ${who} ${JSON.stringify(e)}`)
            const sent = started.events().filter((e) => 'bitrate' in e)
            console.log(`\nspeed ${who} sent up to`, sent.map((e) => `${e.bitrate / 1e6} Mbps ${e.done ?? ''}`).join(', '))
            started.child.kill()
          },
        }
      }
      await viewer.waitForFunction(() => document.querySelector('.picture video')?.videoWidth > 0)
      // In front of the app and of the sharing Chrome window.
      const session = await moving.context().newCDPSession(moving)
      const { windowId } = await session.send('Browser.getWindowForTarget')
      for (const windowState of ['normal', 'minimized', 'normal', 'fullscreen']) {
        await session.send('Browser.setWindowBounds', { windowId, bounds: { windowState } })
        await sleep(300)
      }
      await sleep(6000)
      const height = await moving.evaluate(() => innerHeight)
      const used = () => Number(execFileSync('powershell', ['-NoProfile', '-c', `(Get-Process -Id ${pid}).CPU`]).toString())
      const [cpu, at] = [used(), Date.now()]
      const drawn = await moving.evaluate(() => window.drawn)
      const [result, smallResult] = await Promise.all([watch(viewer, 9000, height), watch(small, 9000, height)])
      console.log(`\nspeed ${who} page drew`, (((await moving.evaluate(() => window.drawn)) - drawn) / (Date.now() - at)) * 1000, 'per second')
      console.log(`\nspeed ${who} cpu ${(((used() - cpu) / (Date.now() - at)) * 1e5).toFixed(0)} % of ${os.cpus().length} cores`)
      console.log(`\nspeed ${who}, small window ${JSON.stringify(smallResult)}`)
      // Once nothing moves, how long until the picture has its full size again.
      await moving.evaluate(() => (window.still = true))
      const from = Date.now()
      const full = await viewer
        .waitForFunction((h) => document.querySelector('.picture video').videoHeight >= h, height, { timeout: 12_000 })
        .then(() => Date.now() - from, () => 'never')
      await moving.evaluate(() => (window.still = false))
      Object.assign(result, { screen: height, fullSizeAfter: full })
      console.log(`\nspeed ${who.padEnd(16)} ${JSON.stringify(result)}`)
      assert(result.fps >= 8 && result.late95 < 600, `${who}: too slow`)
      assert.equal(result.size.split('x')[1], String(height))
      if (who === 'chrome') assert(smallResult.fps >= 1 && smallResult.size !== result.size, 'no working small copy')
      {
        const picture = await viewer.screenshot({ type: 'jpeg', quality: 25, clip: { x: 0, y: 0, width: 1000, height: 640 } })
        console.log(`picture: ${picture.toString('base64')}`)
      }
    } catch (error) {
      console.log(`speed ${who} failed`, error.message.slice(0, 400))
      process.exitCode = 1
    } finally {
      await sharer?.stop()
      await viewer.context().close()
      await small.context().close()
    }
  }
  await browser.close()
  await screen.close()
})
