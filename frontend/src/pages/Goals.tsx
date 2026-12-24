import { useEffect, useId, useState, type ReactNode } from 'react'
import {
  addToGoal,
  createGoal,
  deleteGoal,
  getCurrentCycle,
  getGoalCoach,
  getGoalHistory,
  setGoalState,
  withdrawFromGoal,
  listGoals,
  updateGoal,
  previewGoal,
  type GoalCoach,
  type GoalContribution,
  type GoalHorizon,
  type GoalPriority,
  type GoalInput,
  type GoalView,
  type GoalsOverview,
} from '../api'
import GoalCelebration from '../components/GoalCelebration'
import GoalPlanner from '../components/GoalPlanner'
import GoalProgressChart from '../components/GoalProgressChart'
import GoalTimeline from '../components/GoalTimeline'
import LeftoverSweep from '../components/LeftoverSweep'
import {
  ALMOST_PERCENT,
  goalCounts,
  goalTemplates,
  isOpen,
  monthLabel,
  shownGoals,
  whatIf,
  type GoalFilter,
  type PriorityFilter,
  type GoalSort,
} from '../goalPlanning'
import Meter from '../components/Meter'
import PageSkeleton from '../components/PageSkeleton'
import { PencilIcon, PlusIcon, SparkIcon, TrashIcon } from '../components/icons'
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
  // The goal just reached, for the celebration.
  const [reached, setReached] = useState<GoalView | null>(null)
  const [filter, setFilter] = useState<GoalFilter>('ALL')
  const [sort, setSort] = useState<GoalSort>('PLAN')
  const [priority, setPriority] = useState<PriorityFilter>('ANY')
  // The current pay cycle's last day: plans finish at the end of a cycle.
  const [cycleEnd, setCycleEnd] = useState<string | null>(null)

  useEffect(() => {
    getCurrentCycle()
      .then((c) => setCycleEnd(c.periodEnd))
      .catch(() => {})
  }, [])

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
    <section className="goals">
      <div className="page-head">
        <div>
          <h1>Saving goals</h1>
          <p className="sub">Save up for something specific. Fifty30 works out how much to put aside each pay cycle.</p>
        </div>
        {!adding && data.goals.length > 0 && (
          <div className="actions">
            <button type="button" onClick={() => setAdding(true)}>
              <PlusIcon size={18} /> New goal
            </button>
          </div>
        )}
      </div>

      {toast && (
        <p className="toast" role="status">
          {toast}
        </p>
      )}
      {reached && <GoalCelebration goal={reached} onClose={() => setReached(null)} />}

      <LeftoverSweep key={`sweep-${reloads}`} goals={data.goals} onDone={reload} />

      {data.goals.length > 0 && (
        <Overview data={data}>{data.goals.some(isOpen) && <Coach key={reloads} />}</Overview>
      )}

      {cycleEnd && data.goals.some(isOpen) && (
        <>
          <GoalTimeline goals={data.goals} today={todayIst()} cycleEnd={cycleEnd} />
          <GoalPlanner key={`plan-${reloads}`} data={data} cycleEnd={cycleEnd} onSaved={reload} />
        </>
      )}

      {data.goals.length > 0 && (
        <GoalFilters
          goals={data.goals}
          filter={filter}
          sort={sort}
          priority={priority}
          onFilter={setFilter}
          onSort={setSort}
          onPriority={setPriority}
        />
      )}

      {adding && (
        <article className="card goal-form">
          <h2>New goal</h2>
          <GoalForm
            submitLabel="Save goal"
            overview={data}
            onCancel={data.goals.length > 0 ? () => setAdding(false) : undefined}
            onSubmit={async (input) => {
              await createGoal(input)
              setAdding(false)
              reload(`${input.name} added.`)
            }}
          />
        </article>
      )}

      {data.goals.length > 0 && shownGoals(data.goals, filter, sort, priority).length === 0 && (
        <p className="muted goals-none">No goals here. Try another filter.</p>
      )}
      <div className="goal-grid">
      {shownGoals(data.goals, filter, sort, priority).map((goal) =>
        editing === goal.id ? (
          <article key={goal.id} className="card">
            <h2>Change {goal.name}</h2>
            <GoalForm
              initial={goal}
              submitLabel="Save changes"
              onCancel={() => setEditing(null)}
              onSubmit={async (input) => {
                const saved = await updateGoal(goal.id, input)
                if (saved.status === 'DONE' && goal.status !== 'DONE') setReached(saved)
                setEditing(null)
                reload(`${input.name} saved.`)
              }}
            />
          </article>
        ) : (
          <GoalCard
            key={goal.id}
            goal={goal}
            // Within reach on its own: other goals are what squeeze it.
            crowded={goal.perCyclePaise <= data.plannedSavingsPaise + data.wantsPlanPaise / 2}
            cycleEnd={cycleEnd}
            onEdit={() => setEditing(goal.id)}
            onChanged={reload}
            onReached={setReached}
          />
        ),
      )}
      </div>
    </section>
  )
}

