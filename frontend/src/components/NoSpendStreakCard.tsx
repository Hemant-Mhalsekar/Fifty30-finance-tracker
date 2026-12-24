import { useEffect, useState } from 'react'
import { getWeekly } from '../api'
import { FlameIcon } from './icons'
import { todayIst } from '../dates'
import { noSpendStreak, type DayState, type NoSpendStreak } from '../streak'

const DAY_LETTERS = ['M', 'T', 'W', 'T', 'F', 'S', 'S']
const DAY_NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
const STATE_WORDS: Record<DayState, string> = {
  clear: 'nothing on wants',
  spent: 'spent on wants',
  future: 'still to come',
  before: 'before you started',
}

/** Home: wants-free days in a row, and this week as seven dots. Hidden until something is logged. */
export default function NoSpendStreakCard({ reloadKey = 0 }: { reloadKey?: number }) {
  const [streak, setStreak] = useState<NoSpendStreak | null>(null)

  useEffect(() => {
    let cancelled = false
    getWeekly(8)
      .then((data) => !cancelled && setStreak(noSpendStreak(data, todayIst())))
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [reloadKey])

  if (!streak) return null
  const { days, atLeast, brokenToday } = streak
  const headline =
    days === 0
      ? 'No-spend streak'
      : `${days}${atLeast ? '+' : ''} no-spend ${days === 1 ? 'day' : 'days'} in a row`
  const line = brokenToday
    ? 'You spent on wants today. A new streak starts tomorrow.'
    : days === 0
      ? 'Skip wants today to start one.'
      : 'Days with nothing spent on wants. Needs like rent and groceries don’t count.'

  return (
    <article className="card streak-card" aria-labelledby="streak-title">
      <div className="streak-top">
        <span className={`streak-flame ${days > 0 ? 'lit' : ''}`} aria-hidden="true">
          <FlameIcon size={22} />
        </span>
        <div>
          <h2 id="streak-title">{headline}</h2>
          <p className="muted">{line}</p>
        </div>
      </div>
      <ol className="streak-week" aria-label={`This week: ${streak.clearThisWeek} no-spend ${streak.clearThisWeek === 1 ? 'day' : 'days'} so far`}>
        {streak.week.map((d, i) => (
          <li key={d.date} className={`streak-day ${d.state}`} aria-label={`${DAY_NAMES[i]}: ${STATE_WORDS[d.state]}`}>
            <span className="streak-dot" aria-hidden="true" />
            <span className="letter" aria-hidden="true">
              {DAY_LETTERS[i]}
            </span>
          </li>
        ))}
      </ol>
    </article>
  )
}
