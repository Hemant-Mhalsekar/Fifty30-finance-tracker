import { describe, expect, it } from 'vitest'
import type { CategorySpend, CycleReport, RecurringExpense, WeeklyData } from './api'
import {
  byWeekday,
  categoryChanges,
  heatLevel,
  daysCovered,
  firstLogged,
  highlightLines,
  mondayOf,
  paymentBreakdown,
  projection,
  savingChances,
  topExpenses,
  weekComparison,
} from './reportFacts'

const cat = (name: string, type: 'NEED' | 'WANT' | 'INVESTMENT', spentPaise: number, expenseCount: number): CategorySpend => ({
  categoryId: name.toLowerCase(),
  name,
  archived: false,
  type,
  spentPaise,
  expenseCount,
})

function report(elapsed: number, total: number, needs: number, wants: number, categories: CategorySpend[]): CycleReport {
  return {
    cycle: {
      periodStart: '2026-12-01',
      periodEnd: '2026-12-31',
      salaryPaise: 2_500_000,
      needsPaise: 1_500_000,
      wantsPaise: 500_000,
      savingsPaise: 500_000,
      salaryConfirmed: true,
      bonusPaise: 0,
      needsPct: 60,
      wantsPct: 20,
      savingsPct: 20,
    },
    days: { total, elapsed, remaining: total - elapsed },
    needs: { allocatedPaise: 1_500_000, spentPaise: needs, remainingPaise: 1_500_000 - needs, overspent: false },
    wants: { allocatedPaise: 500_000, spentPaise: wants, remainingPaise: 500_000 - wants, overspent: wants > 500_000 },
    savings: { plannedPaise: 500_000, savedPaise: 2_500_000 - needs - wants, investedPaise: 0, deficit: false },
    totalLoggedPaise: needs + wants,
    spendingExceedsSalary: false,
    expenseCount: categories.reduce((t, c) => t + c.expenseCount, 0),
    categories,
    lastExpenseLoggedOn: null,
    daysSinceLastExpenseLogged: null,
    daily: [],
  }
}

describe('projection', () => {
  it('scales spending so far to the whole cycle, to the nearest ₹100', () => {
    const p = projection(report(10, 30, 100_000, 200_000, []))
    expect(p.projectedPaise).toBe(900_000)
    expect(p.projectedSavedPaise).toBe(1_600_000)
  })
  it('counts a big one-off payment like rent once', () => {
    const rent = { id: 'r', categoryId: 'rent', type: 'NEED' as const, amountPaise: 1_200_000, expenseDate: '2026-12-01', description: 'Rent', createdAt: null }
    // ₹12,000 rent + ₹1,100 over 11 days: ₹100 a day for the other 20 days.
    expect(projection(report(11, 31, 1_250_000, 60_000, []), [rent]).projectedPaise).toBe(1_510_000)
  })
  it('says nothing in the first two days', () => {
    expect(projection(report(2, 30, 100_000, 0, [])).projectedPaise).toBeNull()
  })
})

const weekly = (to: string, daily: WeeklyData['daily']): WeeklyData => ({ from: '2026-11-02', to, cycles: [], daily })

describe('weeks', () => {
  it('finds the Monday', () => {
    expect(mondayOf('2026-12-23')).toBe('2026-12-21')
    expect(mondayOf('2026-12-21')).toBe('2026-12-21')
    expect(mondayOf('2026-12-27')).toBe('2026-12-21')
  })
  it('compares this week with the same days last week', () => {
    const w = weekComparison(
      weekly('2026-12-23', [
        { date: '2026-12-15', type: 'WANT', spentPaise: 100_000 },
        { date: '2026-12-19', type: 'WANT', spentPaise: 900_000 },
        { date: '2026-12-22', type: 'NEED', spentPaise: 150_000 },
        { date: '2026-12-22', type: 'INVESTMENT', spentPaise: 500_000 },
      ]),
    )
    expect(w).toEqual({ thisWeekPaise: 150_000, sameDaysLastWeekPaise: 100_000, lastWeekPaise: 1_000_000, pct: 50 })
  })
  it('lets only needs and wants start the weeks, not an investment', () => {
    const data = weekly('2026-12-23', [
      { date: '2026-12-15', type: 'INVESTMENT', spentPaise: 50_000 },
      { date: '2026-12-22', type: 'WANT', spentPaise: 10_000 },
    ])
    expect(firstLogged(data)).toBe('2026-12-22')
    expect(weekComparison(data)).toBeNull()
  })
  it('has nothing to compare when logging started this week', () => {
    expect(weekComparison(weekly('2026-12-23', [{ date: '2026-12-21', type: 'WANT', spentPaise: 100 }]))).toBeNull()
  })
  it('averages each weekday from the first logged day only', () => {
    const data = weekly('2026-12-27', [
      { date: '2026-12-21', type: 'WANT', spentPaise: 10_000 },
      { date: '2026-12-26', type: 'WANT', spentPaise: 50_000 },
    ])
    const rows = byWeekday(data)
    expect(rows[0]).toMatchObject({ day: 'Mon', totalPaise: 10_000, count: 1 })
    expect(rows[5]).toMatchObject({ day: 'Sat', averagePaise: 50_000 })
    expect(daysCovered(data)).toBe(7)
  })
})

