import type { ButtonHTMLAttributes } from 'react'

export function Icon({ path }: { path: string }) {
  return (
    <svg className="icon" viewBox="0 0 24 24" aria-hidden>
      <path d={path} fill="currentColor" />
    </svg>
  )
}

/** A round button with only an icon. The label shows on hover and is read by screen readers. */
export function IconButton(
  props: { icon: string; label: string } & ButtonHTMLAttributes<HTMLButtonElement>,
) {
  const { icon, label, className = '', ...rest } = props
  return (
    <button type="button" title={label} {...rest} aria-label={label} className={`round ${className}`}>
      <Icon path={icon} />
    </button>
  )
}
