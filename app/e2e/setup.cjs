// What the tests on Windows share: a local LiveKit server and the built website. Writes config.php, so
// it refuses to run if there is one.
const { spawn, execFileSync } = require('node:child_process')
const assert = require('node:assert')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')

const WEB = 'http://localhost:8088'
const PASSWORD = 'only for this test'
const SECRET = 'x'.repeat(40)
// Not in AppData if possible: Windows keeps what the Store version writes there apart.
const folder = fs.mkdtempSync(path.join(process.env.RUNNER_TEMP ?? os.tmpdir(), 'raza-'))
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

async function startServers(livekit) {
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
}

/** Runs a test and cleans up after it. */
const test = (run) =>
  run()
    .catch((error) => {
      console.log('FAIL', error)
      process.exitCode = 1
    })
    .finally(() => {
      for (const child of started) child.kill()
      fs.rmSync('config.php', { force: true })
      process.exit() // even if a browser is still open after a failure
    })

/** Makes a meeting and returns its link. */
const createMeeting = async () => {
  const response = await fetch(`${WEB}/api/create.php`, {
    method: 'POST',
    body: JSON.stringify({ password: PASSWORD }),
  })
  const { meeting, pass } = await response.json()
  return `${WEB}/m/${meeting}#${pass}` // as in an email invite, so nobody has to be let in
}

/** Joins a meeting on the website. */
const joinOnWebsite = async (page, link, name) => {
  const messages = []
  page.on('console', (message) => messages.push(message.text()))
  await page.goto(link)
  // The website offers its Chrome extension first.
  await page.getByRole('button', { name: 'Not now' }).click()
  await page.getByLabel('Your name').fill(name)
  // GitHub's machines sometimes fail to connect a browser to the local server. Try again once, as a
  // person would, and say so.
  for (const last of [false, true]) {
    await page.getByRole('button', { name: 'Join meeting' }).click()
    try {
      await page.getByRole('button', { name: 'Leave' }).waitFor()
      return
    } catch (error) {
      console.log(`${name} did not get in:`, await page.locator('body').innerText(), messages)
      if (last) throw error
    }
  }
}

/** Starts the app in a meeting, by default sharing its screen. `events()` is what it wrote to its log so far. */
const startApp = async (app, link, args = ['--share']) => {
  const logFile = path.join(folder, `app-${Date.now()}.log`)
  const child = start(app, [`--link=${link}`, '--name=App', `--log=${logFile}`, ...args])
  const events = () =>
    fs.existsSync(logFile)
      ? fs.readFileSync(logFile, 'utf8').trim().split('\n').filter(Boolean).map((l) => JSON.parse(l))
      : []
  const wanted = args.includes('--share') ? 'sharing' : 'joined'
  const shared = await until(`the app is ${wanted}`, () => {
    const failed = events().find((e) => /failed/.test(e.event))
    if (failed) throw new Error(JSON.stringify(failed))
    return events().find((e) => e.event === wanted)
  })
  return { child, events, shared }
}

module.exports = { WEB, sleep, until, startServers, test, createMeeting, joinOnWebsite, startApp }
