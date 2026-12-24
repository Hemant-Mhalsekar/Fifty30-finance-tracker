import { useEffect, useState } from 'react'
import { Link } from 'react-router'
import { getCurrentReport, listCategories, listRecurring, type CycleReport, type Frequency } from '../api'
import EmptyState from '../components/EmptyState'
import { CalendarIcon, CategoryIcon, PlusIcon, RepeatIcon, SearchIcon } from '../components/icons'
import PageSkeleton from '../components/PageSkeleton'
import { addDays, formatDate, todayIst } from '../dates'
import { formatPaiseShort } from '../money'
import {
  byCategory,
  comingUp,
  filterCounts,
  shownSubscriptions,
  subscriptions,
  type Subscription,
  type Subscriptions as Subs,
  type SubsFilter,
  type SubsSort,
} from '../subscriptions'

const EVERY: Record<Frequency, string> = { WEEKLY: 'a week', MONTHLY: 'a month', YEARLY: 'a year' }
const FILTERS: { value: SubsFilter; label: string }[] = [
  { value: 'ALL', label: 'All' },
  { value: 'MONTHLY', label: 'Monthly' },
  { value: 'YEARLY', label: 'Yearly' },
  { value: 'WEEKLY', label: 'Weekly' },
  { value: 'PAUSED', label: 'Paused' },
]
const SORTS: { value: SubsSort; label: string }[] = [
  { value: 'COST', label: 'Costliest first' },
  { value: 'NEXT', label: 'Due soonest' },
  { value: 'NAME', label: 'A to Z' },
]
// "Coming up" looks this far ahead.
const AHEAD_DAYS = 30

