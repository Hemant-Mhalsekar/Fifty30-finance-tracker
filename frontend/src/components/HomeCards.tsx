import { useEffect, useState, type CSSProperties } from 'react'
import { Link } from 'react-router'
import { listGoals, type BudgetLine, type CycleReport, type GoalView } from '../api'
import { usePrefs } from '../devicePrefs'
import { paceStatus, percentOf } from '../display'
import { isOpen, planOrder } from '../goalPlanning'
import { formatPaise, formatPaiseShort, HIDDEN_AMOUNT } from '../money'
import HideAmountsButton from './HideAmountsButton'
import { AlertIcon, CameraIcon, ChartIcon, MicIcon, PiggyIcon, PlusIcon } from './icons'

// Home's cards from the redesign: the black "Safe to spend today" card first, then the plan,
// the top goal and a way into Reports.

/** Whole rupees a day for the rest of the cycle, today included, rounded down so following it never overspends. */
function safePerDay(report: CycleReport): number {
  const left = report.needs.remainingPaise + report.wants.remainingPaise
  const daysLeft = report.days.remaining + 1
  return left > 0 ? Math.floor(left / daysLeft / 100) * 100 : 0
}

/** The black card: what can be spent today, the cycle so far, and the three ways to add an expense. */
export function SafeToSpendCard({ report }: { report: CycleReport }) {
  const { needs, wants, days } = report
  // The eye on this card hides its own amounts, nothing else on the page.
  const { hideCardAmounts } = usePrefs()
  const money = (paise: number) => (hideCardAmounts ? HIDDEN_AMOUNT : formatPaiseShort(paise))
  const budget = needs.allocatedPaise + wants.allocatedPaise
  const spent = needs.spentPaise + wants.spentPaise
  const left = needs.remainingPaise + wants.remainingPaise
  const daysLeft = days.remaining + 1
  const status = paceStatus(report, true)
  const used = percentOf(spent, budget)
  const needsShare = budget > 0 ? Math.min(100, (needs.spentPaise / budget) * 100) : 0
  const wantsShare = budget > 0 ? Math.min(100 - needsShare, (wants.spentPaise / budget) * 100) : 0

  return (
    <article className="hero-card safe-card" aria-labelledby="safe-title">
      <div className="safe-head">
        <div className="hero-label-row">
          <h2 className="label" id="safe-title">
            Safe to spend today
          </h2>
          <HideAmountsButton className="hero-eye" />
        </div>
        <span className={`pill ${status.tone}`}>{status.label}</span>
      </div>
      <p className={`amount ${left < 0 ? 'bad' : ''}`}>{money(safePerDay(report))}</p>
      {left < 0 ? (
        <p className="safe-note bad">
          <AlertIcon /> Over your needs and wants plan by {hideCardAmounts ? HIDDEN_AMOUNT : formatPaise(-left)}
        </p>
      ) : (
        <p className="safe-note">
          {money(left)} left for needs and wants, for {daysLeft} {daysLeft === 1 ? 'day' : 'days'}. Spend less today
          and tomorrow gets more.
        </p>
      )}
      <div
        className="safe-meter"
        role="img"
        aria-label={
          hideCardAmounts
            ? `${used}% of needs and wants used`
            : `Needs ${formatPaiseShort(needs.spentPaise)} and wants ${formatPaiseShort(wants.spentPaise)} spent of ${formatPaiseShort(budget)}`
        }
      >
        <span style={{ width: `${needsShare}%`, '--c': 'var(--need)' } as CSSProperties} />
        <span style={{ width: `${wantsShare}%`, '--c': 'var(--want)' } as CSSProperties} />
      </div>
      <div className="safe-legend">
        <span>
          {money(spent)} spent of {money(budget)}
        </span>
        <span>
          {used}% used · day {days.elapsed} of {days.total}
        </span>
      </div>
      <div className="safe-actions">
        <Link to="/add" className="safe-action">
          <PlusIcon size={18} /> Add
        </Link>
        <Link to="/add?smart=voice" className="safe-action">
          <MicIcon size={18} /> Say it
        </Link>
        <Link to="/add?smart=photo" className="safe-action">
          <CameraIcon size={18} /> Scan bill
        </Link>
      </div>
    </article>
  )
}

