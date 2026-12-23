import { lazy, Suspense } from 'react'
import Home from './Home.tsx'
import Page from './Page.tsx'

const Meeting = lazy(() => import('./Meeting.tsx'))

export default function App() {
  const meeting = window.location.pathname.match(/^\/m\/([^/]+)\/?$/)?.[1]
  if (!meeting) return <Home />
  return (
    <Suspense fallback={<Page>Loading…</Page>}>
      <Meeting id={meeting} />
    </Suspense>
  )
}
