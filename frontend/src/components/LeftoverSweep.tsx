import { useEffect, useState } from 'react'
import { addToGoal, getHistory, type GoalView } from '../api'
import { todayIst } from '../dates'
import { setPrefs, usePrefs } from '../devicePrefs'
import { isOpen, leftover, planOrder, type Leftover } from '../goalPlanning'
import { formatPaiseShort } from '../money'

/** "₹2,000 was left in Wants last cycle. Put it in Laptop?" Early in a new cycle, once per cycle. */
export default function LeftoverSweep({ goals, onDone }: { goals: GoalView[]; onDone: (message: string) => void }) {
  const { sweptCycles } = usePrefs()
  const [left, setLeft] = useState<Leftover | null>(null)
  const open = goals.filter(isOpen).sort(planOrder)
  const [goalId, setGoalId] = useState<string>('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    getHistory()
      .then((h) => !cancelled && setLeft(leftover(h, todayIst())))
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  if (!left || open.length === 0 || sweptCycles.includes(left.periodStart)) return null
  const chosen = open.find((g) => g.id === goalId) ?? open[0]
  const amount = Math.min(left.wantsLeftPaise, chosen.remainingPaise)
  const dismiss = () => setPrefs({ sweptCycles: [...sweptCycles.slice(-11), left.periodStart] })

  return (
    <section className="card leftover" aria-labelledby="leftover-title">
      <div>
        <h2 id="leftover-title">{formatPaiseShort(left.wantsLeftPaise)} was left in Wants last cycle</h2>
        <p className="muted">Move it into a goal before it gets spent.</p>
      </div>
      <div className="leftover-actions">
        <select aria-label="Goal" value={chosen.id} onChange={(e) => setGoalId(e.target.value)}>
          {open.map((g) => (
            <option key={g.id} value={g.id}>
              {g.name}
            </option>
          ))}
        </select>
        <button
          type="button"
          disabled={busy || amount <= 0}
          onClick={async () => {
            setBusy(true)
            setError(null)
            try {
              await addToGoal(chosen.id, amount)
              dismiss()
              onDone(`${formatPaiseShort(amount)} moved into ${chosen.name}.`)
            } catch (e) {
              setError(e instanceof Error ? e.message : 'Something went wrong')
            } finally {
              setBusy(false)
            }
          }}
        >
          Put {formatPaiseShort(amount)} in {chosen.name}
        </button>
        <button type="button" className="secondary" onClick={dismiss}>
          Not now
        </button>
      </div>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </section>
  )
}
