import { useEffect, useRef, useState } from 'react'
import {
  createExpense,
  PAYMENT_METHODS,
  readSmartAdd,
  readSmartAddImage,
  type BudgetType,
  type Category,
  type PaymentMethod,
  type SmartAddDraft,
} from '../api'
import { buzz } from '../devicePrefs'
import { todayIst } from '../dates'
import { formatPaise, paiseToInput, parseRupeesToPaise } from '../money'
import { shrinkImage } from '../images'
import { listen, speechSupported, type Listening } from '../speech'
import { CameraIcon, MicIcon, SparkIcon, TrashIcon } from './icons'

type Row = {
  key: string
  clientId: string
  description: string
  amountText: string
  date: string
  categoryId: string
  // Only for a category without a type (Other).
  type: BudgetType | ''
  usedAi: boolean
  // Spoken "254 groceries" may have been "250 for groceries": both are offered.
  amounts: number[]
  // Read from the text when it says ("via UPI"); the person can change it.
  paymentMethod: PaymentMethod | ''
  saved: boolean
  error: string | null
}

let nextKey = 0

function toRow(d: SmartAddDraft): Row {
  return {
    key: `row-${++nextKey}`,
    clientId: crypto.randomUUID(),
    description: d.description,
    amountText: paiseToInput(d.amountPaise),
    date: d.expenseDate,
    categoryId: d.categoryId ?? '',
    type: '',
    usedAi: d.usedAi,
    amounts: d.alternativeAmountPaise ? [d.alternativeAmountPaise, d.amountPaise] : [],
    paymentMethod: d.paymentMethod ?? '',
    saved: false,
    error: null,
  }
}

const TYPES: { value: BudgetType; label: string }[] = [
  { value: 'NEED', label: 'Need' },
  { value: 'WANT', label: 'Want' },
  { value: 'INVESTMENT', label: 'Investment' },
]

/**
 * Smart add: paste a bank or UPI message, or type or say a quick line ("chai 40, uber 230
 * yesterday"). The server reads it into expenses, which are checked here and saved together.
 */
