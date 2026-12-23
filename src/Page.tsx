import type { ReactNode } from 'react'

/** The frame around every screen outside a call: logo, warm glow and centred content. */
export default function Page({ children }: { children: ReactNode }) {
  return (
    <div className="page">
      <header className="brand">
        <a href="/" aria-label="Raza home">
          <svg viewBox="0 0 32 32" aria-hidden>
            <path d="M7 4l19 11-8 2-4 8z" fill="currentColor" />
          </svg>
          Raza <span lang="ps" dir="rtl">راځه</span>
        </a>
      </header>
      <main>{children}</main>
    </div>
  )
}