/** Needs, wants and savings as what's left of each, in one card. */
export function PlanCard({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const { cycle, needs, wants, savings } = report
  const row = (name: string, kind: 'need' | 'want', pct: number, l: BudgetLine) => ({
    name,
    kind,
    pct,
    big: formatPaiseShort(l.overspent ? l.spentPaise : l.remainingPaise),
    small: l.overspent
      ? `Over by ${formatPaiseShort(-l.remainingPaise)} of ${formatPaiseShort(l.allocatedPaise)}`
      : `left of ${formatPaiseShort(l.allocatedPaise)}`,
    used: l.allocatedPaise > 0 ? Math.min(100, (l.spentPaise / l.allocatedPaise) * 100) : 0,
    over: l.overspent,
  })
  const rows = [
    row('Needs', 'need', cycle.needsPct, needs),
    row('Wants', 'want', cycle.wantsPct, wants),
    {
      name: 'Savings',
      kind: 'save' as const,
      pct: cycle.savingsPct,
      big: formatPaiseShort(Math.abs(savings.savedPaise)),
      small: savings.deficit
        ? 'short of your income'
        : `${isCurrent ? 'so far ' : ''}of ${formatPaiseShort(savings.plannedPaise)} planned`,
      used: savings.plannedPaise > 0 ? Math.min(100, (Math.max(0, savings.savedPaise) / savings.plannedPaise) * 100) : 0,
      over: savings.deficit,
    },
  ]
  return (
    <article className="card plan-card" aria-labelledby="plan-title">
      <div className="card-head">
        <h2 id="plan-title">
          Your {cycle.needsPct}/{cycle.wantsPct}/{cycle.savingsPct} plan
        </h2>
        <Link to="/budgets">Budgets</Link>
      </div>
      <ul>
        {rows.map((r) => (
          <li key={r.name} aria-label={r.name}>
            <span className="plan-name">
              <span className={`dot ${r.kind}`} aria-hidden="true" />
              {r.name} <small className="muted">{r.pct}%</small>
            </span>
            <strong className={`num ${r.over ? 'negative' : ''}`}>{r.big}</strong>
            <small className={`note muted ${r.over ? 'over' : ''}`}>{r.small}</small>
            <span className="plan-bar" aria-hidden="true">
              <span className={r.over ? 'over' : r.kind} style={{ width: `${r.used}%` }} />
            </span>
          </li>
        ))}
      </ul>
    </article>
  )
}

/** The goal first in the plan's order, and what to put aside for it this cycle. Hidden with no open goal. */
export function TopGoalCard({ reloadKey = 0 }: { reloadKey?: number }) {
  const [goal, setGoal] = useState<GoalView | null>(null)
  useEffect(() => {
    let cancelled = false
    listGoals()
      .then((data) => {
        if (!cancelled) setGoal(data.goals.filter(isOpen).sort(planOrder)[0] ?? null)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [reloadKey])
  if (!goal) return null
  return (
    <Link to="/goals" className="card top-goal" aria-label={`${goal.name}: ${goal.percent}% saved. Open Goals`}>
      <span className="top-goal-ring" style={{ '--p': `${Math.min(goal.percent, 100)}` } as CSSProperties}>
        <PiggyIcon size={18} />
      </span>
      <span className="top-goal-text">
        <strong>
          {goal.name} · {goal.percent}%
        </strong>
        <small className="muted">
          {goal.perCyclePaise > 0
            ? `Put aside ${formatPaiseShort(goal.perCyclePaise)} this cycle`
            : `${formatPaiseShort(goal.remainingPaise)} to go`}
        </small>
      </span>
    </Link>
  )
}

/** A way into Reports, with the top three categories as a line. */
export function ReportsLink({ report }: { report: CycleReport }) {
  // Needs and wants only: investments are not spending.
  const spending = report.categories.filter((c) => c.type !== 'INVESTMENT' && c.spentPaise > 0)
  const total = spending.reduce((t, c) => t + c.spentPaise, 0)
  const top = [...spending]
    .sort((a, b) => b.spentPaise - a.spentPaise)
    .slice(0, 3)
  return (
    <Link to="/reports" className="card reports-link">
      <span className="badge-icon">
        <ChartIcon size={20} />
      </span>
      <span className="reports-link-text">
        <strong>Where your money went</strong>
        <small className="muted">
          {top.length > 0 && total > 0
            ? `${top.map((c) => `${c.name} ${percentOf(c.spentPaise, total)}%`).join(' · ')}. See all in Reports`
            : 'Categories, the trend and last cycle, in Reports'}
        </small>
      </span>
    </Link>
  )
}
