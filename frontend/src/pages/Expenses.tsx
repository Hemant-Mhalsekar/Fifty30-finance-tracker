import { useEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import {
  deleteExpense,
  exportExpensesCsv,
  getCurrentCycle,
  listCategories,
  listExpenses,
  updateExpense,
  type BudgetType,
  type Category,
  type Expense,
  type ExpensePage,
} from '../api'
import AskFifty30 from '../components/AskFifty30'
import ExpenseForm from '../components/ExpenseForm'
import ExpenseRow from '../components/ExpenseRow'
import SplitEditor from '../components/SplitEditor'
import { CalendarIcon, DownloadIcon, PencilIcon, ReceiptIcon, SearchIcon, TrashIcon, UsersIcon } from '../components/icons'
import { formatRange, todayIst } from '../dates'
import { dayLabel } from '../display'
import { formatPaiseShort } from '../money'
import EmptyState from '../components/EmptyState'
import PageSkeleton from '../components/PageSkeleton'
import Sheet from '../components/Sheet'
import { useIsPhone } from '../useIsPhone'

const PAGE_SIZE = 20
// How long "Deleted · Undo" stays before the expense is really deleted.
const UNDO_MS = 5_000
// Typing pauses this long before the list reloads, so each key press is not a request.
const SEARCH_DELAY_MS = 300

type Query = { from: string; to: string; categoryId: string; type: BudgetType | ''; q: string; page: number }

const TYPE_FILTERS: { value: BudgetType | ''; label: string; className: string }[] = [
  { value: '', label: 'All', className: '' },
  { value: 'NEED', label: 'Needs', className: 'need' },
  { value: 'WANT', label: 'Wants', className: 'want' },
  { value: 'INVESTMENT', label: 'Investments', className: 'investment' },
]

const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/

// Filters handed over in the address (a category tapped in Reports). Anything malformed is ignored.
function filtersFromAddress(params: URLSearchParams): Partial<Query> {
  const out: Partial<Query> = {}
  const from = params.get('from')
  const to = params.get('to')
  if (from && to && ISO_DATE.test(from) && ISO_DATE.test(to) && from <= to) Object.assign(out, { from, to })
  const categoryId = params.get('categoryId')
  if (categoryId) out.categoryId = categoryId
  const type = params.get('type')
  if (type === 'NEED' || type === 'WANT' || type === 'INVESTMENT') out.type = type
  const q = params.get('q')
  if (q) out.q = q.slice(0, 100)
  return out
}

export default function Expenses() {
  const [params] = useSearchParams()
  // Read once: after that the page's own filters take over.
  const [fromAddress] = useState(() => filtersFromAddress(params))
  const [categories, setCategories] = useState<Category[] | null>(null)
  const [cycleRange, setCycleRange] = useState<{ from: string; to: string } | null>(null)
  const [cycleEnd, setCycleEnd] = useState<string | null>(null)
  const [query, setQuery] = useState<Query | null>(null)
  // What is typed in the search box; copied into the query after a short pause.
  const [searchText, setSearchText] = useState(() => fromAddress.q ?? '')
  // Bumped after an edit or delete to reload the same page.
  const [reloadCount, setReloadCount] = useState(0)
  const [result, setResult] = useState<{ key: string; page: ExpensePage } | null>(null)
  const [error, setError] = useState<string | null>(null)

  const [editingId, setEditingId] = useState<string | null>(null)
  // The expense whose split is open, and what saving it said.
  const [splitting, setSplitting] = useState<Expense | null>(null)
  const [splitNote, setSplitNote] = useState<string | null>(null)
  // Deleted but still undoable for 5 seconds: hidden from the list, then really deleted.
  const [pendingDelete, setPendingDelete] = useState<Expense | null>(null)
  const pendingRef = useRef<Expense | null>(null)
  const undoTimer = useRef<number | undefined>(undefined)
  const [downloading, setDownloading] = useState(false)
  const isPhone = useIsPhone()
  // The wide-screen popover's open state, so Done can close it.
  const [popoverOpen, setPopoverOpen] = useState(false)
  const [filtersOpen, setFiltersOpen] = useState(false)

  // Defaults: the current cycle, everything in it.
  useEffect(() => {
    let cancelled = false
    Promise.all([listCategories(true), getCurrentCycle()])
      .then(([all, cycle]) => {
        if (cancelled) return
        setCategories(all)
        const range = { from: cycle.periodStart, to: todayIst() }
        setCycleRange(range)
        setCycleEnd(cycle.periodEnd)
        setQuery({ ...range, categoryId: '', type: '', q: '', page: 0, ...fromAddress })
      })
      .catch((e: unknown) => {
        if (!cancelled) setError(e instanceof Error ? e.message : 'Something went wrong')
      })
    return () => {
      cancelled = true
    }
  }, [fromAddress])

  useEffect(() => {
    const timer = setTimeout(() => {
      setQuery((q) => (q && q.q !== searchText.trim() ? { ...q, q: searchText.trim(), page: 0 } : q))
    }, SEARCH_DELAY_MS)
    return () => clearTimeout(timer)
  }, [searchText])

  const requestKey = query ? `${JSON.stringify(query)}#${reloadCount}` : null

  useEffect(() => {
    if (!query || !requestKey) return
    let cancelled = false
    listExpenses({ ...query, size: PAGE_SIZE })
      .then((page) => {
        if (cancelled) return
        setResult({ key: requestKey, page })
        setError(null)
      })
      .catch((e: unknown) => {
        if (!cancelled) setError(e instanceof Error ? e.message : 'Something went wrong')
      })
    return () => {
      cancelled = true
    }
  }, [query, requestKey])

  const loading = requestKey !== null && result?.key !== requestKey
  const page = result?.page ?? null
  const editingExpense = page?.items.find((e) => e.id === editingId) ?? null
  const categoryById = new Map((categories ?? []).map((c) => [c.id, c]))

  function closeRow() {
    setEditingId(null)
  }

  // Any filter change goes back to the first page.
  function updateFilter(changes: Partial<Omit<Query, 'page'>>) {
    setQuery((q) => (q ? { ...q, ...changes, page: 0 } : q))
    closeRow()
  }

  function goToPage(next: number) {
    setQuery((q) => (q ? { ...q, page: next } : q))
    closeRow()
  }

  async function handleDownload() {
    if (!query) return
    setDownloading(true)
    setError(null)
    try {
      const { filename, blob } = await exportExpensesCsv(query)
      const url = URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = filename
      document.body.append(link)
      link.click()
      link.remove()
      // Revoked later: some browsers start reading the file only after click() returns.
      setTimeout(() => URL.revokeObjectURL(url), 10_000)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setDownloading(false)
    }
  }

  // Deletes the expense that was waiting, now. Called when the 5 seconds are up, when another
  // expense is deleted, and when the page closes.
  async function finishDelete() {
    window.clearTimeout(undoTimer.current)
    const expense = pendingRef.current
    pendingRef.current = null
    setPendingDelete(null)
    if (!expense) return
    try {
      await deleteExpense(expense.id)
      // Deleting the last row of a later page would leave an empty page.
      if (page && page.items.length === 1 && page.page > 0) {
        goToPage(page.page - 1)
      } else {
        setReloadCount((n) => n + 1)
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    }
  }

  function handleDelete(expense: Expense) {
    if (pendingRef.current) void finishDelete()
    closeRow()
    setError(null)
    pendingRef.current = expense
    setPendingDelete(expense)
    undoTimer.current = window.setTimeout(() => void finishDelete(), UNDO_MS)
  }

  function undoDelete() {
    window.clearTimeout(undoTimer.current)
    pendingRef.current = null
    setPendingDelete(null)
  }

  // Leaving the page (or closing the tab) doesn't keep a deleted expense: it is deleted then.
  useEffect(() => {
    const flush = () => {
      const expense = pendingRef.current
      if (expense) {
        pendingRef.current = null
        deleteExpense(expense.id).catch(() => {})
      }
    }
    window.addEventListener('pagehide', flush)
    return () => {
      window.removeEventListener('pagehide', flush)
      window.clearTimeout(undoTimer.current)
      flush()
    }
  }, [])

  // Editing may keep an archived category in place, but never move into one.
  function editableCategories(expense: Expense): Category[] {
    return (categories ?? [])
      .filter((c) => !c.archived || c.id === expense.categoryId)
      .sort((a, b) => a.name.localeCompare(b.name))
  }

  if (!query || !categories || !cycleRange) {
    return (
      <section>
        <h1>Your Expenses</h1>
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

  const showingCurrentCycle =
    query.from === cycleRange.from &&
    query.to === cycleRange.to &&
    query.categoryId === '' &&
    query.type === '' &&
    query.q === ''
  const rangeIsCycle = query.from === cycleRange.from && query.to === cycleRange.to
  const rangeLabel = rangeIsCycle ? 'This cycle' : formatRange(query.from, query.to)
  const categoryName = query.categoryId ? (categoryById.get(query.categoryId)?.name ?? 'One category') : null
  const dayTotals = new Map((page?.dayTotals ?? []).map((d) => [d.date, d.totalPaise]))
  const first = page ? page.page * PAGE_SIZE + 1 : 0
  const last = page ? page.page * PAGE_SIZE + page.items.length : 0

  // The date and category filters: a popover on wide screens, a bottom sheet on phones.
  const filterPanel = (close: () => void) => (
    <div className="range-panel">
      <div className="two">
        <div className="field">
          <label htmlFor="filter-from">From</label>
          <input
            id="filter-from"
            type="date"
            min="2000-01-01"
            max={query.to}
            value={query.from}
            onChange={(e) => e.target.value && updateFilter({ from: e.target.value })}
          />
        </div>
        <div className="field">
          <label htmlFor="filter-to">To</label>
          <input
            id="filter-to"
            type="date"
            min={query.from}
            max={todayIst()}
            value={query.to}
            onChange={(e) => e.target.value && updateFilter({ to: e.target.value })}
          />
        </div>
      </div>
      <div className="field">
        <label htmlFor="filter-category">Category</label>
        <select
          id="filter-category"
          value={query.categoryId}
          onChange={(e) => updateFilter({ categoryId: e.target.value })}
        >
          <option value="">All categories</option>
          {[...categories]
            .sort((a, b) => a.name.localeCompare(b.name))
            .map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
                {c.archived ? ' (archived)' : ''}
              </option>
            ))}
        </select>
      </div>
      <div className="form-actions">
        <button
          type="button"
          className="secondary"
          disabled={showingCurrentCycle}
          onClick={() => {
            setSearchText('')
            updateFilter({ ...cycleRange, categoryId: '', type: '', q: '' })
          }}
        >
          Reset to this cycle
        </button>
        <button type="button" onClick={close}>
          Done
        </button>
      </div>
    </div>
  )

  return (
    <section className="expenses" aria-busy={loading}>
      <div className="page-head">
        <div>
          <h1>Your Expenses</h1>
          <p className="sub" aria-live="polite">
            {rangeIsCycle ? `${formatRange(query.from, cycleEnd ?? query.to)} pay cycle` : rangeLabel}
            {page && (
              <>
                {' • '}
                <span className="num">{formatPaiseShort(page.totalPaise)}</span> spent across {page.totalItems}{' '}
                {page.totalItems === 1 ? 'expense' : 'expenses'}
              </>
            )}
            {loading ? ' • updating…' : ''}
          </p>
        </div>
        <div className="actions">
          <Link to="/import" className="button outline">
            Import CSV
          </Link>
          <button
            type="button"
            className="outline"
            disabled={downloading || !page || page.totalItems === 0}
            onClick={handleDownload}
          >
            <DownloadIcon size={18} />
            {downloading ? 'Preparing…' : 'Export CSV'}
          </button>
        </div>
      </div>

      <AskFifty30
        onShow={(f) => {
          setSearchText(f.search ?? '')
          updateFilter({ from: f.from, to: f.to, categoryId: f.categoryId ?? '', type: f.type ?? '', q: f.search ?? '' })
        }}
      />

      <div className="filter-bar">
        <div className="search-field">
          <SearchIcon size={18} />
          <input
            type="search"
            aria-label="Search expenses"
            placeholder="Search by description"
            maxLength={100}
            value={searchText}
            onChange={(e) => setSearchText(e.target.value)}
          />
        </div>
        <div className="filter-row">
          {isPhone ? (
            <>
              <button type="button" className="range-picker-button" onClick={() => setFiltersOpen(true)}>
                <CalendarIcon size={16} />
                {rangeLabel}
                {categoryName && ` • ${categoryName}`}
              </button>
              <Sheet open={filtersOpen} title="Filters" onClose={() => setFiltersOpen(false)}>
                {filterPanel(() => setFiltersOpen(false))}
              </Sheet>
            </>
          ) : (
            <details className="range-picker" open={popoverOpen} onToggle={(e) => setPopoverOpen(e.currentTarget.open)}>
              <summary>
                <CalendarIcon size={16} />
                {rangeLabel}
                {categoryName && ` • ${categoryName}`}
              </summary>
              {filterPanel(() => setPopoverOpen(false))}
            </details>
          )}
          <div className="chips type-chips" role="group" aria-label="Type">
            {TYPE_FILTERS.map((t) => (
              <button
                key={t.label}
                type="button"
                className={`chip ${t.className}`}
                aria-pressed={query.type === t.value}
                onClick={() => updateFilter({ type: t.value })}
              >
                {t.label}
              </button>
            ))}
          </div>
        </div>
      </div>

      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}

      {!page && !error && <PageSkeleton variant="list" />}

      {page &&
        (page.items.length === 0 ? (
          query.categoryId || query.type || query.q ? (
            <EmptyState
              icon={<SearchIcon size={26} />}
              title="Nothing matches these filters"
              action={
                <button
                  type="button"
                  className="secondary"
                  onClick={() => {
                    setSearchText('')
                    updateFilter({ categoryId: '', type: '', q: '' })
                  }}
                >
                  Clear filters
                </button>
              }
            >
              Try another category or word, or clear the filters to see everything in these dates.
            </EmptyState>
          ) : rangeIsCycle ? (
            <EmptyState
              icon={<ReceiptIcon size={26} />}
              title="No expenses this cycle yet"
              action={
                <Link className="button" to="/add">
                  Add expense
                </Link>
              }
            >
              Log what you spend and Fifty30 shows where it goes and what you can still spend.
            </EmptyState>
          ) : (
            <EmptyState
              icon={<CalendarIcon size={26} />}
              title="No expenses in these dates"
              action={
                <button type="button" className="secondary" onClick={() => updateFilter(cycleRange)}>
                  Show this cycle
                </button>
              }
            />
          )
        ) : (
          groupByDate(page.items).map(([date, items]) => (
            <section key={date} className="card day-card" aria-label={dayLabel(date)}>
              <div className="day-head">
                <h2>{dayLabel(date)}</h2>
                {dayTotals.has(date) && (
                  <span className="total">
                    <span className="wide-only-inline">Daily total: </span>
                    {formatPaiseShort(dayTotals.get(date)!)}
                  </span>
                )}
              </div>
              <ul className="tx-list">
                {items.filter((expense) => expense.id !== pendingDelete?.id).map((expense) => {
                  const category = categoryById.get(expense.categoryId)
                  if (editingId === expense.id && !isPhone) {
                    return (
                      <li key={expense.id} className="editing">
                        <div className="edit-panel">
                          <h3>Edit expense</h3>
                          <ExpenseForm
                            categories={editableCategories(expense)}
                            initial={expense}
                            submitLabel="Save changes"
                            onSubmit={async (changes) => {
                              await updateExpense(expense.id, changes)
                              closeRow()
                              setReloadCount((n) => n + 1)
                              return null
                            }}
                            onCancel={closeRow}
                          />
                        </div>
                      </li>
                    )
                  }
                  return (
                    <li key={expense.id}>
                      <ExpenseRow
                        expense={expense}
                        category={category}
                        showDate={false}
                        onOpen={() => setEditingId(expense.id)}
                        openLabel={`Edit ${expense.description}, ${formatPaiseShort(expense.amountPaise)}`}
                        actions={
                          <span className="tx-actions">
                            <button
                              type="button"
                              className="icon-plain edit-action"
                              aria-label={`Edit ${expense.description}`}
                              onClick={() => setEditingId(expense.id)}
                            >
                              <PencilIcon size={18} />
                            </button>
                            <button
                              type="button"
                              className="icon-plain"
                              aria-label={`Split ${expense.description}`}
                              onClick={() => setSplitting(expense)}
                            >
                              <UsersIcon size={18} />
                            </button>
                            <button
                              type="button"
                              className="icon-plain"
                              aria-label={`Delete ${expense.description}`}
                              onClick={() => handleDelete(expense)}
                            >
                              <TrashIcon size={18} />
                            </button>
                          </span>
                        }
                      />
                    </li>
                  )
                })}
              </ul>
            </section>
          ))
        ))}

      <Sheet open={splitting !== null} title="Split with friends" onClose={() => setSplitting(null)}>
        {splitting && (
          <SplitEditor
            key={splitting.id}
            expense={splitting}
            onSaved={(message) => {
              setSplitting(null)
              setSplitNote(message)
              setReloadCount((n) => n + 1)
            }}
          />
        )}
      </Sheet>
      {splitNote && (
        <p className="notice" role="status">
          {splitNote} <Link to="/friends">Friends</Link>
        </p>
      )}

      {pendingDelete && (
        <div className="undo-bar" role="status">
          <span>Deleted “{pendingDelete.description}”</span>
          <button type="button" className="small" onClick={undoDelete}>
            Undo
          </button>
          <span className="undo-timer" aria-hidden="true" key={pendingDelete.id} />
        </div>
      )}

      {isPhone && (
        <Sheet open={editingExpense !== null} title="Edit expense" onClose={closeRow}>
          {editingExpense && (
            <ExpenseForm
              categories={editableCategories(editingExpense)}
              initial={editingExpense}
              submitLabel="Save changes"
              onSubmit={async (changes) => {
                await updateExpense(editingExpense.id, changes)
                closeRow()
                setReloadCount((n) => n + 1)
                return null
              }}
              onCancel={closeRow}
            />
          )}
        </Sheet>
      )}

      {page && page.totalItems > 0 && (
        <nav className="pager" aria-label="Pages">
          <span className="muted">
            Showing {first}–{last} of {page.totalItems}
          </span>
          {page.totalPages > 1 && (
            <span className="buttons">
              <button
                type="button"
                className="secondary"
                disabled={loading || page.page === 0}
                onClick={() => goToPage(page.page - 1)}
              >
                Previous
              </button>
              <button
                type="button"
                className="outline"
                disabled={loading || page.page >= page.totalPages - 1}
                onClick={() => goToPage(page.page + 1)}
              >
                Next
              </button>
            </span>
          )}
        </nav>
      )}
    </section>
  )
}

// Items arrive newest first, so groups come out in date order without sorting.
function groupByDate(items: Expense[]): [string, Expense[]][] {
  const groups = new Map<string, Expense[]>()
  for (const item of items) {
    const group = groups.get(item.expenseDate)
    if (group) group.push(item)
    else groups.set(item.expenseDate, [item])
  }
  return [...groups.entries()]
}
