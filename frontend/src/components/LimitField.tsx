import { useId, useState, type FormEvent } from 'react'
import { formatPaiseShort, paiseToInput, parseRupeesToPaise } from '../money'

/**
 * A category's limit per pay cycle: an amount and Save, or Remove. Alerts come at 80% and 100%.
 * onSave gets paise, or 0 to remove the limit.
 */
export default function LimitField({
  limitPaise,
  disabled,
  onSave,
}: {
  limitPaise: number | null | undefined
  disabled?: boolean
  onSave: (paise: number) => Promise<void>
}) {
  const id = useId()
  const [text, setText] = useState(limitPaise ? paiseToInput(limitPaise) : '')
  const [error, setError] = useState<string | null>(null)
  const typed = text.trim() ? parseRupeesToPaise(text) : null
  const changed = (typed ?? 0) !== (limitPaise ?? 0)

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (text.trim() && (typed === null || typed < 100)) {
      setError('Enter an amount of at least ₹1')
      return
    }
    setError(null)
    await onSave(typed ?? 0)
  }

  return (
    <form className="field" onSubmit={(e) => void save(e)} noValidate>
      <label htmlFor={id}>Limit per pay cycle</label>
      <div className="inline-fields">
        <div className="amount-mini">
          <span aria-hidden="true">₹</span>
          <input
            id={id}
            inputMode="decimal"
            placeholder="No limit"
            value={text}
            disabled={disabled}
            onChange={(e) => setText(e.target.value)}
          />
        </div>
        <button type="submit" className="secondary" disabled={disabled || !changed}>
          {limitPaise && !text.trim() ? 'Remove limit' : 'Save limit'}
        </button>
      </div>
      {error ? (
        <p className="error" role="alert">
          {error}
        </p>
      ) : (
        <p className="hint">
          {limitPaise
            ? `${formatPaiseShort(limitPaise)} a cycle. You're told at 80% and when it's used up.`
            : "Optional. You're told at 80% of it and when it's used up."}
        </p>
      )}
    </form>
  )
}
