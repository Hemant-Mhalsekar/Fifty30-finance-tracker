import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('Try the demo signs in to a read-only sample account', async ({ page }) => {
  // Start on the login form.
  await page.route('**/api/auth/refresh', (route) => route.fulfill({ status: 401, body: '{}' }))
  await page.goto('/')
  await page.getByRole('button', { name: 'Try the demo' }).click()

  await expect(page.getByText('Demo account.')).toBeVisible()
  await expect(page.getByRole('heading', { name: /Asha/ })).toBeVisible()

  // Saving is refused with a clear message, and nothing changes.
  // In-app navigation: a reload would forget the session, as the refresh is refused above.
  await page.locator('a[href="/add"]:visible').first().click()
  await page.getByLabel('Amount (INR)').fill('120')
  await page.getByLabel('Description').fill('Chai')
  await page.getByRole('button', { name: 'Dining', exact: true }).click()
  await page.getByRole('button', { name: 'Save Expense' }).click()
  await expect(page.getByRole('alert')).toContainText('The demo is read-only')

  await page.getByRole('button', { name: 'Leave the demo' }).click()
  await expect(page.getByRole('heading', { name: 'Log in' })).toBeVisible()
})
