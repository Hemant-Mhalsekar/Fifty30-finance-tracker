import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

const ANDROID = 'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36'

test.describe('on an Android phone', () => {
  test.use({ userAgent: ANDROID })

  test('the website offers the app, straight to the APK, and "Not now" hides it', async ({ page, request }) => {
    await resetApi(request)
    await page.goto('/')
    const banner = page.getByRole('complementary', { name: 'Android app' })
    await expect(banner).toContainText('Get the Fifty30 app')
    await expect(banner.getByRole('link', { name: 'Download' })).toHaveAttribute(
      'href',
      'https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/releases/latest/download/fifty30.apk',
    )
    await banner.getByRole('button', { name: 'Not now' }).click()
    await expect(banner).toBeHidden()
    await page.reload()
    await expect(page.getByRole('heading', { name: /Good (morning|afternoon|evening)/ })).toBeVisible()
    await expect(page.getByRole('complementary', { name: 'Android app' })).toHaveCount(0)
  })
})

test('not on other devices', async ({ page, request }) => {
  await resetApi(request)
  await page.goto('/')
  await expect(page.getByRole('heading', { name: /Good (morning|afternoon|evening)/ })).toBeVisible()
  await expect(page.getByRole('complementary', { name: 'Android app' })).toHaveCount(0)
})
