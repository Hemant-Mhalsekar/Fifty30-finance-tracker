import type { GoalContribution } from '../api'
import { progressPoints } from '../goalPlanning'
import { formatPaiseShort } from '../money'

const W = 320
const H = 120

/** Saved over time (the history added up) against a straight line from the first entry to the target. */
export default function GoalProgressChart({
  history,
  targetPaise,
  targetDate,
}: {
  history: GoalContribution[]
  targetPaise: number
  targetDate: string
}) {
  const points = progressPoints(history)
  if (points.length === 0) return null
  const start = Date.parse(points[0].date)
  const end = Math.max(Date.parse(targetDate), Date.parse(points[points.length - 1].date), start + 86_400_000)
  const max = Math.max(targetPaise, ...points.map((p) => p.savedPaise), 1)
  const x = (iso: string) => ((Date.parse(iso) - start) / (end - start)) * (W - 8) + 4
  const y = (paise: number) => H - 6 - (paise / max) * (H - 12)
  // Steps: saved stays flat until the next entry.
  let path = `M ${x(points[0].date)} ${y(0)} L ${x(points[0].date)} ${y(points[0].savedPaise)}`
  for (let i = 1; i < points.length; i++) {
    path += ` L ${x(points[i].date)} ${y(points[i - 1].savedPaise)} L ${x(points[i].date)} ${y(points[i].savedPaise)}`
  }
  const last = points[points.length - 1]
  return (
    <figure className="goal-progress">
      <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Saved ${formatPaiseShort(last.savedPaise)} of ${formatPaiseShort(targetPaise)} so far, against the plan`}>
        <line className="plan" x1={x(points[0].date)} y1={y(points[0].savedPaise)} x2={x(targetDate)} y2={y(targetPaise)} />
        <line className="target" x1={4} y1={y(targetPaise)} x2={W - 4} y2={y(targetPaise)} />
        <path className="saved" d={path} />
        <circle className="now" cx={x(last.date)} cy={y(last.savedPaise)} r={3.5} />
      </svg>
      <figcaption className="muted small">
        <span className="key saved" /> Saved <span className="key plan" /> Plan to the date{' '}
        <span className="key target" /> Target {formatPaiseShort(targetPaise)}
      </figcaption>
    </figure>
  )
}
