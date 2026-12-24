import { useEffect, useState } from 'react'
import { Link } from 'react-router'
import { getCurrentReport, listCategories, listRecurring, type CycleReport, type Frequency } from '../api'
import EmptyState from '../components/EmptyState'
import { CategoryIcon } from '../components/icons'
import PageSkeleton from '../components/PageSkeleton'
import { formatDate } from '../dates'
import { formatPaiseShort } from '../money'
import { subscriptions, type Subscription, type Subscriptions as Subs } from '../subscriptions'

const EVERY: Record<Frequency, string> = { WEEKLY: 'a week', MONTHLY: 'a month', YEARLY: 'a year' }

// Every recurring want with what it costs in a year, so the small monthly ones add up.
export default function Subscriptions() {
  const [data, setData] = useState<Subs | null>(null)
  const [report, setReport] = useState<CycleReport | null>(null)
  const [error, setError] = useState<string | null>(null)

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
    </div>
  )

  if (!data) {
    return (
      <section className="narrow">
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
      <section className="narrow sections">
        {head}
        <EmptyState
          emoji="📺"
          title="No subscriptions yet"
          action={
            <Link className="button" to="/recurring">
              Add a recurring expense
            </Link>
          }
        >
          Add a recurring expense in a Wants category, like Netflix every month, and it shows here with its yearly cost.
        </EmptyState>
      </section>
    )
  }

  const plan = report?.cycle.wantsPaise ?? 0
  const share = plan > 0 ? Math.round((data.monthlyPaise * 100) / plan) : null
  const biggest = data.active[0]

  return (
    <section className="narrow sections subscriptions">
      {head}
      <div className="card subs-hero">
        <p className="muted">You pay for these each year</p>
        <p className="subs-total num">{formatPaiseShort(data.yearlyPaise)}</p>
        <p>
          About <span className="num">{formatPaiseShort(data.monthlyPaise)}</span> a month
          {share != null && share > 0 && <>, {share}% of your Wants plan</>}.
          {biggest && data.active.length > 1 && (
            <>
              {' '}
              The biggest is {biggest.item.description} at{' '}
              <span className="num">{formatPaiseShort(biggest.yearlyPaise)}</span> a year.
            </>
          )}
        </p>
      </div>

      {data.active.length > 0 && (
        <div className="card">
          <h2>Running</h2>
          <ul className="subs-list" aria-label="Running subscriptions">
            {data.active.map((s) => (
              <SubscriptionRow key={s.item.id} s={s} max={biggest.yearlyPaise} />
            ))}
          </ul>
        </div>
      )}

      {data.paused.length > 0 && (
        <div className="card">
          <h2>Paused</h2>
          <p className="hint">Not counted in the total.</p>
          <ul className="subs-list" aria-label="Paused subscriptions">
            {data.paused.map((s) => (
              <SubscriptionRow key={s.item.id} s={s} max={0} />
            ))}
          </ul>
        </div>
      )}

      <p className="muted">
        To change, pause or stop one, go to <Link to="/recurring">Recurring expenses</Link>.
      </p>
    </section>
  )
}

function SubscriptionRow({ s, max }: { s: Subscription; max: number }) {
  const { item, category } = s
  return (
    <li className="subs-row">
      <span className="badge-icon">
        <CategoryIcon name={category?.name ?? ''} type="WANT" emoji={category?.emoji} size={18} />
      </span>
      <span className="subs-what">
        <span className="category-name">{item.description}</span>
        <span className="muted">
          <span className="num">{formatPaiseShort(item.amountPaise)}</span> {EVERY[item.frequency]}
          {item.paused ? '' : ` · next ${formatDate(item.nextDueDate)}`}
        </span>
        {max > 0 && (
          <span className="subs-bar" aria-hidden="true">
            <span style={{ width: `${Math.max(4, Math.round((s.yearlyPaise * 100) / max))}%` }} />
          </span>
        )}
      </span>
      <span className="subs-year">
        <span className="num">{formatPaiseShort(s.yearlyPaise)}</span>
        <span className="muted">a year</span>
      </span>
    </li>
  )
}
