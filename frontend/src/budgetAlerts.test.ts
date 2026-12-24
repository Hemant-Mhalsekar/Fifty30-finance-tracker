import { describe, expect, it } from 'vitest'
import type { Category, CycleReport } from './api'
import {
  alertLevel,
  alertText,
  budgetAlerts,
  categoryAlertText,
  categoryAlerts,
  categorySpent,
  crossedCategoryText,
  crossedLevel,
  crossedText,
} from './budgetAlerts'

function report(needsSpent: number, wantsSpent: number): CycleReport {
  const line = (allocated: number, spent: number) => ({
    allocatedPaise: allocated,
    spentPaise: spent,
    remainingPaise: allocated - spent,
    overspent: spent > allocated,
  })
  return {
    needs: line(25_000_00, needsSpent),
    wants: line(15_000_00, wantsSpent),
  } as unknown as CycleReport
}

describe('alertLevel', () => {
  it('warns from exactly 80% and marks the plan used up from exactly 100%', () => {
    expect(alertLevel(7_999, 10_000)).toBeNull()
    expect(alertLevel(8_000, 10_000)).toBe('near')
    expect(alertLevel(9_999, 10_000)).toBe('near')
    expect(alertLevel(10_000, 10_000)).toBe('reached')
    expect(alertLevel(12_000, 10_000)).toBe('reached')
    expect(alertLevel(0, 0)).toBeNull()
    expect(alertLevel(1, 0)).toBe('reached')
  })
})

describe('budgetAlerts', () => {
  it('lists needs before wants, only the ones at 80% or more', () => {
    expect(budgetAlerts(report(10_000_00, 5_000_00))).toEqual([])
    const alerts = budgetAlerts(report(21_000_00, 16_500_00))
    expect(alerts.map((a) => [a.type, a.level, a.percent, a.over])).toEqual([
      ['NEED', 'near', 84, false],
      ['WANT', 'reached', 110, true],
    ])
    expect(alertText(alerts[0], 9)).toBe('Needs: 84% of the plan used, ₹4,000.00 left for 9 days.')
    expect(alertText(alerts[1], 1)).toBe('Wants are ₹1,500.00 over plan. The extra comes out of savings.')
    const [usedUp] = budgetAlerts(report(25_000_00, 0))
    expect(alertText(usedUp, 1)).toBe('Needs: the whole plan is used, with 1 day to go.')
  })
})

describe('crossedLevel', () => {
  it('reports only the line this expense crossed', () => {
    expect(crossedLevel(7_000, 500, 10_000)).toBeNull() // still under 80%
    expect(crossedLevel(8_200, 500, 10_000)).toBe('near') // 77% -> 82%
    expect(crossedLevel(8_700, 500, 10_000)).toBeNull() // already past 80%
    expect(crossedLevel(10_100, 500, 10_000)).toBe('reached') // 96% -> 101%
    expect(crossedLevel(10_500, 6_000, 10_000)).toBe('reached') // 45% straight past both
    expect(crossedLevel(12_000, 500, 10_000)).toBeNull() // already over
    expect(crossedText('WANT', 'near', 8_200_00, 10_000_00)).toBe(
      'Heads up: wants are at 82% of the plan, ₹1,800.00 left.',
    )
    expect(crossedText('NEED', 'reached', 10_000_00, 10_000_00)).toBe(
      'Heads up: that uses up the needs plan for this cycle.',
    )
    expect(crossedText('NEED', 'reached', 10_100_00, 10_000_00)).toBe('Heads up: needs are now ₹100.00 over plan.')
  })
})

describe('category limits', () => {
  const report = {
    categories: [
      { categoryId: 'dining', name: 'Dining', archived: false, type: 'WANT', spentPaise: 250_000, expenseCount: 5 },
      { categoryId: 'other', name: 'Other', archived: false, type: 'NEED', spentPaise: 30_000, expenseCount: 1 },
      { categoryId: 'other', name: 'Other', archived: false, type: 'WANT', spentPaise: 80_000, expenseCount: 2 },
      { categoryId: 'fuel', name: 'Fuel', archived: false, type: 'NEED', spentPaise: 100_000, expenseCount: 2 },
    ],
  } as unknown as CycleReport
  const categories: Category[] = [
    { id: 'dining', name: 'Dining', type: 'WANT', archived: false, limitPaise: 300_000 },
    { id: 'other', name: 'Other', type: null, archived: false, limitPaise: 100_000 },
    { id: 'fuel', name: 'Fuel', type: 'NEED', archived: false, limitPaise: 500_000 },
    { id: 'gym', name: 'Gym', type: 'WANT', archived: false },
  ]

  it('adds up Other across types, and lists those at 80% or more, the fullest first', () => {
    expect(categorySpent(report, 'other')).toBe(110_000)
    const alerts = categoryAlerts(report, categories)
    expect(alerts.map((a) => [a.name, a.level, a.percent, a.over])).toEqual([
      ['Other', 'reached', 110, true],
      ['Dining', 'near', 83, false],
    ])
    expect(categoryAlertText(alerts[0], 3)).toBe('Other is ₹100.00 over its ₹1,000.00 limit.')
    expect(categoryAlertText(alerts[1], 1)).toBe('Dining: 83% of its ₹3,000.00 limit used, with 1 day to go.')
  })

  it('says when one expense takes a category across a line', () => {
    expect(crossedCategoryText('Dining', 'near', 250_000, 300_000)).toBe('Dining is at 83% of its limit.')
    expect(crossedCategoryText('Dining', 'reached', 300_000, 300_000)).toBe('That uses up the Dining limit for this cycle.')
  })
})
