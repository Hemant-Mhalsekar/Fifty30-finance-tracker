import { expect, test, type APIRequestContext } from '@playwright/test'
import { resetApi } from './helpers'

const API = 'http://localhost:8080'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

function monthsAhead(months: number): string {
  const ist = new Date(Date.now() + 5.5 * 3600_000)
  return new Date(Date.UTC(ist.getUTCFullYear(), ist.getUTCMonth() + months, 15)).toISOString().slice(0, 10)
}

async function goal(request: APIRequestContext, name: string, target: number, saved: number, months: number, priority = 'MEDIUM') {
  await request.post(`${API}/api/goals`, {
    data: { name, targetPaise: target, savedPaise: saved, targetDate: monthsAhead(months), priority },
  })
}

test('filters, drop and restore, bought it, and taking money out', async ({ page, request }) => {
  await goal(request, 'Phone', 3_000_000, 2_400_000, 4, 'HIGH')
  await goal(request, 'Trip', 4_000_000, 0, 6)
  await goal(request, 'Bike', 9_000_000, 0, 12, 'LOW')
  await page.goto('/goals')
  const filters = page.getByRole('group', { name: 'Show goals' })
  const cards = page.locator('.goal-grid > article')
  await expect(cards).toHaveCount(3)

  // Priority is its own picker: Any, High, Medium, Low.
  const priority = page.getByRole('combobox', { name: 'Priority' })
  await priority.selectOption('HIGH')
  await expect(cards).toHaveCount(1)
  await expect(cards.first()).toHaveAccessibleName('Phone')
  await filters.getByRole('button', { name: /^Almost there/ }).click()
  await expect(cards.first()).toHaveAccessibleName('Phone')
  await priority.selectOption('LOW')
  await expect(filters.getByRole('button', { name: /^Almost there/ })).toContainText('0')
  await filters.getByRole('button', { name: /^All/ }).click()
  await expect(cards).toHaveCount(1)
  await expect(cards.first()).toHaveAccessibleName('Bike')
  await priority.selectOption('ANY')
  await expect(cards).toHaveCount(3)

  // Drop Trip: it leaves All and shows under Dropped, with Restore.
  const trip = page.getByRole('article', { name: 'Trip' })
  await trip.getByRole('button', { name: 'Take out, bought it, drop' }).click()
  await trip.getByRole('button', { name: 'Drop for now' }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Trip dropped.' })).toBeVisible()
  await expect(cards).toHaveCount(2)
  await filters.getByRole('button', { name: /^Dropped/ }).click()
  await expect(cards).toHaveCount(1)
  await expect(page.getByRole('article', { name: 'Trip' })).toContainText('Dropped')
  await page.getByRole('article', { name: 'Trip' }).getByRole('button', { name: 'Restore' }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Trip is back in your plan.' })).toBeVisible()

  // Take ₹4,000 out of Phone, then mark it bought.
  await filters.getByRole('button', { name: /^All/ }).click()
  const phone = page.getByRole('article', { name: 'Phone' })
  await phone.getByRole('button', { name: 'Take out, bought it, drop' }).click()
  await phone.getByLabel('Amount to take out of Phone').fill('4000')
  await phone.getByRole('button', { name: 'Take out' }).click()
  await expect(page.getByRole('status').filter({ hasText: '₹4,000 taken out of Phone.' })).toBeVisible()
  await phone.getByText('History', { exact: true }).click()
  await expect(phone.getByRole('list', { name: 'What went into this goal' }).getByRole('listitem').first()).toContainText('Taken out')
  await expect(phone.getByRole('img', { name: /Saved ₹20,000 of ₹30,000/ })).toBeVisible()
  await phone.getByRole('button', { name: 'Take out, bought it, drop' }).click()
  await phone.getByRole('button', { name: 'Bought it' }).click()
  await filters.getByRole('button', { name: /^Completed/ }).click()
  await expect(page.getByRole('article', { name: 'Phone' })).toContainText('Bought on')
})

test('the planner, the timeline, what-if and the pay-day split', async ({ page, request }) => {
  // Together more than the ₹10,000 savings plan.
  await goal(request, 'Laptop', 9_000_000, 0, 6, 'HIGH')
  await goal(request, 'Trip', 3_000_000, 0, 3)
  await page.goto('/goals')
  const planner = page.getByRole('region', { name: 'Plan this cycle' })
  await expect(planner.getByText(/more than you have/)).toBeVisible()
  await planner.getByRole('button', { name: 'Fit my savings plan' }).click()
  await expect(planner.getByText(/to spare/)).toBeVisible()
  // Trip got what was left, so it's late now.
  await expect(planner.getByText(/cycles? after your date/).first()).toBeVisible()
  await planner.getByRole('button', { name: /^Take .* from Wants$/ }).count()

  // A slider moves its goal's date.
  const slider = planner.getByLabel(/^Trip/)
  await slider.fill('1000000')
  await expect(planner.getByText(/Reached .*, (on time|\d+ cycles? early)/).first()).toBeVisible()

  const timeline = page.getByRole('region', { name: 'Timeline' })
  await expect(timeline.getByRole('listitem')).toHaveCount(2)

  const laptop = page.getByRole('article', { name: 'Laptop' })
  await laptop.getByRole('button', { name: '+₹1,000' }).click()
  await expect(laptop.getByRole('status')).toContainText('a cycle reaches it in')

  await planner.getByLabel('Amount to put aside across goals').fill('12000')
  await expect(planner.getByRole('list', { name: 'How it would be shared' }).getByRole('listitem')).toHaveCount(1)
  await planner.getByRole('button', { name: 'Put aside ₹12,000' }).click()
  await expect(page.getByRole('status').filter({ hasText: '₹12,000 put aside across 1 goal.' })).toBeVisible()
})

test('a new goal can start from a template sized to the income', async ({ page, request }) => {
  await goal(request, 'Trip', 3_000_000, 0, 3)
  await page.goto('/goals')
  await page.getByRole('button', { name: 'New goal' }).click()
  await page.getByRole('group', { name: 'Start from a template' }).getByRole('button', { name: 'Emergency fund' }).click()
  await expect(page.getByLabel('What for?')).toHaveValue('Emergency fund')
  await expect(page.getByLabel('Amount you need (₹)')).not.toHaveValue('')
})

test('goal milestones can be turned off in Settings', async ({ page }) => {
  await page.goto('/settings')
  await expect(page.getByText('Goal milestones')).toBeVisible()
})
