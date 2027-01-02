// Joins again and again, and checks that messages still reach the app a few seconds later.
// node app/e2e/stress.cjs raza.exe livekit-server.exe [minutes]
const fs = require('node:fs')
const { chromium } = require('playwright')
const { sleep, until, startServers, test, createMeeting, joinOnWebsite, startApp } = require('./setup.cjs')

const [app, livekit, minutes = 8] = process.argv.slice(2)

test(async () => {
  await startServers(livekit)
  const browser = await chromium.launch({
    args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'],
  })
  let runs = 0
  let lost = 0
  for (const end = Date.now() + minutes * 60_000; Date.now() < end; runs++) {
    const link = await createMeeting()
    const context = await browser.newContext({ viewport: { width: 1300, height: 900 } })
    const [bina, cem] = await Promise.all(
      ['Bina', 'Cem'].map(async (name) => {
        const page = await context.newPage()
        await joinOnWebsite(page, link, name)
        return page
      }),
    )
    const write = async (page, text, ...files) => {
      if (!(await page.locator('.chat').isVisible())) await page.getByRole('button', { name: /^Chat/ }).click()
      if (files.length) await page.locator('.chat input[type=file]').setInputFiles(files)
      await page.getByLabel('Message', { exact: true }).fill(text)
      await page.keyboard.press('Enter')
    }
    await bina.screenshot({ path: 'early.png' })
    await write(bina, 'Before the app came', 'early.png')
    await cem.getByRole('button', { name: /^Chat, 2 new/ }).waitFor()
    const { child, events, shared } = await startApp(app, link, ['--camera'])
    const has = (event) => () => events().find((e) => e.event === event)
    const file = await until('the picture', has('file'), 15_000).catch(() => undefined)
    await bina.getByRole('button', { name: 'Turn camera on' }).click()
    await sleep(1000 * (runs % 4))
    await write(bina, 'Hello')
    const came = await until('the message', has('chat'), 8000).catch(() => undefined)
    if (!file || !came) {
      lost++
      await write(cem, 'And from Cem')
      await sleep(4000)
      console.log(`LOST in run ${runs}:`, events().map((e) => `${e.at - shared.at} ${e.event} ${e.text ?? e.name ?? e.error ?? ''}`).join(' | '))
    }
    child.kill()
    await context.close()
  }
  console.log(`RESULT ${lost} of ${runs} lost`)
  fs.rmSync('early.png', { force: true })
})
