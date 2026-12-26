// Bank and UPI statements as CSV, read in the browser: only the rows picked go to the server.
// The app's copy is mobile/lib/core/csv_import.dart; keep the two in step.

export type Mapping = {
  /** The first row names the columns. */
  header: boolean
  date: number
  description: number
  /** One amount column, or -1 when the file has separate money-out and money-in columns. */
  amount: number
  /** Money out (debit / withdrawal). Used when amount is -1. */
  debit: number
  /** Money in (credit / deposit): rows with only this are skipped. -1 for none. */
  credit: number
  /** With one amount column: which rows are money out. */
  sign: 'negative' | 'all'
  /** 03/04/2026 is 3 April (day first, as in India) or 4 March. */
  dayFirst: boolean
}

export type StatementLine = { date: string; description: string; amountPaise: number }

export type Parsed = { lines: StatementLine[]; skippedIn: number; unreadable: number }

export const MAX_IMPORT_ROWS = 1000

/** RFC 4180 CSV: quoted cells, doubled quotes, commas and line breaks inside quotes. Semicolons and tabs too. */
export function parseCsv(text: string): string[][] {
  const clean = text.replace(/^\uFEFF/, '')
  const firstLine = clean.split(/\r?\n/, 1)[0] ?? ''
  const count = (ch: string) => firstLine.split(ch).length - 1
  const sep = count('\t') > count(',') ? '\t' : count(';') > count(',') ? ';' : ','
  const rows: string[][] = []
  let row: string[] = []
  let cell = ''
  let quoted = false
  for (let i = 0; i < clean.length; i++) {
    const ch = clean[i]
    if (quoted) {
      if (ch === '"') {
        if (clean[i + 1] === '"') {
          cell += '"'
          i++
        } else quoted = false
      } else cell += ch
    } else if (ch === '"' && cell.trim() === '') {
      quoted = true
      cell = ''
    } else if (ch === sep) {
      row.push(cell.trim())
      cell = ''
    } else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && clean[i + 1] === '\n') i++
      row.push(cell.trim())
      if (row.some((c) => c !== '')) rows.push(row)
      row = []
      cell = ''
    } else cell += ch
  }
  row.push(cell.trim())
  if (row.some((c) => c !== '')) rows.push(row)
  return rows
}

// Whole words, so "dr" doesn't match "address" and "cr" doesn't match "description".
const has = (name: string, words: string[]) =>
  words.some((w) => new RegExp(`(^|[^a-z])${w.replace('.', '\\.')}([^a-z]|$)`).test(name))

/** Guesses which column is which from the header names, and how dates and amounts are written. */
export function guessMapping(rows: string[][]): Mapping {
  const first = (rows[0] ?? []).map((c) => c.toLowerCase())
  // A header row has no amount-looking or date-looking cell in it.
  const header = first.length > 0 && first.every((c) => parseAmount(c) === null && parseDate(c, true) === null && parseDate(c, false) === null)
  const find = (words: string[], not: number[] = []) =>
    header ? first.findIndex((c, i) => !not.includes(i) && has(c, words)) : -1
  let date = find(['txn date', 'transaction date', 'date'])
  let description = find(['narration', 'description', 'particulars', 'remarks', 'details', 'merchant', 'payee', 'note'])
  const debit = find(['debit', 'withdrawal', 'dr', 'paid out', 'money out', 'spent'])
  const credit = find(['credit', 'deposit', 'cr', 'paid in', 'money in', 'received'], [debit])
  let amount = debit >= 0 ? -1 : find(['amount', 'amt', 'value', 'inr', 'rs'])
  const body = header ? rows.slice(1) : rows
  const sample = body.slice(0, 20)
  // No header, or names not found: pick by what the cells look like.
  const width = Math.max(0, ...rows.map((r) => r.length))
  const share = (test: (s: string) => boolean, col: number) =>
    sample.length === 0 ? 0 : sample.filter((r) => test(r[col] ?? '')).length / sample.length
  if (date < 0) {
    for (let c = 0; c < width && date < 0; c++) if (share((s) => parseDate(s, true) !== null || parseDate(s, false) !== null, c) > 0.6) date = c
  }
  if (amount < 0 && debit < 0) {
    for (let c = width - 1; c >= 0 && amount < 0; c--) {
      if (c !== date && share((s) => parseAmount(s) !== null, c) > 0.6) amount = c
    }
  }
  if (description < 0) {
    let best = -1
    let longest = 0
    for (let c = 0; c < width; c++) {
      if (c === date || c === amount || c === debit || c === credit) continue
      const avg = sample.reduce((t, r) => t + (r[c] ?? '').length, 0) / Math.max(1, sample.length)
      if (avg > longest) {
        longest = avg
        best = c
      }
    }
    description = best
  }
  const negatives = amount >= 0 && sample.some((r) => (parseAmount(r[amount] ?? '') ?? 0) < 0)
  // 13/04/2026 can only be day first; 04/13/2026 only month first. Day first otherwise (India).
  const dates = date >= 0 ? sample.map((r) => r[date] ?? '') : []
  const monthFirst = dates.some((d) => parseDate(d, true) === null && parseDate(d, false) !== null)
  return {
    header,
    date,
    description,
    amount,
    debit: amount >= 0 ? -1 : debit,
    credit,
    sign: negatives ? 'negative' : 'all',
    dayFirst: !monthFirst,
  }
}

