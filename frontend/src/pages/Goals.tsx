import { useEffect, useState } from 'react'
import {
  addToGoal,
  createGoal,
  deleteGoal,
  getGoalCoach,
  listGoals,
  updateGoal,
  type GoalCoach,
  type GoalInput,
  type GoalView,
  type GoalsOverview,
} from '../api'
import Meter from '../components/Meter'
import PageSkeleton from '../components/PageSkeleton'
import { SparkIcon } from '../components/icons'
import { formatDate, todayIst, addDays } from '../dates'
import { formatPaiseShort as formatPaise, paiseToInput, parseRupeesToPaise } from '../money'

/**
 * Saving goals: "Goa trip, ₹40,000 by May". Fifty30 works out what to put aside each pay cycle and
 * compares it with the savings plan and what was actually saved; "Get tips" asks the coach.
 */
export default function Goals() {
  const [data, setData] = useState<GoalsOverview | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [adding, setAdding] = useState(false)
  const [editing, setEditing] = useState<string | null>(null)
  const [toast, setToast] = useState<string | null>(null)
  const [reloads, setReloads] = useState(0)

  useEffect(() => {
    let cancelled = false
    listGoals()
      .then((d) => {
        if (cancelled) return
        setData(d)
        if (d.goals.length === 0) setAdding(true)
      })
      .catch((e: unknown) => {
        if (!cancelled) setError(e instanceof Error ? e.message : 'Something went wrong')
      })
    return () => {
      cancelled = true
    }
  }, [reloads])

  if (!data) {
    return (
      <section className="narrow">
        <h1>Saving goals</h1>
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

  const reload = (message?: string) => {
    if (message) setToast(message)
    setReloads((n) => n + 1)
  }

  return (
    <section className="narrow goals">
      <div className="page-head">
        <div>
          <h1>Saving goals</h1>
          <p className="sub">Save up for something specific. Fifty30 works out how much to put aside each pay cycle.</p>
        </div>
      </div>

      {toast && (
        <p className="toast" role="status">
          {toast}
        </p>
      )}

      {data.goals.length > 0 && <Overview data={data} />}
      {data.goals.some((g) => g.status !== 'DONE') && <Coach key={reloads} />}

      {data.goals.map((goal) =>
        editing === goal.id ? (
          <article key={goal.id} className="card">
            <h2>Change {goal.name}</h2>
            <GoalForm
              initial={goal}
              submitLabel="Save changes"
              onCancel={() => setEditing(null)}
              onSubmit={async (input) => {
                await updateGoal(goal.id, input)
                setEditing(null)
                reload(`${input.name} saved.`)
              }}
            />
          </article>
        ) : (
          <GoalCard
            key={goal.id}
            goal={goal}
            onEdit={() => setEditing(goal.id)}
            onChanged={reload}
          />
        ),
      )}

      {adding ? (
        <article className="card">
          <h2>New goal</h2>
          <GoalForm
            submitLabel="Save goal"
            onCancel={data.goals.length > 0 ? () => setAdding(false) : undefined}
            onSubmit={async (input) => {
              await createGoal(input)
              setAdding(false)
              reload(`${input.name} added.`)
            }}
          />
        </article>
      ) : (
        <button type="button" onClick={() => setAdding(true)}>
          New goal
        </button>
      )}
    </section>
  )
}

function Overview({ data }: { data: GoalsOverview }) {
  const base = data.averageSavedPaise ?? data.plannedSavingsPaise
  const fits = data.perCyclePaise <= base
  return (
    <section className="card goals-overview" aria-label="All goals">
      <p className="label">Your goals need each pay cycle</p>
      <p className={fits ? 'big' : 'big negative'}>{formatPaise(data.perCyclePaise)}</p>
      <p className="muted">
        Savings plan {formatPaise(data.plannedSavingsPaise)}
        {data.averageSavedPaise !== null && <> · saved on average lately {formatPaise(data.averageSavedPaise)}</>}
      </p>
    </section>
  )
}

function Coach() {
  const [coach, setCoach] = useState<GoalCoach | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function ask() {
    setBusy(true)
    setError(null)
    try {
      setCoach(await getGoalCoach())
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  return (
    <section className="card coach" aria-labelledby="coach-title">
      <h2 id="coach-title" className="smart-add-title">
        <SparkIcon /> How to get there
      </h2>
      {coach ? (
        <>
          <ul>
            {coach.lines.map((line) => (
              <li key={line}>{line}</li>
            ))}
          </ul>
          {coach.usedAi && <p className="hint">Written with AI from your own numbers.</p>}
        </>
      ) : (
        <button type="button" className="outline" onClick={() => void ask()} disabled={busy}>
          {busy ? 'Thinking…' : 'Get tips'}
        </button>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </section>
  )
}

function planLine(goal: GoalView): string {
  if (goal.status === 'DONE') return 'Reached. Well done!'
  if (goal.status === 'PAST_DUE') return `The date has passed with ${formatPaise(goal.remainingPaise)} to go.`
  return `Put aside ${formatPaise(goal.perCyclePaise)} each pay cycle (${goal.cyclesLeft} ${
    goal.cyclesLeft === 1 ? 'cycle' : 'cycles'
  } left).`
}

function GoalCard({
  goal,
  onEdit,
  onChanged,
}: {
  goal: GoalView
  onEdit: () => void
  onChanged: (message?: string) => void
}) {
  const [amount, setAmount] = useState('')
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function run(action: () => Promise<unknown>, message: string) {
    setBusy(true)
    setError(null)
    try {
      await action()
      setAmount('')
      setConfirmDelete(false)
      onChanged(message)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  const paise = parseRupeesToPaise(amount)
  return (
    <article className="card goal" aria-label={goal.name}>
      <div className="goal-head">
        <h2>{goal.name}</h2>
        <span className="muted">by {formatDate(goal.targetDate)}</span>
      </div>
      <Meter label={`${goal.name}: ${goal.percent}% saved`} value={goal.savedPaise} max={goal.targetPaise} color="var(--save)" />
      <p>
        <strong>{formatPaise(goal.savedPaise)}</strong> of {formatPaise(goal.targetPaise)} · {goal.percent}%
      </p>
      <p className={goal.status === 'PAST_DUE' ? 'error' : 'muted'}>{planLine(goal)}</p>
      {goal.status !== 'DONE' && (
        <form
          className="goal-add"
          onSubmit={(e) => {
            e.preventDefault()
            if (paise !== null) void run(() => addToGoal(goal.id, paise), `${formatPaise(paise)} put aside for ${goal.name}.`)
          }}
        >
          <div className="amount-mini">
            <span aria-hidden="true">₹</span>
            <input
              aria-label={`Amount to put aside for ${goal.name}`}
              inputMode="decimal"
              placeholder={paiseToInput(goal.perCyclePaise)}
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
            />
          </div>
          <button type="submit" disabled={busy || paise === null}>
            Put aside
          </button>
        </form>
      )}
      <div className="row-actions">
        <button type="button" className="secondary" onClick={onEdit} disabled={busy}>
          Edit
        </button>
        {confirmDelete ? (
          <>
            <button
              type="button"
              className="danger"
              onClick={() => void run(() => deleteGoal(goal.id), `${goal.name} deleted.`)}
              disabled={busy}
            >
              Delete {goal.name}
            </button>
            <button type="button" className="secondary" onClick={() => setConfirmDelete(false)}>
              Keep it
            </button>
          </>
        ) : (
          <button type="button" className="secondary" onClick={() => setConfirmDelete(true)} disabled={busy}>
            Delete
          </button>
        )}
      </div>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </article>
  )
}

function GoalForm({
  initial,
  submitLabel,
  onSubmit,
  onCancel,
}: {
  initial?: GoalView
  submitLabel: string
  onSubmit: (input: GoalInput) => Promise<void>
  onCancel?: () => void
}) {
  const [name, setName] = useState(initial?.name ?? '')
  const [target, setTarget] = useState(initial ? paiseToInput(initial.targetPaise) : '')
  const [saved, setSaved] = useState(initial ? paiseToInput(initial.savedPaise) : '')
  const [date, setDate] = useState(initial?.targetDate ?? '')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function submit() {
    const targetPaise = parseRupeesToPaise(target)
    const savedPaise = saved.trim() ? parseRupeesToPaise(saved) : 0
    const problem = !name.trim()
      ? 'Enter a name'
      : targetPaise === null
        ? 'Enter the amount you need'
        : savedPaise === null
          ? 'Enter what you have saved so far, or leave it empty'
          : !date
            ? 'Choose the date you need it by'
            : null
    if (problem || targetPaise === null || savedPaise === null) {
      setError(problem)
      return
    }
    setBusy(true)
    setError(null)
    try {
      await onSubmit({ name: name.trim(), targetPaise, savedPaise, targetDate: date })
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
      setBusy(false)
    }
  }

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault()
        void submit()
      }}
    >
      <label className="field">
        <span>What for?</span>
        <input value={name} maxLength={60} placeholder="Goa trip" onChange={(e) => setName(e.target.value)} />
      </label>
      <label className="field">
        <span>Amount you need (₹)</span>
        <input inputMode="decimal" value={target} placeholder="40000" onChange={(e) => setTarget(e.target.value)} />
      </label>
      <label className="field">
        <span>Saved so far (₹)</span>
        <input inputMode="decimal" value={saved} placeholder="0" onChange={(e) => setSaved(e.target.value)} />
      </label>
      <label className="field">
        <span>Need it by</span>
        <input
          type="date"
          value={date}
          min={initial ? undefined : addDays(todayIst(), 1)}
          onChange={(e) => setDate(e.target.value)}
        />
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