const FILTERS: { value: GoalFilter; label: string }[] = [
  { value: 'ALL', label: 'All' },
  { value: 'ACTIVE', label: 'Active' },
  { value: 'ALMOST', label: 'Almost there' },
  { value: 'COMPLETED', label: 'Completed' },
  { value: 'DROPPED', label: 'Dropped' },
]

const PRIORITY_PICKS: { value: PriorityFilter; label: string }[] = [
  { value: 'ANY', label: 'Any priority' },
  { value: 'HIGH', label: 'High priority' },
  { value: 'MEDIUM', label: 'Medium priority' },
  { value: 'LOW', label: 'Low priority' },
]

const SORTS: { value: GoalSort; label: string }[] = [
  { value: 'PLAN', label: 'Plan order' },
  { value: 'LEFT', label: 'Smallest amount left' },
  { value: 'DATE', label: 'Soonest date' },
]

function GoalFilters({
  goals,
  filter,
  sort,
  priority,
  onFilter,
  onSort,
  onPriority,
}: {
  goals: GoalView[]
  filter: GoalFilter
  sort: GoalSort
  priority: PriorityFilter
  onFilter: (f: GoalFilter) => void
  onSort: (s: GoalSort) => void
  onPriority: (p: PriorityFilter) => void
}) {
  const counts = goalCounts(goals, priority)
  return (
    <div className="goal-filters">
      <div className="chip-row" role="group" aria-label="Show goals">
        {FILTERS.filter((f) => f.value === 'ALL' || counts[f.value] > 0 || f.value === filter).map((f) => (
          <button
            key={f.value}
            type="button"
            className="chip"
            aria-pressed={filter === f.value}
            title={f.value === 'ALMOST' ? `${ALMOST_PERCENT}% saved or more` : undefined}
            onClick={() => onFilter(f.value)}
          >
            {f.label} <span className="count">{counts[f.value]}</span>
          </button>
        ))}
      </div>
      <div className="goal-pickers">
        <select
          aria-label="Priority"
          value={priority}
          onChange={(e) => onPriority(e.target.value as PriorityFilter)}
        >
          {PRIORITY_PICKS.map((p) => (
            <option key={p.value} value={p.value}>
              {p.label}
            </option>
          ))}
        </select>
        <select aria-label="Sort goals" value={sort} onChange={(e) => onSort(e.target.value as GoalSort)}>
          {SORTS.map((s) => (
            <option key={s.value} value={s.value}>
              {s.label}
            </option>
          ))}
        </select>
      </div>
    </div>
  )
}

