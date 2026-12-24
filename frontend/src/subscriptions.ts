import type { Category, Frequency, RecurringExpense } from './api'

// Subscriptions are the recurring payments that count as Wants: streaming, apps, the gym.
// Rent, EMIs and SIPs are recurring too but are needs or savings, so they stay off this page.
// The app's copy is mobile/lib/core/subscriptions.dart; keep the two in step.

const PER_YEAR: Record<Frequency, number> = { WEEKLY: 52, MONTHLY: 12, YEARLY: 1 }

export type Subscription = { item: RecurringExpense; category: Category | undefined; yearlyPaise: number }

export type Subscriptions = {
  /** Running ones, the costliest first. */
  active: Subscription[]
  /** Paused ones: shown, but not counted. */
  paused: Subscription[]
  yearlyPaise: number
  /** A twelfth of the year, in whole rupees. */
  monthlyPaise: number
}

export function yearlyCost(item: Pick<RecurringExpense, 'frequency' | 'amountPaise'>): number {
  return item.amountPaise * PER_YEAR[item.frequency]
}

export function subscriptions(items: RecurringExpense[], categories: Category[]): Subscriptions {
  const byId = new Map(categories.map((c) => [c.id, c]))
  const wants = items
    .map((item) => ({ item, category: byId.get(item.categoryId), yearlyPaise: yearlyCost(item) }))
    .filter((s) => (s.item.type ?? s.category?.type) === 'WANT')
    .sort((a, b) => b.yearlyPaise - a.yearlyPaise || a.item.description.localeCompare(b.item.description))
  const active = wants.filter((s) => !s.item.paused)
  const yearlyPaise = active.reduce((t, s) => t + s.yearlyPaise, 0)
  return { active, paused: wants.filter((s) => s.item.paused), yearlyPaise, monthlyPaise: Math.round(yearlyPaise / 1200) * 100 }
}

export type SubsFilter = 'ALL' | 'WEEKLY' | 'MONTHLY' | 'YEARLY' | 'PAUSED'
export type SubsSort = 'COST' | 'NEXT' | 'NAME'

/** The rows a filter, a search and a sort leave, from all of them (paused ones only under PAUSED or ALL). */
export function shownSubscriptions(data: Subscriptions, filter: SubsFilter, sort: SubsSort, search: string): Subscription[] {
  const words = search.trim().toLowerCase()
  const pool = filter === 'PAUSED' ? data.paused : filter === 'ALL' ? [...data.active, ...data.paused] : data.active
  const rows = pool.filter(
    (s) =>
      (filter === 'ALL' || filter === 'PAUSED' || s.item.frequency === filter) &&
      (!words ||
        s.item.description.toLowerCase().includes(words) ||
        (s.category?.name.toLowerCase().includes(words) ?? false)),
  )
  const byName = (a: Subscription, b: Subscription) => a.item.description.localeCompare(b.item.description)
  return [...rows].sort((a, b) => {
    // Paused ones always after running ones.
    if (a.item.paused !== b.item.paused) return a.item.paused ? 1 : -1
    if (sort === 'NEXT') return a.item.nextDueDate.localeCompare(b.item.nextDueDate) || byName(a, b)
    if (sort === 'NAME') return byName(a, b)
    return b.yearlyPaise - a.yearlyPaise || byName(a, b)
  })
}

/** How many each filter would show, for the chips. */
export function filterCounts(data: Subscriptions): Record<SubsFilter, number> {
  const count = (f: string) => data.active.filter((s) => s.item.frequency === f).length
  return {
    ALL: data.active.length + data.paused.length,
    WEEKLY: count('WEEKLY'),
    MONTHLY: count('MONTHLY'),
    YEARLY: count('YEARLY'),
    PAUSED: data.paused.length,
  }
}

/** Running ones due within `days` days from today, soonest first. */
export function comingUp(data: Subscriptions, today: string, until: string): Subscription[] {
  return data.active
    .filter((s) => s.item.nextDueDate >= today && s.item.nextDueDate <= until)
    .sort((a, b) => a.item.nextDueDate.localeCompare(b.item.nextDueDate))
}

/** Yearly cost by category, biggest first. */
export function byCategory(data: Subscriptions): { name: string; yearlyPaise: number; count: number }[] {
  const totals = new Map<string, { name: string; yearlyPaise: number; count: number }>()
  for (const s of data.active) {
    const name = s.category?.name ?? 'Other'
    const row = totals.get(name) ?? { name, yearlyPaise: 0, count: 0 }
    row.yearlyPaise += s.yearlyPaise
    row.count += 1
    totals.set(name, row)
  }
  return [...totals.values()].sort((a, b) => b.yearlyPaise - a.yearlyPaise)
}
