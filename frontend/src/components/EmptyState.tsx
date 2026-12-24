import type { ReactNode } from 'react'

/** A friendly empty page or card: one icon, one line, one action. The app's EmptyState. */
export default function EmptyState({
  icon,
  title,
  children,
  action,
  plain = false,
}: {
  /** A line icon from components/icons, never an emoji. */
  icon: ReactNode
  title: string
  children?: ReactNode
  /** A Link or button: the one thing to do next. */
  action?: ReactNode
  /** Inside a card that is already there: no card of its own. */
  plain?: boolean
}) {
  return (
    <div className={plain ? 'empty-state' : 'card empty-state'}>
      <span className="empty-icon" aria-hidden="true">
        {icon}
      </span>
      <h2>{title}</h2>
      {children && <p className="muted">{children}</p>}
      {action}
    </div>
  )
}