function Overview({ data, children }: { data: GoalsOverview; children?: ReactNode }) {
  const base = data.averageSavedPaise ?? data.plannedSavingsPaise
  const gap = data.perCyclePaise - base
  const against = data.averageSavedPaise !== null ? 'what you\'ve saved lately' : 'your savings plan'
  // Dropped goals are out of the plan, so out of the totals too.
  const kept = data.goals.filter((g) => g.status !== 'DROPPED')
  const saved = kept.reduce((t, g) => t + Math.min(g.savedPaise, g.targetPaise), 0)
  const target = kept.reduce((t, g) => t + g.targetPaise, 0)
  const reached = kept.filter((g) => g.status === 'DONE').length
  // The bar is the larger of the two: what fits in the plan is green, the rest red.
  const scale = Math.max(data.perCyclePaise, base, 1)
  return (
    <section className="card goals-overview" aria-label="All goals">
      <div className="goals-summary">
        <div className="goals-summary-part">
          <p className="label">This pay cycle</p>
          <p className="goal-big">
            {formatPaise(data.perCyclePaise)} <span className="muted">needed</span>
          </p>
          <div className="need-bar" aria-hidden="true">
            <span className="fits" style={{ width: `${(Math.min(data.perCyclePaise, base) / scale) * 100}%` }} />
            {gap > 0 && <span className="over" style={{ width: `${(gap / scale) * 100}%` }} />}
            <span className="plan-mark" style={{ left: `${(base / scale) * 100}%` }} />
          </div>
          <p className="muted small">
            Savings plan {formatPaise(data.plannedSavingsPaise)}
            {data.averageSavedPaise !== null && <> · saved lately {formatPaise(data.averageSavedPaise)}</>}
          </p>
        </div>
        <div className="goals-summary-part">
          <p className="label">All goals</p>
          <p className="goal-big">
            {formatPaise(saved)} <span className="muted">of {formatPaise(target)}</span>
          </p>
          <Meter label="Saved across all goals" value={saved} max={target} color="var(--save)" track="var(--save-soft)" />
          <p className="muted small">
            {kept.length} {kept.length === 1 ? 'goal' : 'goals'}
            {reached > 0 && `, ${reached} reached`}
          </p>
        </div>
      </div>
      <p className={gap > 0 ? 'goal-fit over' : 'goal-fit'}>
        {gap > 0
          ? `${formatPaise(gap)} more than ${against} each cycle${
              data.incomePaise > 0
                ? `: your goals need ${Math.round((data.perCyclePaise * 100) / data.incomePaise)}% of your ${formatPaise(data.incomePaise)} income`
                : ''
            }.`
          : `Your goals fit in ${against}, with ${formatPaise(-gap)} to spare each cycle.`}
      </p>
      {children}
    </section>
  )
}

