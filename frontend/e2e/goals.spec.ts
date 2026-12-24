import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

// yyyy-mm-dd in India, some months from now.
function monthsAhead(months: number): string {
  const ist = new Date(Date.now() + 5.5 * 3600_000)
  return new Date(Date.UTC(ist.getUTCFullYear(), ist.getUTCMonth() + months, 15)).toISOString().slice(0, 10)
}

test('A saving goal shows what to put aside each pay cycle, takes money and gives tips', async ({ page }) => {
  await page.goto('/goals')
  await expect(page.getByRole('heading', { name: 'Saving goals', level: 1 })).toBeVisible()

  // No goals yet: the form is already open.
  await page.getByLabel('What for?').fill('Goa trip')
  await page.getByLabel('Amount you need (₹)').fill('40000')
  await page.getByLabel('Saved so far (₹)').fill('8000')
  await page.getByLabel('Need it by').fill(monthsAhead(3))
  await page.getByRole('button', { name: 'Save goal' }).click()

  await expect(page.getByRole('status').filter({ hasText: 'Goa trip added.' })).toBeVisible()
  const goal = page.getByRole('article', { name: 'Goa trip' })
  // Saved, goal and per cycle.
  await expect(goal.getByRole('definition')).toHaveText(['₹8,000', '₹40,000', '₹8,000'])
  await expect(goal.getByRole('progressbar', { name: 'Goa trip: 20% saved' })).toBeVisible()
  await expect(goal.getByText('· 4 cycles left')).toBeVisible()

  await goal.getByLabel('Amount to put aside for Goa trip').fill('2000')
  await goal.getByRole('button', { name: 'Put aside ₹2,000' }).click()
  await expect(page.getByRole('status').filter({ hasText: '₹2,000 put aside for Goa trip.' })).toBeVisible()
  await expect(page.getByRole('article', { name: 'Goa trip' }).getByRole('definition').first()).toHaveText('₹10,000')

  await page.getByRole('button', { name: 'Get tips' }).click()
  await expect(page.getByRole('region', { name: 'How to get there' })).toContainText('Put aside ₹7,500 each pay cycle')

  const card = page.getByRole('article', { name: 'Goa trip' })
  await card.getByRole('button', { name: 'Delete Goa trip' }).click()
  await card.getByRole('button', { name: 'Yes, delete' }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Goa trip deleted.' })).toBeVisible()
  await expect(page.getByRole('article', { name: 'Goa trip' })).toHaveCount(0)
})

test('An empty amount puts aside the per-cycle amount', async ({ page, request }) => {
  await request.post('http://localhost:8080/api/goals', {
    data: { name: 'Phone', targetPaise: 3_000_000, savedPaise: 0, targetDate: monthsAhead(2) },
  })
  await page.goto('/goals')
  const goal = page.getByRole('article', { name: 'Phone' })
  await goal.getByRole('button', { name: 'Put aside ₹10,000' }).click()
  await expect(page.getByRole('status').filter({ hasText: '₹10,000 put aside for Phone.' })).toBeVisible()
})

test('A goal too big for the income says so and offers a realistic date', async ({ page, request }) => {
  // ₹1,00,000 in 2 months on a ₹50,000 salary with a ₹10,000 savings plan.
  await request.post('http://localhost:8080/api/goals', {
    data: { name: 'Car', targetPaise: 10_000_000, savedPaise: 0, targetDate: monthsAhead(1) },
  })
  await page.goto('/goals')
  const goal = page.getByRole('article', { name: 'Car' })
  await expect(goal.getByText('Out of reach: 100% of your income')).toBeVisible()
  const use = goal.getByRole('button', { name: /^Use / })
  await use.click()
  await expect(page.getByRole('status').filter({ hasText: /Car moved to/ })).toBeVisible()
  await expect(page.getByRole('article', { name: 'Car' }).getByText('Fits in your savings plan')).toBeVisible()
})

test('The form checks the goal as you type and offers a realistic date', async ({ page }) => {
  await page.goto('/goals')
  await page.getByLabel('What for?').fill('Phone')
  // ₹1,00,000 next month on a ₹50,000 salary.
  await page.getByLabel('Amount you need (₹)').fill('100000')
  await page.getByLabel('Need it by').fill(monthsAhead(1))
  const check = page.getByRole('region', { name: 'Is this goal realistic?' })
  await expect(check).toContainText('Not realistic on your income.')
  await expect(check).toContainText('Extend the deadline to')
  await check.getByRole('button', { name: /^Use / }).click()
  await expect(check).toContainText('Fits in your savings plan.')

  await page.getByLabel('High').check()
  await page.getByRole('button', { name: 'Save goal' }).click()
  const goal = page.getByRole('article', { name: 'Phone' })
  await expect(goal.getByText('High priority')).toBeVisible()
  await expect(goal.getByText('Fits in your savings plan')).toBeVisible()
})

test('A goal with a plan and no date gets its date from the plan', async ({ page }) => {
  await page.goto('/goals')
  await page.getByLabel('What for?').fill('Laptop')
  await page.getByLabel('Amount you need (₹)').fill('60000')
  await page.getByLabel('I can put aside each cycle (₹, optional)').fill('10000')
  await expect(page.getByRole('region', { name: 'Is this goal realistic?' })).toContainText(
    "At your ₹10,000 a cycle you'll have ₹60,000 by",
  )
  await page.getByRole('button', { name: 'Save goal' }).click()
  const goal = page.getByRole('article', { name: 'Laptop' })
  await expect(goal.getByText(/Your plan: ₹10,000 a cycle, so ₹60,000 by/)).toBeVisible()
  await expect(goal.getByText('Short term')).toBeVisible()
})

test('Goals are one tap away from More', async ({ page }) => {
  await page.goto('/more')
  await page.getByRole('link', { name: 'Saving goals' }).click()
  await expect(page).toHaveURL(/\/goals$/)
})

test('History lists what went into a goal, and reaching it is celebrated', async ({ page, request }) => {
  await request.post('http://localhost:8080/api/goals', {
    data: { name: 'Bike', targetPaise: 1_000_000, savedPaise: 200_000, targetDate: monthsAhead(3) },
  })
  await page.goto('/goals')
  const goal = page.getByRole('article', { name: 'Bike' })
  await goal.getByLabel('Amount to put aside for Bike').fill('3000')
  await goal.getByRole('button', { name: 'Put aside ₹3,000' }).click()
  await expect(page.getByRole('status').filter({ hasText: '₹3,000 put aside for Bike.' })).toBeVisible()

  await goal.getByText('History', { exact: true }).click()
  const history = goal.getByRole('list', { name: 'What went into this goal' }).getByRole('listitem')
  await expect(history).toHaveCount(2)
  await expect(history.first()).toContainText('Put aside')
  await expect(history.first()).toContainText('+₹3,000')
  await expect(history.last()).toContainText('Already saved')

  // The last ₹5,000 reaches it.
  await goal.getByLabel('Amount to put aside for Bike').fill('5000')
  await goal.getByRole('button', { name: 'Put aside ₹5,000' }).click()
  const party = page.getByRole('dialog', { name: 'You reached Bike!' })
  await expect(party).toBeVisible()
  await expect(party.getByRole('button', { name: 'Nice!' })).toBeFocused()
  await page.keyboard.press('Escape')
  await expect(party).toHaveCount(0)
})
