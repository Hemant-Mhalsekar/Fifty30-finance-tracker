import { useEffect, useState } from 'react'
import { getLastCycleSummary, type CycleSummary } from '../api'
import { formatRange } from '../dates'
import { maskAmounts } from '../money'
import { SparkIcon } from './icons'

/**
 * The last finished cycle in 2–3 plain lines. Fifty30 works out every number; with AI on, the AI
 * only words them. Shows nothing until a finished cycle has expenses, or if loading fails.
 */
export default function CycleSummaryCard() {
  const [summary, setSummary] = useState<CycleSummary | null>(null)

  useEffect(() => {
    let cancelled = false
    getLastCycleSummary()
      .then((s) => {
        if (!cancelled) setSummary(s)
      })
      // A summary is a bonus: the page works without it.
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  if (!summary?.cycle || summary.lines.length === 0) return null
  return (
    <section className="card cycle-summary" aria-labelledby="cycle-summary-title">
      <h2 id="cycle-summary-title">
        <SparkIcon /> Your last cycle
      </h2>
      <p className="muted">{formatRange(summary.cycle.periodStart, summary.cycle.periodEnd)}</p>
      <ul>
        {summary.lines.map((line) => (
          <li key={line}>{maskAmounts(line)}</li>
        ))}
      </ul>
      {summary.usedAi && <p className="hint">Written with AI from your own numbers.</p>}
    </section>
  )
}
