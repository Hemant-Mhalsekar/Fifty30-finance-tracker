import { useEffect, useState, type FormEvent } from 'react'
import { addFriend, getSplit, listFriends, setSplit, type Expense, type ExpenseSplit, type Friend } from '../api'
import { formatPaise, parseRupeesToPaise } from '../money'

/** Equal parts of a whole between people, in paise; you keep the leftover paise so the parts add up. */
function equalShares(totalPaise: number, friends: number): { each: number; yours: number } {
  const people = friends + 1
  const each = Math.floor(totalPaise / people)
  return { each, yours: totalPaise - each * friends }
}

/**
 * Who shares an expense and how much each owes you. The whole amount stays; your share is what
 * the friends' shares leave, and only that counts in your budget.
 */
export default function SplitEditor({ expense, onSaved }: { expense: Expense; onSaved: (message: string) => void }) {
  const [split, setSplitState] = useState<ExpenseSplit | null>(null)
  const [friends, setFriends] = useState<Friend[]>([])
  // Friend id -> amount typed (rupees), for those ticked.
  const [amounts, setAmounts] = useState<Record<string, string>>({})
  const [newName, setNewName] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    Promise.all([getSplit(expense.id), listFriends()])
      .then(([s, all]) => {
        if (cancelled) return
        setSplitState(s)
        setFriends(all)
        setAmounts(Object.fromEntries(s.shares.map((x) => [x.friendId, String(x.amountPaise / 100)])))
      })
      .catch((e: unknown) => !cancelled && setError(e instanceof Error ? e.message : 'Something went wrong'))
    return () => {
      cancelled = true
    }
  }, [expense.id])

  if (!split) return error ? <p className="error" role="alert">{error}</p> : <p className="muted">Loading…</p>

  const ticked = Object.keys(amounts)
  const paise = Object.fromEntries(ticked.map((id) => [id, parseRupeesToPaise(amounts[id]) ?? NaN]))
  const shared = ticked.reduce((t, id) => t + (Number.isFinite(paise[id]) ? paise[id] : 0), 0)
  const yours = split.totalPaise - shared
  const bad = ticked.some((id) => !Number.isFinite(paise[id]) || paise[id] < 1) || yours < 1

  function equally(ids: string[]) {
    const { each } = equalShares(split!.totalPaise, ids.length)
    setAmounts(Object.fromEntries(ids.map((id) => [id, (each / 100).toFixed(2).replace(/\.00$/, '')])))
  }

  function toggle(id: string) {
    const next = ticked.includes(id) ? ticked.filter((x) => x !== id) : [...ticked, id]
    equally(next)
  }

  async function add(e: FormEvent) {
    e.preventDefault()
    if (!newName.trim()) return
    setError(null)
    try {
      const friend = await addFriend(newName)
      setFriends((all) => [...all, friend])
      setNewName('')
      equally([...ticked, friend.id])
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Something went wrong')
    }
  }

  async function save() {
    setBusy(true)
    setError(null)
    try {
      await setSplit(
        expense.id,
        ticked.map((id) => ({ friendId: id, amountPaise: paise[id] })),
      )
      onSaved(
        ticked.length === 0
          ? `${expense.description} is all yours again.`
          : `Split. Your share is ${formatPaise(yours)}; friends owe you ${formatPaise(shared)}.`,
      )
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="split-editor stack">
      <p className="split-total">
        <span className="muted">Whole amount</span> <strong className="num">{formatPaise(split.totalPaise)}</strong>
      </p>
      {friends.length === 0 && <p className="muted">Add the people who shared it. They don't need Fifty30.</p>}
      <ul className="split-friends" aria-label="Who shared it">
        {friends.map((f) => {
          const on = ticked.includes(f.id)
          return (
            <li key={f.id}>
              <label className="check">
                <input type="checkbox" checked={on} onChange={() => toggle(f.id)} /> {f.name}
              </label>
              {on && (
                <span className="split-amount">
                  ₹
                  <input
                    inputMode="decimal"
                    aria-label={`${f.name}'s share`}
                    value={amounts[f.id]}
                    onChange={(e) => setAmounts({ ...amounts, [f.id]: e.target.value })}
                  />
                </span>
              )}
            </li>
          )
        })}
      </ul>
      <form className="split-add" onSubmit={(e) => void add(e)}>
        <input
          aria-label="Friend's name"
          placeholder="Add a friend: Asha"
          maxLength={50}
          value={newName}
          onChange={(e) => setNewName(e.target.value)}
        />
        <button type="submit" className="secondary" disabled={!newName.trim()}>
          Add
        </button>
      </form>
      {ticked.length > 0 && (
        <button type="button" className="secondary small" onClick={() => equally(ticked)}>
          Split equally with {ticked.length} {ticked.length === 1 ? 'friend' : 'friends'}
        </button>
      )}
      <p className={yours < 1 ? 'error' : 'muted'} aria-live="polite">
        Your share: <strong className="num">{formatPaise(Math.max(yours, 0))}</strong>
        {yours < 1 && ' — leave some of it as yours.'}
        {ticked.length > 0 && yours >= 1 && ` · they owe you ${formatPaise(shared)}`}
      </p>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <button type="button" disabled={busy || bad} onClick={() => void save()}>
        {busy ? 'Saving…' : ticked.length === 0 && split.shares.length > 0 ? 'Remove the split' : 'Save split'}
      </button>
    </div>
  )
}
