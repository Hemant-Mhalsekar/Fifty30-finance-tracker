import { addDays } from './dates'
import type { WeeklyData } from './api'

// A no-spend day is a day with nothing spent on Wants. Needs (rent, groceries) and investments
// don't break it: the point is the treats you chose to skip. The app's copy is
// mobile/lib/core/streak.dart; keep the two in step.

export type DayState = 'clear' | 'spent' | 'future' | 'before'

export type NoSpendStreak = {
  /** Wants-free days in a row up to today (today counts while nothing is spent on wants). */
  days: number
  /** True when the run goes back to the start of the data, so it may be longer. */
  atLeast: boolean
  /** True when something was spent on wants today, so the run starts again tomorrow. */
  brokenToday: boolean
  /** This week, Monday to Sunday. */
  week: { date: string; state: DayState }[]
  /** Wants-free days so far this week. */
  clearThisWeek: number
}

/** Null until something has been logged, so a new account isn't told it has a streak. */
export function noSpendStreak(data: WeeklyData, today: string): NoSpendStreak | null {
  const spentOn = new Set<string>()
  let first: string | null = null
  for (const d of data.daily) {
    if (d.spentPaise <= 0) continue
    if (first == null || d.date < first) first = d.date
    if (d.type === 'WANT') spentOn.add(d.date)
  }
  if (first == null) return null

  const brokenToday = spentOn.has(today)
  let days = 0
  let day = today
  while (!brokenToday && day >= first && !spentOn.has(day)) {
    days++
    day = addDays(day, -1)
  }
  // Before the first logged day nothing is known, so the run may be longer than shown.
  const atLeast = days > 0 && day < first && first <= data.from

  const monday = addDays(today, -((new Date(`${today}T00:00:00Z`).getUTCDay() + 6) % 7))
  const week = Array.from({ length: 7 }, (_, i) => {
    const date = addDays(monday, i)
    const state: DayState =
      date > today ? 'future' : date < first ? 'before' : spentOn.has(date) ? 'spent' : 'clear'
    return { date, state }
  })
  return { days, atLeast, brokenToday, week, clearThisWeek: week.filter((d) => d.state === 'clear').length }
}
