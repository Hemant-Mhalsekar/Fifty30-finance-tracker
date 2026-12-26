import { useEffect, useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { importExpenses, listCategories, previewImport, type BudgetType, type Category, type ImportGuess } from '../api'
import { ArrowLeftIcon, DownloadIcon } from '../components/icons'
import { guessMapping, MAX_IMPORT_ROWS, parseCsv, readLines, type Mapping } from '../csvImport'
import { shortDate } from '../display'
import { formatPaise, formatPaiseShort } from '../money'

// Files bigger than this are not a statement; reading them would only freeze the page.
const MAX_FILE_BYTES = 2 * 1024 * 1024

type Row = ImportGuess & { key: number; include: boolean; pickedType: BudgetType | null }

/**
 * Import a bank or UPI statement (CSV): pick the file, check which column is which, then check the
 * rows with their guessed categories. Rows already logged start unticked; nothing is saved until Import.
 */
export default function ImportCsv() {
  const navigate = useNavigate()
  const [categories, setCategories] = useState<Category[]>([])
  const [fileName, setFileName] = useState<string | null>(null)
  const [cells, setCells] = useState<string[][] | null>(null)
  const [mapping, setMapping] = useState<Mapping | null>(null)
  const [rows, setRows] = useState<Row[] | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [done, setDone] = useState<string | null>(null)

  useEffect(() => {
    listCategories()
      .then((all) => setCategories(all.filter((c) => !c.archived)))
      .catch(() => {})
  }, [])

  async function open(file: File) {
    setError(null)
    setDone(null)
    setRows(null)
    if (file.size > MAX_FILE_BYTES) {
      setError('That file is too big for a statement. Export a shorter date range as CSV.')
      return
    }
    const text = await file.text()
    const parsed = parseCsv(text)
    if (parsed.length === 0 || Math.max(...parsed.map((r) => r.length)) < 2) {
      setError("Couldn't find columns in that file. Is it a CSV export of your statement?")
      return
    }
    setFileName(file.name)
    setCells(parsed)
    setMapping(guessMapping(parsed))
  }

  const parsed = cells && mapping && mapping.date >= 0 && mapping.description >= 0 ? readLines(cells, mapping) : null
  const ready = parsed !== null && (mapping!.amount >= 0 || mapping!.debit >= 0)

  async function check() {
    if (!parsed) return
    setBusy(true)
    setError(null)
    try {
      const guesses = await previewImport(parsed.lines.slice(0, MAX_IMPORT_ROWS))
      setRows(
        guesses.map((g, key) => ({ ...g, key, include: !g.duplicate, pickedType: g.type ?? null })),
      )
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  const chosen = rows?.filter((r) => r.include) ?? []
  const missing = chosen.filter((r) => !r.categoryId || (!categoryType(r.categoryId) && !r.pickedType)).length

  function categoryType(id: string | null): BudgetType | null {
    return categories.find((c) => c.id === id)?.type ?? null
  }

  async function save() {
    setBusy(true)
    setError(null)
    try {
      const result = await importExpenses(
        chosen.map((r) => ({
          date: r.date,
          description: r.description,
          amountPaise: r.amountPaise,
          categoryId: r.categoryId!,
          ...(categoryType(r.categoryId) ? {} : { type: r.pickedType! }),
        })),
      )
      setDone(
        `Imported ${result.added} ${result.added === 1 ? 'expense' : 'expenses'}` +
          (result.skipped > 0 ? `; ${result.skipped} were already logged.` : '.'),
      )
      setRows(null)
      setCells(null)
      setMapping(null)
      setFileName(null)
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  const update = (key: number, change: Partial<Row>) =>
    setRows((all) => all?.map((r) => (r.key === key ? { ...r, ...change } : r)) ?? null)
  const columns = cells ? Math.max(...cells.map((r) => r.length)) : 0
  const columnName = (i: number) => (mapping?.header ? cells?.[0]?.[i] || `Column ${i + 1}` : `Column ${i + 1}`)
  const total = chosen.reduce((t, r) => t + r.amountPaise, 0)

  return (
    <section className="import-csv">
      <div className="page-head">
        <div className="back-title">
          <button type="button" className="icon outline" aria-label="Back" onClick={() => navigate('/expenses')}>
            <ArrowLeftIcon />
          </button>
          <div>
            <h1>Import a statement</h1>
            <p className="sub">A CSV from your bank or UPI app. Only money going out is added.</p>
          </div>
        </div>
      </div>

      {done && (
        <p className="notice" role="status">
          {done} <Link to="/expenses">See expenses</Link>
        </p>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}

      <article className="card import-step" aria-labelledby="import-file-title">
        <h2 id="import-file-title">1. Choose the file</h2>
        <p className="muted">
          In your bank's app or net banking, download the statement as CSV (Excel files: save as CSV first). It's
          read here, in your browser; only the rows you import are sent.
        </p>
        <label className="button secondary import-pick">
          <DownloadIcon size={18} /> {fileName ? `Change file (${fileName})` : 'Choose CSV file'}
          <input
            type="file"
            accept=".csv,text/csv,text/plain"
            className="visually-hidden"
            aria-label="Statement CSV file"
            onChange={(e) => {
              const file = e.target.files?.[0]
              e.target.value = ''
              if (file) void open(file)
            }}
          />
        </label>
      </article>

      {cells && mapping && (
        <article className="card import-step" aria-labelledby="import-columns-title">
          <h2 id="import-columns-title">2. Check the columns</h2>
          <label className="check">
            <input
              type="checkbox"
              checked={mapping.header}
              onChange={(e) => setMapping({ ...mapping, header: e.target.checked })}
            />{' '}
            The first row is column names
          </label>
          <div className="import-columns">
            <ColumnPick label="Date" value={mapping.date} columns={columns} name={columnName} onChange={(v) => setMapping({ ...mapping, date: v })} />
            <ColumnPick
              label="Description"
              value={mapping.description}
              columns={columns}
              name={columnName}
              onChange={(v) => setMapping({ ...mapping, description: v })}
            />
            <ColumnPick
              label="Amount"
              value={mapping.amount}
              columns={columns}
              name={columnName}
              none="Separate money out / in columns"
              onChange={(v) => setMapping({ ...mapping, amount: v })}
            />
            {mapping.amount < 0 ? (
              <>
                <ColumnPick label="Money out (debit)" value={mapping.debit} columns={columns} name={columnName} onChange={(v) => setMapping({ ...mapping, debit: v })} />
                <ColumnPick
                  label="Money in (credit), skipped"
                  value={mapping.credit}
                  columns={columns}
                  name={columnName}
                  none="None"
                  onChange={(v) => setMapping({ ...mapping, credit: v })}
                />
              </>
            ) : (
              <label>
                Which rows are spending?
                <select value={mapping.sign} onChange={(e) => setMapping({ ...mapping, sign: e.target.value as Mapping['sign'] })}>
                  <option value="negative">Only negative amounts (money out)</option>
                  <option value="all">Every row</option>
                </select>
              </label>
            )}
            <label>
              Dates like 03/04/2026 are
              <select value={mapping.dayFirst ? 'day' : 'month'} onChange={(e) => setMapping({ ...mapping, dayFirst: e.target.value === 'day' })}>
                <option value="day">3 April (day first)</option>
                <option value="month">4 March (month first)</option>
              </select>
            </label>
          </div>
          {parsed && (
            <p className="muted" aria-live="polite">
              {parsed.lines.length} {parsed.lines.length === 1 ? 'payment' : 'payments'} found
              {parsed.skippedIn > 0 && `, ${parsed.skippedIn} money in skipped`}
              {parsed.unreadable > 0 && `, ${parsed.unreadable} ${parsed.unreadable === 1 ? 'row' : 'rows'} without a date or amount`}
              {parsed.lines.length > MAX_IMPORT_ROWS && `. The first ${MAX_IMPORT_ROWS} are checked; import the rest after`}.
            </p>
          )}
          <button type="button" disabled={!ready || busy || (parsed?.lines.length ?? 0) === 0} onClick={() => void check()}>
            {busy && !rows ? 'Checking…' : 'Check the rows'}
          </button>
        </article>
      )}

      {rows && (
        <article className="card import-step" aria-labelledby="import-rows-title">
          <div className="card-head">
            <h2 id="import-rows-title">3. Check categories</h2>
            <span className="muted">
              {chosen.length} of {rows.length} ticked · {formatPaiseShort(total)}
            </span>
          </div>
          <p className="muted">
            Categories come from what you logged before and well-known shops. Rows already in Fifty30 start unticked.
          </p>
          <ul className="import-rows" aria-label="Rows to import">
            {rows.map((r) => {
              const fixedType = categoryType(r.categoryId)
              return (
                <li key={r.key} className={r.include ? '' : 'off'} aria-label={r.description}>
                  <input
                    type="checkbox"
                    checked={r.include}
                    aria-label={`Import ${r.description}`}
                    onChange={(e) => update(r.key, { include: e.target.checked })}
                  />
                  <span className="import-main">
                    <span className="import-desc">{r.description}</span>
                    <small className="muted">
                      {shortDate(r.date)}
                      {r.duplicate && ' · already logged'}
                    </small>
                  </span>
                  <strong className="num">{formatPaise(r.amountPaise)}</strong>
                  <select
                    aria-label={`Category for ${r.description}`}
                    value={r.categoryId ?? ''}
                    onChange={(e) => update(r.key, { categoryId: e.target.value || null, include: true })}
                  >
                    <option value="">Pick a category</option>
                    {categories.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name}
                      </option>
                    ))}
                  </select>
                  {r.categoryId && !fixedType && (
                    <select
                      aria-label={`Type for ${r.description}`}
                      value={r.pickedType ?? ''}
                      onChange={(e) => update(r.key, { pickedType: (e.target.value || null) as BudgetType | null })}
                    >
                      <option value="">Need or want?</option>
                      <option value="NEED">Need</option>
                      <option value="WANT">Want</option>
                      <option value="INVESTMENT">Investment</option>
                    </select>
                  )}
                </li>
              )
            })}
          </ul>
          {missing > 0 && (
            <p className="muted" role="status">
              {missing} ticked {missing === 1 ? 'row needs' : 'rows need'} a category first.
            </p>
          )}
          <div className="row-actions">
            <button type="button" disabled={busy || chosen.length === 0 || missing > 0} onClick={() => void save()}>
              {busy ? 'Importing…' : `Import ${chosen.length} ${chosen.length === 1 ? 'expense' : 'expenses'}`}
            </button>
            <button type="button" className="secondary" disabled={busy} onClick={() => setRows(null)}>
              Back to columns
            </button>
          </div>
        </article>
      )}
    </section>
  )
}

function ColumnPick({
  label,
  value,
  columns,
  name,
  none,
  onChange,
}: {
  label: string
  value: number
  columns: number
  name: (i: number) => string
  none?: string
  onChange: (v: number) => void
}) {
  return (
    <label>
      {label}
      <select value={value} onChange={(e) => onChange(Number(e.target.value))}>
        {(none !== undefined || value < 0) && <option value={-1}>{none ?? 'Pick a column'}</option>}
        {Array.from({ length: columns }, (_, i) => (
          <option key={i} value={i}>
            {name(i)}
          </option>
        ))}
      </select>
    </label>
  )
}