describe('saving chances', () => {
  it('names wants bought often, wants heading over plan, and recurring wants', () => {
    const r = report(10, 30, 0, 300_000, [cat('Dining', 'WANT', 132_000, 8), cat('Rent', 'NEED', 0, 0)])
    const recurring = [
      { id: '1', categoryId: 'x', type: 'WANT', amountPaise: 19_900, description: 'Netflix', paused: false, frequency: 'MONTHLY' },
      { id: '2', categoryId: 'x', type: 'WANT', amountPaise: 120_000, description: 'Prime', paused: false, frequency: 'YEARLY' },
    ] as RecurringExpense[]
    const chances = savingChances(r, recurring)
    expect(chances.map((c) => c.key)).toEqual(['wants-pace', 'often-dining', 'recurring-wants'])
    expect(chances[0].detail).toContain('₹9,000')
    expect(chances[1]).toMatchObject({ title: 'Dining: 8 times this cycle', savesPaise: 66_000 })
    expect(chances[2].title).toBe('2 recurring wants: ₹299 a cycle')
  })
})

describe('highlights', () => {
  it('leads with the biggest category and the pace', () => {
    const r = report(23, 31, 25_000, 191_900, [cat('Dining', 'WANT', 132_000, 8), cat('Groceries', 'NEED', 25_000, 1)])
    const lines = highlightLines(r, null, byWeekday(weekly('2026-12-23', [])), 0)
    expect(lines[0]).toBe('Dining is 84% of your spending: ₹1,320 across 8 expenses.')
    expect(lines[1]).toBe("At this pace you'll spend about ₹2,900 this cycle, within your ₹20,000 plan.")
  })
})

describe('top expenses', () => {
  it('keeps the biggest needs and wants', () => {
    const e = (id: string, amountPaise: number, type: 'NEED' | 'WANT' | 'INVESTMENT') => ({
      id,
      categoryId: 'c',
      type,
      amountPaise,
      expenseDate: '2026-12-01',
      description: id,
      createdAt: null,
    })
    expect(topExpenses([e('a', 100, 'WANT'), e('b', 900, 'INVESTMENT'), e('c', 500, 'NEED')]).map((x) => x.id)).toEqual(['c', 'a'])
  })
})

describe('the Cycles view', () => {
  it('lists the categories that moved most between two months', () => {
    const changes = categoryChanges(
      [
        { key: 'dining', name: 'Dining', perCycle: [100_000, 250_000] },
        { key: 'rent', name: 'Rent', perCycle: [2_200_000, 2_200_000] },
        { key: 'shopping', name: 'Shopping', perCycle: [400_000, 150_000] },
        { key: 'health', name: 'Health', perCycle: [0, 65_000] },
      ],
      1,
      0,
    )
    expect(changes.map((c) => [c.name, c.diffPaise, c.pct])).toEqual([
      ['Shopping', -250_000, -62],
      ['Dining', 150_000, 150],
      ['Health', 65_000, null],
    ])
  })
  it('shades heatmap cells against the row’s biggest month', () => {
    expect([0, 1, 25, 26, 50, 100].map((v) => heatLevel(v, 100))).toEqual([0, 1, 1, 2, 2, 4])
  })
})

describe('payment breakdown', () => {
  const e = (amountPaise: number, paymentMethod: 'UPI' | 'CARD' | null, type: 'NEED' | 'WANT' | 'INVESTMENT' = 'WANT') => ({
    id: String(amountPaise),
    categoryId: 'c',
    type,
    amountPaise,
    expenseDate: '2026-12-01',
    description: 'x',
    createdAt: null,
    paymentMethod,
  })
  it('groups needs and wants by how they were paid, with "not set" last', () => {
    const rows = paymentBreakdown([e(60_000, 'UPI'), e(20_000, null), e(10_000, 'CARD'), e(10_000, 'UPI'), e(99_000, 'CARD', 'INVESTMENT')])
    expect(rows.map((r) => [r.method, r.totalPaise, r.count, r.sharePct])).toEqual([
      ['UPI', 70_000, 2, 70],
      ['CARD', 10_000, 1, 10],
      [null, 20_000, 1, 20],
    ])
  })
  it('is empty until some expense says how it was paid', () => {
    expect(paymentBreakdown([e(100, null)])).toEqual([])
  })
})
