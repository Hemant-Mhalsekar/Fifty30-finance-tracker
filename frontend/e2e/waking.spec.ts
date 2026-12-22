import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('a slow start shows the time, a preview and the demo hint, then carries on by itself', async ({ page }) => {
  // The server "sleeps" until the test wakes it.
  let wake = () => {}
  const awake = new Promise<void>((resolve) => (wake = resolve))
  await page.route('**/api/ping', async (route) => {
    await awake
    // A ping the page gave up on (after 10 s) can no longer be answered; that is fine.
    await route.fulfill({ status: 200, contentType: 'text/plain', body: 'ok' }).catch(() => {})
  })

  await page.goto('/')
  await expect(page.getByText('Waking up the server…')).toBeVisible()
  // Only a real wait gets the preview, so a warm start never flashes it.
  await expect(page.getByRole('heading', { name: 'While you wait' })).toBeVisible({ timeout: 8_000 })
  await expect(page.getByRole('progressbar', { name: 'Server start-up, estimated' })).toBeVisible()
  await expect(page.getByRole('img', { name: /Dashboard/ })).toBeVisible()
  await expect(page.getByText('Try the demo', { exact: false })).toBeVisible()

  wake()
  await expect(page.getByRole('heading', { name: 'While you wait' })).toBeHidden({ timeout: 10_000 })
})
