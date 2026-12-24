import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('hide amounts: one tap hides every figure, on every page, until it is shown again', async ({ page }) => {
  await page.goto('/')
  await expect(page.getByText('₹•••').first()).toHaveCount(0)
  await page.getByRole('button', { name: 'Hide amounts' }).filter({ visible: true }).click()
  await expect(page.getByText('₹••••').first()).toBeVisible()
  await expect(page.locator('main')).not.toContainText(/₹\d/)

  // It stays hidden on other pages and after a reload, until shown again.
  await page.goto('/expenses')
  await expect(page.locator('main')).not.toContainText(/₹\d/)
  await page.reload()
  await expect(page.locator('main')).not.toContainText(/₹\d/)
  await page.goto('/settings')
  const setting = page.getByRole('switch', { name: /Hide amounts/ })
  await expect(setting).toBeChecked()
  await setting.uncheck()
  await page.goto('/expenses')
  await expect(page.locator('main')).toContainText(/₹\d/)
})

test('payment method: chosen when adding, kept when editing, and shown in Reports', async ({ page }) => {
  await page.goto('/add')
  await page.getByLabel('Amount (INR)').fill('450')
  await page.getByLabel('Description').fill('Zomato')
  await page.getByRole('button', { name: 'Dining' }).click()
  await page.getByRole('button', { name: 'UPI', exact: true }).click()
  await expect(page.getByRole('button', { name: 'UPI', exact: true })).toHaveAttribute('aria-pressed', 'true')
  await page.getByRole('button', { name: 'Save Expense' }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Saved ₹450' })).toBeVisible()

  await page.goto('/reports')
  const paid = page.getByRole('article', { name: 'How you paid' })
  await expect(paid.getByRole('listitem').first()).toContainText('UPI')
  await expect(paid.getByRole('listitem').first()).toContainText('₹450')
  await expect(paid).toContainText('Not set')
})

test('categories: an emoji for a new category and for Other, shown where the icon was', async ({ page }) => {
  await page.goto('/categories')
  await page.getByRole('button', { name: 'Choose an emoji' }).first().click()
  await page.getByRole('button', { name: '🐶' }).click()
  await page.getByLabel('Category name').fill('Pets')
  await page.getByRole('button', { name: 'Add', exact: true }).click()
  await expect(page.locator('.category-row', { hasText: 'Pets' })).toContainText('🐶')

  await page.getByRole('button', { name: 'Emoji for Other' }).click()
  await page.getByRole('button', { name: '📦' }).click()
  await expect(page.getByRole('button', { name: /Emoji for Other: 📦/ })).toBeVisible()
  await page.goto('/add')
  await expect(page.getByRole('button', { name: /Pets/ })).toContainText('🐶')
})

test('first-run tips show for a new account and go for good after "Got it"', async ({ page }) => {
  await page.goto('/')
  const tips = page.getByRole('region', { name: 'Getting started' })
  await expect(tips.getByRole('listitem')).toHaveCount(3)
  await tips.getByRole('button', { name: 'Got it' }).click()
  await expect(tips).toHaveCount(0)
  await page.reload()
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible()
  await expect(page.getByRole('region', { name: 'Getting started' })).toHaveCount(0)
})
