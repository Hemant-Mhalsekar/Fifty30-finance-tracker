import type { CycleHistoryItem, GoalContribution, GoalPriority, GoalView, GoalsOverview } from './api'

// Everything the Goals page works out on its own: filters, the planner's sliders and dates,
// "what if", the pay-day split preview, the leftover sweep, templates and the progress line.
// The app's copy is mobile/lib/core/goal_planning.dart; keep the two in step.

export type GoalFilter = 'ALL' | 'ACTIVE' | 'ALMOST' | 'COMPLETED' | 'DROPPED'
/** The priority picker, on top of the filter: any, or one priority. */
export type PriorityFilter = 'ANY' | GoalPriority
export type GoalSort = 'PLAN' | 'LEFT' | 'DATE'

const RANK: Record<GoalPriority, number> = { HIGH: 0, MEDIUM: 1, LOW: 2 }
// "Almost there" from this share saved.
export const ALMOST_PERCENT = 75

/** Still being saved for: not reached, bought or dropped. */
export function isOpen(g: GoalView): boolean {
  return g.status === 'ACTIVE' || g.status === 'PAST_DUE'
}

function matches(g: GoalView, filter: GoalFilter): boolean {
  switch (filter) {
    case 'ALL':
      return g.status !== 'DROPPED'
    case 'ACTIVE':
      return isOpen(g)
    case 'ALMOST':
      return isOpen(g) && g.percent >= ALMOST_PERCENT
    case 'COMPLETED':
      return g.status === 'DONE'
    case 'DROPPED':
      return g.status === 'DROPPED'
  }
}

/** The plan's order: higher priority first, then the sooner date. */
export function planOrder(a: GoalView, b: GoalView): number {
  return RANK[a.priority] - RANK[b.priority] || a.targetDate.localeCompare(b.targetDate)
}

/** The goals a filter keeps, sorted; open goals always before reached, bought and dropped ones. */
export function shownGoals(
  goals: GoalView[],
  filter: GoalFilter,
  sort: GoalSort,
  priority: PriorityFilter = 'ANY',
): GoalView[] {
  const by: Record<GoalSort, (a: GoalView, b: GoalView) => number> = {
    PLAN: planOrder,
    LEFT: (a, b) => a.remainingPaise - b.remainingPaise || planOrder(a, b),
    DATE: (a, b) => a.targetDate.localeCompare(b.targetDate) || planOrder(a, b),
  }
  return goals
    .filter((g) => matches(g, filter) && (priority === 'ANY' || g.priority === priority))
    .sort((a, b) => Number(isOpen(b)) - Number(isOpen(a)) || by[sort](a, b))
}

/** How many goals each filter chip would show, within the picked priority. */
export function goalCounts(goals: GoalView[], priority: PriorityFilter = 'ANY'): Record<GoalFilter, number> {
  const filters: GoalFilter[] = ['ALL', 'ACTIVE', 'ALMOST', 'COMPLETED', 'DROPPED']
  const kept = goals.filter((g) => priority === 'ANY' || g.priority === priority)
  return Object.fromEntries(filters.map((f) => [f, kept.filter((g) => matches(g, f)).length])) as Record<
    GoalFilter,
    number
  >
}

// ---- dates by pay cycle, month by month like the server's ----

/** The same day n months later, or the month's last day when it's shorter: 31 Jan + 1 -> 28 Feb. */
export function addMonths(iso: string, months: number): string {
  const [y, m, d] = iso.split('-').map(Number)
  const last = new Date(Date.UTC(y, m - 1 + months + 1, 0)).getUTCDate()
  return new Date(Date.UTC(y, m - 1 + months, Math.min(d, last))).toISOString().slice(0, 10)
}

/** Pay cycles to save `remaining` at `perCycle` a cycle; null when it would never get there. */
export function cyclesToFinish(remainingPaise: number, perCyclePaise: number): number | null {
  if (remainingPaise <= 0) return 0
  if (perCyclePaise <= 0) return null
  return Math.ceil(remainingPaise / perCyclePaise)
}

/** The end of the n-th pay cycle from the current one (1 = this one). */
export function finishDate(cycleEnd: string, cycles: number): string {
  return addMonths(cycleEnd, Math.max(0, cycles - 1))
}

/** The end of the pay cycle a date falls in: the first cycle end on or after it. */
export function cycleEndFor(cycleEnd: string, iso: string): string {
  let months = Math.max(0, monthsBetween(cycleEnd, iso) - 1)
  while (addMonths(cycleEnd, months) < iso) months++
  return addMonths(cycleEnd, months)
}

/** Whole pay cycles a finish is after the cycle of the chosen date (negative: early, 0: on time). */
export function cyclesLate(cycleEnd: string, targetDate: string, finish: string): number {
  return monthsBetween(cycleEndFor(cycleEnd, targetDate), finish)
}

/** "Mar 2027" for a plan's finish, where the exact day doesn't matter. */
export function monthLabel(iso: string): string {
  const [y, m] = iso.split('-').map(Number)
  return `${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1]} ${y}`
}

