import { expect, test, type APIRequestContext } from '@playwright/test'
import { resetApi } from './helpers'

const API = 'http://localhost:8080'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

// Today in India minus some months, on the same day (the 1st if today is the 1st), as yyyy-mm-dd.
function monthsAgo(months: number): string {
  const ist = new Date(Date.now() + 5.5 * 3600_000)
  const day = Math.min(ist.getUTCDate(), 28)
  const d = new Date(Date.UTC(ist.getUTCFullYear(), ist.getUTCMonth() - months, day))
  return d.toISOString().slice(0, 10)
}

async function logMonthly(request: APIRequestContext, description: string, amountPaise: number) {
  const categories = (await (await request.get(`${API}/api/categories`)).json()) as { id: string; name: string }[]
  const dining = categories.find((c) => c.name === 'Dining')!
  for (const months of [0, 1, 2]) {
    await request.post(`${API}/api/expenses`, {
      data: { amountPaise, categoryId: dining.id, description, expenseDate: monthsAgo(months) },
    })
  }
}

test('A payment seen every month is offered as a recurring payment in one tap', async ({ page, request }) => {
  await logMonthly(request, 'Netflix', 64_900)
  await page.goto('/recurring')

  const card = page.getByRole('region', { name: 'Looks like a monthly payment' })
  await expect(card.getByText('Netflix')).toBeVisible()
  await expect(card.getByText(/seen in 3 months/)).toBeVisible()
  await card.getByRole('button', { name: 'Make Netflix recurring' }).click()

  await expect(page.getByRole('status').filter({ hasText: 'Netflix is now recurring' })).toBeVisible()
  await expect(card).toHaveCount(0)
  const recurring = (await (await request.get(`${API}/api/recurring-expenses`)).json()) as {
    description: string
    amountPaise: number
    frequency: string
  }[]
  expect(recurring).toMatchObject([{ description: 'Netflix', amountPaise: 64_900, frequency: 'MONTHLY' }])
})

test('"Not recurring" stops the suggestion for good', async ({ page, request }) => {
  await logMonthly(request, 'Gym', 150_000)
  await page.goto('/recurring')
  const card = page.getByRole('region', { name: 'Looks like a monthly payment' })
  await card.getByRole('button', { name: 'Gym is not recurring' }).click()
  await expect(card).toHaveCount(0)
  await page.reload()
  await expect(page.getByRole('heading', { name: 'Recurring expenses', level: 1 })).toBeVisible()
  await expect(page.getByRole('region', { name: 'Looks like a monthly payment' })).toHaveCount(0)
})

test('Reports shows the last cycle in a few lines once it has expenses', async ({ page, request }) => {
  await page.goto('/reports?view=monthly')
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible()
  await expect(page.getByRole('region', { name: 'Your last cycle' })).toHaveCount(0)

  const cycles = (await (await request.get(`${API}/api/reports/cycles`)).json()) as { cycle: { periodEnd: string } }[]
  const categories = (await (await request.get(`${API}/api/categories`)).json()) as { id: string; name: string }[]
  await request.post(`${API}/api/expenses`, {
    data: {
      amountPaise: 1_000_000,
      categoryId: categories.find((c) => c.name === 'Dining')!.id,
      description: 'Dinner',
      expenseDate: cycles.at(-2)!.cycle.periodEnd,
    },
  })
  await page.reload()
  const summary = page.getByRole('region', { name: 'Your last cycle' })
  await expect(summary.getByText(/^Saved ₹/)).toBeVisible()
})
