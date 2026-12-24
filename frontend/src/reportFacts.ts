import type { CycleReport, Expense, PaymentMethod, RecurringExpense, WeeklyData } from './api'
import { addDays } from './dates'
import { formatPaiseShort } from './money'
import { incomeOf } from './splits'

// Fifty30 works out every figure the Reports page shows here; nothing is estimated by AI.

const roundTo = (paise: number, step: number) => Math.round(paise / step) * step
const RUPEES_100 = 10_000

export type Projection = {
  spentPaise: number
  planPaise: number
  day: number
  totalDays: number
  // Needs + wants by the cycle's last day at the pace so far; null in the first two days (too early to say).
  projectedPaise: number | null
  // Income - projected needs and wants; null when there is no projection.
  projectedSavedPaise: number | null
  incomePaise: number
}

/**
 * Needs and wants paid in one go, like rent or a big purchase: over a tenth of the needs + wants plan.
 * They count once in a projection instead of repeating at the daily pace.
 */
export function oneOffs(report: CycleReport, expenses: Expense[], type?: 'NEED' | 'WANT'): number {
  const plan = report.needs.allocatedPaise + report.wants.allocatedPaise
  return expenses
    .filter((e) => e.type !== 'INVESTMENT' && (!type || e.type === type) && plan > 0 && e.amountPaise > plan / 10)
    .reduce((t, e) => t + e.amountPaise, 0)
}

function pace(spent: number, big: number, elapsed: number, total: number): number | null {
  if (elapsed >= total) return spent
  if (elapsed < 3) return null
  return roundTo(spent + ((spent - big) / elapsed) * (total - elapsed), RUPEES_100)
}

export function projection(report: CycleReport, expenses: Expense[] = []): Projection {
  const spent = report.needs.spentPaise + report.wants.spentPaise
  const plan = report.needs.allocatedPaise + report.wants.allocatedPaise
  const { elapsed, total } = report.days
  const income = incomeOf(report.cycle)
  const projected = pace(spent, oneOffs(report, expenses), elapsed, total)
  return {
    spentPaise: spent,
    planPaise: plan,
    day: elapsed,
    totalDays: total,
    projectedPaise: projected,
    projectedSavedPaise: projected === null ? null : income - projected,
    incomePaise: income,
  }
}

const spendOf = (daily: WeeklyData['daily'], from: string, to: string) =>
  daily.filter((r) => r.type !== 'INVESTMENT' && r.date >= from && r.date <= to).reduce((t, r) => t + r.spentPaise, 0)

/**
 * The first day a need or want was logged in the weekly data, or null. Investments are savings, not
 * spending, so one logged earlier doesn't start the weeks.
 */
export function firstLogged(data: WeeklyData): string | null {
  return data.daily.reduce<string | null>(
    (first, r) => (r.type === 'INVESTMENT' || (first !== null && r.date >= first) ? first : r.date),
    null,
  )
}

export type WeekComparison = {
  thisWeekPaise: number
  // Last week over the same days (Monday up to the same weekday as today).
  sameDaysLastWeekPaise: number
  lastWeekPaise: number
  pct: number | null
}

/** This week so far against the same days of last week; null when nothing was logged before this week. */
export function weekComparison(data: WeeklyData): WeekComparison | null {
  const today = data.to
  const monday = mondayOf(today)
  const first = firstLogged(data)
  if (first === null || first >= monday) return null
  const lastMonday = addDays(monday, -7)
  const sameDay = addDays(today, -7)
  const now = spendOf(data.daily, monday, today)
  const then = spendOf(data.daily, lastMonday, sameDay)
  return {
    thisWeekPaise: now,
    sameDaysLastWeekPaise: then,
    lastWeekPaise: spendOf(data.daily, lastMonday, addDays(lastMonday, 6)),
    pct: then > 0 ? Math.round(((now - then) * 100) / then) : null,
  }
}

export function mondayOf(iso: string): string {
  const day = new Date(`${iso}T00:00:00Z`).getUTCDay() // 0 Sunday
  return addDays(iso, -((day + 6) % 7))
}

export const WEEKDAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'] as const

export type WeekdayRow = { day: (typeof WEEKDAYS)[number]; averagePaise: number; totalPaise: number; count: number }

