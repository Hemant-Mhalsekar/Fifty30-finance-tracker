import { describe, expect, it } from 'vitest'
import type { CycleHistoryItem, GoalView, GoalsOverview } from './api'
import {
  addMonths,
  allocate,
  cyclesToFinish,
  finishDate,
  goalCounts,
  goalTemplates,
  leftover,
  monthLabel,
  progressPoints,
  shownGoals,
  whatIf,
} from './goalPlanning'

function goal(id: string, extra: Partial<GoalView> = {}): GoalView {
  return {
    id,
    name: id,
    targetPaise: 1_000_000,
    savedPaise: 0,
    targetDate: '2027-12-31',
    remainingPaise: 1_000_000,
    cyclesLeft: 10,
    perCyclePaise: 100_000,
    percent: 0,
    status: 'ACTIVE',
    fit: 'FITS',
    incomePercent: 4,
    fromSavingsPaise: 100_000,
    realisticDate: null,
    realisticCycles: 0,
    priority: 'MEDIUM',
    horizon: 'SHORT',
    horizonChosen: false,
    plannedPaise: null,
    plannedDate: null,
    ...extra,
  }
}

const goals = [
  goal('Car', { priority: 'LOW', targetDate: '2028-06-30', remainingPaise: 5_000_000 }),
  goal('Phone', { priority: 'HIGH', targetDate: '2027-09-30', percent: 80, remainingPaise: 200_000 }),
  goal('Trip', { targetDate: '2027-03-31' }),
  goal('Laptop', { status: 'DONE', percent: 100, remainingPaise: 0, perCyclePaise: 0 }),
  goal('Gym', { status: 'DROPPED', perCyclePaise: 0 }),
]
const names = (gs: GoalView[]) => gs.map((g) => g.name)

describe('filters and sorting', () => {
  it('keeps what each filter says, open goals first', () => {
    expect(names(shownGoals(goals, 'ALL', 'PLAN'))).toEqual(['Phone', 'Trip', 'Car', 'Laptop'])
    expect(names(shownGoals(goals, 'ACTIVE', 'DATE'))).toEqual(['Trip', 'Phone', 'Car'])
    expect(names(shownGoals(goals, 'ACTIVE', 'LEFT'))).toEqual(['Phone', 'Trip', 'Car'])
    expect(names(shownGoals(goals, 'ACTIVE', 'PLAN', 'HIGH'))).toEqual(['Phone'])
    expect(names(shownGoals(goals, 'ACTIVE', 'PLAN', 'LOW'))).toEqual(['Car'])
    expect(names(shownGoals(goals, 'ALMOST', 'PLAN'))).toEqual(['Phone'])
    expect(names(shownGoals(goals, 'COMPLETED', 'PLAN'))).toEqual(['Laptop'])
    expect(names(shownGoals(goals, 'DROPPED', 'PLAN'))).toEqual(['Gym'])
    expect(goalCounts(goals)).toEqual({ ALL: 4, ACTIVE: 3, ALMOST: 1, COMPLETED: 1, DROPPED: 1 })
    expect(goalCounts(goals, 'HIGH')).toEqual({ ALL: 1, ACTIVE: 1, ALMOST: 1, COMPLETED: 0, DROPPED: 0 })
  })
})

describe('planning', () => {
  it('adds months, ending at a shorter month', () => {
    expect(addMonths('2027-01-31', 1)).toBe('2027-02-28')
    expect(addMonths('2026-12-14', 3)).toBe('2027-03-14')
    expect(finishDate('2027-01-14', 1)).toBe('2027-01-14')
    expect(finishDate('2027-01-14', 4)).toBe('2027-04-14')
    expect(monthLabel('2027-04-14')).toBe('Apr 2027')
    expect(cyclesToFinish(1_000_000, 300_000)).toBe(4)
    expect(cyclesToFinish(1_000_000, 0)).toBeNull()
  })

  it('shares the savings plan in plan order, each up to what it needs', () => {
    const shares = allocate(goals, 150_000)
    expect(Object.fromEntries(shares)).toEqual({ Phone: 100_000, Trip: 50_000, Car: 0 })
  })

  it('says how much sooner a bit more a cycle gets there', () => {
    const w = whatIf(goal('Bike', { remainingPaise: 1_200_000, perCyclePaise: 100_000 }), 50_000, '2027-01-14')!
    expect(w.cycles).toBe(8)
    expect(w.finish).toBe('2027-08-14')
    expect(w.monthsSooner).toBe(4)
  })
})

