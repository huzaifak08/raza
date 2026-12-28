// Sends raza-cursors.zip to the Chrome Web Store for review (.github/workflows/chrome-store.yml).
// With --check it only shows how far each version is. store/LISTING.md says how to get the secrets.
// Everyone can read the workflow's log, so this prints neither the secrets nor whole answers.
import { createSign } from 'node:crypto'
import { readFileSync } from 'node:fs'

const ITEM = 'iafbhjebeaoohdefmlcconhoidiefjmn'
const API = process.env.CHROME_API ?? 'https://chromewebstore.googleapis.com'
const TOKENS = process.env.CHROME_TOKENS ?? 'https://oauth2.googleapis.com/token'
const SCOPE = 'https://www.googleapis.com/auth/chromewebstore'
const root = new URL('..', import.meta.url)

const publisher = process.env.CHROME_PUBLISHER_ID.trim()
const name = `publishers/${publisher}/items/${ITEM}`

try {
  await run()
} catch (error) {
  console.log(`::error::${error.message}`)
  process.exitCode = 1
}

async function run() {
  const token = await signIn()
  const status = await call(token, 'GET', `v2/${name}:fetchStatus`)
  const published = describe('Published', status.publishedItemRevisionStatus)
  const submitted = describe('Submitted', status.submittedItemRevisionStatus)
  if (status.takenDown || status.warned) {
    console.log('::warning::Google has a complaint about the extension. See the developer dashboard.')
  }
  const { version } = JSON.parse(readFileSync(new URL('extension/manifest.json', root), 'utf8'))
  console.log(`In the repository: ${version}`)
  if (process.argv.includes('--check')) return

  if (published && !isNewer(version, published.version)) {
    return console.log('Nothing to send: the store has this version already.')
  }
  if (submitted?.state === 'PENDING_REVIEW' || submitted?.state === 'STAGED') {
    if (!isNewer(version, submitted.version)) {
      return console.log('Nothing to send: this version was submitted already.')
    }
    throw new Error(
      `Version ${submitted.version} is still in review. Start this workflow again once that is published.`,
    )
  }

  const zip = readFileSync(new URL('raza-cursors.zip', root))
  let { uploadState } = await call(token, 'POST', `upload/v2/${name}:upload`, zip, 'application/zip')
  for (let i = 0; uploadState === 'IN_PROGRESS' && i < 30; i++) {
    await new Promise((resolve) => setTimeout(resolve, 5000))
    uploadState = (await call(token, 'GET', `v2/${name}:fetchStatus`)).lastAsyncUploadState
  }
  if (uploadState !== 'SUCCEEDED') throw new Error(`The upload ended as ${uploadState}.`)
  console.log(`Uploaded ${version}.`)

  const { state, warningInfo } = await call(token, 'POST', `v2/${name}:publish`, '{}')
  for (const { reason } of warningInfo?.warnings ?? []) console.log(`::warning::${reason}`)
  if (state !== 'PENDING_REVIEW' && state !== 'PUBLISHED') {
    throw new Error(`Submitting it ended as ${state}.`)
  }
  console.log(`Submitted ${version}: ${state}.`)
}

function describe(label, revision) {
  const version = revision?.distributionChannels?.[0]?.crxVersion
  console.log(`${label}: ${revision ? `${version ?? 'unknown version'}, ${revision.state}` : 'nothing'}`)
  return revision && { version: version ?? '0', state: revision.state }
}

function isNewer(a, b) {
  const [left, right] = [a, b].map((version) => version.split('.').map(Number))
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const difference = (left[i] ?? 0) - (right[i] ?? 0)
    if (difference) return difference > 0
  }
  return false
}

async function signIn() {
  let account
  try {
    account = JSON.parse(process.env.CHROME_SERVICE_ACCOUNT)
  } catch {
    // The parser's own message would quote a part of the secret.
  }
  if (!account?.client_email || !account.private_key) {
    throw new Error('CHROME_SERVICE_ACCOUNT must hold everything that is in the JSON file.')
  }
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url')
  const now = Math.floor(Date.now() / 1000)
  const claims = {
    iss: account.client_email,
    scope: SCOPE,
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }
  const unsigned = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode(claims)}`
  const signature = createSign('RSA-SHA256').update(unsigned).sign(account.private_key, 'base64url')
  const answer = await fetch(TOKENS, {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${signature}`,
    }),
  })
  const { access_token: token, error } = await answer.json().catch(() => ({}))
  if (!token) throw new Error(`Google refused the sign-in (${answer.status} ${error ?? ''}).`)
  console.log(`::add-mask::${token}`)
  console.log('Signed in.')
  return token
}

async function call(token, method, path, body, type = 'application/json') {
  const answer = await fetch(`${API}/${path}`, {
    method,
    headers: { Authorization: `Bearer ${token}`, ...(body && { 'Content-Type': type }) },
    body,
  })
  const result = await answer.json().catch(() => ({}))
  if (answer.ok) return result
  const step = path.split(':').at(-1)
  const { status = '', message = '' } = result.error ?? {}
  throw new Error(`${step} failed: ${answer.status} ${status} ${message.replaceAll(publisher, '…')}`)
}
