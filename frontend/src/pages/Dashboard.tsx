import { useEffect, useState, type CSSProperties, type ReactNode } from 'react'
import { Link } from 'react-router'
import {
  ApiError,
  getCurrentReport,
  getReportForDate,
  listCategories,
  listExpenses,
  listRecurring,
  type BudgetLine,
  type Category,
  type CycleReport,
  type Expense,
  type Me,
  type RecurringExpense,
} from '../api'
import CycleSpendChart from '../components/CycleSpendChart'
import HideAmountsButton from '../components/HideAmountsButton'
import NoSpendStreakCard from '../components/NoSpendStreakCard'
import { setPrefs, usePrefs } from '../devicePrefs'
import CycleSummaryCard from '../components/CycleSummaryCard'
import Donut from '../components/Donut'
import EmptyState from '../components/EmptyState'
import ExpenseRow from '../components/ExpenseRow'
import Meter from '../components/Meter'
import SalaryCheck from '../components/SalaryCheck'
import UpcomingRecurring from '../components/UpcomingRecurring'
import { AlertIcon, BagIcon, ChevronLeftIcon, ChevronRightIcon, HomeIcon, PiggyIcon, ReceiptIcon } from '../components/icons'
import { alertText, budgetAlerts, categoryAlertText, categoryAlerts } from '../budgetAlerts'
import { addDays, formatRange, todayIst } from '../dates'
import { donutSlices, firstName, greeting, initial, paceStatus, percentOf } from '../display'
import { formatPaise, formatPaiseCompact, formatPaiseShort, HIDDEN_AMOUNT } from '../money'
import { incomeOf } from '../splits'
import PageSkeleton from '../components/PageSkeleton'
import { useIsPhone } from '../useIsPhone'

// Nudge only after a few quiet days; daily loggers should not see it.
const NUDGE_AFTER_DAYS = 3
const RECENT_SHOWN = 4

// How many days into a cycle the last cycle's summary stays on Home.
const SUMMARY_DAYS = 7