/** A ring with the share saved. */
function ProgressRing({ name, percent, done }: { name: string; percent: number; done: boolean }) {
  const r = 22
  const c = 2 * Math.PI * r
  return (
    <svg
      className="goal-ring"
      viewBox="0 0 52 52"
      width="52"
      height="52"
      role="progressbar"
      aria-label={`${name}: ${percent}% saved`}
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={percent}
    >
      <circle cx="26" cy="26" r={r} className="track" />
      <circle
        cx="26"
        cy="26"
        r={r}
        className={done ? 'fill done' : 'fill'}
        strokeDasharray={`${(c * Math.min(100, percent)) / 100} ${c}`}
        transform="rotate(-90 26 26)"
      />
      <text x="26" y="30" textAnchor="middle">
        {done ? '✓' : `${percent}%`}
      </text>
    </svg>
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
    <section className="coach" aria-labelledby="coach-title">
      <div className="coach-head">
        <h2 id="coach-title" className="smart-add-title">
          <SparkIcon /> How to get there
        </h2>
        {!coach && (
          <button type="button" className="outline" onClick={() => void ask()} disabled={busy}>
            {busy ? 'Thinking…' : 'Get tips'}
          </button>
        )}
      </div>
      {coach && (
        <>
          <ul>
            {coach.lines.map((line) => (
              <li key={line}>{line}</li>
            ))}
          </ul>
          {coach.usedAi && <p className="hint">Written with AI from your own numbers.</p>}
        </>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </section>
  )
}

// When it's realistic at the savings plan, in plain words.
function realisticLine(goal: GoalView): string {
  if (!goal.realisticDate) return 'At your savings plan it would take more than 50 years: try a smaller target.'
  if (goal.realisticCycles >= 24) {
    return `At your savings plan it's about ${Math.round(goal.realisticCycles / 12)} years away (${formatDate(
      goal.realisticDate,
    )}): a long-term goal, or start with a smaller target.`
  }
  return `Extend the deadline to ${formatDate(goal.realisticDate)}: at your savings plan it adds up to ${formatPaise(
    goal.targetPaise,
  )} by then.`
}


/** "Halfway to Laptop!" when putting money in takes a goal past 25%, 50% or 75%. */
function milestoneText(name: string, before: number, after: number): string {
  for (const [step, words] of [
    [75, 'Three quarters of the way to'],
    [50, 'Halfway to'],
    [25, 'A quarter of the way to'],
  ] as const) {
    if (before < step && after >= step) return ` ${words} ${name}!`
  }
  return ''
}

function GoalCard({
  goal,
  crowded,
  cycleEnd,
  onEdit,
  onChanged,
  onReached,
}: {
  goal: GoalView
  crowded: boolean
  cycleEnd: string | null
  onEdit: () => void
  onChanged: (message?: string) => void
  onReached: (goal: GoalView) => void
}) {
  const [amount, setAmount] = useState('')
  const [confirmDelete, setConfirmDelete] = useState(false)
  // "Take out", "Bought it" and "Drop", behind one button so the card stays calm.
  const [more, setMore] = useState(false)
  const [taking, setTaking] = useState('')
  const open = isOpen(goal)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  // An action may return its own message (with a milestone); otherwise `message` is shown.
  async function run(action: () => Promise<unknown>, message: string) {
    setBusy(true)
    setError(null)
    try {
      const said = await action()
      setAmount('')
      setTaking('')
      setMore(false)
      setConfirmDelete(false)
      onChanged(typeof said === 'string' ? said : message)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  // Empty box: the per-cycle amount.
  const typed = amount.trim() ? parseRupeesToPaise(amount) : null
  const paise = amount.trim() ? typed : goal.perCyclePaise > 0 ? goal.perCyclePaise : null
  const tone =
    goal.status === 'DROPPED'
      ? 'dropped'
      : goal.status === 'DONE'
        ? 'done'
        : goal.fit === 'FITS'
          ? 'fits'
          : goal.fit === 'STRETCH'
            ? 'stretch'
            : 'out'
  const verdict =
    goal.status === 'DROPPED'
      ? `Dropped${goal.droppedAt ? ` on ${formatDate(goal.droppedAt.slice(0, 10))}` : ''}. Its money and history are kept.`
      : goal.status === 'DONE'
      ? goal.completedAt
        ? `Bought on ${formatDate(goal.completedAt.slice(0, 10))}. Well done!`
        : 'Reached. Well done!'
      : goal.fit === 'FITS'
        ? 'Fits in your savings plan'
        : goal.fit === 'STRETCH'
          ? `A stretch: ${formatPaise(goal.perCyclePaise - goal.fromSavingsPaise)} a cycle from wants`
          : crowded
            ? 'Out of reach with your other goals'
            : `Out of reach: ${goal.incomePercent}% of your income`
  return (
    <article className={`card goal ${tone}`} aria-label={goal.name}>
      <div className="goal-head">
        <ProgressRing name={goal.name} percent={goal.percent} done={goal.status === 'DONE'} />
        <div className="goal-title">
          <h2>{goal.name}</h2>
          <p className="goal-tags">
            <span className={`goal-tag ${goal.priority.toLowerCase()}`}>
              {goal.priority === 'HIGH' ? 'High' : goal.priority === 'LOW' ? 'Low' : 'Medium'} priority
            </span>
            <span className="goal-tag">{goal.horizon === 'LONG' ? 'Long term' : 'Short term'}</span>
            <span className="goal-tag plain">by {formatDate(goal.targetDate)}</span>
          </p>
        </div>
        <div className="goal-tools">
          <button type="button" className="icon-plain" aria-label={`Edit ${goal.name}`} onClick={onEdit} disabled={busy}>
            <PencilIcon />
          </button>
          <button
            type="button"
            className="icon-plain"
            aria-label={`Delete ${goal.name}`}
            onClick={() => setConfirmDelete(true)}
            disabled={busy}
          >
            <TrashIcon />
          </button>
        </div>
      </div>

      <dl className="goal-figures">
        <div>
          <dt>Saved</dt>
          <dd>{formatPaise(goal.savedPaise)}</dd>
        </div>
        <div>
          <dt>Goal</dt>
          <dd>{formatPaise(goal.targetPaise)}</dd>
        </div>
        <div>
          <dt>{goal.status === 'PAST_DUE' ? 'Still to go' : 'Per cycle'}</dt>
          <dd>
            {goal.status === 'DONE'
              ? '–'
              : goal.status === 'PAST_DUE'
                ? formatPaise(goal.remainingPaise)
                : formatPaise(goal.perCyclePaise)}
          </dd>
        </div>
      </dl>

      <div className={`goal-status ${tone}`}>
        <p className="goal-status-line">
          <span className="dot" aria-hidden="true" />
          <strong>{verdict}</strong>
          {goal.status === 'ACTIVE' && (
            <span className="muted">
              {' '}
              · {goal.cyclesLeft} {goal.cyclesLeft === 1 ? 'cycle' : 'cycles'} left
            </span>
          )}
        </p>
        {goal.fit && goal.fit !== 'FITS' && <p className="goal-advice">{realisticLine(goal)}</p>}
        {goal.status === 'PAST_DUE' && <p className="goal-advice">The date has passed: pick a new one.</p>}
        {goal.plannedPaise && goal.plannedDate && goal.status !== 'DONE' && (
          <p className="goal-advice">
            Your plan: {formatPaise(goal.plannedPaise)} a cycle, so {formatPaise(goal.targetPaise)} by{' '}
            {formatDate(goal.plannedDate)}.
          </p>
        )}
        {goal.fit &&
          goal.fit !== 'FITS' &&
          goal.realisticDate &&
          goal.realisticCycles < 24 &&
          goal.realisticDate > goal.targetDate && (
            <button
              type="button"
              className="outline small"
              disabled={busy}
              onClick={() =>
                void run(
                  () =>
                    updateGoal(goal.id, {
                      name: goal.name,
                      targetPaise: goal.targetPaise,
                      savedPaise: goal.savedPaise,
                      targetDate: goal.realisticDate!,
                      priority: goal.priority,
                      horizon: goal.horizonChosen ? goal.horizon : null,
                      plannedPaise: goal.plannedPaise,
                    }),
                  `${goal.name} moved to ${formatDate(goal.realisticDate!)}.`,
                )
              }
            >
              Use {formatDate(goal.realisticDate)}
            </button>
          )}
      </div>

      {confirmDelete ? (
        <div className="row-actions goal-actions">
          <span className="muted">Delete {goal.name}?</span>
          <button
            type="button"
            className="danger"
            onClick={() => void run(() => deleteGoal(goal.id), `${goal.name} deleted.`)}
            disabled={busy}
          >
            Yes, delete
          </button>
          <button type="button" className="secondary" onClick={() => setConfirmDelete(false)}>
            Keep it
          </button>
        </div>
      ) : (
        open && (
          <form
            className="goal-add"
            onSubmit={(e) => {
              e.preventDefault()
              if (paise === null) return
              void run(async () => {
                const after = await addToGoal(goal.id, paise)
                if (after.status === 'DONE') onReached(after)
                return `${formatPaise(paise)} put aside for ${goal.name}.${milestoneText(goal.name, goal.percent, after.percent)}`
              }, `${formatPaise(paise)} put aside for ${goal.name}.`)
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
              {paise === null ? 'Put aside' : `Put aside ${formatPaise(paise)}`}
            </button>
          </form>
        )
      )}
      {open && cycleEnd && !confirmDelete && <WhatIf goal={goal} cycleEnd={cycleEnd} />}

      {!confirmDelete && (
        <div className="goal-more">
          {open ? (
            <button
              type="button"
              className="secondary small"
              aria-expanded={more}
              onClick={() => setMore((m) => !m)}
              disabled={busy}
            >
              {more ? 'Fewer options' : 'Take out, bought it, drop'}
            </button>
          ) : (
            <button
              type="button"
              className="secondary small"
              disabled={busy}
              onClick={() => void run(() => setGoalState(goal.id, 'restore'), `${goal.name} is back in your plan.`)}
            >
              {goal.status === 'DROPPED' ? 'Restore' : 'Back into the plan'}
            </button>
          )}
          {more && open && (
            <div className="goal-more-panel">
              {goal.savedPaise > 0 && (
                <form
                  className="goal-add"
                  onSubmit={(e) => {
                    e.preventDefault()
                    const out = parseRupeesToPaise(taking)
                    if (!out) return
                    void run(() => withdrawFromGoal(goal.id, out), `${formatPaise(out)} taken out of ${goal.name}.`)
                  }}
                >
                  <div className="amount-mini">
                    <span aria-hidden="true">₹</span>
                    <input
                      aria-label={`Amount to take out of ${goal.name}`}
                      inputMode="decimal"
                      placeholder={paiseToInput(goal.savedPaise)}
                      value={taking}
                      onChange={(e) => setTaking(e.target.value)}
                    />
                  </div>
                  <button type="submit" className="secondary" disabled={busy || !parseRupeesToPaise(taking)}>
                    Take out
                  </button>
                </form>
              )}
              <div className="row-actions">
                <button
                  type="button"
                  className="secondary"
                  disabled={busy}
                  onClick={() => void run(() => setGoalState(goal.id, 'bought'), `${goal.name} marked bought. Well done!`)}
                >
                  Bought it
                </button>
                <button
                  type="button"
                  className="secondary"
                  disabled={busy}
                  onClick={() =>
                    void run(
                      () => setGoalState(goal.id, 'drop'),
                      `${goal.name} dropped. It's under Dropped, with its money and history, to restore later.`,
                    )
                  }
                >
                  Drop for now
                </button>
              </div>
              <p className="muted small">
                Bought it moves the goal to Completed with today's date. Drop takes it out of the plan; Restore puts it
                back.
              </p>
            </div>
          )}
        </div>
      )}

      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <GoalHistory goal={goal} />
    </article>
  )
}

const EXTRAS = [50_000, 100_000, 200_000]

/** "What if I put aside more?": a few amounts and how much sooner each gets there. */
function WhatIf({ goal, cycleEnd }: { goal: GoalView; cycleEnd: string }) {
  const [extra, setExtra] = useState<number | null>(null)
  const result = extra === null ? null : whatIf(goal, extra, cycleEnd)
  return (
    <div className="what-if">
      <div className="what-if-row" role="group" aria-label={`What if you put aside more for ${goal.name}`}>
        <span className="muted small">What if, each cycle:</span>
        {EXTRAS.map((x) => (
          <button
            key={x}
            type="button"
            className="chip small"
            aria-pressed={extra === x}
            onClick={() => setExtra(extra === x ? null : x)}
          >
            +{formatPaise(x)}
          </button>
        ))}
      </div>
      {result && (
        <p className="what-if-answer" role="status">
          {formatPaise(result.perCyclePaise)} a cycle reaches it in {monthLabel(result.finish)}
          {result.monthsSooner > 0
            ? `, ${result.monthsSooner} ${result.monthsSooner === 1 ? 'month' : 'months'} sooner.`
            : '. About the same time.'}
        </p>
      )}
    </div>
  )
}

const KIND_WORDS: Record<GoalContribution['kind'], string> = {
  START: 'Already saved',
  ADD: 'Put aside',
  EDIT: 'Changed by hand',
  WITHDRAW: 'Taken out',
}

/** What went into the goal and when; loaded the first time it's opened, again after each change. */
function GoalHistory({ goal }: { goal: GoalView }) {
  const goalId = goal.id
  const savedPaise = goal.savedPaise
  const [open, setOpen] = useState(false)
  const [items, setItems] = useState<GoalContribution[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    if (!open) return
    let cancelled = false
    getGoalHistory(goalId)
      .then((h) => !cancelled && setItems(h))
      .catch((e: unknown) => !cancelled && setError(e instanceof Error ? e.message : 'Something went wrong'))
    return () => {
      cancelled = true
    }
    // savedPaise: a new "Put aside" shows straight away.
  }, [open, goalId, savedPaise])

  return (
    <details className="goal-history" onToggle={(e) => setOpen((e.target as HTMLDetailsElement).open)}>
      <summary>History</summary>
      {error ? (
        <p className="error" role="alert">
          {error}
        </p>
      ) : !items ? (
        <p className="muted">Loading…</p>
      ) : items.length === 0 ? (
        <p className="muted">Nothing put aside yet.</p>
      ) : (
        <>
        <GoalProgressChart history={items} targetPaise={goal.targetPaise} targetDate={goal.targetDate} />
        <ul aria-label="What went into this goal">
          {items.map((c, i) => (
            <li key={`${c.createdAt}-${i}`}>
              <span>
                {KIND_WORDS[c.kind]}
                <span className="muted"> · {formatDate(c.createdAt.slice(0, 10))}</span>
              </span>
              <span className={`num ${c.amountPaise < 0 ? 'negative' : 'positive'}`}>
                {c.amountPaise < 0 ? '−' : '+'}
                {formatPaise(Math.abs(c.amountPaise))}
              </span>
            </li>
          ))}
        </ul>
        </>
      )}
    </details>
  )
}

const PRIORITIES: { value: GoalPriority; label: string }[] = [
  { value: 'HIGH', label: 'High' },
  { value: 'MEDIUM', label: 'Medium' },
  { value: 'LOW', label: 'Low' },
]

function GoalForm({
  initial,
  overview,
  submitLabel,
  onSubmit,
  onCancel,
}: {
  initial?: GoalView
  /** For a new goal: the starting templates are sized to this income. */
  overview?: GoalsOverview
  submitLabel: string
  onSubmit: (input: GoalInput) => Promise<void>
  onCancel?: () => void
}) {
  const id = useId()
  const [name, setName] = useState(initial?.name ?? '')
  const [target, setTarget] = useState(initial ? paiseToInput(initial.targetPaise) : '')
  const [saved, setSaved] = useState(initial ? paiseToInput(initial.savedPaise) : '')
  const [date, setDate] = useState(initial?.targetDate ?? '')
  const [planned, setPlanned] = useState(initial?.plannedPaise ? paiseToInput(initial.plannedPaise) : '')
  const [priority, setPriority] = useState<GoalPriority>(initial?.priority ?? 'MEDIUM')
  // null: follow the date.
  const [horizon, setHorizon] = useState<GoalHorizon | null>(initial?.horizonChosen ? initial.horizon : null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [preview, setPreview] = useState<GoalView | null>(null)

  const targetPaise = parseRupeesToPaise(target)
  const savedPaise = saved.trim() ? parseRupeesToPaise(saved) : 0
  const plannedPaise = planned.trim() ? parseRupeesToPaise(planned) : null
  const autoHorizon: GoalHorizon = date && date > addDays(todayIst(), 365) ? 'LONG' : 'SHORT'
  const input: GoalInput | null =
    targetPaise !== null && savedPaise !== null && (date || plannedPaise !== null) && (!planned.trim() || plannedPaise !== null)
      ? {
          name: name.trim(),
          targetPaise,
          savedPaise,
          targetDate: date || null,
          priority,
          horizon,
          plannedPaise,
        }
      : null
  const key = input ? JSON.stringify(input) : ''

  // The live check, a moment after typing stops.
  useEffect(() => {
    if (!input) {
      setPreview(null)
      return
    }
    let cancelled = false
    const timer = window.setTimeout(() => {
      previewGoal({ ...input, id: initial?.id })
        .then((p) => {
          if (!cancelled) setPreview(p)
        })
        .catch(() => {
          if (!cancelled) setPreview(null)
        })
    }, 400)
    return () => {
      cancelled = true
      window.clearTimeout(timer)
    }
    // key stands for input.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, initial?.id])

  async function submit() {
    const problem = !name.trim()
      ? 'Enter a name'
      : targetPaise === null
        ? 'Enter the amount you need'
        : savedPaise === null
          ? 'Enter what you have saved so far, or leave it empty'
          : planned.trim() && plannedPaise === null
            ? 'Enter how much you can put aside each cycle, or leave it empty'
            : !date && plannedPaise === null
              ? 'Choose the date you need it by, or how much you can put aside each cycle'
              : null
    if (problem || !input) {
      setError(problem)
      return
    }
    setBusy(true)
    setError(null)
    try {
      await onSubmit(input)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
      setBusy(false)
    }
  }

  return (
    <form
      className="goal-form-fields"
      onSubmit={(e) => {
        e.preventDefault()
        void submit()
      }}
    >
      {!initial && overview && overview.incomePaise > 0 && (
        <div className="goal-templates">
          <span className="label-text">Start from</span>
          <div className="chip-row" role="group" aria-label="Start from a template">
            {goalTemplates(overview, todayIst()).map((t) => (
              <button
                key={t.key}
                type="button"
                className="chip"
                onClick={() => {
                  setName(t.name)
                  setTarget(paiseToInput(t.targetPaise))
                  setDate(t.targetDate)
                  setPriority(t.priority)
                  setHorizon(t.horizon)
                  setPlanned('')
                }}
              >
                {t.label}
              </button>
            ))}
          </div>
          <p className="hint">Sized to your income; change anything before saving.</p>
        </div>
      )}
      <label className="field">
        <span>What for?</span>
        <input value={name} maxLength={60} placeholder="Goa trip" onChange={(e) => setName(e.target.value)} />
      </label>
      <div className="goal-form-row">
        <label className="field">
          <span>Amount you need (₹)</span>
          <input inputMode="decimal" value={target} placeholder="40000" onChange={(e) => setTarget(e.target.value)} />
        </label>
        <label className="field">
          <span>Saved so far (₹)</span>
          <input inputMode="decimal" value={saved} placeholder="0" onChange={(e) => setSaved(e.target.value)} />
        </label>
      </div>
      <div className="goal-form-row">
        <label className="field">
          <span>Need it by</span>
          <input
            type="date"
            value={date}
            min={initial ? undefined : addDays(todayIst(), 1)}
            onChange={(e) => setDate(e.target.value)}
          />
        </label>
        <label className="field">
          <span>I can put aside each cycle (₹, optional)</span>
          <input
            inputMode="decimal"
            value={planned}
            placeholder="3000"
            onChange={(e) => setPlanned(e.target.value)}
          />
        </label>
      </div>
      <p className="hint">Leave the date empty and give an amount: Fifty30 works out when you'll get there.</p>
      <fieldset className="field">
        <legend>Priority</legend>
        <div className="segmented">
          {PRIORITIES.map((p) => (
            <label key={p.value}>
              <input
                type="radio"
                name={`${id}-priority`}
                value={p.value}
                checked={priority === p.value}
                onChange={() => setPriority(p.value)}
              />
              {p.label}
            </label>
          ))}
        </div>
      </fieldset>
      <fieldset className="field">
        <legend>Term</legend>
        <div className="segmented">
          {(['SHORT', 'LONG'] as GoalHorizon[]).map((h) => (
            <label key={h}>
              <input
                type="radio"
                name={`${id}-horizon`}
                value={h}
                checked={(horizon ?? autoHorizon) === h}
                onChange={() => setHorizon(h)}
              />
              {h === 'SHORT' ? 'Short term' : 'Long term'}
            </label>
          ))}
        </div>
        {horizon === null && <p className="hint">Set from the date: within a year is short term.</p>}
      </fieldset>

      {preview && <GoalCheck goal={preview} onUseDate={setDate} />}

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

/** The form's live check: what the goal needs, whether it's realistic, and a better date if not. */
function GoalCheck({ goal, onUseDate }: { goal: GoalView; onUseDate: (date: string) => void }) {
  const tone = goal.fit === 'FITS' ? 'fits' : goal.fit === 'STRETCH' ? 'stretch' : 'out'
  return (
    <section className={`goal-check ${tone}`} aria-label="Is this goal realistic?" aria-live="polite">
      <p>
        <strong>
          {formatPaise(goal.perCyclePaise)} a cycle by {formatDate(goal.targetDate)}
        </strong>{' '}
        ({goal.incomePercent}% of your income).{' '}
        {goal.fit === 'FITS'
          ? 'Fits in your savings plan.'
          : goal.fit === 'STRETCH'
            ? `A stretch: ${formatPaise(goal.perCyclePaise - goal.fromSavingsPaise)} a cycle would come out of wants.`
            : 'Not realistic on your income.'}
      </p>
      {goal.plannedPaise && goal.plannedDate && (
        <p>
          At your {formatPaise(goal.plannedPaise)} a cycle you'll have {formatPaise(goal.targetPaise)} by{' '}
          {formatDate(goal.plannedDate)}.
        </p>
      )}
      {goal.fit !== 'FITS' && goal.realisticDate && (
        <>
          <p>
            Extend the deadline to <strong>{formatDate(goal.realisticDate)}</strong>: putting your savings plan into
            your goals ({goal.priority === 'HIGH' ? 'this one first' : 'higher priority and sooner ones first'}), it
            adds up to {formatPaise(goal.targetPaise)} by then.
          </p>
          {goal.realisticDate > goal.targetDate && (
            <button type="button" className="outline" onClick={() => onUseDate(goal.realisticDate!)}>
              Use {formatDate(goal.realisticDate)}
            </button>
          )}
        </>
      )}
      {goal.fit !== 'FITS' && !goal.realisticDate && (
        <p>At your savings plan it would take more than 50 years: try a smaller target.</p>
      )}
    </section>
  )
}
