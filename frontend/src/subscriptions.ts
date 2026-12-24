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
