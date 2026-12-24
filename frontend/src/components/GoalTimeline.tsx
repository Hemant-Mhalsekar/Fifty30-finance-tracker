import type { GoalView } from '../api'
import { cycleEndFor, cyclesToFinish, finishDate, isOpen, monthLabel, monthsBetween, planOrder } from '../goalPlanning'

/**
 * Every open goal on one line from now: the bar ends when it's reached at its current plan, the
 * mark is the date chosen. Bars that run past their mark are late; overlapping bars share the
 * savings plan.
 */
export default function GoalTimeline({ goals, today, cycleEnd }: { goals: GoalView[]; today: string; cycleEnd: string }) {
  const rows = goals
    .filter(isOpen)
    .sort(planOrder)
    .map((g) => {
      const cycles = cyclesToFinish(g.remainingPaise, g.plannedPaise ?? g.perCyclePaise)
      return { goal: g, finish: cycles === null ? null : finishDate(cycleEnd, cycles) }
    })
  if (rows.length === 0) return null
  // The axis runs to the furthest date, at least a year and at most ten.
  const ends = rows.flatMap((r) => [r.goal.targetDate, r.finish ?? r.goal.targetDate])
  const span = Math.min(120, Math.max(12, Math.max(...ends.map((d) => monthsBetween(today, d))) + 1))
  const at = (iso: string) => `${Math.min(100, Math.max(0, (monthsBetween(today, iso) + 0.5) / span) * 100)}%`
  // Three labels: now, the middle and the end, so they never crowd.
  const ticks = [0, Math.round(span / 2), span - 1]
  const [y, m] = today.split('-').map(Number)
  const tickLabel = (months: number) => monthLabel(new Date(Date.UTC(y, m - 1 + months, 1)).toISOString().slice(0, 10))

  return (
    <section className="card goal-timeline" aria-labelledby="timeline-title">
      <div className="card-head">
        <div>
          <h2 id="timeline-title">Timeline</h2>
          <p>When each goal is reached at its current plan. The line is the date you chose.</p>
        </div>
      </div>
      <ol className="timeline-rows">
        {rows.map(({ goal, finish }) => {
          const late = finish !== null && finish > cycleEndFor(cycleEnd, goal.targetDate)
          return (
            <li
              key={goal.id}
              aria-label={`${goal.name}: ${finish ? `reached ${monthLabel(finish)}` : 'not reached at this plan'}, date chosen ${monthLabel(goal.targetDate)}`}
            >
              <span className="timeline-name">{goal.name}</span>
              <span className="timeline-track" aria-hidden="true">
                <span className={`timeline-bar ${late ? 'late' : ''} ${finish ? '' : 'never'}`} style={{ width: finish ? at(finish) : '100%' }} />
                <span className="timeline-mark" style={{ left: at(goal.targetDate) }} />
              </span>
              <span className={`timeline-when ${late ? 'late' : ''}`}>{finish ? monthLabel(finish) : 'Not reached'}</span>
            </li>
          )
        })}
      </ol>
      <div className="timeline-axis" aria-hidden="true">
        <span className="timeline-name" />
        <span className="timeline-ticks">
          {ticks.map((t) => (
            <span key={t} style={{ left: `${((t + 0.5) / span) * 100}%` }}>
              {tickLabel(t)}
            </span>
          ))}
        </span>
        <span className="timeline-when" />
      </div>
    </section>
  )
}
