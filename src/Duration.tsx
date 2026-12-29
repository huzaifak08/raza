import { useEffect, useState } from 'react'

/** How long the meeting has been going on. */
export default function Duration({ since }: { since: number }) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1000)
    return () => clearInterval(timer)
  }, [])

  const seconds = Math.max(0, Math.floor((now - since) / 1000))
  const two = (n: number) => String(n).padStart(2, '0')
  const [h, m, s] = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
  return (
    <div className="duration" role="timer" aria-label="Meeting duration" title="Meeting duration">
      {h ? `${h}:${two(m)}:${two(s)}` : `${two(m)}:${two(s)}`}
    </div>
  )
}
