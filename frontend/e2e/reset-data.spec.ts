import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('reset needs the password, deletes everything and starts setup again', async ({ page }) => {
  await page.goto('/settings')
  const card = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Reset data' }) })
  await card.getByRole('button', { name: 'Reset data…' }).click()

  await card.getByRole('button', { name: 'Reset everything' }).click()
  await expect(card.getByRole('alert')).toHaveText('Enter your password')

  await card.getByLabel('Your password').fill('not-my-password')
  await card.getByRole('button', { name: 'Reset everything' }).click()
  await expect(card.getByRole('alert')).toHaveText('Password is incorrect')

  await card.getByLabel('Your password').fill('password123')
  await card.getByRole('button', { name: 'Reset everything' }).click()

  // Still signed in, back at setup.
  await expect(page).toHaveURL(/\/onboarding$/)
  await page.getByLabel('Monthly take-home salary').fill('50,000')
  await page.getByLabel(/Pay day/).selectOption('25')
  await page.getByRole('button', { name: 'Start tracking' }).click()

  // The old expenses are gone.
  await expect(page.getByText('No expenses logged yet.')).toBeVisible()
})

test('"Keep my data" closes the form without asking the server', async ({ page }) => {
  await page.goto('/settings')
  const card = page.getByRole('article').filter({ has: page.getByRole('heading', { name: 'Reset data' }) })
  await card.getByRole('button', { name: 'Reset data…' }).click()
  await card.getByLabel('Your password').fill('password123')
  await card.getByRole('button', { name: 'Keep my data' }).click()
  await expect(card.getByLabel('Your password')).toBeHidden()
  await expect(page.getByRole('heading', { name: 'Settings' })).toBeVisible()
  await page.goto('/expenses')
  await expect(page.getByText('Gift for Asha')).toBeVisible()
})