/** Average needs + wants per weekday, from the first day anything was logged to today. */
export function byWeekday(data: WeeklyData): WeekdayRow[] {
  const rows = WEEKDAYS.map((day) => ({ day, averagePaise: 0, totalPaise: 0, count: 0 }))
  const first = firstLogged(data)
  if (first === null) return rows
  for (let d = first; d <= data.to; d = addDays(d, 1)) {
    const i = (new Date(`${d}T00:00:00Z`).getUTCDay() + 6) % 7
    rows[i].count += 1
    rows[i].totalPaise += spendOf(data.daily, d, d)
  }
  for (const r of rows) r.averagePaise = r.count > 0 ? roundTo(r.totalPaise / r.count, 100) : 0
  return rows
}

/** Days logged so far, so a weekday pattern is only told once there is enough of it. */
export function daysCovered(data: WeeklyData): number {
  const first = firstLogged(data)
  if (first === null) return 0
  let n = 0
  for (let d = first; d <= data.to; d = addDays(d, 1)) n += 1
  return n
}

export type SavingChance = {
  key: string
  title: string
  detail: string
  // What the change would keep each cycle.
  savesPaise: number
}

const perCycle = (r: RecurringExpense) =>
  r.frequency === 'WEEKLY' ? Math.round((r.amountPaise * 52) / 12) : r.frequency === 'YEARLY' ? Math.round(r.amountPaise / 12) : r.amountPaise

/**
 * Real places to cut back, worked out from this cycle: wants bought often, wants heading over plan, and
 * recurring wants. Each says what it would keep, in whole rupees.
 */
export function savingChances(
  report: CycleReport,
  recurring: RecurringExpense[],
  expenses: Expense[] = [],
): SavingChance[] {
  const chances: SavingChance[] = []
  const wantsPlan = report.wants.allocatedPaise
  const { elapsed, total } = report.days
  if (elapsed < total) {
    const wantsProjected = pace(report.wants.spentPaise, oneOffs(report, expenses, 'WANT'), elapsed, total)
    if (wantsProjected !== null && wantsPlan > 0 && wantsProjected > wantsPlan) {
      chances.push({
        key: 'wants-pace',
        title: 'Wants are heading over plan',
        detail: `At this pace wants reach about ${formatPaiseShort(wantsProjected)} by the cycle's end, ${formatPaiseShort(wantsProjected - wantsPlan)} over your ${formatPaiseShort(wantsPlan)} plan.`,
        savesPaise: wantsProjected - wantsPlan,
      })
    }
  }
  const often = report.categories
    .filter((c) => c.type === 'WANT' && c.expenseCount >= 3 && c.spentPaise > 0)
    .sort((a, b) => b.spentPaise - a.spentPaise)
    .slice(0, 3)
  for (const c of often) {
    const half = Math.floor(c.expenseCount / 2)
    const saves = roundTo((c.spentPaise * half) / c.expenseCount, 1000)
    chances.push({
      key: `often-${c.categoryId}`,
      title: `${c.name}: ${c.expenseCount} times this cycle`,
      detail: `${formatPaiseShort(c.spentPaise)} so far, about ${formatPaiseShort(roundTo(c.spentPaise / c.expenseCount, 100))} each. ${half} fewer would keep about ${formatPaiseShort(saves)}.`,
      savesPaise: saves,
    })
  }
  const wants = recurring.filter((r) => !r.paused && r.type === 'WANT')
  if (wants.length > 0) {
    const total = wants.reduce((t, r) => t + perCycle(r), 0)
    const biggest = [...wants].sort((a, b) => perCycle(b) - perCycle(a))[0]
    chances.push({
      key: 'recurring-wants',
      title: `${wants.length} recurring ${wants.length === 1 ? 'want' : 'wants'}: ${formatPaiseShort(total)} a cycle`,
      detail: `The biggest is ${biggest.description || 'one payment'} at ${formatPaiseShort(perCycle(biggest))} a cycle. Cancel what you no longer use.`,
      savesPaise: perCycle(biggest),
    })
  }
  return chances
}

/** The biggest needs and wants, biggest first. */
export function topExpenses(items: Expense[], count = 5): Expense[] {
  return items
    .filter((e) => e.type !== 'INVESTMENT')
    .sort((a, b) => b.amountPaise - a.amountPaise || b.expenseDate.localeCompare(a.expenseDate))
    .slice(0, count)
}

