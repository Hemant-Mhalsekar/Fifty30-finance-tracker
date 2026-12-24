import { describe, expect, it } from 'vitest'
import type { Category, RecurringExpense } from './api'
import { subscriptions } from './subscriptions'

const cats: Category[] = [
  { id: 'fun', name: 'Entertainment', type: 'WANT', archived: false },
  { id: 'rent', name: 'Rent', type: 'NEED', archived: false },
  { id: 'other', name: 'Other', type: null, archived: false },
]

function item(id: string, categoryId: string, amountPaise: number, frequency: RecurringExpense['frequency'], extra: Partial<RecurringExpense> = {}): RecurringExpense {
  return {
    id,
    categoryId,
    type: null,
    amountPaise,
    description: id,
    nextDueDate: '2027-01-05',
    paused: false,
    due: false,
    frequency,
    dayOfMonth: 5,
    dayOfWeek: null,
    monthOfYear: null,
    ...extra,
  }
}

describe('subscriptions', () => {
  it('keeps wants only, costs each per year, costliest first, and leaves paused ones out of the total', () => {
    const s = subscriptions(
      [
        item('Netflix', 'fun', 64900, 'MONTHLY'),
        item('Rent', 'rent', 1500000, 'MONTHLY'),
        item('Prime', 'fun', 149900, 'YEARLY'),
        item('Cricket club', 'other', 20000, 'WEEKLY', { type: 'WANT' }),
        item('Gym', 'fun', 150000, 'MONTHLY', { paused: true }),
        item('Insurance', 'other', 500000, 'YEARLY', { type: 'NEED' }),
      ],
      cats,
    )
    expect(s.active.map((x) => x.item.description)).toEqual(['Cricket club', 'Netflix', 'Prime'])
    expect(s.active.map((x) => x.yearlyPaise)).toEqual([1040000, 778800, 149900])
    expect(s.paused.map((x) => x.item.description)).toEqual(['Gym'])
    expect(s.yearlyPaise).toBe(1968700)
    expect(s.monthlyPaise).toBe(164100)
  })
})
