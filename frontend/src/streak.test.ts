import { describe, expect, it } from 'vitest'
import type { BudgetType, WeeklyData } from './api'
import { noSpendStreak } from './streak'

const data = (from: string, daily: [string, BudgetType, number][]): WeeklyData => ({
  from,
  to: '2026-12-24',
  cycles: [],
  daily: daily.map(([date, type, spentPaise]) => ({ date, type, spentPaise })),
})

describe('noSpendStreak', () => {
  it('is null before anything is logged', () => {
    expect(noSpendStreak(data('2026-11-02', []), '2026-12-24')).toBeNull()
  })

  it('counts wants-free days up to today; needs and investments do not break it', () => {
    // Thursday 24 Dec. Last want on Sunday 20th.
    const s = noSpendStreak(
      data('2026-11-02', [
        ['2026-12-01', 'NEED', 1000],
        ['2026-12-20', 'WANT', 500],
        ['2026-12-22', 'NEED', 40000],
        ['2026-12-23', 'INVESTMENT', 500000],
      ]),
      '2026-12-24',
    )!
    expect(s.days).toBe(4)
    expect(s.atLeast).toBe(false)
    expect(s.brokenToday).toBe(false)
    expect(s.week.map((d) => d.state)).toEqual(['clear', 'clear', 'clear', 'clear', 'future', 'future', 'future'])
    expect(s.week[0].date).toBe('2026-12-21')
    expect(s.clearThisWeek).toBe(4)
  })

  it('a want today ends the run', () => {
    const s = noSpendStreak(data('2026-11-02', [['2026-12-24', 'WANT', 100]]), '2026-12-24')!
    expect(s.days).toBe(0)
    expect(s.brokenToday).toBe(true)
    expect(s.week[3].state).toBe('spent')
  })

  it('stops at the first logged day, and days before it are unknown', () => {
    const s = noSpendStreak(data('2026-11-02', [['2026-12-23', 'NEED', 100]]), '2026-12-24')!
    expect(s.days).toBe(2)
    expect(s.atLeast).toBe(false)
    expect(s.week.map((d) => d.state).slice(0, 4)).toEqual(['before', 'before', 'clear', 'clear'])
  })

  it('says "at least" when the run reaches back past the data', () => {
    const s = noSpendStreak(data('2026-11-02', [['2026-11-02', 'NEED', 100]]), '2026-12-24')!
    expect(s.days).toBe(53)
    expect(s.atLeast).toBe(true)
  })
})
