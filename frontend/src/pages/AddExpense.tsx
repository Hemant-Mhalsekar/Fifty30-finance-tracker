import { useEffect, useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router'
import {
  createExpense,
  deleteExpense,
  getCurrentReport,
  listCategories,
  listExpenses,
  type Category,
  type Expense,
  type NewExpense,
} from '../api'
import { categorySpent, crossedCategoryText, crossedLevel, crossedText } from '../budgetAlerts'
import { orderByRecentUse } from '../categoryOrder'
import ExpenseForm from '../components/ExpenseForm'
import QuickRepeats, { type Logged } from '../components/QuickRepeats'
import SmartAdd from '../components/SmartAdd'
import { todayIst } from '../dates'
import { quickRepeats, repeatExpense, type QuickRepeat } from '../quickRepeats'
import { ArrowLeftIcon } from '../components/icons'
import { buzz, vibrationHint } from '../devicePrefs'
import { formatPaise } from '../money'

// How many recent expenses decide the chip order. Enough to cover a few days of logging.
const RECENT_SAMPLE = 50

export default function AddExpense() {
  const [categories, setCategories] = useState<Category[] | null>(null)
  const [repeats, setRepeats] = useState<QuickRepeat[]>([])
  const navigate = useNavigate()
  // From Home's black card: "Say it" or "Scan bill" go straight to Smart add.
  const [params] = useSearchParams()
  const smart = params.get('smart')
  const start = smart === 'voice' || smart === 'photo' ? smart : undefined
  // Back to where the user came from; opened directly (a shortcut or bookmark), back to the dashboard.
  const goBack = () => ((window.history.state as { idx?: number } | null)?.idx ? navigate(-1) : navigate('/'))
  const [loadError, setLoadError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    // Recent use is only a nicety: if that request fails, fall back to alphabetical order.
    Promise.all([listCategories(), listExpenses({ size: RECENT_SAMPLE }).catch(() => null)])
      .then(([all, latest]) => {
        if (cancelled) return
        setCategories(orderByRecentUse(all, latest?.items.map((e) => e.categoryId) ?? []))
        setRepeats(quickRepeats(latest?.items ?? [], all))
      })
      .catch((e: unknown) => {
        if (!cancelled) setLoadError(e instanceof Error ? e.message : 'Something went wrong')
      })
    return () => {
      cancelled = true
    }
  }, [])

  // Saves the expense; a failure (offline included) is shown under the form and nothing is kept.
  async function send(expense: NewExpense, category: Category): Promise<Logged> {
    const saved = await createExpense(expense)
    buzz()
    const alert = await budgetNote(saved, category)
    return {
      message: `Saved ${formatPaise(saved.amountPaise)} in ${category.name}.${alert ? ` ${alert}` : ''}${vibrationHint()}`,
      undo: () => deleteExpense(saved.id),
    }
  }

  // One extra request after saving (the save cleared the cached report, so it is fresh; the
  // dashboard then opens from this answer). Any failure just leaves the note out.
  async function budgetNote(saved: Expense, category: Category): Promise<string | null> {
    if (saved.type === 'INVESTMENT') return null
    const report = await getCurrentReport().catch(() => null)
    if (!report) return null
    const { periodStart, periodEnd } = report.cycle
    if (saved.expenseDate < periodStart || saved.expenseDate > periodEnd) return null
    const line = saved.type === 'NEED' ? report.needs : report.wants
    const level = crossedLevel(line.spentPaise, saved.amountPaise, line.allocatedPaise)
    const notes = level ? [crossedText(saved.type, level, line.spentPaise, line.allocatedPaise)] : []
    // The category's own limit, if it has one.
    if (category.limitPaise) {
      const spent = categorySpent(report, category.id)
      const crossed = crossedLevel(spent, saved.amountPaise, category.limitPaise)
      if (crossed) notes.push(crossedCategoryText(category.name, crossed, spent, category.limitPaise))
    }
    return notes.length ? notes.join(' ') : null
  }

  const save = (expense: NewExpense, category: Category) => send(expense, category).then((r) => r.message)
  const logAgain = (r: QuickRepeat) => send(repeatExpense(r, todayIst()), r.category)

  return (
    <section className="add-expense">
      <div className="page-head">
        <div className="back-title">
          <button type="button" className="icon outline" aria-label="Back" onClick={goBack}>
            <ArrowLeftIcon />
          </button>
          <div>
            <h1>Add Expense</h1>
            <p className="sub">Record a transaction in your current pay cycle</p>
          </div>
        </div>
      </div>
      {loadError && (
        <p className="error" role="alert">
          {loadError}
        </p>
      )}
      {!loadError && !categories && <p className="muted">Loading categories…</p>}
      {categories && (
        // Wide screens: the form on the left, Log again and Smart add on the right.
        <div className="add-layout">
          <div className="card add-main">
            <ExpenseForm
              categories={categories}
              submitLabel="Save Expense"
              resetAfterSubmit
              autoFocus={!start}
              stickyActions
              onSubmit={save}
              onCancel={goBack}
            />
          </div>
          <div className="add-side">
            <QuickRepeats repeats={repeats} onLog={logAgain} />
            <SmartAdd categories={categories} start={start} />
          </div>
        </div>
      )}
    </section>
  )
}
