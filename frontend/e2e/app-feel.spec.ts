import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('a new page opens at the top, with its entry animation', async ({ page }) => {
  await page.goto('/')
  await expect(page.getByText('Safe to spend today')).toBeVisible()
  await page.evaluate(() => window.scrollTo(0, 600))
  expect(await page.evaluate(() => window.scrollY)).toBeGreaterThan(0)

  await page.getByRole('navigation', { name: 'Main' }).getByRole('link', { name: 'Expenses' }).click()
  await expect(page.getByRole('heading', { name: 'Your Expenses' })).toBeVisible()
  expect(await page.evaluate(() => window.scrollY)).toBe(0)
  await expect(page.locator('.page-enter')).toHaveCount(1)
})
