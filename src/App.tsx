import { lazy, Suspense } from 'react'
import Home from './Home.tsx'
import Page from './Page.tsx'
import { takePass } from './passes.ts'

const Meeting = lazy(() => import('./Meeting.tsx'))

const meeting = window.location.pathname.match(/^\/m\/([^/]+)\/?$/)?.[1]
if (meeting) takePass(meeting)

export default function App() {
  if (!meeting) return <Home />
  return (
    <Suspense fallback={<Page>Loading…</Page>}>
      <Meeting id={meeting} />
    </Suspense>
  )
}
