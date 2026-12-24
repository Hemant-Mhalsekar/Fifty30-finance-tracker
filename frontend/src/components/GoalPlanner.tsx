import { useMemo, useState } from 'react'
import { putAsideAcrossGoals, updateGoal, type GoalView, type GoalsOverview } from '../api'
import { allocate, cyclesLate, cyclesToFinish, finishDate, isOpen, monthLabel, planOrder, startingAmounts } from '../goalPlanning'
import { formatPaiseShort, paiseToInput, parseRupeesToPaise } from '../money'

type Props = {
  data: GoalsOverview
  /** The current pay cycle's last day: plans finish at the end of a cycle. */
  cycleEnd: string
  onSaved: (message: string) => void
}

// ₹100 steps on the sliders: whole hundreds, like the plans the server works out.
const STEP = 10_000

/**
 * The planner: how this cycle's savings plan is shared across goals. A slider per goal moves its
 * finish date as you drag; the fixes fit it in the plan, or take some from Wants. Then "Put aside
 * now" does pay day's split in one go.
 */
export default function GoalPlanner({ data, cycleEnd, onSaved }: Props) {
  const open = useMemo(() => data.goals.filter(isOpen).sort(planOrder), [data.goals])
  const [amounts, setAmounts] = useState<Map<string, number>>(() => startingAmounts(data.goals))
  const [fromWants, setFromWants] = useState(0)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  if (open.length === 0) return null

  const plan = Math.max(0, data.plannedSavingsPaise)
  const budget = plan + fromWants
  const total = open.reduce((t, g) => t + (amounts.get(g.id) ?? 0), 0)
  const over = total - budget
  const maxFromWants = Math.floor(data.wantsPlanPaise / 2 / STEP) * STEP
  const changed = open.filter((g) => (amounts.get(g.id) ?? 0) !== (g.plannedPaise ?? g.perCyclePaise))

  function set(id: string, paise: number) {
    setAmounts((m) => new Map(m).set(id, paise))
  }

  async function run(action: () => Promise<string>) {
    setBusy(true)
    setError(null)
    try {
      onSaved(await action())
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  // Each changed goal keeps its amount and gets the date that amount reaches.
  const savePlan = () =>
    run(async () => {
      for (const g of changed) {
        const per = amounts.get(g.id) ?? 0
        const cycles = cyclesToFinish(g.remainingPaise, per)
        if (cycles === null || per <= 0) continue
        await updateGoal(g.id, {
          name: g.name,
          targetPaise: g.targetPaise,
          savedPaise: g.savedPaise,
          targetDate: finishDate(cycleEnd, cycles),
          priority: g.priority,
          horizon: g.horizonChosen ? g.horizon : null,
          plannedPaise: per,
        })
      }
      return 'Plan saved. Each goal now has the date its amount reaches.'
    })

  return (
    <section className="card goal-planner" aria-labelledby="planner-title">
      <div className="card-head">
        <div>
          <h2 id="planner-title">Plan this cycle</h2>
          <p>Share your savings plan across goals. Drag a goal's amount and its finish date moves.</p>
        </div>
      </div>

      <div className="planner-budget">
        <div className="planner-budget-row">
          <span>
            <strong className="num">{formatPaiseShort(total)}</strong> planned of{' '}
            <strong className="num">{formatPaiseShort(budget)}</strong>
            {fromWants > 0 && <span className="muted"> (savings plan + {formatPaiseShort(fromWants)} from Wants)</span>}
          </span>
          <span className={over > 0 ? 'planner-over' : 'planner-ok'}>
            {over > 0 ? `${formatPaiseShort(over)} more than you have` : `${formatPaiseShort(-over)} to spare`}
          </span>
        </div>
        <div className="need-bar" aria-hidden="true">
          <span className="fits" style={{ width: `${(Math.min(total, budget) / Math.max(total, budget, 1)) * 100}%` }} />
          {over > 0 && <span className="over" style={{ width: `${(over / Math.max(total, budget, 1)) * 100}%` }} />}
        </div>
        {over > 0 && (
          <div className="planner-fixes" role="group" aria-label="Ways to fit the plan">
            <button type="button" className="secondary small" onClick={() => setAmounts(allocate(open, budget))}>
              Fit my savings plan
            </button>
            {maxFromWants > fromWants && (
              <button
                type="button"
                className="secondary small"
                onClick={() => setFromWants(Math.min(maxFromWants, Math.ceil((fromWants + over) / STEP) * STEP))}
              >
                Take {formatPaiseShort(Math.min(maxFromWants - fromWants, Math.ceil(over / STEP) * STEP))} from Wants
              </button>
            )}
            <span className="muted small">Or lower an amount: its date moves later.</span>
          </div>
        )}
      </div>

      <ul className="planner-list">
        {open.map((g) => (
          <PlannerRow key={g.id} goal={g} amount={amounts.get(g.id) ?? 0} cycleEnd={cycleEnd} onChange={(p) => set(g.id, p)} />
        ))}
      </ul>

      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <div className="row-actions">
        <button type="button" disabled={busy || changed.length === 0} onClick={() => void savePlan()}>
          Save plan
        </button>
        <button
          type="button"
          className="secondary"
          disabled={busy || changed.length === 0}
          onClick={() => {
            setAmounts(startingAmounts(data.goals))
            setFromWants(0)
          }}
        >
          Reset
        </button>
      </div>

      <PayDaySplit data={data} busy={busy} run={run} />
    </section>
  )
}

function PlannerRow({
  goal,
  amount,
  cycleEnd,
  onChange,
}: {
  goal: GoalView
  amount: number
  cycleEnd: string
  onChange: (paise: number) => void
}) {
  // Up to twice what it needs, or all that's left, whichever is less; at least ₹1,000.
  const max = Math.max(100_000, Math.ceil(Math.min(goal.remainingPaise, Math.max(goal.perCyclePaise * 2, STEP)) / STEP) * STEP)
  const cycles = cyclesToFinish(goal.remainingPaise, amount)
  const finish = cycles === null ? null : finishDate(cycleEnd, cycles)
  const late = finish ? cyclesLate(cycleEnd, goal.targetDate, finish) : null
  return (
    <li className="planner-row">
      <div className="planner-row-top">
        <label htmlFor={`plan-${goal.id}`} className="planner-name">
          {goal.name}
          <span className={`goal-tag ${goal.priority.toLowerCase()}`}>
            {goal.priority === 'HIGH' ? 'High' : goal.priority === 'LOW' ? 'Low' : 'Medium'}
          </span>
        </label>
        <span className="planner-amount num">{formatPaiseShort(amount)} a cycle</span>
      </div>
      <input
        id={`plan-${goal.id}`}
        type="range"
        min={0}
        max={max}
        step={STEP}
        value={Math.min(amount, max)}
        aria-valuetext={`${formatPaiseShort(amount)} a cycle`}
        onChange={(e) => onChange(Number(e.target.value))}
      />
      <p className={`planner-when ${late !== null && late > 0 ? 'late' : ''}`}>
        {finish === null
          ? 'Nothing a cycle: not reached'
          : `Reached ${monthLabel(finish)}${
              late === null || late === 0
                ? ', on time'
                : late > 0
                  ? `, ${late} ${late === 1 ? 'cycle' : 'cycles'} after your date`
                  : `, ${-late} ${late === -1 ? 'cycle' : 'cycles'} early`
            }`}
        <span className="muted"> · {formatPaiseShort(goal.remainingPaise)} to go</span>
      </p>
    </li>
  )
}

/** Pay day: an amount across goals in plan order, previewed before it's put aside. */
function PayDaySplit({
  data,
  busy,
  run,
}: {
  data: GoalsOverview
  busy: boolean
  run: (action: () => Promise<string>) => Promise<void>
}) {
  const need = data.goals.filter(isOpen).reduce((t, g) => t + Math.min(g.perCyclePaise, g.remainingPaise), 0)
  const [text, setText] = useState(() => paiseToInput(Math.min(Math.max(0, data.plannedSavingsPaise), need)))
  const amount = parseRupeesToPaise(text)
  const preview = amount ? [...allocate(data.goals, amount)].filter(([, p]) => p > 0) : []
  const name = (id: string) => data.goals.find((g) => g.id === id)?.name ?? ''
  if (need <= 0) return null
  return (
    <div className="payday" aria-labelledby="payday-title">
      <h3 id="payday-title">Pay day: put aside across goals</h3>
      <p className="muted small">Shared in plan order, each up to what it needs this cycle. Each goal's history gets a line.</p>
      <form
        className="goal-add"
        onSubmit={(e) => {
          e.preventDefault()
          if (!amount) return
          void run(async () => {
            const result = await putAsideAcrossGoals(amount)
            const total = result.added.reduce((t, a) => t + a.amountPaise, 0)
            return `${formatPaiseShort(total)} put aside across ${result.added.length} ${result.added.length === 1 ? 'goal' : 'goals'}.`
          })
        }}
      >
        <div className="amount-mini">
          <span aria-hidden="true">₹</span>
          <input aria-label="Amount to put aside across goals" inputMode="decimal" value={text} onChange={(e) => setText(e.target.value)} />
        </div>
        <button type="submit" disabled={busy || !amount}>
          {amount ? `Put aside ${formatPaiseShort(amount)}` : 'Put aside'}
        </button>
      </form>
      {preview.length > 0 && (
        <ul className="payday-preview" aria-label="How it would be shared">
          {preview.map(([id, paise]) => (
            <li key={id}>
              <span>{name(id)}</span>
              <span className="num">{formatPaiseShort(paise)}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
