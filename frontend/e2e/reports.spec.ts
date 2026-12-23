import { expect, test, type APIRequestContext } from '@playwright/test'
import { resetApi } from './helpers'

const API = 'http://localhost:8080'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

// IST date `days` before today, matching the mock API's clock.
function daysAgo(days: number): string {
  const ist = new Date(Date.now() + 5.5 * 3600_000 - days * 86_400_000)
  return ist.toISOString().slice(0, 10)
}

async function logExpense(request: APIRequestContext, category: string, amountPaise: number, date: string) {
  const categories = (await (await request.get(`${API}/api/categories`)).json()) as { id: string; name: string }[]
  const categoryId = categories.find((c) => c.name === category)!.id
  const response = await request.post(`${API}/api/expenses`, {
    data: { categoryId, amountPaise, description: category, expenseDate: date },
  })
  expect(response.ok()).toBeTruthy()
}

test('reports are reached from More and remember the chosen view in the address', async ({ page }) => {
  await page.goto('/more')
  await page.getByRole('link', { name: 'Reports' }).click()
  await expect(page.getByRole('heading', { name: 'Reports' })).toBeVisible()
  await expect(page.getByLabel('This cycle')).toBeChecked()

  await page.getByLabel('Trends').check()
  await page.getByLabel('Years').check()
  await expect(page).toHaveURL(/view=trends&by=years/)
  await page.reload()
  await expect(page.getByLabel('Years')).toBeChecked()

  // Links from before the three tabs still open the same report.
  await page.goto('/reports?view=weekly')
  await expect(page.getByLabel('Trends')).toBeChecked()
  await expect(page.getByLabel('Weeks')).toBeChecked()
})

test('this cycle: one statement against the same day last cycle, and categories that open their expenses', async ({
  page,
  request,
}) => {
  // ₹1,500 of groceries today, on top of what the mock already holds for this cycle. The mock's
  // cycle started 10 days ago (day 11 today); ₹1,000 of dining on day 2 of the previous cycle.
  await logExpense(request, 'Groceries', 150_000, daysAgo(0))
  await logExpense(request, 'Dining', 100_000, daysAgo(40))
  await page.goto('/reports')
  const statement = page.getByRole('article', { name: /cycle so far$/ })
  await expect(statement.getByText('Income', { exact: true })).toBeVisible()
  await expect(statement.getByText('Daily limit')).toBeVisible()
  await expect(statement).toContainText(/of ₹25,000 planned/)
  await expect(statement).toContainText(/than by day 11 last cycle \(₹1,000\)/)

  const where = page.getByRole('list', { name: /Spending by category/ })
  const groceries = where.getByRole('link', { name: /Groceries/ })
  await expect(groceries).toContainText('% of the total')
  await groceries.click()
  await expect(page).toHaveURL(/\/expenses\?categoryId=/)
  // The list opens filtered to groceries over this cycle.
  await expect(page.locator('.range-picker-button')).toContainText('Groceries')
  await expect(page.getByText('₹1,500').first()).toBeVisible()
})

