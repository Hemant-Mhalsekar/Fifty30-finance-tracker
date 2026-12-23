import { useEffect, useState } from 'react'
import {
  createRecurring,
  dismissRecurringSuggestion,
  getRecurringSuggestions,
  type Category,
  type RecurringExpense,
  type RecurringSuggestion,
} from '../api'
import { formatPaise } from '../money'
import { ordinal } from '../recurring'

type Props = {
  categories: Category[]
  onCreated: (created: RecurringExpense) => void
}

/**
 * "Looks like a monthly payment": payments seen in 3+ months at about the same amount and day,
 * offered as recurring payments in one tap. Shows nothing when there are none.
 */
export default function RecurringSuggestions({ categories, onCreated }: Props) {
  const [items, setItems] = useState<RecurringSuggestion[]>([])
  const [busy, setBusy] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    getRecurringSuggestions()
      .then((found) => {
        if (!cancelled) setItems(found)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [])

  if (items.length === 0) return null

  function drop(s: RecurringSuggestion) {
    setItems((all) => all.filter((x) => x.description !== s.description))
  }

  async function accept(s: RecurringSuggestion) {
    const category = categories.find((c) => c.id === s.categoryId)
    setBusy(s.description)
    setError(null)
    try {
      const created = await createRecurring({
        categoryId: s.categoryId,
        // Only a category without a fixed type (Other) takes one.
        ...(category && category.type === null ? { type: s.type } : {}),
        amountPaise: s.amountPaise,
        description: s.description,
        frequency: 'MONTHLY',
        dayOfMonth: s.dayOfMonth,
        dayOfWeek: null,
        monthOfYear: null,
      })
      drop(s)
      onCreated(created)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(null)
    }
  }

  async function dismiss(s: RecurringSuggestion) {
    setBusy(s.description)
    setError(null)
    try {
      await dismissRecurringSuggestion(s.description)
      drop(s)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(null)
    }
  }

  return (
    <section className="card suggestions" aria-labelledby="suggestions-title">
      <h2 id="suggestions-title">Looks like a monthly payment</h2>
      <p className="muted">Make it recurring and Fifty30 reminds you when it's due, so it's one tap to log.</p>
      <ul>
        {items.map((s) => {
          const category = categories.find((c) => c.id === s.categoryId)
          return (
            <li key={s.description} className="suggestion">
              <div>
                <strong>{s.description}</strong> · {formatPaise(s.amountPaise)}
                <p className="muted">
                  {category ? `${category.name} · ` : ''}around the {ordinal(s.dayOfMonth)}, seen in {s.timesSeen}{' '}
                  months
                </p>
              </div>
              <div className="row-actions">
                <button
                  type="button"
                  onClick={() => void accept(s)}
                  disabled={busy !== null}
                  aria-label={`Make ${s.description} recurring`}
                >
                  {busy === s.description ? 'Saving…' : 'Make it recurring'}
                </button>
                <button
                  type="button"
                  className="secondary"
                  onClick={() => void dismiss(s)}
                  disabled={busy !== null}
                  aria-label={`${s.description} is not recurring`}
                >
                  Not recurring
                </button>
              </div>
            </li>
          )
        })}
      </ul>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </section>
  )
}
