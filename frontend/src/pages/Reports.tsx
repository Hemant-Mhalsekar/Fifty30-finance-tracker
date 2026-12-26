import { useCallback, useEffect, useId, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import {
  ApiError,
  downloadReportPdf,
  getAllCycles,
  getCategoryTrends,
  getCurrentReport,
  getReportInsights,
  getReportForDate,
  getWeekly,
  getYearReport,
  listExpenses,
  listGoals,
  PAYMENT_METHODS,
  listRecurring,
  type GoalsOverview,
  type Expense,
  type RecurringExpense,
  type CategoryTrends,
  type CycleHistoryItem,
  type CycleReport,
  type WeeklyData,
} from '../api'
import AskFifty30 from '../components/AskFifty30'
import CycleSummaryCard from '../components/CycleSummaryCard'
import { DownloadIcon, SparkIcon } from '../components/icons'
import CategoryBars from '../components/CategoryBars'
import ChartTable from '../components/ChartTable'
import ColumnChart from '../components/ColumnChart'
import LineChart from '../components/LineChart'
import CycleSpendChart from '../components/CycleSpendChart'
import Donut from '../components/Donut'
import { SLICE_COLORS } from '../display'
import { byWeekday, categoryChanges, daysCovered, heatLevel, paymentBreakdown, firstLogged, highlightLines, oneOffs, projection, savingChances, topExpenses, weekComparison, type SavingChance } from '../reportFacts'
import { addDays, formatDate, formatRange, todayIst } from '../dates'
import { formatPaiseCompact, formatPaiseShort } from '../money'
import {
  categoryExpensesLink,
  categoryInsights,
  categoryShares,
  categoryTrends,
  changePct,
  cycleInsights,
  cycleMonth,
  monthRows,
  samePointLastCycle,
  savingsRate,
  savingsSummary,
  weekRows,
  yearReview,
  yearReviewLines,
  yearRows,
  type MonthRow,
  type PaceComparison,
} from '../reports'
import { incomeOf } from '../splits'
import PageSkeleton from '../components/PageSkeleton'

type View = 'cycle' | 'trends' | 'savings'
const VIEWS: { value: View; label: string }[] = [
  { value: 'cycle', label: 'This cycle' },
  { value: 'trends', label: 'Trends' },
  { value: 'savings', label: 'Savings' },
]
type TrendBy = 'weeks' | 'cycles' | 'categories' | 'years'
const TREND_BY: { value: TrendBy; label: string }[] = [
  { value: 'weeks', label: 'Weeks' },
  { value: 'cycles', label: 'Cycles' },
  { value: 'categories', label: 'Categories' },
  { value: 'years', label: 'Years' },
]
// Addresses from before the three tabs (saved links, the home-screen app) still open the same report.
const OLD_VIEWS: Record<string, TrendBy> = {
  weekly: 'weeks',
  monthly: 'cycles',
  categories: 'categories',
  yearly: 'years',
}

function viewFromAddress(params: URLSearchParams): { view: View; by: TrendBy } {
  const view = params.get('view') ?? ''
  const by = params.get('by') ?? ''
  if (view in OLD_VIEWS) return { view: 'trends', by: OLD_VIEWS[view] }
  return {
    view: VIEWS.some((v) => v.value === view) ? (view as View) : 'cycle',
    by: TREND_BY.some((b) => b.value === by) ? (by as TrendBy) : 'cycles',
  }
}
const WEEKS = 8
// Module-level so the loader passed to useLoad never changes between renders.
const loadWeekly = () => getWeekly(WEEKS)
const TREND_CYCLES = 6
const loadTrends = () => getCategoryTrends(TREND_CYCLES)
// The categories drawn one by one, like the dashboard donut; the rest share one grey segment.
// No green: it means "saved" everywhere else in the app.

const percent = (value: number | null) => (value === null ? '–' : `${value}%`)
const signedPercent = (value: number | null) => (value === null ? '–' : `${value > 0 ? '+' : ''}${value}%`)

const DAY_MONTH = new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', day: 'numeric', month: 'short' })
const shortDate = (iso: string) => DAY_MONTH.format(new Date(`${iso}T00:00:00Z`))

export default function Reports({ openingBalancePaise }: { openingBalancePaise: number | null }) {
  // The view lives in the address, so a reload or a shared link keeps it.
  const [params, setParams] = useSearchParams()
  // Local state answers the tap at once; the address update can land a moment later.
  const [{ view, by }, setChoice] = useState(() => viewFromAddress(params))
  const choose = (next: { view: View; by: TrendBy }) => {
    setChoice(next)
    setParams(next.view === 'trends' ? { view: next.view, by: next.by } : { view: next.view }, { replace: true })
  }
  const switchRef = useRef<HTMLDivElement>(null)
  // On a phone the row scrolls sideways: keep the chosen report in sight (a shared link may open on the last one).
  useEffect(() => {
    switchRef.current
      ?.querySelector('label:has(input:checked)')
      ?.scrollIntoView({ block: 'nearest', inline: 'nearest' })
  }, [view])

  return (
    <section className="reports">
      <div className="page-head">
        <div>
          <h1>Reports</h1>
          <p className="sub">
            How this pay cycle is going, how your spending changes over time, and what you have saved
          </p>
        </div>
        <div className="actions">
          <PdfButton />
        </div>
      </div>
      <fieldset className="field report-switch">
        <legend className="visually-hidden">Report</legend>
        <div className="segmented" ref={switchRef}>
          {VIEWS.map((v) => (
            <label key={v.value}>
              <input
                type="radio"
                name="report-view"
                value={v.value}
                checked={view === v.value}
                onChange={() => choose({ view: v.value, by })}
              />
              {v.label}
            </label>
          ))}
        </div>
      </fieldset>
      {view === 'trends' && (
        <fieldset className="field report-switch trend-switch">
          <legend className="visually-hidden">Trends by</legend>
          <div className="segmented">
            {TREND_BY.map((b) => (
              <label key={b.value}>
                <input
                  type="radio"
                  name="trend-by"
                  value={b.value}
                  checked={by === b.value}
                  onChange={() => choose({ view, by: b.value })}
                />
                {b.label}
              </label>
            ))}
          </div>
        </fieldset>
      )}
      {view === 'cycle' ? (
        <ThisCycle />
      ) : view === 'savings' ? (
        <CycleReports view="savings" openingPaise={openingBalancePaise ?? 0} />
      ) : by === 'weeks' ? (
        <WeeklyReport />
      ) : by === 'categories' ? (
        <CategoryReport />
      ) : (
        <CycleReports view={by === 'years' ? 'yearly' : 'monthly'} openingPaise={openingBalancePaise ?? 0} />
      )}
    </section>
  )
}

function useLoad<T>(load: () => Promise<T>): { data: T | null; error: string | null } {
  const [data, setData] = useState<T | null>(null)
  const [error, setError] = useState<string | null>(null)
  useEffect(() => {
    let cancelled = false
    load()
      .then((result) => {
        if (!cancelled) setData(result)
      })
      .catch((e: unknown) => {
        if (!cancelled) setError(e instanceof Error ? e.message : 'Something went wrong')
      })
    return () => {
      cancelled = true
    }
  }, [load])
  return { data, error }
}

function Status({ error }: { error: string | null }) {
  return error ? (
    <p className="error" role="alert">
      {error}
    </p>
  ) : (
    <PageSkeleton />
  )
}

// A few plain sentences above a report; nothing when there is not enough data yet.
function Insights({ lines }: { lines: string[] }) {
  if (lines.length === 0) return null
  return (
    <section className="card insights" aria-label="Highlights">
      <ul>
        {lines.map((line) => (
          <li key={line}>{line}</li>
        ))}
      </ul>
    </section>
  )
}

function Tile({ label, value, note, negative }: { label: string; value: string; note?: string; negative?: boolean }) {
  return (
    <div className="card stat-tile">
      <p className="label">{label}</p>
      <p className={negative ? 'big negative' : 'big'}>{value}</p>
      {note && <p className="muted">{note}</p>}
    </div>
  )
}

function WeeklyReport() {
  const { data, error } = useLoad<WeeklyData>(loadWeekly)
  if (!data) return <Status error={error} />

  // Weeks before the first expense was logged say nothing, and would show as ₹0.
  const first = firstLogged(data)
  const rows = weekRows(data).filter((r) => r.current || (first !== null && r.end >= first))
  const thisWeek = rows.find((r) => r.current)
  // Weeks before the first cycle have no plan and would drag the average down with zeros.
  const past = rows.filter((r) => !r.current && r.planPaise > 0)
  const average = past.length > 0 ? past.reduce((t, r) => t + r.needsPaise + r.wantsPaise, 0) / past.length : null
  const spent = (r: (typeof rows)[number]) => r.needsPaise + r.wantsPaise

  return (
    <>
      <div className="stat-tiles">
        {thisWeek && (
          <Tile
            label="This week so far"
            value={formatPaiseShort(spent(thisWeek))}
            note={`Plan for the week ${formatPaiseShort(thisWeek.planPaise)}`}
            negative={spent(thisWeek) > thisWeek.planPaise && thisWeek.planPaise > 0}
          />
        )}
        {average !== null && (
          <Tile
            label={past.length === 1 ? 'Last week' : `Average of the last ${past.length} weeks`}
            value={formatPaiseShort(Math.round(average / 100) * 100)}
            note="Needs and wants"
          />
        )}
      </div>
      <ColumnChart
        title="Spending by week"
        subtitle="Monday to Sunday"
        legend={[
          { name: 'Needs', color: 'var(--need)' },
          { name: 'Wants', color: 'var(--want)' },
          { name: 'Weekly plan', color: 'var(--text)', marker: true },
        ]}
        columns={rows.map((r) => ({
          key: r.start,
          label: shortDate(r.start),
          strong: r.current,
          segments: [
            { key: 'needs', value: r.needsPaise, color: 'var(--need)' },
            { key: 'wants', value: r.wantsPaise, color: 'var(--want)' },
          ],
          plan: r.planPaise > 0 ? r.planPaise : undefined,
          topLabel: formatPaiseCompact(spent(r)),
          topNegative: r.planPaise > 0 && spent(r) > r.planPaise,
          ariaLabel: `Week of ${formatDate(r.start)}${r.current ? ' (this week so far)' : ''}: needs ${formatPaiseShort(r.needsPaise)}, wants ${formatPaiseShort(r.wantsPaise)}, plan ${formatPaiseShort(r.planPaise)}`,
          tooltip: {
            title: `${formatRange(r.start, r.end)}${r.current ? ' (so far)' : ''}`,
            lines: [
              `Needs ${formatPaiseShort(r.needsPaise)}`,
              `Wants ${formatPaiseShort(r.wantsPaise)}`,
              `Plan ${formatPaiseShort(r.planPaise)}`,
              ...(r.investedPaise > 0 ? [`Invested ${formatPaiseShort(r.investedPaise)}`] : []),
            ],
          },
        }))}
        table={{
          columns: ['Week', 'Needs', 'Wants', 'Plan', 'Invested'],
          rows: rows.map((r) => [
            formatRange(r.start, r.end),
            formatPaiseShort(r.needsPaise),
            formatPaiseShort(r.wantsPaise),
            formatPaiseShort(r.planPaise),
            formatPaiseShort(r.investedPaise),
          ]),
        }}
      >
        <p className="hint chart-note">
          The plan is your needs and wants budget spread evenly over each day of the cycle. Investments are savings, so
          they are not counted as spending.
        </p>
      </ColumnChart>
    </>
  )
}

function CycleReports({ view, openingPaise }: { view: 'monthly' | 'yearly' | 'savings'; openingPaise: number }) {
  const { data, error } = useLoad<CycleHistoryItem[]>(getAllCycles)
  if (!data) return <Status error={error} />
  if (view === 'monthly') return <MonthlyReport items={data} />
  if (view === 'savings')
    return (
      <>
        <SavingsNow />
        <SavingsReport items={data} openingPaise={openingPaise} />
      </>
    )
  return (
    <>
      <YearlyReport items={data} />
      <YearInReview items={data} />
    </>
  )
}

const MONTHS_SHOWN = 12

// One pay cycle is the app's month: it runs from one pay day to the day before the next.
const loadYearOfCategories = () => getCategoryTrends(MONTHS_SHOWN)

const arrow = (pct: number | null) => (pct === null || pct === 0 ? '' : pct > 0 ? '▲' : '▼')

// Month by month: tiles, a line of spending against the plan, saved each month, a category heatmap,
// what changed, and a plain list of every month.
function MonthlyReport({ items }: { items: CycleHistoryItem[] }) {
  const today = todayIst()
  // Cycles before the first one with expenses are from before you started logging: leave them out.
  const all = monthRows(items, today, MONTHS_SHOWN)
  const start = all.findIndex((r) => r.current || r.item.expenseCount > 0)
  const rows = start > 0 ? all.slice(start) : all
  const current = rows.find((r) => r.current)
  const finished = rows.filter((r) => r.counted)
  const last = finished.at(-1)
  const beforeLast = finished.at(-2)
  const averageSpent = finished.length > 1 ? finished.reduce((t, r) => t + r.spentPaise, 0) / finished.length : null
  const averageSaved = finished.length > 1 ? finished.reduce((t, r) => t + r.item.savedPaise, 0) / finished.length : null
  const rate = (r: MonthRow) => (r.counted ? savingsRate(r.item.savedPaise, r.incomePaise) : null)
  const short = (r: MonthRow) => r.month.split(' ')[0]
  const lastChange = last && beforeLast ? changePct(last.spentPaise, beforeLast.spentPaise) : null

  return (
    <>
      <CycleSummaryCard />
      <Insights lines={cycleInsights(items, today)} />
      <div className="stat-tiles">
        {current && (
          <Tile
            label={`${current.month} so far`}
            value={formatPaiseShort(current.spentPaise)}
            note={`Spent of ${formatPaiseShort(current.planPaise)} planned for needs and wants`}
            negative={current.spentPaise > current.planPaise}
          />
        )}
        {last && (
          <Tile
            label={`Spent in ${last.month}`}
            value={formatPaiseShort(last.spentPaise)}
            note={
              beforeLast && lastChange !== null
                ? `${arrow(lastChange)} ${Math.abs(lastChange)}% ${lastChange >= 0 ? 'more' : 'less'} than ${beforeLast.month}`
                : `Of ${formatPaiseShort(last.planPaise)} planned`
            }
          />
        )}
        {last && (
          <Tile
            label={`Saved in ${last.month}`}
            value={formatPaiseShort(last.item.savedPaise)}
            note={`${percent(rate(last))} of income · target ${formatPaiseShort(last.item.cycle.savingsPaise)}`}
            negative={last.item.savedPaise < 0}
          />
        )}
        {averageSpent !== null && averageSaved !== null && (
          <Tile
            label={`Average of ${finished.length} months`}
            value={formatPaiseShort(Math.round(averageSpent / 100) * 100)}
            note={`Spent a month; saved ${formatPaiseShort(Math.round(averageSaved / 100) * 100)}`}
          />
        )}
      </div>

      {rows.length < 2 ? (
        <NotYet title="Spending month by month">
          Shows once you have two months of spending.
          {current &&
            ` ${current.month} so far: ${formatPaiseShort(current.spentPaise)} of ${formatPaiseShort(current.planPaise)} planned.`}
        </NotYet>
      ) : (
      <LineChart
        title="Spending month by month"
        subtitle="Needs and wants against your plan"
        series={[
          // Finished months as a line; the month under way only joins it dotted, since it isn't over yet.
          { name: 'Spent', color: 'var(--want)', values: rows.map((r) => (r.current ? null : r.spentPaise)) },
          ...(current && rows.length > 1
            ? [
                {
                  name: `${current.month.split(' ')[0]} so far`,
                  color: 'var(--want)',
                  dashed: true,
                  dots: true,
                  values: rows.map((r, i) => (r.current || rows[i + 1]?.current ? r.spentPaise : null)),
                },
              ]
            : []),
          { name: 'Needs + wants plan', color: 'var(--muted)', values: rows.map((r) => r.planPaise), dashed: true },
        ]}
        points={rows.map((r) => ({
          key: r.item.cycle.periodStart,
          label: short(r),
          strong: r.current,
          open: r.current,
          ariaLabel: `${r.month}${r.current ? ' (so far)' : ''}: spent ${formatPaiseShort(r.spentPaise)} of ${formatPaiseShort(r.planPaise)} planned`,
          tooltip: {
            title: `${r.month}${r.current ? ' so far' : ''} · ${formatRange(r.item.cycle.periodStart, r.item.cycle.periodEnd)}`,
            lines: [
              `Spent ${formatPaiseShort(r.spentPaise)} of ${formatPaiseShort(r.planPaise)}`,
              `Needs ${formatPaiseShort(r.item.needsSpentPaise)} · wants ${formatPaiseShort(r.item.wantsSpentPaise)}`,
              ...(r.counted ? [`Saved ${formatPaiseShort(r.item.savedPaise)} (${percent(rate(r))})`] : []),
            ],
          },
        }))}
      >
      </LineChart>
      )}

      <ColumnChart
        title="Saved each month"
        subtitle="Finished months; red is a deficit"
        emptyText="Shows once a month with expenses has ended."
        legend={[
          { name: 'Saved', color: 'var(--save)' },
          { name: 'Deficit', color: 'var(--danger)' },
        ]}
        columns={finished.map((r) => ({
          key: r.item.cycle.periodStart,
          label: short(r),
          segments: [
            { key: 'saved', value: r.item.savedPaise, color: r.item.savedPaise < 0 ? 'var(--danger)' : 'var(--save)' },
          ],
          topLabel: `${percent(rate(r))}`,
          topNegative: r.item.savedPaise < 0,
          ariaLabel: `${r.month}: ${r.item.savedPaise < 0 ? 'deficit' : 'saved'} ${formatPaiseShort(Math.abs(r.item.savedPaise))}, ${percent(rate(r))} of income`,
          tooltip: {
            title: `${r.month} · ${formatRange(r.item.cycle.periodStart, r.item.cycle.periodEnd)}`,
            lines: [
              `${r.item.savedPaise < 0 ? 'Deficit' : 'Saved'} ${formatPaiseShort(Math.abs(r.item.savedPaise))}`,
              `${percent(rate(r))} of ${formatPaiseShort(r.incomePaise)} income`,
              `Target ${formatPaiseShort(r.item.cycle.savingsPaise)}`,
              ...(r.item.investedPaise > 0 ? [`Invested ${formatPaiseShort(r.item.investedPaise)}`] : []),
            ],
          },
        }))}
        table={{
          columns: ['Month', 'Saved', 'Saved %', 'Target'],
          rows: finished.map((r) => [
            r.month,
            formatPaiseShort(r.item.savedPaise),
            percent(rate(r)),
            formatPaiseShort(r.item.cycle.savingsPaise),
          ]),
        }}
      >
        <p className="hint chart-note">
          The percentage above each bar is how much of that month&apos;s income you kept.
        </p>
      </ColumnChart>

      <CategoryMonths />

      <MonthList rows={rows} rate={rate} />
    </>
  )
}

// A chart's card before there is enough to draw: its title and what it needs.
function NotYet({ title, children }: { title: string; children: ReactNode }) {
  return (
    <article className="card" aria-label={title}>
      <div className="card-head">
        <h2>{title}</h2>
      </div>
      <p className="muted">{children}</p>
    </article>
  )
}

// The category heatmap and what changed, from spending per category in each of the last 12 cycles.
function CategoryMonths() {
  const { data, error } = useLoad<CategoryTrends>(loadYearOfCategories)
  if (!data) return <Status error={error} />
  const today = todayIst()
  const summary = categoryTrends(data, today)
  const { cycles, categories, lastIndex, beforeIndex } = summary
  const spentIn = (i: number) => categories.reduce((t, c) => t + c.perCycle[i], 0)
  // From the first month with spending.
  const first = cycles.findIndex((_, i) => spentIn(i) > 0)
  if (first < 0 || categories.length === 0) return null
  const shown = cycles.map((_, i) => i).filter((i) => i >= first)
  // One month has nothing to compare with: every cell would be its own darkest.
  if (shown.length < 2) {
    return (
      <NotYet title="Categories month by month">
        Shows once you have two months of spending, so you can see which categories go up and down.
      </NotYet>
    )
  }
  const month = (i: number) => cycleMonth(cycles[i].periodStart, cycles[i].periodEnd)
  const rows = categories.slice(0, 10)
  const canCompare = lastIndex >= 0 && beforeIndex >= 0 && spentIn(lastIndex) > 0 && spentIn(beforeIndex) > 0
  const changes = canCompare ? categoryChanges(categories, lastIndex, beforeIndex) : []

  return (
    <>
      <article className="card heatmap-card" aria-labelledby="heat-title">
        <div className="chart-head">
          <h2 id="heat-title">Categories month by month</h2>
          <span className="muted">Darker is more, compared with that category&apos;s own biggest month</span>
        </div>
        <div className="heatmap-scroll">
          <table className="heatmap">
            <thead>
              <tr>
                <th scope="col">
                  <span className="visually-hidden">Category</span>
                </th>
                {shown.map((i) => (
                  <th key={cycles[i].periodStart} scope="col" className={i === summary.currentIndex ? 'now' : undefined}>
                    {month(i).split(' ')[0]}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((c) => {
                const max = Math.max(...shown.map((i) => c.perCycle[i]))
                return (
                  <tr key={c.key}>
                    <th scope="row">{c.name}</th>
                    {shown.map((i) => {
                      const value = c.perCycle[i]
                      const end = cycles[i].periodEnd < today ? cycles[i].periodEnd : today
                      return (
                        <td key={cycles[i].periodStart} className={`heat-${heatLevel(value, max)}`}>
                          {value > 0 ? (
                            <Link
                              to={categoryExpensesLink(c, cycles[i].periodStart, end)}
                              aria-label={`${c.name}, ${month(i)}: ${formatPaiseShort(value)}`}
                              title={`${c.name}, ${month(i)}: ${formatPaiseShort(value)}`}
                            >
                              {formatPaiseCompact(value)}
                            </Link>
                          ) : (
                            <span aria-label={`${c.name}, ${month(i)}: nothing`}>·</span>
                          )}
                        </td>
                      )
                    })}
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
        {categories.length > rows.length && (
          <p className="hint chart-note">
            Your {rows.length} biggest categories. Tap a month to see its expenses.
          </p>
        )}
      </article>

      <article className="card" aria-labelledby="changed-title">
        <div className="card-head">
          <div>
            <h2 id="changed-title">What changed</h2>
            <p className="muted">
              {canCompare ? `${month(lastIndex)} against ${month(beforeIndex)}` : 'Shows once two months have ended'}
            </p>
          </div>
        </div>
        {canCompare && changes.length === 0 && <p className="muted">Every category spent the same.</p>}
        {changes.length > 0 && (
          <ul className="changes" aria-label="Biggest changes by category">
            {changes.map((c) => (
              <li key={c.key} className={c.diffPaise > 0 ? 'up' : 'down'}>
                <span className="name">{c.name}</span>
                <span className="move">
                  {c.diffPaise > 0 ? '▲' : '▼'} {formatPaiseShort(Math.abs(c.diffPaise))}
                  {c.pct !== null && ` (${c.pct > 0 ? '+' : ''}${c.pct}%)`}
                </span>
                <span className="muted small">
                  {formatPaiseShort(c.beforePaise)} → {formatPaiseShort(c.nowPaise)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </article>
    </>
  )
}

// Every month as a row: spent against plan, the change from the month before, and what it saved.
function MonthList({ rows, rate }: { rows: MonthRow[]; rate: (r: MonthRow) => number | null }) {
  const newest = [...rows].reverse()
  return (
    <article className="card" aria-labelledby="months-title">
      <div className="card-head">
        <h2 id="months-title">Every month</h2>
      </div>
      <div className="heatmap-scroll">
        <table className="month-list">
          <thead>
            <tr>
              <th scope="col">Month</th>
              <th scope="col" className="num">
                Spent
              </th>
              <th scope="col" className="num">
                vs before
              </th>
              <th scope="col" className="num">
                Saved
              </th>
            </tr>
          </thead>
          <tbody>
            {newest.map((r, k) => {
              const before = newest[k + 1]
              const change = before ? changePct(r.spentPaise, before.spentPaise) : null
              return (
                <tr key={r.item.cycle.periodStart} className={r.current ? 'now' : undefined}>
                  <th scope="row">
                    {r.month}
                    {r.current && <span className="muted small"> so far</span>}
                  </th>
                  <td className="num">
                    <strong className={r.spentPaise > r.planPaise ? 'negative' : undefined}>
                      {formatPaiseShort(r.spentPaise)}
                    </strong>
                    <span className="muted small of-plan"> of {formatPaiseCompact(r.planPaise)}</span>
                  </td>
                  <td className={`num ${change !== null && !r.current ? (change > 0 ? 'up' : 'down') : ''}`}>
                    {change === null || r.current ? '–' : `${arrow(change)} ${Math.abs(change)}%`}
                  </td>
                  <td className="num">
                    {r.counted ? (
                      <>
                        <span className={r.item.savedPaise < 0 ? 'negative' : undefined}>
                          {formatPaiseCompact(r.item.savedPaise)}
                        </span>
                        <span className="muted small"> {percent(rate(r))}</span>
                      </>
                    ) : (
                      '–'
                    )}
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>
    </article>
  )
}

function YearlyReport({ items }: { items: CycleHistoryItem[] }) {
  const rows = yearRows(items, todayIst())
  const thisYear = Number(todayIst().slice(0, 4))
  return (
    <>
      <div className="stat-tiles">
        {rows
          .filter((r) => r.year === thisYear)
          .map((r) => (
            <Tile
              key={r.year}
              label={`${r.year} so far`}
              value={formatPaiseShort(r.savedPaise)}
              note={
                r.savedCycles === 0
                  ? 'Saved shows once a cycle with expenses has ended'
                  : `Saved in ${r.savedCycles} finished ${r.savedCycles === 1 ? 'cycle' : 'cycles'}; income ${formatPaiseShort(r.incomePaise)}`
              }
              negative={r.savedPaise < 0}
            />
          ))}
      </div>
      <ColumnChart
        title="By year"
        subtitle="Needs and wants spent; cycles count in the year they start"
        legend={[
          { name: 'Needs', color: 'var(--need)' },
          { name: 'Wants', color: 'var(--want)' },
        ]}
        columns={rows.map((r) => ({
          key: String(r.year),
          label: String(r.year),
          strong: r.year === thisYear,
          segments: [
            { key: 'needs', value: r.needsPaise, color: 'var(--need)' },
            { key: 'wants', value: r.wantsPaise, color: 'var(--want)' },
          ],
          // Spent, like the bar under it; saved is in the tile, the tooltip and the table.
          topLabel: formatPaiseCompact(r.needsPaise + r.wantsPaise),
          ariaLabel: `${r.year}: income ${formatPaiseShort(r.incomePaise)}, needs ${formatPaiseShort(r.needsPaise)}, wants ${formatPaiseShort(r.wantsPaise)}, saved ${formatPaiseShort(r.savedPaise)}`,
          tooltip: {
            title: `${r.year} · ${r.cycles} ${r.cycles === 1 ? 'cycle' : 'cycles'}`,
            lines: [
              `Income ${formatPaiseShort(r.incomePaise)}`,
              `Needs ${formatPaiseShort(r.needsPaise)}`,
              `Wants ${formatPaiseShort(r.wantsPaise)}`,
              `Saved ${formatPaiseShort(r.savedPaise)}`,
              ...(r.investedPaise > 0 ? [`Invested ${formatPaiseShort(r.investedPaise)}`] : []),
            ],
          },
        }))}
        table={{
          columns: ['Year', 'Cycles', 'Income', 'Needs', 'Wants', 'Saved', 'Invested'],
          rows: rows.map((r) => [
            String(r.year),
            String(r.cycles),
            formatPaiseShort(r.incomePaise),
            formatPaiseShort(r.needsPaise),
            formatPaiseShort(r.wantsPaise),
            formatPaiseShort(r.savedPaise),
            formatPaiseShort(r.investedPaise),
          ]),
        }}
      />
    </>
  )
}

// Years that have cycles, newest first. January shows last year's review until this year has a
// finished cycle with expenses, since one unfinished cycle says little.
function reviewYears(items: CycleHistoryItem[], today: string): { years: number[]; initial: number } {
  const years = [...new Set(items.map((i) => Number(i.cycle.periodStart.slice(0, 4))))].sort((a, b) => b - a)
  const thisYear = Number(today.slice(0, 4))
  const thisYearCounted = items.some(
    (i) => i.cycle.periodStart.startsWith(String(thisYear)) && i.cycle.periodEnd < today && i.expenseCount > 0,
  )
  const initial = !thisYearCounted && years.includes(thisYear - 1) ? thisYear - 1 : (years[0] ?? thisYear)
  return { years, initial }
}

function YearInReview({ items }: { items: CycleHistoryItem[] }) {
  const today = todayIst()
  const { years, initial } = reviewYears(items, today)
  const [year, setYear] = useState(initial)
  const id = useId()
  if (years.length === 0) return null
  return (
    <article className="card year-review" aria-labelledby={`${id}-title`}>
      <div className="card-head">
        <h2 id={`${id}-title`}>Year in review</h2>
        <label className="visually-hidden" htmlFor={`${id}-year`}>
          Year
        </label>
        <select id={`${id}-year`} value={year} onChange={(e) => setYear(Number(e.target.value))}>
          {years.map((y) => (
            <option key={y} value={y}>
              {y}
            </option>
          ))}
        </select>
      </div>
      {/* A new year loads afresh, so an answer for the previous choice can never show under it. */}
      <YearReviewBody key={year} year={year} items={items} today={today} />
    </article>
  )
}

function YearReviewBody({ year, items, today }: { year: number; items: CycleHistoryItem[]; today: string }) {
  const { data, error } = useLoad(useCallback(() => getYearReport(year), [year]))
  if (!data) return <Status error={error} />
  const review = yearReview(items, data.rows, year, today)
  if (!review) return <p className="muted">No pay cycles started in {year}.</p>
  const top = review.categories.slice(0, 5)
  return (
    <>
      <p className="muted">
        {review.complete ? '' : 'So far: '}
        {review.cycles} pay {review.cycles === 1 ? 'cycle' : 'cycles'}, {formatRange(review.from, review.to)}
      </p>
      <div className="stat-tiles">
        <Tile label="Income" value={formatPaiseShort(review.incomePaise)} note="Salary and bonuses" />
        <Tile
          label="Needs and wants"
          value={formatPaiseShort(review.needsPaise + review.wantsPaise)}
          note={`Needs ${formatPaiseShort(review.needsPaise)} · wants ${formatPaiseShort(review.wantsPaise)}`}
        />
        <Tile
          label="Saved"
          value={review.savingsRatePct === null ? '–' : formatPaiseShort(review.savedPaise)}
          note={
            review.savingsRatePct === null
              ? 'Shows once a cycle with expenses has ended'
              : `${review.savingsRatePct}% of income in ${review.savedCycles} finished ${review.savedCycles === 1 ? 'cycle' : 'cycles'}`
          }
          negative={review.savedPaise < 0}
        />
        <Tile label="Invested" value={formatPaiseShort(review.investedPaise)} note="Part of what you saved" />
      </div>
      <ul className="review-lines">
        {yearReviewLines(review).map((line) => (
          <li key={line}>{line}</li>
        ))}
      </ul>
      {top.length > 0 && (
        <>
          <h3 className="review-subtitle">Where it went in {year}</h3>
          <CategoryBars
            title={`Top categories in ${year}`}
            compareLabel=""
            totalPaise={review.categoriesTotalPaise}
            rows={top.map((c) => ({
              key: c.key,
              name: c.name,
              type: c.type,
              amountPaise: c.spentPaise,
              comparePaise: null,
              href: categoryExpensesLink(c, review.from, review.to),
            }))}
          />
        </>
      )}
    </>
  )
}

type SavingsData = { current: CycleReport; expenses: Expense[]; goals: GoalsOverview | null }

async function loadSavingsNow(): Promise<SavingsData> {
  const current = await getCurrentReport()
  const to = current.cycle.periodEnd < todayIst() ? current.cycle.periodEnd : todayIst()
  const [expenses, goals] = await Promise.all([
    allExpenses(current.cycle.periodStart, to).catch(() => []),
    listGoals().catch(() => null),
  ])
  return { current, expenses, goals }
}

// The cycle under way: what it is likely to save, what that adds up to over a year, how much of it
// is invested, and whether it covers the goals.
function SavingsNow() {
  const { data, error } = useLoad(loadSavingsNow)
  if (!data) return <Status error={error} />
  const { current, expenses, goals } = data
  const p = projection(current, expenses)
  const target = current.savings.plannedPaise
  const likely = p.projectedSavedPaise
  const soFar = current.savings.savedPaise
  const invested = current.savings.investedPaise
  const rate = (paise: number) => (p.incomePaise > 0 ? Math.round((paise * 100) / p.incomePaise) : 0)
  const month = cycleMonth(current.cycle.periodStart, current.cycle.periodEnd)
  const goalNeed = goals && goals.goals.some((g) => g.status === 'ACTIVE') ? goals.perCyclePaise : null
  return (
    <div className="overview-report">
      <section className="card report-hero" aria-label="This cycle so far">
        <p className="label">This cycle so far · {month}</p>
        {likely !== null ? (
          <>
            <p className="hero-number">
              {formatPaiseShort(likely)} <span className="muted">likely saved by {formatDate(current.cycle.periodEnd)}</span>
            </p>
            <p className={likely >= target ? 'hero-pace' : 'hero-pace over'}>
              {rate(likely)}% of your income.{' '}
              {likely >= target
                ? `That beats your ${formatPaiseShort(target)} target by ${formatPaiseShort(likely - target)}.`
                : `${formatPaiseShort(target - likely)} short of your ${formatPaiseShort(target)} target: spend about ${formatPaiseShort(Math.ceil((target - likely) / Math.max(1, current.days.remaining + 1) / 100) * 100)} less a day to reach it.`}
            </p>
          </>
        ) : (
          <p className="hero-number">
            {formatPaiseShort(soFar)} <span className="muted">left if you stop spending now</span>
          </p>
        )}
        <div className="hero-compare">
          <div className="change">
            <p className="label">If you stop spending now</p>
            <p className="num big-ish">{formatPaiseShort(soFar)}</p>
            <p className="muted small">Not counted in the totals until the cycle ends</p>
          </div>
          {likely !== null && (
            <div className="change">
              <p className="label">A year at this pace</p>
              <p className="num big-ish">{formatPaiseShort(Math.round((likely * 12) / 100_000) * 100_000)}</p>
              <p className="muted small">If every cycle went like this one</p>
            </div>
          )}
          <div className="change">
            <p className="label">Invested this cycle</p>
            <p className="num big-ish">{formatPaiseShort(invested)}</p>
            <p className="muted small">
              {invested > 0 && soFar > 0 ? `${Math.round((invested * 100) / soFar)}% of what you've kept so far` : 'Log an investment to see it here'}
            </p>
          </div>
        </div>
      </section>
      {goalNeed !== null && goals && (
        <section className="card goals-link" aria-label="Goals">
          <div>
            <p className="label">Saving goals</p>
            <p>
              Your goals need <strong>{formatPaiseShort(goalNeed)}</strong> a cycle.{' '}
              {likely !== null &&
                (likely >= goalNeed
                  ? `This cycle's likely saving covers it, with ${formatPaiseShort(likely - goalNeed)} to spare.`
                  : `This cycle's likely saving covers ${Math.max(0, Math.round((likely * 100) / goalNeed))}% of it.`)}
            </p>
          </div>
          <Link className="button secondary" to="/goals">
            See goals
          </Link>
        </section>
      )}
    </div>
  )
}

function SavingsReport({ items, openingPaise }: { items: CycleHistoryItem[]; openingPaise: number }) {
  const summary = savingsSummary(items, todayIst(), openingPaise)
  const { rows } = summary
  const average = rows.length > 0 ? summary.totalSavedPaise / rows.length : null
  const totalIncome = rows.reduce((t, { item }) => t + incomeOf(item.cycle), 0)

  return (
    <>
      <Insights lines={cycleInsights(items, todayIst())} />
      <div className="stat-tiles">
        {openingPaise > 0 && (
          <Tile
            label="Total savings"
            value={formatPaiseShort(summary.totalWithOpeningPaise)}
            note={`Your opening balance of ${formatPaiseShort(openingPaise)} plus what finished cycles saved`}
            negative={summary.totalWithOpeningPaise < 0}
          />
        )}
        {rows.length > 0 && (
        <Tile
          label="Saved in finished cycles"
          value={formatPaiseShort(summary.totalSavedPaise)}
          note={
            rows.length === 0
              ? 'Shows up once a cycle with expenses has ended'
              : `${percent(savingsRate(summary.totalSavedPaise, totalIncome))} of income over ${rows.length} ${rows.length === 1 ? 'cycle' : 'cycles'}`
          }
          negative={summary.totalSavedPaise < 0}
        />
        )}
        {average !== null && (
          <Tile
            label="Average per cycle"
            value={formatPaiseShort(Math.round(average / 100) * 100)}
            negative={average < 0}
          />
        )}
        {rows.length > 0 && <Tile label="Of which invested" value={formatPaiseShort(summary.totalInvestedPaise)} />}
      </div>
      <ColumnChart
        title="Saved per cycle"
        subtitle={
          rows.length > 0
            ? `Running total ${formatPaiseShort(summary.totalWithOpeningPaise)}${openingPaise > 0 ? ' with your opening balance' : ''}`
            : undefined
        }
        emptyText="No finished cycles with expenses yet. Your first one appears here after the current cycle ends."
        legend={[
          { name: 'Saved', color: 'var(--save)' },
          { name: 'Deficit', color: 'var(--danger)' },
        ]}
        columns={rows.map(({ item, runningPaise }) => ({
          key: item.cycle.periodStart,
          label: shortDate(item.cycle.periodStart),
          segments: [
            {
              key: 'saved',
              value: item.savedPaise,
              color: item.savedPaise < 0 ? 'var(--danger)' : 'var(--save)',
            },
          ],
          topLabel: formatPaiseCompact(item.savedPaise),
          topNegative: item.savedPaise < 0,
          ariaLabel: `${formatRange(item.cycle.periodStart, item.cycle.periodEnd)}: ${item.savedPaise < 0 ? 'deficit' : 'saved'} ${formatPaiseShort(Math.abs(item.savedPaise))}, running total ${formatPaiseShort(runningPaise)}`,
          tooltip: {
            title: formatRange(item.cycle.periodStart, item.cycle.periodEnd),
            lines: [
              `${item.savedPaise < 0 ? 'Deficit' : 'Saved'} ${formatPaiseShort(Math.abs(item.savedPaise))} (${percent(savingsRate(item.savedPaise, incomeOf(item.cycle)))} of income)`,
              `Running total ${formatPaiseShort(runningPaise)}`,
              ...(item.investedPaise > 0 ? [`Invested ${formatPaiseShort(item.investedPaise)}`] : []),
            ],
          },
        }))}
        table={{
          columns: ['Cycle', 'Income', 'Saved', 'Saved %', 'Invested', 'Running total'],
          rows: rows.map(({ item, runningPaise }) => [
            formatRange(item.cycle.periodStart, item.cycle.periodEnd),
            formatPaiseShort(incomeOf(item.cycle)),
            formatPaiseShort(item.savedPaise),
            percent(savingsRate(item.savedPaise, incomeOf(item.cycle))),
            formatPaiseShort(item.investedPaise),
            formatPaiseShort(runningPaise),
          ]),
        }}
      >
        {summary.skipped > 0 && (
          <p className="hint chart-note">
            {summary.skipped} finished {summary.skipped === 1 ? 'cycle has' : 'cycles have'} no expenses logged, so{' '}
            {summary.skipped === 1 ? 'it is' : 'they are'} left out instead of counting the whole salary as saved.
          </p>
        )}
      </ColumnChart>
    </>
  )
}

function CategoryReport() {
  const { data, error } = useLoad<CategoryTrends>(loadTrends)
  if (!data) return <Status error={error} />

  const summary = categoryTrends(data, todayIst())
  const { cycles, categories, currentIndex, lastIndex, beforeIndex } = summary
  const month = (i: number) => cycleMonth(cycles[i].periodStart, cycles[i].periodEnd)
  const finished = cycles.flatMap((_, i) => (i !== currentIndex ? [i] : []))
  const average = (perCycle: number[]) =>
    finished.length > 0 ? finished.reduce((t, i) => t + perCycle[i], 0) / finished.length : null

  const columns = ['Category']
  if (currentIndex >= 0) columns.push(`${month(currentIndex)} so far`)
  if (lastIndex >= 0) columns.push(month(lastIndex))
  if (beforeIndex >= 0) columns.push(month(beforeIndex), 'Change')
  if (finished.length > 1) columns.push(`Average of ${finished.length}`)

  const table = {
    columns,
    rows: categories.map((c) => {
      const cells = [c.archived ? `${c.name} (archived)` : c.name]
      if (currentIndex >= 0) cells.push(formatPaiseShort(c.perCycle[currentIndex]))
      if (lastIndex >= 0) cells.push(formatPaiseShort(c.perCycle[lastIndex]))
      if (beforeIndex >= 0) {
        cells.push(
          formatPaiseShort(c.perCycle[beforeIndex]),
          signedPercent(changePct(c.perCycle[lastIndex], c.perCycle[beforeIndex])),
        )
      }
      const avg = average(c.perCycle)
      if (finished.length > 1 && avg !== null) cells.push(formatPaiseShort(Math.round(avg / 100) * 100))
      return cells
    }),
  }
  // One cycle as bars, side by side with the cycle before: the last finished one (or this one so far).
  const spentIn = (i: number) => (i >= 0 ? categories.reduce((t, c) => t + c.perCycle[i], 0) : 0)
  // A finished cycle with nothing logged (before you started) says nothing: show this one instead.
  const shown = lastIndex >= 0 && spentIn(lastIndex) > 0 ? lastIndex : currentIndex
  const compared = shown === lastIndex && spentIn(beforeIndex) > 0 ? beforeIndex : -1

  return (
    <>
      <Insights lines={categoryInsights(summary)} />
      {shown >= 0 && categories.length > 0 && (
        <article className="card" aria-labelledby="bars-title">
          <div className="card-head">
            <h2 id="bars-title">
              {month(shown)}
              {shown === currentIndex ? ' so far' : ''}
            </h2>
            <span className="muted">Needs and wants by category</span>
          </div>
          <CategoryBars
            title={`Spending by category, ${month(shown)}`}
            compareLabel={compared >= 0 ? `vs ${month(compared)}` : ''}
            rows={categories
              .filter((c) => c.perCycle[shown] > 0)
              .sort((a, b) => b.perCycle[shown] - a.perCycle[shown])
              .map((c) => ({
                key: c.key,
                name: c.name,
                type: c.type,
                amountPaise: c.perCycle[shown],
                comparePaise: compared >= 0 ? c.perCycle[compared] : null,
                href: categoryExpensesLink(
                  c,
                  cycles[shown].periodStart,
                  cycles[shown].periodEnd < todayIst() ? cycles[shown].periodEnd : todayIst(),
                ),
              }))}
          />
          <p className="hint chart-note">
            Each cycle is named after the month most of it falls in. Investments are savings, so they are left out.
          </p>
          <ChartTable {...table} />
        </article>
      )}
    </>
  )
}

// The current cycle and the one before it: the first for the statement, the second to compare with.
// A brand-new account has no earlier cycle (404); that only removes the comparisons.
function loadThisCycle(): Promise<{ current: CycleReport; previous: CycleReport | null }> {
  return getCurrentReport().then((current) =>
    getReportForDate(addDays(current.cycle.periodStart, -1))
      .catch((e: unknown) => {
        if (e instanceof ApiError && e.status === 404) return null
        throw e
      })
      .then((previous) => ({ current, previous })),
  )
}

// "▲ 12% vs day 11 last cycle". Spending more is the warning colour; the arrow and the words carry
// the meaning, so colour is never the only signal.
function Pace({ pace }: { pace: PaceComparison | null }) {
  if (!pace || (pace.nowPaise === 0 && pace.thenPaise === 0)) return null
  const by = `by day ${pace.day} last cycle`
  if (pace.pct === null) return <span className="pace up">Nothing spent {by}</span>
  if (pace.pct === 0) return <span className="pace">Same as {by}</span>
  return (
    <span className={`pace ${pace.pct > 0 ? 'up' : 'down'}`}>
      {pace.pct > 0 ? '▲' : '▼'} {Math.abs(pace.pct)}% {pace.pct > 0 ? 'more' : 'less'} than {by} (
      {formatPaiseShort(pace.thenPaise)})
    </span>
  )
}

function StatementRow({
  label,
  value,
  note,
  children,
}: {
  label: string
  value: string
  note?: string
  children?: ReactNode
}) {
  return (
    <div className="statement-row">
      <dt>{label}</dt>
      <dd>
        <strong className="num">{value}</strong>
        {note && <span className="muted">{note}</span>}
        {children}
      </dd>
    </div>
  )
}

type Overview = {
  current: CycleReport
  previous: CycleReport | null
  weekly: WeeklyData | null
  recurring: RecurringExpense[]
  expenses: Expense[]
}

// Everything the first page needs. The extras (weeks, recurring, expenses) only add detail, so a
// failure there leaves them out instead of failing the page.
async function loadOverview(): Promise<Overview> {
  const { current, previous } = await loadThisCycle()
  const to = current.cycle.periodEnd < todayIst() ? current.cycle.periodEnd : todayIst()
  const [weekly, recurring, expenses] = await Promise.all([
    getWeekly(WEEKS).catch(() => null),
    listRecurring().catch(() => []),
    allExpenses(current.cycle.periodStart, to).catch(() => []),
  ])
  return { current, previous, weekly, recurring, expenses }
}

async function allExpenses(from: string, to: string): Promise<Expense[]> {
  const items: Expense[] = []
  for (let page = 0; page < 10; page++) {
    const result = await listExpenses({ from, to, page, size: 100 })
    items.push(...result.items)
    if (page + 1 >= result.totalPages) break
  }
  return items
}

type Kind = 'ALL' | 'NEED' | 'WANT'
const KINDS: { value: Kind; label: string }[] = [
  { value: 'ALL', label: 'All' },
  { value: 'NEED', label: 'Needs' },
  { value: 'WANT', label: 'Wants' },
]

// Colours follow the category's rank in all spending, so a category keeps its colour whichever group is shown.
const DONUT_SHOWN = 5

function WhereItWent({ current, month }: { current: CycleReport; month: string }) {
  const [kind, setKind] = useState<Kind>('ALL')
  const name = useId()
  const shares = categoryShares(current, null)
  const colour = new Map(shares.map((s, i) => [s.key, i < DONUT_SHOWN ? SLICE_COLORS[i] : 'var(--slate)']))
  const shown = shares.filter((s) => kind === 'ALL' || s.type === kind)
  const total = shown.reduce((t, s) => t + s.spentPaise, 0)
  const all = shares.reduce((t, s) => t + s.spentPaise, 0)
  const cycle = current.cycle
  const to = cycle.periodEnd < todayIst() ? cycle.periodEnd : todayIst()
  return (
    <article className="card where-went" aria-labelledby="went-title">
      <div className="card-head">
        <div>
          <h2 id="went-title">Where it went</h2>
          <p className="muted">Tap a category to see its expenses.</p>
        </div>
        <fieldset className="mini-switch">
          <legend className="visually-hidden">Show</legend>
          {KINDS.map((k) => (
            <label key={k.value}>
              <input type="radio" name={name} checked={kind === k.value} onChange={() => setKind(k.value)} />
              {k.label}
            </label>
          ))}
        </fieldset>
      </div>
      {shown.length === 0 ? (
        <p className="muted">
          {all === 0 ? (
            <>
              Nothing spent on needs or wants yet this cycle. <Link to="/add">Add an expense</Link>
            </>
          ) : (
            `No ${kind === 'NEED' ? 'needs' : 'wants'} yet this cycle.`
          )}
        </p>
      ) : (
        <div className="donut-layout">
          <Donut size={168} thickness={22} slices={shown.map((s) => ({ key: s.key, value: s.spentPaise, color: colour.get(s.key)! }))}>
            <small>{kind === 'ALL' ? 'Spent' : kind === 'NEED' ? 'Needs' : 'Wants'}</small>
            <strong>{formatPaiseCompact(total)}</strong>
          </Donut>
          <ul className="donut-legend linked" aria-label={`Spending by category, ${month}`}>
            {shown.map((s) => (
              <li key={s.key}>
                <Link to={categoryExpensesLink(s, cycle.periodStart, to)}>
                  <span className="dot" style={{ '--c': colour.get(s.key) } as CSSProperties} aria-hidden="true" />
                  <span className="name">{s.name}</span>
                  <span className="value">{formatPaiseShort(s.spentPaise)}</span>
                  <span className="share">{all > 0 ? Math.round((s.spentPaise * 100) / all) : 0}% of the total</span>
                </Link>
              </li>
            ))}
          </ul>
        </div>
      )}
    </article>
  )
}

function Ring({ label, used, of, note, color, over }: { label: string; used: number; of: number; note: string; color: string; over?: boolean }) {
  const pct = of > 0 ? Math.round((used * 100) / of) : 0
  const r = 34
  const c = 2 * Math.PI * r
  return (
    <div className="split-ring">
      <svg viewBox="0 0 84 84" width="84" height="84" role="img" aria-label={`${label}: ${pct}% ${note}`}>
        <circle cx="42" cy="42" r={r} className="track" />
        <circle
          cx="42"
          cy="42"
          r={r}
          className="fill"
          style={{ stroke: over ? 'var(--danger)' : color }}
          strokeDasharray={`${(c * Math.min(100, pct)) / 100} ${c}`}
          transform="rotate(-90 42 42)"
        />
        <text x="42" y="47" textAnchor="middle">
          {pct}%
        </text>
      </svg>
      <p className="ring-label">{label}</p>
      <p className="muted small">{note}</p>
    </div>
  )
}

function SplitRings({ current, expenses }: { current: CycleReport; expenses: Expense[] }) {
  const p = projection(current, expenses)
  const { needs, wants, savings } = current
  const saving = p.projectedSavedPaise ?? savings.savedPaise
  return (
    <article className="card split-card" aria-labelledby="split-title">
      <div className="card-head">
        <div>
          <h2 id="split-title">Your plan so far</h2>
          <p className="muted">
            Day {p.day} of {p.totalDays}: {Math.round((p.day * 100) / p.totalDays)}% of the cycle has gone.
          </p>
        </div>
      </div>
      <div className="split-rings">
        <Ring
          label="Needs"
          used={needs.spentPaise}
          of={needs.allocatedPaise}
          note={`${formatPaiseShort(needs.spentPaise)} of ${formatPaiseShort(needs.allocatedPaise)}`}
          color="var(--need)"
          over={needs.overspent}
        />
        <Ring
          label="Wants"
          used={wants.spentPaise}
          of={wants.allocatedPaise}
          note={`${formatPaiseShort(wants.spentPaise)} of ${formatPaiseShort(wants.allocatedPaise)}`}
          color="var(--want)"
          over={wants.overspent}
        />
        <Ring
          label={p.projectedSavedPaise !== null ? 'Savings, likely' : 'Savings'}
          used={Math.max(0, saving)}
          of={savings.plannedPaise}
          note={`${formatPaiseShort(saving)} of ${formatPaiseShort(savings.plannedPaise)} target`}
          color="var(--save)"
          over={saving < 0}
        />
      </div>
    </article>
  )
}

function Headline({ data, month }: { data: Overview; month: string }) {
  const p = projection(data.current, data.expenses)
  const week = data.weekly ? weekComparison(data.weekly) : null
  const pace = samePointLastCycle(data.current, data.previous, 'BOTH')
  const over = p.projectedPaise !== null && p.projectedPaise > p.planPaise
  return (
    <section className="card report-hero" aria-label="Summary">
      <p className="label">{month} cycle · day {p.day} of {p.totalDays}</p>
      <p className="hero-number">
        {formatPaiseShort(p.spentPaise)} <span className="muted">spent on needs and wants</span>
      </p>
      {p.projectedPaise !== null && p.day < p.totalDays && (
        <p className={over ? 'hero-pace over' : 'hero-pace'}>
          At this pace about <strong>{formatPaiseShort(p.projectedPaise)}</strong> by {formatDate(data.current.cycle.periodEnd)}
          {over
            ? `, ${formatPaiseShort(p.projectedPaise - p.planPaise)} over your ${formatPaiseShort(p.planPaise)} plan.`
            : `, within your ${formatPaiseShort(p.planPaise)} plan.`}
          {oneOffs(data.current, data.expenses) > 0 && (
            <span className="small"> Big one-off payments, like rent, are counted once.</span>
          )}
        </p>
      )}
      <div className="hero-compare">
        {week && (
          <Change
            label="This week"
            now={week.thisWeekPaise}
            then={week.sameDaysLastWeekPaise}
            pct={week.pct}
            against="the same days last week"
          />
        )}
        {pace && pace.thenPaise > 0 && (
          <Change label="This cycle" now={pace.nowPaise} then={pace.thenPaise} pct={pace.pct} against={`day ${pace.day} last cycle`} />
        )}
        {week && <Change label="Last week" now={week.lastWeekPaise} />}
      </div>
    </section>
  )
}

function Change({ label, now, then, pct, against }: { label: string; now: number; then?: number; pct?: number | null; against?: string }) {
  return (
    <div className="change">
      <p className="label">{label}</p>
      <p className="num big-ish">{formatPaiseShort(now)}</p>
      {then !== undefined && (
        <p className={`pace ${pct === null || pct === undefined || pct === 0 ? '' : pct > 0 ? 'up' : 'down'}`}>
          {pct === null || pct === undefined
            ? `Nothing by ${against}`
            : pct === 0
              ? `Same as ${against}`
              : `${pct > 0 ? '▲' : '▼'} ${Math.abs(pct)}% vs ${against} (${formatPaiseShort(then)})`}
        </p>
      )}
    </div>
  )
}

function SavingChances({ data }: { data: Overview }) {
  const chances = savingChances(data.current, data.recurring, data.expenses)
  return (
    <article className="card" aria-labelledby="save-title">
      <div className="card-head">
        <h2 id="save-title">Where you can save</h2>
      </div>
      {chances.length === 0 ? (
        <p className="muted">Nothing stands out: your wants are on plan and none are bought very often.</p>
      ) : (
        <ul className="chances">
          {chances.map((c) => (
            <li key={c.key}>
              <p className="chance-title">
                <strong>{c.title}</strong>
                <span className="keep">keep ~{formatPaiseShort(c.savesPaise)}</span>
              </p>
              <p className="muted">{c.detail}</p>
            </li>
          ))}
        </ul>
      )}
    </article>
  )
}

const METHOD_LABELS: Record<string, string> = Object.fromEntries(PAYMENT_METHODS.map((m) => [m.value, m.label]))

// Needs and wants this cycle by how they were paid; only once some expense says.
function HowYouPaid({ expenses }: { expenses: Expense[] }) {
  const rows = paymentBreakdown(expenses)
  if (rows.length === 0) return null
  const max = Math.max(...rows.map((r) => r.totalPaise), 1)
  return (
    <article className="card" aria-labelledby="paid-title">
      <div className="card-head">
        <div>
          <h2 id="paid-title">How you paid</h2>
          <p className="muted">Needs and wants this cycle</p>
        </div>
      </div>
      <ul className="paid-list" aria-label="Spending by payment method">
        {rows.map((r) => (
          <li key={r.method ?? 'none'}>
            <span className="name">{r.method ? METHOD_LABELS[r.method] : 'Not set'}</span>
            <span className="num">
              {formatPaiseShort(r.totalPaise)} <span className="muted small">{r.sharePct}%</span>
            </span>
            <span className="bar" aria-hidden="true">
              <span
                className={r.method ? 'fill' : 'fill none'}
                style={{ width: `${(r.totalPaise / max) * 100}%` }}
              />
            </span>
            <span className="muted small">
              {r.count} {r.count === 1 ? 'expense' : 'expenses'}
            </span>
          </li>
        ))}
      </ul>
    </article>
  )
}

function TopExpenses({ data }: { data: Overview }) {
  const top = topExpenses(data.expenses)
  const names = new Map(data.current.categories.map((c) => [c.categoryId, c.name]))
  return (
    <article className="card" aria-labelledby="top-title">
      <div className="card-head">
        <h2 id="top-title">Biggest expenses</h2>
        <Link to="/expenses">All expenses</Link>
      </div>
      {top.length === 0 ? (
        <p className="muted">None yet this cycle.</p>
      ) : (
        <ol className="top-list">
          {top.map((e) => (
            <li key={e.id}>
              <span className="what">
                <strong>{e.description || names.get(e.categoryId) || 'Expense'}</strong>
                <span className="muted small">
                  {names.get(e.categoryId) ?? ''} · {shortDate(e.expenseDate)}
                </span>
              </span>
              <span className="num">{formatPaiseShort(e.amountPaise)}</span>
            </li>
          ))}
        </ol>
      )}
    </article>
  )
}

function Weekdays({ weekly }: { weekly: WeeklyData }) {
  const rows = byWeekday(weekly)
  const covered = daysCovered(weekly)
  const max = Math.max(...rows.map((r) => r.averagePaise), 1)
  const top = rows.reduce((a, b) => (b.averagePaise > a.averagePaise ? b : a))
  return (
    <article className="card" aria-labelledby="weekday-title">
      <div className="card-head">
        <div>
          <h2 id="weekday-title">By day of the week</h2>
          <p className="muted">Average needs and wants a day, last {covered} {covered === 1 ? 'day' : 'days'}</p>
        </div>
      </div>
      {covered < 7 ? (
        <p className="muted">Shows once you have logged for a week.</p>
      ) : (
        <ul className="weekday-bars" aria-label="Average spending by day of the week">
          {rows.map((r) => (
            <li key={r.day} className={r === top && r.averagePaise > 0 ? 'top' : ''}>
              <span className="bar" aria-hidden="true">
                <span style={{ height: `${(r.averagePaise / max) * 100}%` }} />
              </span>
              <span className="day">{r.day}</span>
              <span className="visually-hidden">: about </span>
              <span className="amt">{formatPaiseCompact(r.averagePaise)}</span>
            </li>
          ))}
        </ul>
      )}
    </article>
  )
}

// Fifty30's own sentences straight away; the AI's friendlier wording replaces them when it comes
// back (it only rewords: an answer with a number that isn't in these sentences is thrown away).
function SmartInsights({ lines, chances }: { lines: string[]; chances: SavingChance[] }) {
  const facts = [...lines, ...chances.map((c) => `${c.title}. ${c.detail}`)].slice(0, 10)
  const key = facts.join('\n')
  const [ai, setAi] = useState<{ key: string; lines: string[] } | null>(null)
  useEffect(() => {
    if (facts.length === 0) return
    let cancelled = false
    getReportInsights(facts)
      .then((r) => {
        if (!cancelled && r.usedAi && r.lines.length > 0) setAi({ key, lines: r.lines })
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
    // The sentences are the input; key changes exactly when they do.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key])
  const worded = ai && ai.key === key ? ai.lines : null
  if (lines.length === 0 && !worded) return null
  return (
    <section className="card insights" aria-label="Highlights">
      {worded && (
        <p className="ai-note">
          <SparkIcon size={16} /> Worded by AI from Fifty30&apos;s own figures
        </p>
      )}
      <ul>
        {(worded ?? lines).map((line) => (
          <li key={line}>{line}</li>
        ))}
      </ul>
    </section>
  )
}

function ThisCycle() {
  const navigate = useNavigate()
  const { data, error } = useLoad(loadOverview)
  if (!data) return <Status error={error} />
  const { current, previous, weekly } = data
  const month = cycleMonth(current.cycle.periodStart, current.cycle.periodEnd)
  const previousMonth = previous ? cycleMonth(previous.cycle.periodStart, previous.cycle.periodEnd) : null
  const lines = highlightLines(current, weekly ? weekComparison(weekly) : null, weekly ? byWeekday(weekly) : [], weekly ? daysCovered(weekly) : 0, data.expenses)
  const shares = categoryShares(current, previous)
  const to = current.cycle.periodEnd < todayIst() ? current.cycle.periodEnd : todayIst()
  return (
    <div className="overview-report">
      <Headline data={data} month={month} />
      <SmartInsights lines={lines} chances={savingChances(current, data.recurring, data.expenses)} />
      <AskFifty30
        onShow={(f) => {
          const q = new URLSearchParams()
          for (const [k, v] of Object.entries({ from: f.from, to: f.to, categoryId: f.categoryId, type: f.type, q: f.search }))
            if (v) q.set(k, v)
          navigate(`/expenses?${q}`)
        }}
      />
      {/* Two independent columns on wide screens, so a short card never leaves a gap beside a tall one.
          On phones one column, in the order set in index.css. */}
      <div className="report-columns">
        <div className="report-col">
          <div className="o-where">
            <WhereItWent current={current} month={month} />
          </div>
          <div className="o-save">
            <SavingChances data={data} />
          </div>
          {weekly && (
            <div className="o-days">
              <Weekdays weekly={weekly} />
            </div>
          )}
        </div>
        <div className="report-col">
          <div className="o-plan">
            <SplitRings current={current} expenses={data.expenses} />
          </div>
          <div className="o-top">
            <TopExpenses data={data} />
          </div>
          <div className="o-paid">
            <HowYouPaid expenses={data.expenses} />
          </div>
          {previous && previousMonth && shares.length > 0 && previous.needs.spentPaise + previous.wants.spentPaise > 0 && (
            <div className="o-compare">
              <article className="card" aria-labelledby="compare-title">
                <div className="card-head">
                  <div>
                    <h2 id="compare-title">Compared with {previousMonth}</h2>
                    <p className="muted">This cycle so far against all of {previousMonth}</p>
                  </div>
                </div>
                <CategoryBars
                  title={`Change by category vs ${previousMonth}`}
                  compareLabel={`vs ${previousMonth}`}
                  compareAs="amount"
                  rows={shares.map((s) => ({
                    key: s.key,
                    name: s.name,
                    type: s.type,
                    amountPaise: s.spentPaise,
                    comparePaise: s.lastCyclePaise,
                    href: categoryExpensesLink(s, current.cycle.periodStart, to),
                  }))}
                />
              </article>
            </div>
          )}
        </div>
      </div>
      <CycleSpendChart report={current} isCurrent upFrontPaise={oneOffs(current, data.expenses)} />
      <Statement current={current} previous={previous} />
    </div>
  )
}

// The full statement for the cycle under way, every figure with what it means.
function Statement({ current, previous }: { current: CycleReport; previous: CycleReport | null }) {
  const { cycle, days, needs, wants, savings } = current
  const income = incomeOf(cycle)
  const month = cycleMonth(cycle.periodStart, cycle.periodEnd)
  const leftToSpend = Math.max(0, needs.remainingPaise) + Math.max(0, wants.remainingPaise)
  // Today included, as on the dashboard: today's money can still be spent.
  const daysLeft = days.remaining + 1
  const perDay = Math.floor(leftToSpend / daysLeft / 100) * 100

  return (
    <article className="card statement" aria-labelledby="statement-title">
      <div className="statement-head">
        <h2 id="statement-title">{month} cycle so far</h2>
        <p className="muted">
          {formatRange(cycle.periodStart, cycle.periodEnd)} · day {days.elapsed} of {days.total}
        </p>
      </div>
      <dl className="statement-rows">
        <StatementRow
          label="Income"
          value={formatPaiseShort(income)}
          note={
            cycle.bonusPaise > 0
              ? `Salary ${formatPaiseShort(cycle.salaryPaise)} + bonus ${formatPaiseShort(cycle.bonusPaise)}`
              : undefined
          }
        />
        <StatementRow
          label="Needs"
          value={formatPaiseShort(needs.spentPaise)}
          note={`of ${formatPaiseShort(needs.allocatedPaise)} planned (${percent(savingsRate(needs.spentPaise, needs.allocatedPaise))})`}
        >
          <Pace pace={samePointLastCycle(current, previous, 'NEED')} />
        </StatementRow>
        <StatementRow
          label="Wants"
          value={formatPaiseShort(wants.spentPaise)}
          note={`of ${formatPaiseShort(wants.allocatedPaise)} planned (${percent(savingsRate(wants.spentPaise, wants.allocatedPaise))})`}
        >
          <Pace pace={samePointLastCycle(current, previous, 'WANT')} />
        </StatementRow>
        <StatementRow
          label={savings.deficit ? 'Deficit so far' : 'Saved so far'}
          value={formatPaiseShort(Math.abs(savings.savedPaise))}
          note={`${percent(savingsRate(savings.savedPaise, income))} of income if you stop spending now; target ${formatPaiseShort(savings.plannedPaise)}`}
        />
        {savings.investedPaise > 0 && (
          <StatementRow label="Invested" value={formatPaiseShort(savings.investedPaise)} note="Part of what you saved" />
        )}
        <StatementRow
          label="Daily limit"
          value={`${formatPaiseShort(perDay)} a day`}
          note={`${formatPaiseShort(leftToSpend)} of needs and wants left for ${daysLeft} ${daysLeft === 1 ? 'day' : 'days'}, today included`}
        />
      </dl>
    </article>
  )
}

/** This pay cycle on one A4 page, to keep or share. */
function PdfButton() {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  async function download() {
    setBusy(true)
    setError(null)
    try {
      const { filename, blob } = await downloadReportPdf()
      const url = URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = filename
      document.body.append(link)
      link.click()
      link.remove()
      // Revoked later: some browsers start reading the file only after click() returns.
      setTimeout(() => URL.revokeObjectURL(url), 10_000)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }
  return (
    <>
      <button type="button" className="outline" disabled={busy} onClick={() => void download()}>
        <DownloadIcon size={18} />
        {busy ? 'Preparing…' : 'Download PDF'}
      </button>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </>
  )
}
