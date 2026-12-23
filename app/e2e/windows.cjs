// A real call on Windows between the app and the Raza website, against a local LiveKit server.
// Usage: node app/e2e/windows.cjs <raza.exe> <livekit-server.exe>, from the repository root, with
// `dist` built and Playwright installed. Writes config.php, so it refuses to run if there is one.
const { spawn, execFileSync } = require('node:child_process')
const assert = require('node:assert')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { chromium } = require('playwright')

const [, , app, livekit] = process.argv
const WEB = 'http://localhost:8088'
const PASSWORD = 'only for this test'
const SECRET = 'x'.repeat(40)
const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'raza-'))
const started = []
const start = (file, args) => {
  const child = spawn(file, args, { stdio: ['ignore', 'inherit', 'inherit'] })
  started.push(child)
  return child
}
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const until = async (what, check, ms = 30_000) => {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) {
    const result = await check()
    if (result) return result
  }
  throw new Error(`Timed out: ${what}`)
}
const ok = (text) => console.log(`ok   ${text}`)
const cpuSeconds = (pid) =>
  Number(execFileSync('powershell', ['-NoProfile', '-c', `(Get-Process -Id ${pid}).CPU`]).toString())

async function run(browser, inVideo) {
  console.log(inVideo ? '\n== Cursors allowed in the video' : '\n== Cursors hidden from the video')
  const { meeting } = await fetch(`${WEB}/api/create.php`, {
    method: 'POST',
    body: JSON.stringify({ password: PASSWORD }),
  }).then((r) => r.json())
  const link = `${WEB}/m/${meeting}`

  const viewer = await (await browser.newContext({ viewport: { width: 1300, height: 900 } })).newPage()
  await viewer.goto(link)
  await viewer.getByLabel('Your name').fill('Bina')
  await viewer.getByRole('button', { name: 'Join meeting' }).click()
  await viewer.getByRole('button', { name: 'Leave' }).waitFor()

  const logFile = path.join(folder, `app-${inVideo}.log`)
  const args = [`--link=${link}`, '--name=App', '--share', `--log=${logFile}`]
  if (inVideo) args.push('--cursors-in-video')
  const process = start(app, args)
  const events = () =>
    fs.existsSync(logFile)
      ? fs.readFileSync(logFile, 'utf8').trim().split('\n').filter(Boolean).map((l) => JSON.parse(l))
      : []
  try {
    const shared = await until('the app shares', () => {
      const failed = events().find((e) => /failed/.test(e.event))
      if (failed) throw new Error(JSON.stringify(failed))
      return events().find((e) => e.event === 'sharing')
    })
    console.log(JSON.stringify(shared))
    await viewer.waitForFunction(() => document.querySelector('.picture video')?.videoWidth > 0)
    await sleep(4000)
    const size = await viewer.evaluate(() => {
      const v = document.querySelector('.picture video')
      return [v.videoWidth, v.videoHeight]
    })
    ok(`the website shows the app's screen (${size.join('x')})`)
    assert.equal(shared.hiddenFromVideo, !inVideo)

    // Pixels near a place in the video that have the cursor's colour now but did not when `before`
    // was taken, and where the first ones are.
    const look = (at, colour, before) =>
      viewer.evaluate(
        ([[x, y], colour, before]) => {
          const want = [16, 8, 0].map((shift) => (colour >> shift) & 255)
          const video = document.querySelector('.picture video')
          const canvas = document.createElement('canvas')
          const W = (canvas.width = video.videoWidth)
          const H = (canvas.height = video.videoHeight)
          const context = canvas.getContext('2d')
          context.drawImage(video, 0, 0)
          let [count, left, top] = [0, W, H]
          const matching = []
          for (let py = Math.max(0, Math.round(y * H) - 10); py < Math.min(H, y * H + 45); py++) {
            for (let px = Math.max(0, Math.round(x * W) - 10); px < Math.min(W, x * W + 70); px++) {
              const d = context.getImageData(px, py, 1, 1).data
              if (want.some((c, i) => Math.abs(c - d[i]) > 45)) continue
              matching.push(`${px},${py}`)
              if (before?.includes(matching.at(-1))) continue
              count++
              left = Math.min(left, px)
              top = Math.min(top, py)
            }
          }
          return { count, dx: left - x * W, dy: top - y * H, matching }
        },
        [at, colour, before],
      )
    const point = async (x, y, steps = 5) => {
      const box = await viewer.locator('.picture').boundingBox()
      await viewer.mouse.move(box.x + box.width * x, box.y + box.height * y, { steps })
    }

    for (const at of [[0.7, 0.3], [0.2, 0.8], [0.95, 0.5]]) {
      const colour = await until('the cursor has a colour', () =>
        events().findLast((e) => e.event === 'person' && e.name === 'Bina')?.colour,
      )
      const empty = await look(at, colour)
      const before = events().length
      await point(...at)
      await viewer.mouse.down()
      await viewer.mouse.up()
      const probe = await until('the cursor is drawn', () =>
        events().slice(before).find((e) => e.event === 'probe'),
      )
      const off = [probe.x - at[0] * probe.screenWidth, probe.y - at[1] * probe.screenHeight]
      console.log(at.join(), JSON.stringify(probe), 'off by px', off.map((n) => n.toFixed(1)).join())
      assert(probe.visible && probe.clicksPassThrough)
      assert.equal(probe.hiddenFromVideo, !inVideo)
      assert(off.every((n) => Math.abs(n) <= 2))
      await sleep(1800)
      await point(...at) // keep it from fading
      await sleep(700)
      const { matching, ...seen } = await look(at, colour, empty.matching)
      const drawn = await viewer.locator('.cursor').count()
      console.log('in the video', JSON.stringify(seen), '| same colour before', empty.count, '| in all', matching.length, '| colour', colour.toString(16), '| drawn by the website', drawn)
      if (inVideo) assert(seen.count > 40 && Math.abs(seen.dx) < 6 && Math.abs(seen.dy) < 6)
      else assert(seen.count < 15)
      if (inVideo) assert.equal(drawn, 0) // it is in the video already
    }
    const picture = await viewer.screenshot({ type: 'jpeg', quality: 40 })
    console.log(`picture: ${picture.toString('base64')}`)
    ok('cursor in the right place, clicks pass through, viewers see it once')
    await viewer.screenshot({ path: `viewer-${inVideo ? 'in' : 'hidden'}.png` })

    if (!inVideo) {
      // How long from a mouse movement on the website until the app has it.
      const delays = []
      for (let i = 0; i < 30; i++) {
        const x = 0.3 + i * 0.01
        const before = events().length
        const at = Date.now()
        await point(x, 0.5, 1)
        const got = await until('a movement arrives', () => events()[before], 3000)
        delays.push(got.at - at)
      }
      delays.sort((a, b) => a - b)
      ok(`movement reaches the app in ${delays[15]} ms (slowest ${delays.at(-1)} ms), same computer`)

      const measure = async (moving) => {
        const [cpu, at] = [cpuSeconds(process.pid), Date.now()]
        while (Date.now() - at < 8000) {
          if (moving) await point(0.2 + Math.random() * 0.6, 0.5, 3)
          else await sleep(200)
        }
        return ((cpuSeconds(process.pid) - cpu) / ((Date.now() - at) / 1000)) * 100
      }
      const [still, moving] = [await measure(false), await measure(true)]
      console.log(`processor use of the app, % of one core: ${still.toFixed(0)} still, ${moving.toFixed(0)} while a cursor moves (${os.cpus().length} cores)`)

      // A real mouse click on "Stop sharing", through Bina's cursor.
      const button = await viewer.evaluate(() => {
        const video = document.querySelector('.picture video')
        const canvas = document.createElement('canvas')
        const W = (canvas.width = video.videoWidth)
        const H = (canvas.height = video.videoHeight)
        const context = canvas.getContext('2d')
        context.drawImage(video, 0, 0)
        const { data } = context.getImageData(0, 0, W, H)
        for (let y = 0; y < H; y++) {
          const orange = []
          for (let x = 0; x < W; x++) {
            const [r, g, b] = data.slice((y * W + x) * 4)
            if (r > 200 && g > 60 && g < 130 && b < 60) orange.push(x)
          }
          if (orange.length > 250) return { x: orange[orange.length >> 1] / W, y: (y + 12) / H }
        }
      })
      assert(button, 'the button is in the video')
      const from = events().length
      await point(button.x, button.y)
      await viewer.mouse.down()
      await viewer.mouse.up()
      const above = await until('the cursor is on the button', () =>
        events().slice(from).find((e) => e.event === 'probe'),
      )
      assert(above.visible)
      const at = `${above.x + 5}, ${above.y + 8}` // inside the arrow
      execFileSync('powershell', ['-NoProfile', '-c', `
        Add-Type -Name U -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, System.UIntPtr e);'
        [W.U]::SetCursorPos(${at}); Start-Sleep -Milliseconds 200
        [W.U]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [W.U]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)`])
      await until('the app stops sharing', () => events().find((e) => e.event === 'stopped'))
      await viewer.locator('.picture video').waitFor({ state: 'detached' })
      ok('a real click goes through the cursor and stops sharing, also for viewers')
    }
  } catch (error) {
    console.log('app log:', JSON.stringify(events().slice(-15)))
    await viewer.screenshot({ path: 'viewer-failed.png' })
    const small = await viewer.screenshot({ type: 'jpeg', quality: 40 })
    console.log(`picture: ${small.toString('base64')}`)
    throw error
  } finally {
    process.kill()
    await viewer.context().close()
  }
}

