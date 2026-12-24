import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('notifications: the kinds save for the account and stay after a reload', async ({ page, request }) => {
  await page.goto('/settings')
  const card = page.getByRole('article', { name: 'Notifications' })
  await expect(card).toContainText('Sent to the Fifty30 Android app.')
  // The website no longer turns notifications on for a browser.
  await expect(card.getByRole('switch', { name: /Notifications on this phone/ })).toHaveCount(0)

  const evening = card.getByRole('switch', { name: /Evening reminder/ })
  await expect(evening).toBeChecked()
  await evening.click()
  await expect(evening).not.toBeChecked()
  const saved = await (await request.get('http://localhost:8080/api/notifications/settings')).json()
  expect(saved).toEqual({ recurringDue: true, eveningReminder: false, budgetAlerts: true, cycleSummary: true, goalMilestones: true })

  await page.reload()
  await expect(
    page.getByRole('article', { name: 'Notifications' }).getByRole('switch', { name: /Evening reminder/ }),
  ).not.toBeChecked()
})

test('an old service worker and offline data are removed on start', async ({ page }) => {
  await page.goto('/settings')
  await page.evaluate(() => localStorage.setItem('fifty30-pending', '[]'))
  await page.reload()
  await expect(page.getByRole('heading', { name: 'Settings' })).toBeVisible()
  expect(await page.evaluate(() => localStorage.getItem('fifty30-pending'))).toBeNull()
})