export default function Dashboard({ me }: { me: Me }) {
  const isPhone = useIsPhone()
  // null = the current cycle; otherwise any date inside the cycle being viewed.
  const [viewDate, setViewDate] = useState<string | null>(null)
  const [report, setReport] = useState<CycleReport | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  // Bumped after a recurring expense is added, to reload the report without the loading state.
  const [reloads, setReloads] = useState(0)
  // The extras below are null until loaded; a failure just hides their card.
  const [recurring, setRecurring] = useState<RecurringExpense[] | null>(null)
  const [recent, setRecent] = useState<Expense[] | null>(null)
  const [categories, setCategories] = useState<Category[] | null>(null)

  useEffect(() => {
    let cancelled = false
    listRecurring()
      .then((items) => {
        if (!cancelled) setRecurring(items)
      })
      .catch(() => {})
    listCategories(true)
      .then((items) => {
        if (!cancelled) setCategories(items)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  useEffect(() => {
    let cancelled = false
    listExpenses({ size: RECENT_SHOWN })
      .then((page) => {
        if (!cancelled) setRecent(page.items)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [reloads])

  useEffect(() => {
    let cancelled = false
    ;(viewDate === null ? getCurrentReport() : getReportForDate(viewDate))
      .then((result) => {
        if (cancelled) return
        setReport(result)
        setError(null)
      })
      .catch((e: unknown) => {
        if (cancelled) return
        // Asking for the cycle before the first one: keep showing the report already on screen.
        if (e instanceof ApiError && e.status === 404) {
          setNotice('There is no earlier cycle.')
          return
        }
        setError(e instanceof Error ? e.message : 'Something went wrong')
      })
      .finally(() => {
        if (!cancelled) setLoading(false)
      })
    return () => {
      cancelled = true
    }
  }, [viewDate, reloads])

  // Loading state is set here, in the event, rather than in the effect that fetches.
  function goTo(date: string) {
    // The same date would not re-run the effect, leaving the page stuck on loading.
    if (date === viewDate) return
    setLoading(true)
    setNotice(null)
    setViewDate(date)
  }

  const name = me.showName ? firstName(me.name) : null
  const title = `${greeting()}${name ? `, ${name}` : ''}`

  if (!report) {
    return (
      <section className="dashboard">
        <h1>{title}</h1>
        {error ? (
          <p className="error" role="alert">
            {error}
          </p>
        ) : (
          <PageSkeleton />
        )}
      </section>
    )
  }

  const { cycle } = report
  const isCurrent = cycle.periodEnd >= todayIst()

  return (
    <section className="dashboard" aria-busy={loading}>
      <header className="dash-head">
        <div className="titles">
          <h1>{title}</h1>
          <p className="hello">Your money, under control.</p>
        </div>
        <div className="tools">
          <div className="cycle-switch">
            <button
              type="button"
              aria-label="Previous cycle"
              disabled={loading || notice !== null}
              onClick={() => goTo(addDays(cycle.periodStart, -1))}
            >
              <ChevronLeftIcon />
            </button>
            <span className="range">
              <strong>{formatRange(cycle.periodStart, cycle.periodEnd)}</strong>
              <small>{isCurrent ? `Day ${report.days.elapsed} of ${report.days.total}` : 'Past cycle'}</small>
            </span>
            <button
              type="button"
              aria-label="Next cycle"
              disabled={loading || isCurrent}
              onClick={() => goTo(addDays(cycle.periodEnd, 1))}
            >
              <ChevronRightIcon />
            </button>
          </div>
        </div>
        {/* Phones: top right, next to the greeting. Wide screens: after the cycle switch. */}
        <Link to="/settings" className="avatar" aria-label="Settings" title={me.email}>
          {initial(me.name, me.email)}
        </Link>
      </header>

      {notice && (
        <p className="muted" role="status">
          {notice}
        </p>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}

      {isCurrent && !cycle.salaryConfirmed && (
        <SalaryCheck
          cycle={cycle}
          onAnswered={(changed) => {
            // Hide the question at once; a new salary also changes every number on the page.
            setReport((r) => (r ? { ...r, cycle: { ...r.cycle, salaryConfirmed: true } } : r))
            if (changed) setReloads((n) => n + 1)
          }}
        />
      )}

      {isCurrent && !isPhone && <FirstTips recentCount={recent?.length ?? null} />}
      {isCurrent && <BudgetAlerts report={report} categories={categories} />}
      <Warnings report={report} isCurrent={isCurrent} />
      {/* The first week of a new cycle: how the last one went. */}
      {isCurrent && report.days.elapsed <= SUMMARY_DAYS && <CycleSummaryCard />}

      {isPhone ? (
        <>
          {isCurrent ? <TodayCard report={report} /> : <LeftToSpend report={report} isCurrent={false} />}
          <BucketRows report={report} isCurrent={isCurrent} />
          {/* Below the budget on a phone, so what can be spent stays on the first screen. */}
          {isCurrent && <FirstTips recentCount={recent?.length ?? null} />}
          {isCurrent && <NoSpendStreakCard reloadKey={reloads} />}
          {isCurrent && recurring && (
            <UpcomingRecurring
              items={recurring}
              categories={categories ?? []}
              onUpdated={(updated) =>
                setRecurring((all) => all?.map((r) => (r.id === updated.id ? updated : r)) ?? null)
              }
              onExpenseAdded={() => setReloads((n) => n + 1)}
            />
          )}
          <RecentCard items={recent} categories={categories} />
          {/* The rest is one tap away, so the first screen answers "how am I doing today?". */}
          <details className="more-details">
            <summary className="card">
              <span className="more-text">
                <span>More details</span>
                <small>Income, spending by category and the trend</small>
              </span>
              <span className="more-toggle" aria-hidden="true" />
            </summary>
            <div className="more-details-body">
              <BudgetHero report={report} isCurrent={isCurrent} />
              <CategoryCard report={report} isCurrent={isCurrent} />
              <CycleSpendChart report={report} isCurrent={isCurrent} />
            </div>
          </details>
        </>
      ) : (
        <>
          <div className="dash-grid hero-row">
            <BudgetHero report={report} isCurrent={isCurrent} />
            <LeftToSpend report={report} isCurrent={isCurrent} />
          </div>

          <h2 className="section-title phone-only">
            {cycle.needsPct}/{cycle.wantsPct}/{cycle.savingsPct} breakdown
          </h2>
          <div className="dash-grid three">
            <SpendCard
              name="Needs"
              share={`${cycle.needsPct}% • Essentials`}
              icon={<HomeIcon />}
              kind="need"
              line={report.needs}
            />
            <SpendCard
              name="Wants"
              share={`${cycle.wantsPct}% • Lifestyle`}
              icon={<BagIcon />}
              kind="want"
              line={report.wants}
            />
            <SavingsCard report={report} isCurrent={isCurrent} />
          </div>

          {isCurrent && <NoSpendStreakCard reloadKey={reloads} />}

          <div className="dash-grid two">
            <div className="wide-only">
              <SpentVsPlan report={report} />
            </div>
            <CategoryCard report={report} isCurrent={isCurrent} />
          </div>

          <CycleSpendChart report={report} isCurrent={isCurrent} />

          <div className="dash-grid two">
            <RecentCard items={recent} categories={categories} />
            {isCurrent && recurring && (
              <UpcomingRecurring
                items={recurring}
                categories={categories ?? []}
                onUpdated={(updated) =>
                  setRecurring((all) => all?.map((r) => (r.id === updated.id ? updated : r)) ?? null)
                }
                onExpenseAdded={() => setReloads((n) => n + 1)}
              />
            )}
          </div>
        </>
      )}
    </section>
  )
}

// Phones, current cycle: the one number that matters today, first.
function TodayCard({ report }: { report: CycleReport }) {
  const { needs, wants, days } = report
  const budget = needs.allocatedPaise + wants.allocatedPaise
  const left = needs.remainingPaise + wants.remainingPaise
  const status = paceStatus(report, true)
  // Today included, the same as Left to spend on wide screens.
  const daysLeft = days.remaining + 1
  // Whole rupees per day, rounded down so following it never overspends.
  const perDay = left > 0 ? Math.floor(left / daysLeft / 100) * 100 : 0
  const needsShare = budget > 0 ? Math.min(100, (needs.spentPaise / budget) * 100) : 0
  const wantsShare = budget > 0 ? Math.min(100 - needsShare, (wants.spentPaise / budget) * 100) : 0

  return (
    <article className="card today-card" aria-labelledby="today-title">
      <div className="card-head">
        <h2 id="today-title">You can spend today</h2>
        <span className={`pill ${status.tone}`}>{status.label}</span>
      </div>
      <p className={`big ${left < 0 ? 'negative' : ''}`}>{formatPaiseShort(perDay)}</p>
      {left < 0 ? (
        <p className="negative">
          <AlertIcon /> Over your needs and wants plan by {formatPaise(-left)}
        </p>
      ) : (
        <p className="muted">
          {formatPaiseShort(left)} of {formatPaiseShort(budget)} left for needs and wants, {daysLeft}{' '}
          {daysLeft === 1 ? 'day' : 'days'} to go
        </p>
      )}
      <div
        className="meter split"
        role="img"
        aria-label={`Needs ${formatPaiseShort(needs.spentPaise)} and wants ${formatPaiseShort(wants.spentPaise)} spent of ${formatPaiseShort(budget)}`}
      >
        <div className="meter-fill" style={{ width: `${needsShare}%`, '--c': 'var(--need)' } as CSSProperties} />
        <div className="meter-fill" style={{ width: `${wantsShare}%`, '--c': 'var(--want)' } as CSSProperties} />
      </div>
    </article>
  )
}

// Phones: the three buckets as compact rows in one card instead of three tall cards.
function BucketRows({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const { cycle, needs, wants, savings } = report
  const line = (name: string, kind: 'need' | 'want', pct: number, l: BudgetLine) => ({
    name,
    kind,
    pct,
    spent: l.spentPaise,
    of: l.allocatedPaise,
    over: l.overspent,
    note: l.overspent ? `Over by ${formatPaiseShort(-l.remainingPaise)}` : `${formatPaiseShort(l.remainingPaise)} left`,
  })
  const rows = [
    line('Needs', 'need', cycle.needsPct, needs),
    line('Wants', 'want', cycle.wantsPct, wants),
    {
      name: 'Savings',
      kind: 'save' as const,
      pct: cycle.savingsPct,
      spent: Math.max(0, savings.savedPaise),
      of: savings.plannedPaise,
      over: savings.deficit,
      note: savings.deficit
        ? `Deficit of ${formatPaiseShort(-savings.savedPaise)}`
        : `${isCurrent ? 'Saved so far, if you stop spending now' : 'Saved'}${savings.investedPaise > 0 ? `; ${formatPaiseShort(savings.investedPaise)} invested` : ''}`,
    },
  ]
  return (
    <article className="card bucket-rows" aria-label="Needs, wants and savings">
      <ul>
        {rows.map((r) => (
          <li key={r.name} aria-label={r.name}>
            <div className="bucket-row-top">
              <span className="bucket-row-name">
                <span className={`dot ${r.kind}`} aria-hidden="true" />
                {r.name} <small className="muted">{r.pct}%</small>
              </span>
              <span>
                <strong className="num">{formatPaiseShort(r.spent)}</strong>{' '}
                <small className="muted">of {formatPaiseShort(r.of)}</small>
              </span>
            </div>
            <Meter
              label={`${r.name} ${r.kind === 'save' ? 'saved' : 'used'}`}
              value={r.spent}
              max={r.of}
              color={r.over ? 'var(--danger)' : KIND_COLORS[r.kind].c}
              track={KIND_COLORS[r.kind].t}
            />
            <p className={`note ${r.over ? 'over' : ''}`}>{r.note}</p>
          </li>
        ))}
      </ul>
    </article>
  )
}

// Needs or wants at 80% of the plan (amber) or used up (red). Only for the cycle under way:
// a finished cycle has nothing left to act on, and its cards already show any overspending.
function BudgetAlerts({ report, categories }: { report: CycleReport; categories: Category[] | null }) {
  const alerts = budgetAlerts(report)
  const limits = categoryAlerts(report, categories ?? [])
  if (alerts.length === 0 && limits.length === 0) return null
  const daysLeft = report.days.remaining + 1
  const { periodStart, periodEnd } = report.cycle
  return (
    <ul className="budget-alerts" aria-label="Budget alerts">
      {alerts.map((alert) => (
        <li key={alert.type} className={alert.level}>
          <AlertIcon />
          <span>
            <strong>{alert.level === 'near' ? 'Close to the limit. ' : 'Limit reached. '}</strong>
            {alertText(alert, daysLeft)}{' '}
            <Link to={`/expenses?${new URLSearchParams({ type: alert.type, from: periodStart, to: periodEnd })}`}>
              See {alert.type === 'NEED' ? 'needs' : 'wants'}
            </Link>
          </span>
        </li>
      ))}
      {limits.map((alert) => (
        <li key={alert.categoryId} className={alert.level}>
          <AlertIcon />
          <span>
            <strong>{alert.level === 'near' ? 'Close to the limit. ' : 'Limit reached. '}</strong>
            {categoryAlertText(alert, daysLeft)}{' '}
            <Link to={`/expenses?${new URLSearchParams({ categoryId: alert.categoryId, from: periodStart, to: periodEnd })}`}>
              See {alert.name}
            </Link>
          </span>
        </li>
      ))}
    </ul>
  )
}

function Warnings({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const messages: string[] = []
  if (report.spendingExceedsSalary) {
    messages.push(
      `You logged ${formatPaise(report.totalLoggedPaise)} this cycle, more than your income of ${formatPaise(incomeOf(report.cycle))}.`,
    )
  }
  if (report.savings.deficit) {
    messages.push(`Needs and wants are ${formatPaise(-report.savings.savedPaise)} over your salary.`)
  }
  if (isCurrent) {
    if (report.daysSinceLastExpenseLogged === null) {
      messages.push('No expenses logged yet.')
    } else if (report.daysSinceLastExpenseLogged >= NUDGE_AFTER_DAYS) {
      messages.push(`Your last expense was logged ${report.daysSinceLastExpenseLogged} days ago.`)
    }
  }
  if (messages.length === 0) return null

  return (
    <ul className="warnings">
      {messages.map((m) => (
        <li key={m}>
          <AlertIcon />
          <span>
            {m}
            {m === 'No expenses logged yet.' && (
              <>
                {' '}
                <Link to="/add">Add one</Link>
              </>
            )}
          </span>
        </li>
      ))}
    </ul>
  )
}

// The dark card: the salary for the cycle, how much of it needs and wants have used, and what is left.
function BudgetHero({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const { cycle, needs, wants, savings } = report
  // The eye on this card hides its own amounts, nothing else on the page.
  const { hideCardAmounts } = usePrefs()
  const money = (paise: number) => (hideCardAmounts ? HIDDEN_AMOUNT : formatPaiseShort(paise))
  const spent = needs.spentPaise + wants.spentPaise
  const income = incomeOf(cycle)
  const used = percentOf(spent, income)
  const size = 76
  const stroke = 7
  const r = (size - stroke) / 2
  const c = 2 * Math.PI * r
  return (
    <article className="hero-card" aria-labelledby="hero-title">
      <div className="top">
        <div>
          <div className="hero-label-row">
            <p className="label" id="hero-title">
              Pay cycle budget
            </p>
            {/* Hide or show every amount, right where they are. */}
            <HideAmountsButton className="hero-eye" />
          </div>
          <p className="amount">{money(income)}</p>
          <p className="range">
            {formatRange(cycle.periodStart, cycle.periodEnd)} • {cycle.needsPct}/{cycle.wantsPct}/{cycle.savingsPct}{' '}
            split
          </p>
          {cycle.bonusPaise > 0 ? (
            <p className="range">
              Salary {money(cycle.salaryPaise)} + bonus {money(cycle.bonusPaise)}
            </p>
          ) : (
            isCurrent && (
              <Link to="/settings#bonus-title" className="hero-link">
                + Add a bonus
              </Link>
            )
          )}
        </div>
        <div className="ring" role="img" aria-label={`${used}% of income used on needs and wants`}>
          <svg width={size} height={size} aria-hidden="true">
            <circle className="track" cx={size / 2} cy={size / 2} r={r} fill="none" strokeWidth={stroke} />
            <circle
              className={`value ${used > 100 ? 'over' : ''}`}
              cx={size / 2}
              cy={size / 2}
              r={r}
              fill="none"
              strokeWidth={stroke}
              strokeLinecap="round"
              strokeDasharray={c}
              strokeDashoffset={c * (1 - Math.min(used, 100) / 100)}
            />
          </svg>
          <span className="ring-label" aria-hidden="true">
            <strong>{used}%</strong>
            <small>used</small>
          </span>
        </div>
      </div>
      <div className="tiles">
        <div className="tile">
          <p className="label">Spent</p>
          <strong>{money(spent)}</strong>
        </div>
        <div className="tile">
          <p className="label">{savings.deficit ? 'Over income' : isCurrent ? 'Left this cycle' : 'Unspent'}</p>
          <strong className={savings.deficit ? 'bad' : 'good'}>{money(Math.abs(savings.savedPaise))}</strong>
        </div>
      </div>
    </article>
  )
}

function LeftToSpend({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const { needs, wants, days } = report
  const budget = needs.allocatedPaise + wants.allocatedPaise
  const left = needs.remainingPaise + wants.remainingPaise
  const spent = needs.spentPaise + wants.spentPaise
  const status = paceStatus(report, isCurrent)
  const daysLeft = days.remaining + 1
  // Whole rupees per day, rounded down so following it never overspends.
  const perDay = left > 0 ? Math.floor(left / daysLeft / 100) * 100 : 0
  const needsShare = budget > 0 ? Math.min(100, (needs.spentPaise / budget) * 100) : 0
  const wantsShare = budget > 0 ? Math.min(100 - needsShare, (wants.spentPaise / budget) * 100) : 0
  const spentPct = percentOf(spent, budget)

  return (
    <article className="card left-card" aria-labelledby="left-title">
      <div className="card-head">
        <div>
          <h2 id="left-title">{isCurrent ? 'Left to spend' : 'Left unspent'}</h2>
          <p>Remaining needs &amp; wants</p>
        </div>
        <span className={`pill ${status.tone}`}>{status.label}</span>
      </div>
      <div className="amount-row">
        <p className={`big ${left < 0 ? 'negative' : ''}`}>{formatPaiseShort(left)}</p>
        <span className="of">of {formatPaiseShort(budget)}</span>
      </div>
      {left < 0 && (
        <p className="negative">
          <AlertIcon /> Over your needs and wants plan by {formatPaise(-left)}
        </p>
      )}
      <div
        className="meter split"
        role="img"
        aria-label={`Needs ${formatPaiseShort(needs.spentPaise)} and wants ${formatPaiseShort(wants.spentPaise)} spent of ${formatPaiseShort(budget)}`}
      >
        <div className="meter-fill" style={{ width: `${needsShare}%`, '--c': 'var(--need)' } as CSSProperties} />
        <div className="meter-fill" style={{ width: `${wantsShare}%`, '--c': 'var(--want)' } as CSSProperties} />
      </div>
      <div className="meter-legend">
        <span>{spentPct}% spent</span>
        <span>{Math.max(0, 100 - spentPct)}% left</span>
      </div>
      <div className="stat-pair">
        {isCurrent ? (
          <>
            <div>
              <p className="label">Daily allowance</p>
              <strong>{left > 0 ? formatPaiseShort(perDay) : '₹0'}</strong>
            </div>
            <div>
              <p className="label">Days remaining</p>
              <strong>
                {daysLeft} {daysLeft === 1 ? 'day' : 'days'}
              </strong>
            </div>
          </>
        ) : (
          <>
            <div>
              <p className="label">Days in cycle</p>
              <strong>{days.total}</strong>
            </div>
            <div>
              <p className="label">Expenses logged</p>
              <strong>{report.expenseCount}</strong>
            </div>
          </>
        )}
      </div>
    </article>
  )
}

const KIND_COLORS = {
  need: { c: 'var(--need)', t: 'var(--need-soft)' },
  want: { c: 'var(--want)', t: 'var(--want-soft)' },
  save: { c: 'var(--save)', t: 'var(--save-soft)' },
}

function SpendCard({
  name,
  share,
  icon,
  kind,
  line,
}: {
  name: string
  share: string
  icon: ReactNode
  kind: 'need' | 'want'
  line: BudgetLine
}) {
  const used = percentOf(line.spentPaise, line.allocatedPaise)
  return (
    <article className="card bucket-card" aria-label={name}>
      <div className="head">
        <span className={`badge-icon ${kind}`}>{icon}</span>
        <div className="titles">
          <h3>{name}</h3>
          <small>{share}</small>
        </div>
        <span className={`pill ${line.overspent ? 'bad' : kind}`}>{used}%</span>
      </div>
      <div className="amount-row">
        <strong>{formatPaiseShort(line.spentPaise)}</strong>
        <span className="of muted">of {formatPaiseShort(line.allocatedPaise)}</span>
      </div>
      <Meter
        label={`${name} used`}
        value={line.spentPaise}
        max={line.allocatedPaise}
        color={line.overspent ? 'var(--danger)' : KIND_COLORS[kind].c}
        track={KIND_COLORS[kind].t}
      />
      {line.overspent ? (
        <p className="note over">
          <AlertIcon /> Over by {formatPaiseShort(-line.remainingPaise)}
        </p>
      ) : (
        <p className="note">{formatPaiseShort(line.remainingPaise)} remaining</p>
      )}
    </article>
  )
}

// Savings is what needs and wants have not used (salary - needs - wants), measured against the plan.
function SavingsCard({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const { savings } = report
  const pct = percentOf(Math.max(0, savings.savedPaise), savings.plannedPaise)
  const short = savings.plannedPaise - savings.savedPaise
  return (
    <article className="card bucket-card" aria-label="Savings">
      <div className="head">
        <span className="badge-icon save">
          <PiggyIcon />
        </span>
        <div className="titles">
          <h3>Savings</h3>
          <small>{report.cycle.savingsPct}% • Goal</small>
        </div>
        <span className={`pill ${savings.deficit ? 'bad' : pct >= 100 ? 'good' : 'save'}`}>
          {pct >= 100 ? 'On track' : `${pct}%`}
        </span>
      </div>
      <div className="amount-row">
        <strong className={savings.deficit ? 'negative' : 'save-text'}>
          {formatPaiseShort(savings.savedPaise)} <small>{isCurrent ? 'so far' : 'saved'}</small>
        </strong>
        <span className="of muted">of {formatPaiseShort(savings.plannedPaise)}</span>
      </div>
      <Meter
        label="Savings goal reached"
        value={Math.max(0, savings.savedPaise)}
        max={savings.plannedPaise}
        color="var(--save)"
        track={KIND_COLORS.save.t}
      />
      <p className={`note ${savings.deficit ? 'over' : ''}`}>
        {savings.deficit
          ? `Deficit of ${formatPaiseShort(-savings.savedPaise)}`
          : short > 0
            ? `${formatPaiseShort(short)} short of the goal`
            : isCurrent
              ? 'If you stop spending now'
              : 'Goal reached'}
        {!savings.deficit && savings.investedPaise > 0 && ` • ${formatPaiseShort(savings.investedPaise)} invested`}
      </p>
    </article>
  )
}

// Planned vs actual columns for each bucket, scaled together. Values are always printed below.
function SpentVsPlan({ report }: { report: CycleReport }) {
  const { needs, wants, savings } = report
  const groups = [
    {
      name: 'Needs',
      plan: needs.allocatedPaise,
      actual: needs.spentPaise,
      color: 'var(--need)',
      over: needs.overspent,
    },
    {
      name: 'Wants',
      plan: wants.allocatedPaise,
      actual: wants.spentPaise,
      color: 'var(--want)',
      over: wants.overspent,
    },
    {
      name: 'Savings',
      plan: savings.plannedPaise,
      actual: Math.max(0, savings.savedPaise),
      color: 'var(--save)',
      over: false,
    },
  ]
  // Saved-so-far can be far above its plan early in a cycle; cap the drawing so needs and wants stay readable.
  const max = Math.max(1, ...groups.map((g) => Math.max(g.plan, Math.min(g.actual, g.plan * 1.5))))
  const h = (v: number) => `${Math.max(2, (Math.min(v, max) / max) * 100)}%`
  return (
    <article className="card" aria-labelledby="plan-title">
      <div className="card-head">
        <div>
          <h2 id="plan-title">Spent vs Plan</h2>
          <p>Planned vs actual this cycle</p>
        </div>
        <ul className="mini-legend" aria-hidden="true">
          <li>
            <span className="swatch" style={{ '--c': 'var(--surface-3)' } as CSSProperties} />
            Planned
          </li>
          <li>
            <span className="swatch" style={{ '--c': 'var(--text)' } as CSSProperties} />
            Actual
          </li>
        </ul>
      </div>
      <div className="plan-columns">
        {groups.map((g) => (
          <div className="plan-group" key={g.name}>
            <div className="plan-bars" aria-hidden="true">
              <span className="planned" style={{ height: h(g.plan) }} />
              <span
                className={`actual ${g.over ? 'over' : ''}`}
                style={{ height: h(g.actual), '--c': g.color } as CSSProperties}
              />
            </div>
            <span className="name">{g.name}</span>
            <span className={`vals ${g.over ? 'over' : ''}`}>
              <span className="visually-hidden">Actual </span>
              {formatPaiseCompact(g.actual)}
              <span aria-hidden="true"> / </span>
              <span className="visually-hidden"> of planned </span>
              {formatPaiseCompact(g.plan)}
            </span>
          </div>
        ))}
      </div>
    </article>
  )
}

function CategoryCard({ report, isCurrent }: { report: CycleReport; isCurrent: boolean }) {
  const slices = donutSlices(report.categories)
  const total = slices.reduce((sum, s) => sum + s.spentPaise, 0)
  const count = new Set(report.categories.filter((c) => c.type !== 'INVESTMENT').map((c) => c.categoryId)).size
  return (
    <article className="card" aria-labelledby="category-title">
      <div className="card-head">
        <div>
          <h2 id="category-title">Spending by category</h2>
          {total > 0 && (
            <p>
              {formatPaiseShort(total)} across {count} {count === 1 ? 'category' : 'categories'}
            </p>
          )}
        </div>
      </div>
      {total === 0 ? (
        <p className="empty">
          {isCurrent ? 'No expenses in this cycle yet.' : 'No expenses in this cycle.'}{' '}
          {isCurrent && <Link to="/add">Add one</Link>}
        </p>
      ) : (
        <div className="donut-layout">
          <Donut slices={slices.map((s) => ({ key: s.key, value: s.spentPaise, color: s.color }))}>
            <small>Spent</small>
            <strong>{formatPaiseCompact(total)}</strong>
          </Donut>
          <ul className="donut-legend">
            {slices.map((s) => (
              <li key={s.key}>
                <span className="dot" style={{ '--c': s.color } as CSSProperties} aria-hidden="true" />
                <span className="name">{s.name}</span>
                <span className="value">{formatPaiseShort(s.spentPaise)}</span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </article>
  )
}

function RecentCard({ items, categories }: { items: Expense[] | null; categories: Category[] | null }) {
  if (!items) return null
  const byId = new Map((categories ?? []).map((c) => [c.id, c]))
  return (
    <article className="card" aria-labelledby="recent-title">
      <div className="card-head">
        <h2 id="recent-title">Recent transactions</h2>
        <Link to="/expenses">View all</Link>
      </div>
      {items.length === 0 ? (
        <EmptyState
          plain
          icon={<ReceiptIcon size={26} />}
          title="Nothing logged yet"
          action={
            <Link className="button small" to="/add">
              Add your first expense
            </Link>
          }
        >
          It takes a few seconds, and Home fills in as you go.
        </EmptyState>
      ) : (
        <ul className="tx-list">
          {items.map((e) => (
            <li key={e.id}>
              <ExpenseRow expense={e} category={byId.get(e.categoryId)} />
            </li>
          ))}
        </ul>
      )}
    </article>
  )
}

const TIPS = [
  { title: 'Log what you spend.', text: 'It takes a few seconds.', to: '/add', action: 'Add expense' },
  { title: 'Type or say it.', text: 'In Smart add, “250 for groceries” fills the form for you.', to: '/add', action: 'Try it' },
  {
    title: 'Save for something.',
    text: 'Fifty30 works out what to put aside each pay cycle.',
    to: '/goals',
    action: 'Add a goal',
  },
]

// Three short hints for a new account; gone for good on this device after "Got it".
function FirstTips({ recentCount }: { recentCount: number | null }) {
  const { tipsDismissed } = usePrefs()
  // Only while the account is new: someone with plenty of expenses knows their way around.
  if (tipsDismissed || recentCount === null || recentCount >= 10) return null
  return (
    <section className="card first-tips" aria-label="Getting started">
      <div className="card-head">
        <h2>Getting started</h2>
        <button type="button" className="secondary small" onClick={() => setPrefs({ tipsDismissed: true })}>
          Got it
        </button>
      </div>
      <ol>
        {TIPS.map((tip) => (
          <li key={tip.title}>
            <span className="tip-text">
              <strong>{tip.title}</strong> {tip.text}
            </span>
            <Link to={tip.to} className="button secondary small">
              {tip.action}
            </Link>
          </li>
        ))}
      </ol>
    </section>
  )
}
