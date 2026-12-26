import { useEffect, useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import {
  createAccount,
  deleteAccount,
  getNetWorth,
  updateAccount,
  type Account,
  type AccountKind,
  type NetWorth as NetWorthData,
} from '../api'
import EmptyState from '../components/EmptyState'
import { WalletIcon } from '../components/icons'
import LineChart from '../components/LineChart'
import PageSkeleton from '../components/PageSkeleton'
import { formatDate } from '../dates'
import { formatPaise, formatPaiseShort, paiseToInput, parseRupeesToPaise } from '../money'

const KINDS: { value: AccountKind; label: string; owe?: boolean }[] = [
  { value: 'BANK', label: 'Bank account' },
  { value: 'CASH', label: 'Cash' },
  { value: 'WALLET', label: 'UPI wallet' },
  { value: 'INVESTMENT', label: 'Investments (MFs, stocks, PF)' },
  { value: 'GOLD', label: 'Gold' },
  { value: 'PROPERTY', label: 'Property or vehicle' },
  { value: 'OTHER_ASSET', label: 'Something else you have' },
  { value: 'CREDIT_CARD', label: 'Credit card (owed)', owe: true },
  { value: 'LOAN', label: 'Loan (owed)', owe: true },
  { value: 'OTHER_LOAN', label: 'Something else you owe', owe: true },
]
const KIND_LABEL = Object.fromEntries(KINDS.map((k) => [k.value, k.label.replace(' (owed)', '')])) as Record<
  AccountKind,
  string
>

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const monthName = (ym: string) => {
  const [y, m] = ym.split('-')
  return `${MONTHS[Number(m) - 1]} ${y.slice(2)}`
}

/**
 * Net worth: what you have minus what you owe, plus what friends owe you. Balances are typed in;
 * expenses paid from an account move its balance until the next one is typed.
 */
export default function NetWorth() {
  const [data, setData] = useState<NetWorthData | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [toast, setToast] = useState<string | null>(null)
  const [reloads, setReloads] = useState(0)
  const [adding, setAdding] = useState(false)

  useEffect(() => {
    let cancelled = false
    getNetWorth()
      .then((d) => {
        if (cancelled) return
        setData(d)
        setAdding((a) => a || d.accounts.length === 0)
      })
      .catch((e: unknown) => !cancelled && setError(e instanceof Error ? e.message : 'Something went wrong'))
    return () => {
      cancelled = true
    }
  }, [reloads])

  const reload = (message: string) => {
    setToast(message)
    setError(null)
    setReloads((n) => n + 1)
  }

  const have = data?.accounts.filter((a) => !a.liability) ?? []
  const owe = data?.accounts.filter((a) => a.liability) ?? []

  return (
    <section className="net-worth">
      <div className="page-head">
        <div>
          <h1>Net worth</h1>
          <p className="sub">What you have, minus what you owe. Type balances from your bank app now and then.</p>
        </div>
        {data && data.accounts.length > 0 && !adding && (
          <div className="actions">
            <button type="button" onClick={() => setAdding(true)}>
              Add account
            </button>
          </div>
        )}
      </div>
      {toast && (
        <p className="notice" role="status">
          {toast}
        </p>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      {!data ? (
        !error && <PageSkeleton />
      ) : (
        <>
          <div className="nw-top">
            <article className="hero-card nw-hero" aria-labelledby="nw-title">
              <p className="label" id="nw-title">
                Net worth
              </p>
              <p className={`amount ${data.netWorthPaise < 0 ? 'bad' : ''}`}>{formatPaise(data.netWorthPaise)}</p>
              <div className="tiles">
                <div className="tile">
                  <p className="label">You have</p>
                  <strong className="good">{formatPaiseShort(data.assetsPaise)}</strong>
                </div>
                <div className="tile">
                  <p className="label">You owe</p>
                  <strong className="bad">{formatPaiseShort(data.liabilitiesPaise)}</strong>
                </div>
              </div>
              {data.friendsOwePaise > 0 && (
                <p className="range">
                  Includes <Link to="/friends" className="hero-link">{formatPaiseShort(data.friendsOwePaise)} friends owe you</Link>
                </p>
              )}
            </article>
            {data.history.length > 1 ? (
              <LineChart
                title="Month by month"
                subtitle="Each account at the end of the month"
                series={[
                  { name: 'Net worth', color: 'var(--save)', dots: true, values: data.history.map((h) => Math.max(0, h.netWorthPaise)) },
                ]}
                points={data.history.map((h, i) => ({
                  key: h.month,
                  label: monthName(h.month),
                  strong: i === data.history.length - 1,
                  ariaLabel: `${monthName(h.month)}: ${formatPaise(h.netWorthPaise)}`,
                  tooltip: { title: monthName(h.month), lines: [formatPaise(h.netWorthPaise)] },
                }))}
              />
            ) : (
              <article className="card nw-note">
                <h2>Month by month</h2>
                <p className="muted">
                  The line starts next month. Each month it shows every account as it stood at the month's end.
                </p>
                <p className="muted">
                  Tip: when you add an expense, pick the account it was paid from, and its balance here goes down by
                  itself.
                </p>
              </article>
            )}
          </div>

          {adding && (
            <article className="card nw-form-card" aria-labelledby="nw-add-title">
              <h2 id="nw-add-title">Add an account</h2>
              <AccountForm
                submitLabel="Add account"
                onCancel={data.accounts.length > 0 ? () => setAdding(false) : undefined}
                onSubmit={async (input) => {
                  await createAccount(input)
                  setAdding(false)
                  reload(`${input.name} added.`)
                }}
              />
            </article>
          )}

          {data.accounts.length === 0 && !adding && (
            <EmptyState icon={<WalletIcon size={26} />} title="No accounts yet" />
          )}

          <div className="nw-columns">
            {have.length > 0 && (
              <AccountGroup title="You have" total={data.assetsPaise} accounts={have} onChanged={reload} onError={setError} />
            )}
            {owe.length > 0 && (
              <AccountGroup title="You owe" total={data.liabilitiesPaise} accounts={owe} onChanged={reload} onError={setError} />
            )}
          </div>
        </>
      )}
    </section>
  )
}

function AccountGroup({
  title,
  total,
  accounts,
  onChanged,
  onError,
}: {
  title: string
  total: number
  accounts: Account[]
  onChanged: (message: string) => void
  onError: (message: string | null) => void
}) {
  const [editing, setEditing] = useState<string | null>(null)
  return (
    <article className="card nw-group" aria-label={title}>
      <div className="card-head">
        <h2>{title}</h2>
        <strong className="num">{formatPaise(total)}</strong>
      </div>
      <ul className="nw-list">
        {accounts.map((a) =>
          editing === a.id ? (
            <li key={a.id} className="editing">
              <AccountForm
                initial={a}
                submitLabel="Save"
                onCancel={() => setEditing(null)}
                onSubmit={async (input) => {
                  await updateAccount(a.id, input)
                  setEditing(null)
                  onChanged(`${input.name} saved.`)
                }}
              />
              <button
                type="button"
                className="link danger"
                onClick={async () => {
                  onError(null)
                  try {
                    await deleteAccount(a.id)
                    onChanged(`${a.name} removed. Expenses paid from it stay.`)
                  } catch (e) {
                    onError(e instanceof Error ? e.message : 'Something went wrong')
                  }
                }}
              >
                Remove this account
              </button>
            </li>
          ) : (
            <li key={a.id} aria-label={a.name}>
              <span className="nw-main">
                <strong>{a.name}</strong>
                <small className="muted">
                  {KIND_LABEL[a.kind]} · typed {formatPaiseShort(a.typedPaise)} on {formatDate(a.typedOn)}
                  {a.spentSincePaise > 0 && `, ${formatPaiseShort(a.spentSincePaise)} spent from it since`}
                </small>
              </span>
              <strong className="num">{formatPaise(a.balancePaise)}</strong>
              <button type="button" className="secondary small" onClick={() => setEditing(a.id)}>
                Update
              </button>
            </li>
          ),
        )}
      </ul>
    </article>
  )
}

function AccountForm({
  initial,
  submitLabel,
  onSubmit,
  onCancel,
}: {
  initial?: Account
  submitLabel: string
  onSubmit: (input: { name: string; kind: AccountKind; balancePaise: number }) => Promise<void>
  onCancel?: () => void
}) {
  const [name, setName] = useState(initial?.name ?? '')
  const [kind, setKind] = useState<AccountKind>(initial?.kind ?? 'BANK')
  const [balance, setBalance] = useState(initial ? paiseToInput(initial.balancePaise) : '')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const owed = KINDS.find((k) => k.value === kind)?.owe ?? false

  async function submit(e: FormEvent) {
    e.preventDefault()
    const paise = balance.trim().startsWith('-')
      ? -(parseRupeesToPaise(balance.trim().slice(1)) ?? NaN)
      : parseRupeesToPaise(balance)
    if (!name.trim()) return setError('Give it a name')
    if (paise === null || !Number.isFinite(paise)) return setError('Enter the balance in rupees')
    setBusy(true)
    setError(null)
    try {
      await onSubmit({ name: name.trim(), kind, balancePaise: paise })
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  return (
    <form className="nw-form" onSubmit={(e) => void submit(e)} noValidate>
      <label>
        Name
        <input value={name} maxLength={50} placeholder="HDFC savings" onChange={(e) => setName(e.target.value)} />
      </label>
      <label>
        Kind
        <select value={kind} onChange={(e) => setKind(e.target.value as AccountKind)}>
          {KINDS.map((k) => (
            <option key={k.value} value={k.value}>
              {k.label}
            </option>
          ))}
        </select>
      </label>
      <label>
        {owed ? 'Amount owed today (₹)' : 'Balance today (₹)'}
        <input inputMode="decimal" value={balance} placeholder="50000" onChange={(e) => setBalance(e.target.value)} />
      </label>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <div className="row-actions">
        <button type="submit" disabled={busy}>
          {busy ? 'Saving…' : submitLabel}
        </button>
        {onCancel && (
          <button type="button" className="secondary" onClick={onCancel}>
            Cancel
          </button>
        )}
      </div>
    </form>
  )
}
