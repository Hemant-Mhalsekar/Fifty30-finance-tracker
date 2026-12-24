import { useEffect, useRef } from 'react'
import type { GoalView } from '../api'
import { formatPaiseShort } from '../money'
import { CheckCircleIcon } from './icons'

const COLORS = ['var(--need)', 'var(--want)', 'var(--save)', 'var(--purple)', 'var(--amber)']

/** A goal was just reached: a short burst of confetti and a well done. Goes away on OK or Escape. */
export default function GoalCelebration({ goal, onClose }: { goal: GoalView; onClose: () => void }) {
  const button = useRef<HTMLButtonElement>(null)
  useEffect(() => {
    button.current?.focus()
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  return (
    <div className="celebrate" role="dialog" aria-modal="true" aria-labelledby="celebrate-title" onClick={onClose}>
      <div className="confetti" aria-hidden="true">
        {Array.from({ length: 28 }, (_, i) => (
          <span
            key={i}
            style={{
              left: `${(i * 37) % 100}%`,
              background: COLORS[i % COLORS.length],
              animationDelay: `${(i % 7) * 70}ms`,
              animationDuration: `${1300 + ((i * 53) % 700)}ms`,
              transform: `rotate(${(i * 47) % 360}deg)`,
            }}
          />
        ))}
      </div>
      <div className="card celebrate-card" onClick={(e) => e.stopPropagation()}>
        <span className="celebrate-icon" aria-hidden="true">
          <CheckCircleIcon size={36} />
        </span>
        <h2 id="celebrate-title">You reached {goal.name}!</h2>
        <p className="muted">
          <span className="num">{formatPaiseShort(goal.savedPaise)}</span> saved. Well done.
        </p>
        <button type="button" ref={button} onClick={onClose}>
          Nice!
        </button>
      </div>
    </div>
  )
}
