import { describe, expect, it } from 'vitest'
import type { Category, RecurringExpense } from './api'
import { byCategory, comingUp, filterCounts, shownSubscriptions, subscriptions } from './subscriptions'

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

describe('filters, sorting and summaries', () => {
  const cats: Category[] = [
    { id: 'fun', name: 'Entertainment', type: 'WANT', archived: false },
    { id: 'fit', name: 'Fitness', type: 'WANT', archived: false },
  ]
  const make = (id: string, cat: string, amount: number, f: RecurringExpense['frequency'], next: string, paused = false) =>
    ({
      id,
      categoryId: cat,
      type: null,
      amountPaise: amount,
      description: id,
      nextDueDate: next,
      paused,
      due: false,
      frequency: f,
      dayOfMonth: 5,
      dayOfWeek: null,
      monthOfYear: null,
    }) as RecurringExpense
  const data = subscriptions(
    [
      make('Netflix', 'fun', 64900, 'MONTHLY', '2027-01-05'),
      make('Prime', 'fun', 149900, 'YEARLY', '2027-03-01'),
      make('Yoga', 'fit', 30000, 'WEEKLY', '2026-12-27'),
      make('Gym', 'fit', 150000, 'MONTHLY', '2027-01-01', true),
    ],
    cats,
  )

  it('filters by how often, searches names and categories, and sorts', () => {
    const names = (rows: ReturnType<typeof shownSubscriptions>) => rows.map((r) => r.item.description)
    expect(names(shownSubscriptions(data, 'ALL', 'COST', ''))).toEqual(['Yoga', 'Netflix', 'Prime', 'Gym'])
    expect(names(shownSubscriptions(data, 'MONTHLY', 'COST', ''))).toEqual(['Netflix'])
    expect(names(shownSubscriptions(data, 'PAUSED', 'COST', ''))).toEqual(['Gym'])
    expect(names(shownSubscriptions(data, 'ALL', 'NEXT', ''))).toEqual(['Yoga', 'Netflix', 'Prime', 'Gym'])
    expect(names(shownSubscriptions(data, 'ALL', 'NAME', 'fit'))).toEqual(['Yoga', 'Gym'])
    expect(filterCounts(data)).toEqual({ ALL: 4, WEEKLY: 1, MONTHLY: 1, YEARLY: 1, PAUSED: 1 })
  })

  it('lists what is coming up and the cost by category', () => {
    expect(comingUp(data, '2026-12-25', '2027-01-24').map((s) => s.item.description)).toEqual(['Yoga', 'Netflix'])
    expect(byCategory(data)).toEqual([
      { name: 'Fitness', yearlyPaise: 1560000, count: 1 },
      { name: 'Entertainment', yearlyPaise: 928700, count: 2 },
    ])
  })
})