/** start: opened from Home's "Say it" (listen straight away) or "Scan bill" (the photo button, ready). */
export default function SmartAdd({ categories, start }: { categories: Category[]; start?: 'voice' | 'photo' }) {
  const [text, setText] = useState('')
  const [rows, setRows] = useState<Row[]>([])
  const [message, setMessage] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [reading, setReading] = useState(false)
  const [saving, setSaving] = useState(false)
  const [listening, setListening] = useState(false)
  const listener = useRef<Listening | null>(null)
  const latestText = useRef('')
  // Some of the text came from speech since it was last empty.
  const spoken = useRef(false)
  const canSpeak = speechSupported()
  const active = categories.filter((c) => !c.archived)
  const today = todayIst()

  useEffect(() => () => listener.current?.stop(), [])

  const card = useRef<HTMLElement | null>(null)
  const photo = useRef<HTMLInputElement | null>(null)
  const started = useRef(false)
  useEffect(() => {
    if (!start || started.current) return
    started.current = true
    card.current?.scrollIntoView?.({ block: 'center' })
    if (start === 'voice' && canSpeak) toggleMic()
    else if (start === 'photo') photo.current?.focus()
    else card.current?.querySelector('textarea')?.focus()
    // Once, on the first render: toggleMic is the same function in intent each time.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [start])

  function changeText(value: string) {
    if (!value.trim()) spoken.current = false
    latestText.current = value
    setText(value)
  }

  async function read(value = latestText.current) {
    if (!value.trim() || reading) return
    setReading(true)
    setError(null)
    setMessage(null)
    try {
      const result = await readSmartAdd(value.trim(), spoken.current)
      setRows(result.drafts.map(toRow))
      setMessage(result.message)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setReading(false)
    }
  }

  // A bill or a payment screenshot: shrunk here, read by the AI on the server, never stored.
  async function readPhoto(file: File) {
    if (reading) return
    setReading(true)
    setError(null)
    setMessage(null)
    try {
      const result = await readSmartAddImage(await shrinkImage(file))
      setRows(result.drafts.map(toRow))
      setMessage(result.message)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setReading(false)
    }
  }

  function toggleMic() {
    if (listening) {
      listener.current?.stop()
      return
    }
    const before = latestText.current.trim()
    setError(null)
    listener.current = listen(
      (words) => {
        spoken.current = true
        changeText(before ? `${before}, ${words}` : words)
      },
      (problem) => {
        setListening(false)
        listener.current = null
        if (problem) setError(problem)
        // Finished speaking: read it straight away, hands-free.
        else if (latestText.current.trim() !== before) void read()
      },
    )
    setListening(listener.current !== null)
  }

  function update(key: string, change: Partial<Row>) {
    setRows((all) => all.map((r) => (r.key === key ? { ...r, ...change, error: null } : r)))
  }

  async function saveAll() {
    if (saving) return
    setSaving(true)
    setMessage(null)
    const next = [...rows]
    for (let i = 0; i < next.length; i++) {
      const row = next[i]
      if (row.saved) continue
      const amountPaise = parseRupeesToPaise(row.amountText)
      const category = active.find((c) => c.id === row.categoryId)
      const problem =
        amountPaise === null
          ? 'Enter an amount'
          : !category
            ? 'Choose a category'
            : category.type === null && !row.type
              ? 'Choose need, want or investment'
              : !row.description.trim()
                ? 'Enter a description'
                : null
      if (problem || amountPaise === null || !category) {
        next[i] = { ...row, error: problem }
        continue
      }
      try {
        await createExpense({
          amountPaise,
          categoryId: category.id,
          description: row.description.trim(),
          expenseDate: row.date,
          ...(category.type === null && row.type ? { type: row.type } : {}),
          ...(row.paymentMethod ? { paymentMethod: row.paymentMethod } : {}),
          clientId: row.clientId,
        })
        next[i] = { ...row, saved: true, error: null }
      } catch (e) {
        next[i] = { ...row, error: e instanceof Error ? e.message : 'Something went wrong' }
      }
    }
    setSaving(false)
    if (next.every((r) => r.saved)) {
      buzz()
      setRows([])
      changeText('')
      // Counts the ones saved on an earlier try too.
      setMessage(`Saved ${next.length} ${next.length === 1 ? 'expense' : 'expenses'}.`)
    } else {
      setRows(next)
    }
  }

  const pending = rows.filter((r) => !r.saved)

  return (
    <section
      ref={card}
      className={`card stack smart-add ${start ? 'smart-start' : ''}`}
      aria-labelledby="smart-add-title"
    >
      <h2 id="smart-add-title" className="smart-add-title">
        <SparkIcon /> Smart add
      </h2>
      <p className="muted">
        Paste a bank or UPI message, {canSpeak ? 'type or say' : 'type'} a quick line like “chai 40, uber 230
        yesterday”, or add a photo of a bill or a payment screenshot.
      </p>
      <textarea
        aria-label="Text to read"
        rows={3}
        maxLength={1000}
        placeholder="Rs.450 debited from A/c XX1234 to VPA zomato@hdfcbank…"
        value={text}
        onChange={(e) => changeText(e.target.value)}
      />
      <div className="row-actions">
        {canSpeak && (
          <button type="button" className="secondary" aria-pressed={listening} onClick={toggleMic}>
            {listening ? <span className="rec-dot" aria-hidden="true" /> : <MicIcon />} {listening ? 'Stop' : 'Speak'}
          </button>
        )}
        <label className={reading || listening ? 'button secondary disabled' : 'button secondary'}>
          <CameraIcon /> Photo
          <input
            ref={photo}
            type="file"
            accept="image/*"
            className="visually-hidden"
            aria-label="Photo of a bill or payment"
            disabled={reading || listening}
            onChange={(e) => {
              const file = e.target.files?.[0]
              e.target.value = ''
              if (file) void readPhoto(file)
            }}
          />
        </label>
        <button type="button" onClick={() => void read()} disabled={!text.trim() || reading || listening}>
          {reading ? 'Reading…' : 'Read'}
        </button>
      </div>

      {message && (
        <p className="muted" role="status">
          {message}
        </p>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}

      {rows.length > 0 && (
        <>
          <ul className="smart-drafts" aria-label="Expenses found">
            {rows.map((row, i) => {
              const n = i + 1
              const category = active.find((c) => c.id === row.categoryId)
              return (
                <li key={row.key} className={row.saved ? 'smart-draft saved' : 'smart-draft'}>
                  <div className="smart-draft-top">
                    <input
                      aria-label={`Description ${n}`}
                      value={row.description}
                      maxLength={200}
                      disabled={row.saved}
                      onChange={(e) => update(row.key, { description: e.target.value })}
                    />
                    <div className="amount-mini">
                      <span aria-hidden="true">₹</span>
                      <input
                        aria-label={`Amount ${n}`}
                        inputMode="decimal"
                        value={row.amountText}
                        disabled={row.saved}
                        onChange={(e) => update(row.key, { amountText: e.target.value })}
                      />
                    </div>
                    {!row.saved && (
                      <button
                        type="button"
                        className="icon"
                        aria-label={`Remove ${row.description || `expense ${n}`}`}
                        onClick={() => setRows((all) => all.filter((r) => r.key !== row.key))}
                      >
                        <TrashIcon />
                      </button>
                    )}
                  </div>
                  {row.amounts.length > 0 && !row.saved && (
                    <div className="heard-amount" role="group" aria-label={`Which amount did you say for expense ${n}?`}>
                      <span className="hint">Which did you say?</span>
                      {row.amounts.map((paise) => (
                        <button
                          key={paise}
                          type="button"
                          className="chip"
                          aria-pressed={parseRupeesToPaise(row.amountText) === paise}
                          onClick={() => update(row.key, { amountText: paiseToInput(paise) })}
                        >
                          {formatPaise(paise)}
                        </button>
                      ))}
                    </div>
                  )}
                  <div className="inline-fields">
                    <select
                      aria-label={`Category ${n}`}
                      value={row.categoryId}
                      disabled={row.saved}
                      onChange={(e) => update(row.key, { categoryId: e.target.value })}
                    >
                      <option value="">Choose a category</option>
                      {active.map((c) => (
                        <option key={c.id} value={c.id}>
                          {c.name}
                        </option>
                      ))}
                    </select>
                    {category && category.type === null && (
                      <select
                        aria-label={`Type ${n}`}
                        value={row.type}
                        disabled={row.saved}
                        onChange={(e) => update(row.key, { type: e.target.value as BudgetType | '' })}
                      >
                        <option value="">Need, want or investment?</option>
                        {TYPES.map((t) => (
                          <option key={t.value} value={t.value}>
                            {t.label}
                          </option>
                        ))}
                      </select>
                    )}
                    <input
                      aria-label={`Date ${n}`}
                      type="date"
                      max={today}
                      value={row.date}
                      disabled={row.saved}
                      onChange={(e) => update(row.key, { date: e.target.value })}
                    />
                    <select
                      aria-label={`Paid by ${n}`}
                      value={row.paymentMethod}
                      disabled={row.saved}
                      onChange={(e) => update(row.key, { paymentMethod: e.target.value as PaymentMethod | '' })}
                    >
                      <option value="">Paid by (optional)</option>
                      {PAYMENT_METHODS.map((m) => (
                        <option key={m.value} value={m.value}>
                          {m.label}
                        </option>
                      ))}
                    </select>
                  </div>
                  {row.usedAi && !row.saved && <p className="hint">Read with AI: check it before saving.</p>}
                  {row.saved && <p className="hint">Saved.</p>}
                  {row.error && (
                    <p className="error" role="alert">
                      {row.error}
                    </p>
                  )}
                </li>
              )
            })}
          </ul>
          {pending.length > 0 && (
            <button type="button" className="block" onClick={() => void saveAll()} disabled={saving}>
              {saving
                ? 'Saving…'
                : `Save ${pending.length === 1 ? 'it' : `all ${pending.length}`} (${formatPaise(
                    pending.reduce((t, r) => t + (parseRupeesToPaise(r.amountText) ?? 0), 0),
                  )})`}
            </button>
          )}
        </>
      )}
    </section>
  )
}