// Every recurring want with what it costs in a year, so the small monthly ones add up.
export default function Subscriptions() {
  const [data, setData] = useState<Subs | null>(null)
  const [report, setReport] = useState<CycleReport | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [filter, setFilter] = useState<SubsFilter>('ALL')
  const [sort, setSort] = useState<SubsSort>('COST')
  const [search, setSearch] = useState('')

  useEffect(() => {
    let cancelled = false
    Promise.all([listRecurring(), listCategories(true)])
      .then(([items, categories]) => {
        if (!cancelled) setData(subscriptions(items, categories))
      })
      .catch((e: unknown) => {
        if (!cancelled) setError(e instanceof Error ? e.message : 'Something went wrong')
      })
    // Only for "x% of your Wants plan"; the page works without it.
    getCurrentReport()
      .then((r) => !cancelled && setReport(r))
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  const head = (
    <div className="page-head">
      <div>
        <h1>Subscriptions</h1>
        <p className="sub">Recurring wants, like streaming, apps and the gym. Rent, EMIs and SIPs are not counted here.</p>
      </div>
      <div className="actions">
        <Link className="button" to="/recurring">
          <PlusIcon size={18} /> Add subscription
        </Link>
      </div>
    </div>
  )

  if (!data) {
    return (
      <section className="subscriptions">
        {head}
        {error ? (
          <p className="error" role="alert">
            {error}
          </p>
        ) : (
          <PageSkeleton variant="list" />
        )}
      </section>
    )
  }

  if (data.active.length === 0 && data.paused.length === 0) {
    return (
      <section className="subscriptions">
        {head}
        <div className="subs-empty">
          <EmptyState
            icon={<RepeatIcon size={26} />}
            title="No subscriptions yet"
            action={
              <Link className="button" to="/recurring">
                Add a recurring expense
              </Link>
            }
          >
            Add a recurring expense in a Wants category, like Netflix every month, and it shows here with its yearly
            cost.
          </EmptyState>
          <ol className="card subs-steps" aria-label="How it works">
            <li>
              <strong>Add it once</strong>
              <span className="muted">In Recurring, with its amount and how often it's paid.</span>
            </li>
            <li>
              <strong>See the year</strong>
              <span className="muted">Small monthly amounts add up. Here they're shown for a whole year.</span>
            </li>
            <li>
              <strong>Keep or cut</strong>
              <span className="muted">Pause one you're not using; it stops counting straight away.</span>
            </li>
          </ol>
        </div>
      </section>
    )
  }

  const today = todayIst()
  const plan = report?.cycle.wantsPaise ?? 0
  const share = plan > 0 ? Math.round((data.monthlyPaise * 100) / plan) : null
  const next = comingUp(data, today, addDays(today, 365))[0]
  const soon = comingUp(data, today, addDays(today, AHEAD_DAYS))
  const soonTotal = soon.reduce((t, s) => t + s.item.amountPaise, 0)
  const groups = byCategory(data)
  const counts = filterCounts(data)
  const rows = shownSubscriptions(data, filter, sort, search)
  const max = data.active[0]?.yearlyPaise ?? 0

  return (
    <section className="subscriptions">
      {head}

      <div className="subs-stats">
        <div className="card subs-stat subs-hero">
          <span className="label">Per year</span>
          <strong className="num">{formatPaiseShort(data.yearlyPaise)}</strong>
          <span className="muted">
            {data.active.length} running{data.paused.length ? `, ${data.paused.length} paused` : ''}
          </span>
        </div>
        <div className="card subs-stat">
          <span className="label">Per month</span>
          <strong className="num">{formatPaiseShort(data.monthlyPaise)}</strong>
          <span className="muted">A twelfth of the year</span>
        </div>
        <div className="card subs-stat">
          <span className="label">Of your Wants plan</span>
          <strong className="num">{share === null ? '–' : `${share}%`}</strong>
          <span className="muted">{plan > 0 ? `Plan ${formatPaiseShort(plan)} a cycle` : 'Each month'}</span>
        </div>
        <div className="card subs-stat">
          <span className="label">Next payment</span>
          <strong className="num">{next ? formatPaiseShort(next.item.amountPaise) : '–'}</strong>
          <span className="muted">{next ? `${next.item.description}, ${formatDate(next.item.nextDueDate)}` : 'None due'}</span>
        </div>
      </div>

      <div className="subs-layout">
        <article className="card subs-main" aria-labelledby="subs-list-title">
          <div className="card-head">
            <h2 id="subs-list-title">Every subscription</h2>
          </div>
          <div className="subs-controls">
            <div className="chip-row" role="group" aria-label="Show">
              {FILTERS.map((f) => (
                <button
                  key={f.value}
                  type="button"
                  className={`chip ${filter === f.value ? 'selected' : ''}`}
                  aria-pressed={filter === f.value}
                  onClick={() => setFilter(f.value)}
                >
                  {f.label} <span className="count">{counts[f.value]}</span>
                </button>
              ))}
            </div>
            <div className="subs-tools">
              <label className="search-mini">
                <SearchIcon size={16} />
                <input
                  type="search"
                  aria-label="Search subscriptions"
                  placeholder="Search"
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                />
              </label>
              <select aria-label="Sort" value={sort} onChange={(e) => setSort(e.target.value as SubsSort)}>
                {SORTS.map((s) => (
                  <option key={s.value} value={s.value}>
                    {s.label}
                  </option>
                ))}
              </select>
            </div>
          </div>

          {rows.length === 0 ? (
            <p className="muted subs-none">Nothing matches. Try another filter or word.</p>
          ) : (
            <ul className="subs-list" aria-label="Subscriptions">
              <li className="subs-row subs-row-head" aria-hidden="true">
                <span>Name</span>
                <span>Billing</span>
                <span>Next</span>
                <span className="end">Per year</span>
              </li>
              {rows.map((s) => (
                <SubscriptionRow key={s.item.id} s={s} max={max} />
              ))}
            </ul>
          )}
          <p className="muted subs-foot">
            To change, pause or stop one, go to <Link to="/recurring">Recurring expenses</Link>.
          </p>
        </article>

        <aside className="subs-side">
          <article className="card" aria-labelledby="soon-title">
            <div className="card-head">
              <div>
                <h2 id="soon-title">Coming up</h2>
                <p>Next {AHEAD_DAYS} days</p>
              </div>
              {soon.length > 0 && <span className="num">{formatPaiseShort(soonTotal)}</span>}
            </div>
            {soon.length === 0 ? (
              <p className="muted">Nothing due in the next {AHEAD_DAYS} days.</p>
            ) : (
              <ul className="soon-list">
                {soon.map((s) => (
                  <li key={s.item.id}>
                    <span className="soon-date">
                      <CalendarIcon size={16} />
                      {formatDate(s.item.nextDueDate)}
                    </span>
                    <span className="soon-name">{s.item.description}</span>
                    <strong className="num">{formatPaiseShort(s.item.amountPaise)}</strong>
                  </li>
                ))}
              </ul>
            )}
          </article>

          {groups.length > 0 && (
            <article className="card" aria-labelledby="bycat-title">
              <div className="card-head">
                <div>
                  <h2 id="bycat-title">By category</h2>
                  <p>What each costs in a year</p>
                </div>
              </div>
              <ul className="bycat-list">
                {groups.map((g) => (
                  <li key={g.name}>
                    <div className="bycat-top">
                      <span>
                        {g.name} <small className="muted">· {g.count}</small>
                      </span>
                      <strong className="num">{formatPaiseShort(g.yearlyPaise)}</strong>
                    </div>
                    <span className="subs-bar" aria-hidden="true">
                      <span style={{ width: `${Math.max(4, Math.round((g.yearlyPaise * 100) / data.yearlyPaise))}%` }} />
                    </span>
                  </li>
                ))}
              </ul>
            </article>
          )}

          {data.active.length > 1 && (
            <article className="card subs-idea" aria-labelledby="idea-title">
              <h2 id="idea-title">If you cut the biggest</h2>
              <p>
                Stopping {data.active[0].item.description} keeps{' '}
                <strong className="num">{formatPaiseShort(data.active[0].yearlyPaise)}</strong> a year, about{' '}
                <span className="num">{formatPaiseShort(Math.round(data.active[0].yearlyPaise / 1200) * 100)}</span> a
                month.
              </p>
            </article>
          )}
        </aside>
      </div>
    </section>
  )
}

function SubscriptionRow({ s, max }: { s: Subscription; max: number }) {
  const { item, category } = s
  return (
    <li className={`subs-row ${item.paused ? 'paused' : ''}`}>
      <span className="subs-what">
        <span className="badge-icon small want">
          <CategoryIcon name={category?.name ?? ''} type="WANT" emoji={category?.emoji} size={18} />
        </span>
        <span className="subs-name">
          <span className="category-name">{item.description}</span>
          <span className="muted">
            {category?.name ?? 'Other'}
            {item.paused ? ' · paused' : ''}
          </span>
        </span>
      </span>
      <span className="subs-billing">
        <span className="num">{formatPaiseShort(item.amountPaise)}</span> <span className="muted">{EVERY[item.frequency]}</span>
      </span>
      <span className="subs-next muted">{item.paused ? 'Paused' : formatDate(item.nextDueDate)}</span>
      <span className="subs-year">
        <strong className="num">{item.paused ? '–' : formatPaiseShort(s.yearlyPaise)}</strong>
        {!item.paused && max > 0 && (
          <span className="subs-bar" aria-hidden="true">
            <span style={{ width: `${Math.max(4, Math.round((s.yearlyPaise * 100) / max))}%` }} />
          </span>
        )}
      </span>
    </li>
  )
}
