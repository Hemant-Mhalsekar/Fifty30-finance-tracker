import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('a category limit is set on Categories, warns on Home and shows on Budgets, and can be removed', async ({
  page,
}) => {
  await page.goto('/categories')
  await page.getByRole('button', { name: 'Edit Dining' }).click()
  const dining = page.getByRole('listitem').filter({ has: page.getByRole('button', { name: 'Close Dining' }) })
  const limit = dining.getByLabel('Limit per pay cycle')
  await expect(limit).toHaveValue('')
  // Dining already has more than ₹1,000 this cycle in the sample data.
  await limit.fill('1000')
  await dining.getByRole('button', { name: 'Save limit' }).click()
  await expect(page.getByText('limit ₹1,000', { exact: true })).toBeVisible()

  await page.goto('/')
  const alerts = page.getByRole('list', { name: 'Budget alerts' })
  await expect(alerts).toContainText(/Dining is ₹[\d,.]+ over its ₹1,000\.00 limit\./)
  await expect(alerts.getByRole('link', { name: 'See Dining' })).toHaveAttribute('href', /categoryId=/)

  await page.goto('/budgets')
  await expect(page.getByText(/over its ₹1,000 limit/)).toBeVisible()

  await page.goto('/categories')
  await page.getByRole('button', { name: 'Edit Dining' }).click()
  await dining.getByLabel('Limit per pay cycle').fill('')
  await dining.getByRole('button', { name: 'Remove limit' }).click()
  await expect(page.getByText('limit ₹1,000', { exact: true })).toHaveCount(0)
  await page.goto('/')
  await expect(page.getByText(/over its ₹1,000\.00 limit/)).toHaveCount(0)
})

test('Other can have a limit too', async ({ page }) => {
  await page.goto('/categories')
  const other = page.getByRole('listitem').filter({ hasText: 'Built in' })
  await other.getByLabel('Limit per pay cycle').fill('500')
  await other.getByRole('button', { name: 'Save limit' }).click()
  await expect(other.getByText("₹500 a cycle. You're told at 80% and when it's used up.")).toBeVisible()
})
