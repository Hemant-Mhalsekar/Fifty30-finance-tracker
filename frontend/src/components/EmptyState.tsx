import type { ReactNode } from 'react'

/** A friendly empty page or card: one picture, one line, one action. The app's EmptyState. */
export default function EmptyState({
  emoji,
  title,
  children,
  action,
  plain = false,
}: {
  emoji: string
  title: string
  children?: ReactNode
  /** A Link or button: the one thing to do next. */
  action?: ReactNode
  /** Inside a card that is already there: no card of its own. */
  plain?: boolean
}) {
  return (
    <div className={plain ? 'empty-state' : 'card empty-state'}>
      <span className="empty-emoji" aria-hidden="true">
        {emoji}
      </span>
      <h2>{title}</h2>
      {children && <p className="muted">{children}</p>}
      {action}
    </div>
  )
}
