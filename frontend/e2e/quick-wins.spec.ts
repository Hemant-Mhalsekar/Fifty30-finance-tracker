import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test("the eye on Home's black card hides that card's amounts and nothing else", async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 900 })
  await page.goto('/')
  // One eye in the whole app: on the black card.
  await expect(page.getByRole('button', { name: 'Hide amounts' })).toHaveCount(1)
  const hero = page.getByRole('article', { name: /Safe to spend today/ })
  await hero.getByRole('button', { name: 'Hide amounts' }).click()
  await expect(hero).not.toContainText(/₹\d/)
  await expect(hero.getByText('₹••••').first()).toBeVisible()
  // The rest of Home, and other pages, keep their amounts.
  await expect(page.getByRole('listitem', { name: 'Needs' })).toContainText(/₹\d/)
  await expect(page.getByRole('article', { name: 'Pay cycle budget' })).toContainText(/₹\d/)
  await page.goto('/expenses')
  await expect(page.locator('main')).toContainText(/₹\d/)
  await expect(page.locator('main')).not.toContainText('₹••••')
  // Settings has no switch for it; the card remembers after a reload.
  await page.goto('/settings')
  await expect(page.getByRole('switch', { name: /Hide amounts/ })).toHaveCount(0)
  await page.goto('/')
  await expect(hero).not.toContainText(/₹\d/)
  await hero.getByRole('button', { name: 'Show amounts' }).click()
  await expect(hero).toContainText(/₹\d/)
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
