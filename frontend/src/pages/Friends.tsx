import { useEffect, useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import {
  addFriend,
  deleteFriend,
  friendHistory,
  listFriends,
  settleFriend,
  type Friend,
  type FriendEntry,
} from '../api'
import EmptyState from '../components/EmptyState'
import { UsersIcon } from '../components/icons'
import PageSkeleton from '../components/PageSkeleton'
import { shortDate } from '../display'
import { formatPaise, formatPaiseShort, parseRupeesToPaise } from '../money'

/** Friends and what each owes you from split expenses, with Settle up. Friends are just names. */
export default function Friends() {
  const [friends, setFriends] = useState<Friend[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [toast, setToast] = useState<string | null>(null)
  const [name, setName] = useState('')
  const [reloads, setReloads] = useState(0)

  useEffect(() => {
    let cancelled = false
    listFriends()
      .then((all) => !cancelled && setFriends(all))
      .catch((e: unknown) => !cancelled && setError(e instanceof Error ? e.message : 'Something went wrong'))
    return () => {
      cancelled = true
    }
  }, [reloads])

  const reload = (message?: string) => {
    if (message) setToast(message)
    setReloads((n) => n + 1)
  }

  async function add(e: FormEvent) {
    e.preventDefault()
    setError(null)
    try {
      const friend = await addFriend(name)
      setName('')
      reload(`${friend.name} added.`)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Something went wrong')
    }
  }

  const owed = friends?.reduce((t, f) => t + Math.max(0, f.owedPaise), 0) ?? 0

  return (
    <section className="friends-page">
      <div className="page-head">
        <div>
          <h1>Friends</h1>
          <p className="sub">
            Split an expense from its row on <Link to="/expenses">Expenses</Link>. Only your share counts in your budget.
          </p>
        </div>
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
      {!friends ? (
        !error && <PageSkeleton />
      ) : (
        <>
          <div className="stat-tiles">
            <div className="card stat-tile">
              <p className="label">Friends owe you</p>
              <p className="big">{formatPaiseShort(owed)}</p>
            </div>
            <div className="card stat-tile">
              <p className="label">Owing</p>
              <p className="big">{friends.filter((f) => f.owedPaise > 0).length}</p>
            </div>
          </div>
          {friends.length === 0 ? (
            <EmptyState icon={<UsersIcon size={26} />} title="No friends yet">
              Add the people you split bills with. They don't need Fifty30.
            </EmptyState>
          ) : (
            <div className="friend-grid">
              {friends.map((f) => (
                <FriendCard key={f.id} friend={f} onChanged={reload} onError={setError} />
              ))}
            </div>
          )}
          <form className="card friend-add" onSubmit={(e) => void add(e)}>
            <label>
              Add a friend
              <input value={name} maxLength={50} placeholder="Asha" onChange={(e) => setName(e.target.value)} />
            </label>
            <button type="submit" disabled={!name.trim()}>
              Add
            </button>
          </form>
        </>
      )}
    </section>
  )
}

function FriendCard({
  friend,
  onChanged,
  onError,
}: {
  friend: Friend
  onChanged: (message: string) => void
  onError: (message: string | null) => void
}) {
  const [history, setHistory] = useState<FriendEntry[] | null>(null)
  const [open, setOpen] = useState(false)
  const [part, setPart] = useState('')
  const [busy, setBusy] = useState(false)

  async function run(action: () => Promise<string>) {
    setBusy(true)
    onError(null)
    try {
      onChanged(await action())
    } catch (e) {
      onError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  async function toggle() {
    const next = !open
    setOpen(next)
    if (next && history === null) {
      try {
        setHistory((await friendHistory(friend.id)).entries)
      } catch (e) {
        onError(e instanceof Error ? e.message : 'Something went wrong')
      }
    }
  }

  const partPaise = parseRupeesToPaise(part)
  return (
    <article className="card friend-card" aria-label={friend.name}>
      <div className="friend-head">
        <span className="friend-initial" aria-hidden="true">
          {friend.name.charAt(0).toUpperCase()}
        </span>
        <div>
          <h2>{friend.name}</h2>
          <p className={friend.owedPaise > 0 ? 'owed' : 'muted'}>
            {friend.owedPaise > 0
              ? `Owes you ${formatPaise(friend.owedPaise)}`
              : friend.owedPaise < 0
                ? `Paid you ${formatPaise(-friend.owedPaise)} more than they owe`
                : 'All settled'}
          </p>
        </div>
      </div>
      {friend.owedPaise > 0 && (
        <div className="friend-settle">
          <button
            type="button"
            disabled={busy}
            onClick={() =>
              void run(async () => {
                await settleFriend(friend.id)
                return `${friend.name} paid you back ${formatPaise(friend.owedPaise)}. All settled.`
              })
            }
          >
            Settle up
          </button>
          <span className="split-amount">
            ₹
            <input
              inputMode="decimal"
              aria-label={`Part ${friend.name} paid back`}
              placeholder="Part"
              value={part}
              onChange={(e) => setPart(e.target.value)}
            />
          </span>
          <button
            type="button"
            className="secondary"
            disabled={busy || !partPaise || partPaise > friend.owedPaise}
            onClick={() =>
              void run(async () => {
                const left = await settleFriend(friend.id, partPaise!)
                setPart('')
                return `${friend.name} paid back ${formatPaise(partPaise!)}; ${formatPaise(left.owedPaise)} to go.`
              })
            }
          >
            Paid part
          </button>
        </div>
      )}
      <div className="friend-foot">
        <button type="button" className="link" aria-expanded={open} onClick={() => void toggle()}>
          {open ? 'Hide history' : 'History'}
        </button>
        {friend.owedPaise <= 0 && (
          <button
            type="button"
            className="link danger"
            disabled={busy}
            onClick={() =>
              void run(async () => {
                await deleteFriend(friend.id)
                return `${friend.name} removed.`
              })
            }
          >
            Remove
          </button>
        )}
      </div>
      {open && (
        <ul className="friend-history" aria-label={`${friend.name}'s history`}>
          {history === null && <li className="muted">Loading…</li>}
          {history?.length === 0 && <li className="muted">Nothing yet.</li>}
          {history?.map((h, i) => (
            <li key={i}>
              <span>
                {h.kind === 'SHARE' ? h.description : 'Paid you back'}
                <small className="muted"> · {shortDate(h.date)}</small>
              </span>
              <strong className={`num ${h.kind === 'PAID' ? 'good' : ''}`}>
                {h.kind === 'PAID' ? '−' : '+'}
                {formatPaise(h.amountPaise)}
              </strong>
            </li>
          ))}
        </ul>
      )}
    </article>
  )
}