// Monday of the week an IST date falls in.
function mondayOf(iso: string): string {
  const d = new Date(`${iso}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7))
  return d.toISOString().slice(0, 10)
}

test('weekly: Monday-to-Sunday weeks from the first expense, with this week marked', async ({ page }) => {
  // The test data starts 9 days ago; earlier weeks would only show ₹0, so they are left out.
  const weeks = (Date.parse(mondayOf(daysAgo(0))) - Date.parse(mondayOf(daysAgo(9)))) / (7 * 86_400_000) + 1
  await page.goto('/reports?view=trends&by=weeks')
  const chart = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Spending by week' }) })
  await expect(chart.getByRole('button')).toHaveCount(weeks)
  await expect(chart.locator('text.strong')).toHaveCount(1)
  await expect(chart.getByRole('button').last()).toHaveAccessibleName(/this week so far/)
  await expect(page.getByText('This week so far')).toBeVisible()

  await chart.getByText('Show as table').click()
  await expect(chart.locator('tbody tr')).toHaveCount(weeks)
})

test('cycles: a line of spending against the plan, saved each month, and every month in a list', async ({
  page,
  request,
}) => {
  // ₹12,000 of needs in the previous cycle (salary ₹50,000) leaves ₹38,000 saved.
  await logExpense(request, 'Rent', 1_200_000, daysAgo(20))
  await page.goto('/reports?view=monthly')
  await expect(page.getByLabel('Cycles')).toBeChecked()

  const line = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Spending month by month' }) })
  await expect(line.getByRole('button')).toHaveCount(2)
  await expect(line.locator('text.strong')).toHaveCount(1)
  await expect(line.getByRole('button').last()).toHaveAccessibleName(/\(so far\): spent ₹[\d,]+ of ₹40,000 planned/)

  const saved = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Saved each month' }) })
  // Only the finished month: the current one hasn't saved anything yet.
  await expect(saved.getByRole('button')).toHaveCount(1)
  await expect(saved.getByRole('button')).toHaveAccessibleName(/saved ₹38,000, 76% of income/)

  await expect(page.locator('.stat-tile', { hasText: 'so far' })).toContainText('planned for needs and wants')
  await expect(page.locator('.stat-tile', { hasText: 'Saved in' })).toContainText('₹38,000')

  const months = page.getByRole('article', { name: 'Every month' }).locator('tbody tr')
  await expect(months).toHaveCount(2)
  // Newest first; the current month has no "saved" yet.
  await expect(months.first()).toContainText('so far')
  await expect(months.first().locator('td').last()).toHaveText('–')
  await expect(months.last()).toContainText('76%')
})

test('cycles over a year: categories month by month and what changed', async ({ page, request }) => {
  await resetApi(request, { onboarded: true, year: true })
  await page.goto('/reports?view=trends&by=cycles')
  const line = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Spending month by month' }) })
  await expect(line.getByRole('button')).toHaveCount(12)
  await expect(page.getByRole('article', { name: 'Every month' }).locator('tbody tr')).toHaveCount(12)

  const heat = page.getByRole('article', { name: 'Categories month by month' })
  await expect(heat.getByRole('rowheader', { name: 'Rent' })).toBeVisible()
  // Each month of a category opens its expenses.
  await heat.getByRole('link', { name: /^Rent, .*: ₹22,000$/ }).first().click()
  await expect(page).toHaveURL(/\/expenses\?categoryId=/)

  await page.goBack()
  const changed = page.getByRole('list', { name: 'Biggest changes by category' })
  await expect(changed.getByRole('listitem').first()).toContainText(/[▲▼] ₹[\d,]+/)
})

test('categories: spending per category per cycle, with highlights', async ({ page, request }) => {
  // Previous cycle: ₹12,000 rent and ₹2,000 dining out of a ₹50,000 salary.
  await logExpense(request, 'Rent', 1_200_000, daysAgo(20))
  await logExpense(request, 'Dining', 200_000, daysAgo(25))

  await page.goto('/reports?view=categories')
  await expect(page.getByLabel('Categories')).toBeChecked()
  const highlights = page.getByRole('region', { name: 'Highlights' })
  await expect(highlights).toContainText(/Rent was your biggest spend in .*: ₹12,000, 86% of needs and wants\./)

  // A phone gets the finished cycle as bars, biggest first, each opening its expenses.
  const bars = page.getByRole('list', { name: /Spending by category/ })
  await expect(bars.getByRole('link').first()).toContainText('Rent')
  await expect(bars.getByRole('link').first()).toContainText('₹12,000')
  await expect(bars.getByRole('link').first()).toContainText('86% of the total')
  const card = page.getByRole('article').filter({ has: bars })
  await card.getByText('Show as table').click()
  await expect(card.locator('tbody tr').first()).toContainText('Rent')

  // The cycles report states the savings rate of that cycle: ₹36,000 of ₹50,000.
  await page.getByLabel('Cycles').check()
  await expect(page.getByRole('region', { name: 'Highlights' })).toContainText(/You saved 72% of your income in/)
})

test('yearly: one column per year with this year in bold', async ({ page }) => {
  await page.goto('/reports?view=yearly')
  const chart = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'By year' }) })
  await expect(chart.getByRole('button')).toHaveCount(new Set([daysAgo(41).slice(0, 4), daysAgo(10).slice(0, 4)]).size)
  await expect(chart.locator('text.strong')).toHaveCount(1)
  await expect(page.getByText(`${daysAgo(0).slice(0, 4)} so far`, { exact: true })).toBeVisible()
})

test('savings: only finished cycles with expenses count; the current one stays apart', async ({ page, request }) => {
  await page.goto('/reports?view=savings')
  // The previous cycle has nothing logged yet, so there is nothing to add up.
  await expect(page.getByText('No finished cycles with expenses yet.')).toBeVisible()
  await expect(page.getByText('This cycle so far')).toBeVisible()

  // ₹12,000 of needs in the previous cycle (salary ₹50,000) leaves ₹38,000 saved.
  await logExpense(request, 'Rent', 1_200_000, daysAgo(20))
  await page.reload()
  const chart = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Saved per cycle' }) })
  await expect(chart.getByRole('button')).toHaveCount(1)
  await expect(chart.getByRole('button')).toHaveAccessibleName(/saved ₹38,000, running total ₹38,000/)
  await expect(page.locator('.stat-tile', { hasText: 'Saved in finished cycles' })).toContainText('₹38,000')
})

test('year in review: totals, plain sentences and the top categories of the year', async ({ page, request }) => {
  // ₹12,000 of rent in the previous, finished cycle (salary ₹50,000).
  await logExpense(request, 'Rent', 1_200_000, daysAgo(20))
  await page.goto('/reports?view=trends&by=years')
  const review = page.getByRole('article', { name: 'Year in review' })
  // The mock also has some spending in the current cycle, so Rent is most but not all of it.
  await expect(review).toContainText(/Rent took the most: ₹12,000, \d+% of needs and wants\./)
  await expect(review.locator('.stat-tile').filter({ has: page.getByText('Saved', { exact: true }) })).toContainText(
    '₹38,000',
  )
  const rent = review.getByRole('list', { name: /Top categories in/ }).getByRole('link', { name: /Rent/ })
  await rent.click()
  await expect(page).toHaveURL(/\/expenses\?categoryId=/)
})

test('this cycle opens with the pace, where the money went, and where to save', async ({ page, request }) => {
  await logExpense(request, 'Rent', 1_200_000, daysAgo(8))
  await page.goto('/reports')
  const summary = page.getByRole('region', { name: 'Summary' })
  await expect(summary).toContainText(/At this pace about ₹[\d,]+ by/)
  // The highlights come back worded by the AI (the test server stands in for it).
  await expect(page.getByRole('region', { name: 'Highlights' })).toContainText("Worded by AI from Fifty30's own figures")
  await expect(page.getByRole('region', { name: 'Highlights' })).toContainText(/Rent is \d+% of your spending/)
  // Rent is paid once, so it does not repeat at the daily pace.
  await expect(summary).toContainText('Big one-off payments, like rent, are counted once.')

  const where = page.getByRole('article', { name: 'Where it went' })
  await expect(where.getByRole('list', { name: /Spending by category/ }).getByRole('link').first()).toContainText('Rent')
  await where.getByLabel('Wants').check()
  await expect(where.getByRole('link', { name: /Rent/ })).toHaveCount(0)
  await expect(where.getByRole('link', { name: /Dining/ })).toBeVisible()

  // The test data has 11 dining expenses.
  await expect(page.getByRole('article', { name: 'Where you can save' })).toContainText(/Dining: \d+ times this cycle/)
  await expect(page.getByRole('article', { name: 'Biggest expenses' }).getByRole('listitem').first()).toContainText('₹12,000')
  await expect(page.getByRole('img', { name: /^Needs: \d+%/ })).toBeVisible()
})

test('savings shows what this cycle is likely to save before any cycle has ended', async ({ page }) => {
  await page.goto('/reports?view=savings')
  const now = page.getByRole('region', { name: 'This cycle so far' })
  await expect(now).toContainText(/likely saved by/)
  await expect(now).toContainText('A year at this pace')
  await expect(page.locator('.stat-tile', { hasText: 'Saved in finished cycles' })).toHaveCount(0)
})