/** Months between two dates' months: Aug 2027 vs Mar 2027 = 5. */
export function monthsBetween(fromIso: string, toIso: string): number {
  const [y1, m1] = fromIso.split('-').map(Number)
  const [y2, m2] = toIso.split('-').map(Number)
  return (y2 - y1) * 12 + (m2 - m1)
}

// ---- the planner ----

/**
 * The savings available, shared across open goals in plan order, each up to what it needs this
 * cycle: what the planner's "Fit my plan" sets and what pay day's split puts aside.
 */
export function allocate(goals: GoalView[], budgetPaise: number): Map<string, number> {
  const shares = new Map<string, number>()
  let left = Math.max(0, budgetPaise)
  for (const g of goals.filter(isOpen).sort(planOrder)) {
    const share = Math.min(g.perCyclePaise, g.remainingPaise, left)
    shares.set(g.id, share)
    left -= share
  }
  return shares
}

/** What the planner starts from for each goal: its own plan if it has one, else what it needs. */
export function startingAmounts(goals: GoalView[]): Map<string, number> {
  return new Map(goals.filter(isOpen).map((g) => [g.id, g.plannedPaise ?? g.perCyclePaise]))
}

export type WhatIf = { perCyclePaise: number; cycles: number; finish: string; monthsSooner: number }

/** "Put aside ₹1,000 more a cycle and it's reached in March, 5 months sooner." */
export function whatIf(goal: GoalView, extraPaise: number, cycleEnd: string): WhatIf | null {
  const now = goal.plannedPaise ?? goal.perCyclePaise
  const per = now + extraPaise
  const cycles = cyclesToFinish(goal.remainingPaise, per)
  const before = cyclesToFinish(goal.remainingPaise, now)
  if (cycles === null) return null
  const finish = finishDate(cycleEnd, cycles)
  const was = before === null ? null : finishDate(cycleEnd, before)
  return { perCyclePaise: per, cycles, finish, monthsSooner: was ? Math.max(0, monthsBetween(finish, was)) : 0 }
}

// ---- the leftover sweep ----

export type Leftover = { periodStart: string; periodEnd: string; wantsLeftPaise: number }

/**
 * Wants money left over in the last finished cycle, offered to a goal in the first `days` days of
 * the next one. Null when nothing was left, nothing was logged, or it's too late.
 */
export function leftover(history: CycleHistoryItem[], today: string, days = 10): Leftover | null {
  const finished = history.filter((h) => h.cycle.periodEnd < today && h.expenseCount > 0)
  const last = finished[finished.length - 1]
  if (!last) return null
  const [y, m, d] = last.cycle.periodEnd.split('-').map(Number)
  const deadline = new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10)
  const left = last.cycle.wantsPaise - last.wantsSpentPaise
  if (left < 100 || today > deadline) return null
  // Whole rupees, rounded down.
  return { periodStart: last.cycle.periodStart, periodEnd: last.cycle.periodEnd, wantsLeftPaise: Math.floor(left / 100) * 100 }
}

// ---- templates ----

export type GoalTemplate = {
  key: string
  label: string
  name: string
  targetPaise: number
  targetDate: string
  priority: GoalPriority
  horizon: 'SHORT' | 'LONG'
}

/** Whole thousands of rupees, at least ₹1,000. */
function roundThousand(paise: number): number {
  return Math.max(100_000, Math.round(paise / 100_000) * 100_000)
}

/**
 * Starting points sized to this income: an emergency fund of three months of needs, a trip of one
 * month's income, and so on. Each date is when half the savings plan a cycle would reach it.
 */
export function goalTemplates(overview: GoalsOverview, today: string): GoalTemplate[] {
  const income = overview.incomePaise
  const needs = Math.max(0, income - overview.wantsPlanPaise - overview.plannedSavingsPaise)
  const pace = Math.max(100, Math.floor(overview.plannedSavingsPaise / 2))
  const make = (key: string, label: string, target: number, priority: GoalPriority, minMonths: number): GoalTemplate => {
    const targetPaise = roundThousand(target)
    const months = Math.min(360, Math.max(minMonths, Math.ceil(targetPaise / pace)))
    return {
      key,
      label,
      name: label,
      targetPaise,
      targetDate: addMonths(today, months),
      priority,
      horizon: months > 12 ? 'LONG' : 'SHORT',
    }
  }
  return [
    make('emergency', 'Emergency fund', needs * 3, 'HIGH', 6),
    make('trip', 'Trip', income, 'MEDIUM', 3),
    make('gadget', 'New phone or laptop', income * 2, 'MEDIUM', 4),
    make('bike', 'Bike', income * 4, 'LOW', 6),
    make('wedding', 'Wedding', income * 12, 'MEDIUM', 12),
  ]
}

// ---- the progress line ----

export type ProgressPoint = { date: string; savedPaise: number }

/** What was saved after each entry of the history, oldest first (history comes newest first). */
export function progressPoints(history: GoalContribution[]): ProgressPoint[] {
  let total = 0
  return [...history].reverse().map((c) => {
    total += c.amountPaise
    return { date: c.createdAt.slice(0, 10), savedPaise: Math.max(0, total) }
  })
}