/**
 * Paise from "1,234.50", "₹ 1,23,456", "-450", "(450.00)", "450 Dr" or "450 CR". Negative for money
 * out written as such ("-", brackets or Dr). null when it isn't an amount.
 */
export function parseAmount(raw: string): number | null {
  let s = raw.trim().toLowerCase()
  if (!s) return null
  let negative = false
  if (/\bdr\.?$/.test(s)) {
    negative = true
    s = s.replace(/\bdr\.?$/, '')
  } else if (/\bcr\.?$/.test(s)) s = s.replace(/\bcr\.?$/, '')
  s = s.replace(/₹|rs\.?|inr/g, '').replace(/[,\s]/g, '')
  if (/^\(.*\)$/.test(s)) {
    negative = true
    s = s.slice(1, -1)
  }
  if (s.startsWith('-')) {
    negative = !negative
    s = s.slice(1)
  } else if (s.startsWith('+')) s = s.slice(1)
  if (!/^\d+(\.\d{1,2})?$/.test(s)) return null
  const [whole, frac = ''] = s.split('.')
  const paise = Number(whole) * 100 + Number(frac.padEnd(2, '0'))
  return negative ? -paise : paise
}

const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']

/** "2026-04-03", "03/04/2026", "3-4-26", "03 Apr 2026", "03-APR-2026", "Apr 3, 2026" (a time after it is ignored). */
export function parseDate(raw: string, dayFirst: boolean): string | null {
  const s = raw.trim().toLowerCase().replace(/[t ]\d{1,2}:\d{2}.*$/, '').trim()
  let y: number, m: number, d: number
  let match = /^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$/.exec(s)
  if (match) {
    ;[y, m, d] = [Number(match[1]), Number(match[2]), Number(match[3])]
  } else if ((match = /^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})$/.exec(s))) {
    const a = Number(match[1])
    const b = Number(match[2])
    ;[d, m] = dayFirst ? [a, b] : [b, a]
    y = Number(match[3])
  } else if ((match = /^(\d{1,2})[-/ ]([a-z]{3})[a-z]*[-/ ,]+(\d{2}|\d{4})$/.exec(s))) {
    d = Number(match[1])
    m = MONTHS.indexOf(match[2]) + 1
    y = Number(match[3])
  } else if ((match = /^([a-z]{3})[a-z]* (\d{1,2}),? (\d{4})$/.exec(s))) {
    m = MONTHS.indexOf(match[1]) + 1
    d = Number(match[2])
    y = Number(match[3])
  } else return null
  if (y < 100) y += 2000
  if (m < 1 || m > 12 || d < 1) return null
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate()
  if (d > last || y < 2000 || y > 2100) return null
  return `${y}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`
}

/** Money out on this row in paise, 'in' for money coming in, or null when there is no amount. */
function amountOut(r: string[], mapping: Mapping): number | 'in' | null {
  if (mapping.amount >= 0) {
    const value = parseAmount(r[mapping.amount] ?? '')
    if (value === null || value === 0) return null
    if (mapping.sign === 'all') return Math.abs(value)
    return value < 0 ? -value : 'in'
  }
  const debit = parseAmount(r[mapping.debit] ?? '')
  if (debit !== null && debit !== 0) return Math.abs(debit)
  const credit = mapping.credit >= 0 ? parseAmount(r[mapping.credit] ?? '') : null
  return credit !== null && credit !== 0 ? 'in' : null
}

/** The money-out lines the mapping finds. Money in is skipped, and so is anything unreadable. */
export function readLines(rows: string[][], mapping: Mapping): Parsed {
  const body = mapping.header ? rows.slice(1) : rows
  const lines: StatementLine[] = []
  let skippedIn = 0
  let unreadable = 0
  for (const r of body) {
    const out = amountOut(r, mapping)
    if (out === 'in') {
      skippedIn++
      continue
    }
    const date = parseDate(r[mapping.date] ?? '', mapping.dayFirst)
    const description = (r[mapping.description] ?? '').replace(/\s+/g, ' ').trim().slice(0, 200)
    if (out === null || !date || !description) {
      unreadable++
      continue
    }
    lines.push({ date, description, amountPaise: out })
  }
  return { lines, skippedIn, unreadable }
}