describe('leftover sweep', () => {
  const item = (start: string, end: string, wants: number, spent: number, count = 3) =>
    ({
      cycle: { periodStart: start, periodEnd: end, wantsPaise: wants },
      needsSpentPaise: 0,
      wantsSpentPaise: spent,
      investedPaise: 0,
      savedPaise: 0,
      expenseCount: count,
    }) as unknown as CycleHistoryItem

  it('offers what was left in wants last cycle, for ten days', () => {
    const history = [item('2026-11-14', '2026-12-13', 500_000, 300_050), item('2026-12-14', '2027-01-13', 500_000, 0)]
    expect(leftover(history, '2026-12-20')).toEqual({ periodStart: '2026-11-14', periodEnd: '2026-12-13', wantsLeftPaise: 199_900 })
    expect(leftover(history, '2026-12-24')).toBeNull()
    expect(leftover([item('2026-11-14', '2026-12-13', 500_000, 600_000)], '2026-12-20')).toBeNull()
    expect(leftover([item('2026-11-14', '2026-12-13', 500_000, 0, 0)], '2026-12-20')).toBeNull()
  })
})

describe('templates and progress', () => {
  it('sizes templates to the income', () => {
    const overview = { incomePaise: 5_000_000, wantsPlanPaise: 1_500_000, plannedSavingsPaise: 1_000_000 } as GoalsOverview
    const t = goalTemplates(overview, '2026-12-25')
    const fund = t.find((x) => x.key === 'emergency')!
    // Needs ₹25,000 a month, three months; at ₹5,000 a cycle that's 15 months.
    expect(fund.targetPaise).toBe(7_500_000)
    expect(fund.targetDate).toBe('2028-03-25')
    expect(fund.horizon).toBe('LONG')
    expect(t.find((x) => x.key === 'trip')!.targetPaise).toBe(5_000_000)
  })

  it('turns the history into a running total, oldest first', () => {
    expect(
      progressPoints([
        { amountPaise: -1_000, kind: 'WITHDRAW', createdAt: '2027-01-03T10:00:00Z' },
        { amountPaise: 5_000, kind: 'ADD', createdAt: '2027-01-02T10:00:00Z' },
        { amountPaise: 2_000, kind: 'START', createdAt: '2027-01-01T10:00:00Z' },
      ]),
    ).toEqual([
      { date: '2027-01-01', savedPaise: 2_000 },
      { date: '2027-01-02', savedPaise: 7_000 },
      { date: '2027-01-03', savedPaise: 6_000 },
    ])
  })
})

describe('pay cycles', () => {
  it('finds the cycle a date falls in, and how late a finish is in cycles', async () => {
    const { cycleEndFor, cyclesLate } = await import('./goalPlanning')
    expect(cycleEndFor('2027-01-14', '2027-08-15')).toBe('2027-09-14')
    expect(cycleEndFor('2027-01-14', '2027-08-14')).toBe('2027-08-14')
    expect(cycleEndFor('2027-01-14', '2026-12-20')).toBe('2027-01-14')
    expect(cyclesLate('2027-01-14', '2027-08-15', '2027-09-14')).toBe(0)
    expect(cyclesLate('2027-01-14', '2027-08-15', '2027-10-14')).toBe(1)
    expect(cyclesLate('2027-01-14', '2027-08-15', '2027-07-14')).toBe(-2)
  })
})