async function main() {
  assert(!fs.existsSync('config.php'), 'config.php exists already')
  const hash = execFileSync('php', ['-r', 'echo password_hash($argv[1], PASSWORD_DEFAULT);', PASSWORD])
  fs.writeFileSync(
    'config.php',
    `<?php return ['livekit_url' => 'ws://127.0.0.1:7880', 'livekit_api_key' => 'devkey', 'livekit_api_secret' => '${SECRET}', 'team_password_hash' => '${hash}', 'mail_from' => ''];`,
  )
  const router = path.join(folder, 'router.php')
  fs.writeFileSync(
    router,
    `<?php if (is_file($_SERVER['DOCUMENT_ROOT'] . parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH))) return false; readfile($_SERVER['DOCUMENT_ROOT'] . '/index.html');`,
  )
  const settings = path.join(folder, 'livekit.yaml')
  fs.writeFileSync(
    settings,
    `port: 7880\nbind_addresses: ["127.0.0.1"]\nlogging: { level: warn }\nrtc: { tcp_port: 7881, port_range_start: 50000, port_range_end: 50100, use_external_ip: false, node_ip: 127.0.0.1, enable_loopback_candidate: true }\nkeys: { devkey: ${SECRET} }\n`,
  )
  start(livekit, ['--config', settings])
  start('php', ['-S', 'localhost:8088', '-t', 'dist', router])
  await until('the servers start', async () =>
    (await Promise.all([fetch(`${WEB}/api/health.php`), fetch('http://127.0.0.1:7880')]).catch(() => 0)),
  )
  const browser = await chromium.launch({
    args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'],
  })
  try {
    await run(browser, true)
    await run(browser, false)
  } finally {
    await browser.close()
  }
}

main()
  .catch((error) => {
    console.log('FAIL', error)
    process.exitCode = 1
  })
  .finally(() => {
    for (const child of started) child.kill()
    fs.rmSync('config.php', { force: true })
  })