/** Plain sentences from Fifty30's own figures, most useful first; at most four. */
export function highlightLines(
  report: CycleReport,
  week: WeekComparison | null,
  weekdays: WeekdayRow[],
  coveredDays: number,
  expenses: Expense[] = [],
): string[] {
  const lines: string[] = []
  const p = projection(report, expenses)
  const spending = report.categories.filter((c) => c.type !== 'INVESTMENT' && c.spentPaise > 0)
  const total = spending.reduce((t, c) => t + c.spentPaise, 0)
  const top = [...spending].sort((a, b) => b.spentPaise - a.spentPaise)[0]
  if (top && total > 0) {
    lines.push(
      `${top.name} is ${Math.round((top.spentPaise * 100) / total)}% of your spending: ${formatPaiseShort(top.spentPaise)} across ${top.expenseCount} ${top.expenseCount === 1 ? 'expense' : 'expenses'}.`,
    )
  }
  if (p.projectedPaise !== null && p.day < p.totalDays && p.planPaise > 0) {
    lines.push(
      p.projectedPaise > p.planPaise
        ? `At this pace you'll spend about ${formatPaiseShort(p.projectedPaise)} this cycle, ${formatPaiseShort(p.projectedPaise - p.planPaise)} over your ${formatPaiseShort(p.planPaise)} plan.`
        : `At this pace you'll spend about ${formatPaiseShort(p.projectedPaise)} this cycle, within your ${formatPaiseShort(p.planPaise)} plan.`,
    )
  }
  if (week && week.pct !== null && Math.abs(week.pct) >= 10) {
    lines.push(
      `This week: ${formatPaiseShort(week.thisWeekPaise)}, ${Math.abs(week.pct)}% ${week.pct > 0 ? 'more' : 'less'} than the same days last week (${formatPaiseShort(week.sameDaysLastWeekPaise)}).`,
    )
  }
  if (coveredDays >= 14) {
    const weekend = (weekdays[5].averagePaise + weekdays[6].averagePaise) / 2
    const weekday = weekdays.slice(0, 5).reduce((t, r) => t + r.averagePaise, 0) / 5
    if (weekday > 0 && weekend >= weekday * 1.5) {
      lines.push(
        `You spend more at weekends: about ${formatPaiseShort(roundTo(weekend, 100))} a day, against ${formatPaiseShort(roundTo(weekday, 100))} on weekdays.`,
      )
    }
  }
  return lines.slice(0, 4)
}

// ---- the Cycles view ----

export type CategoryChange = {
  key: string
  name: string
  // Spent in the later and the earlier month.
  nowPaise: number
  beforePaise: number
  diffPaise: number
  pct: number | null
}

/** The categories that moved most between two months, biggest change first; unchanged ones are left out. */
export function categoryChanges(
  categories: { key: string; name: string; perCycle: number[] }[],
  now: number,
  before: number,
  max = 5,
): CategoryChange[] {
  return categories
    .map((c) => {
      const nowPaise = c.perCycle[now] ?? 0
      const beforePaise = c.perCycle[before] ?? 0
      return {
        key: c.key,
        name: c.name,
        nowPaise,
        beforePaise,
        diffPaise: nowPaise - beforePaise,
        pct: beforePaise > 0 ? Math.round(((nowPaise - beforePaise) * 100) / beforePaise) : null,
      }
    })
    .filter((c) => c.diffPaise !== 0)
    .sort((a, b) => Math.abs(b.diffPaise) - Math.abs(a.diffPaise) || a.name.localeCompare(b.name))
    .slice(0, max)
}

/** How dark a heatmap cell is, 0 (nothing) to 4 (the row's biggest month). */
export function heatLevel(value: number, rowMax: number): 0 | 1 | 2 | 3 | 4 {
  if (value <= 0 || rowMax <= 0) return 0
  return Math.max(1, Math.min(4, Math.ceil((value / rowMax) * 4))) as 1 | 2 | 3 | 4
}

export type PaymentShare = { method: PaymentMethod | null; totalPaise: number; count: number; sharePct: number }

/** Needs and wants by how they were paid, biggest first; "not set" last. Empty when none says. */
export function paymentBreakdown(items: Expense[]): PaymentShare[] {
  const spending = items.filter((e) => e.type !== 'INVESTMENT')
  if (!spending.some((e) => e.paymentMethod)) return []
  const total = spending.reduce((t, e) => t + e.amountPaise, 0)
  const by = new Map<PaymentMethod | null, PaymentShare>()
  for (const e of spending) {
    const key = e.paymentMethod ?? null
    const row = by.get(key) ?? { method: key, totalPaise: 0, count: 0, sharePct: 0 }
    row.totalPaise += e.amountPaise
    row.count += 1
    by.set(key, row)
  }
  return [...by.values()]
    .map((r) => ({ ...r, sharePct: total > 0 ? Math.round((r.totalPaise * 100) / total) : 0 }))
    .sort((a, b) => Number(a.method === null) - Number(b.method === null) || b.totalPaise - a.totalPaise)
}
