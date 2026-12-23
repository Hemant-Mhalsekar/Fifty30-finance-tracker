import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('Smart add reads a line into expenses to check, and saves them together', async ({ page, request }) => {
  await page.goto('/add')
  await page.getByRole('textbox', { name: 'Text to read' }).fill('chai 40, stamps 120')
  await page.getByRole('button', { name: 'Read' }).click()

  const found = page.getByRole('list', { name: 'Expenses found' })
  await expect(found.getByRole('listitem')).toHaveCount(2)
  await expect(page.getByLabel('Description 1')).toHaveValue('Chai')
  await expect(page.getByLabel('Category 1')).toHaveValue(/.+/)
  // Unknown: the user picks the category before saving.
  await expect(page.getByLabel('Category 2')).toHaveValue('')
  await page.getByRole('button', { name: 'Save all 2 (₹160.00)' }).click()
  await expect(page.getByRole('alert').filter({ hasText: 'Choose a category' })).toBeVisible()

  // The first one is saved already; only the one that needs a category is left.
  await expect(page.getByText('Saved.')).toBeVisible()
  await page.getByLabel('Category 2').selectOption({ label: 'Shopping' })
  await page.getByLabel('Amount 2').fill('125')
  await page.getByRole('button', { name: 'Save it (₹125.00)' }).click()
  await expect(page.getByText('Saved 2 expenses.')).toBeVisible()
  await expect(page.getByRole('textbox', { name: 'Text to read' })).toHaveValue('')

  const list = await (await request.get('http://localhost:8080/api/expenses?page=0&size=50')).json()
  const stamps = list.items.find((e: { description: string }) => e.description === 'Stamps')
  expect(stamps.amountPaise).toBe(12500)
})

test('Smart add explains when there is nothing to add', async ({ page }) => {
  await page.goto('/add')
  await page.getByRole('textbox', { name: 'Text to read' }).fill('Rs.50,000 credited to A/c XX1234')
  await page.getByRole('button', { name: 'Read' }).click()
  await expect(page.getByRole('status').filter({ hasText: "Money coming in isn't an expense" })).toBeVisible()
})

// A stand-in for the browser's speech recognition that "hears" the given guesses (most likely first).
async function fakeSpeech(page: import('@playwright/test').Page, guesses: string[]) {
  await page.addInitScript((heard) => {
    class FakeRecognition {
      onresult: ((e: unknown) => void) | null = null
      onerror: ((e: unknown) => void) | null = null
      onend: (() => void) | null = null
      lang = ''
      interimResults = false
      continuous = false
      maxAlternatives = 1
      // Like Chrome: hears the guesses once, then stays on (silent) until it's stopped.
      start() {
        const w = window as unknown as { __heardOnce?: boolean }
        if (w.__heardOnce) return
        w.__heardOnce = true
        setTimeout(() => {
          const result = Object.assign(
            heard.slice(0, this.maxAlternatives).map((transcript) => ({ transcript })),
            { isFinal: true },
          )
          this.onresult?.({ resultIndex: 0, results: { length: 1, 0: result } })
        }, 50)
      }
      stop() {
        setTimeout(() => this.onend?.(), 10)
      }
    }
    ;(window as unknown as { SpeechRecognition: unknown }).SpeechRecognition = FakeRecognition
  }, guesses)
}

test('Speaking picks the guess that kept "for" over "254 groceries"', async ({ page }) => {
  await fakeSpeech(page, ['groceries 254 apples', 'groceries 250 for apples'])
  await page.goto('/add')
  await page.getByRole('button', { name: 'Speak' }).click()
  await expect(page.getByRole('textbox', { name: 'Text to read' })).toHaveValue('groceries 250 for apples')
  await expect(page.getByLabel('Amount 1')).toHaveValue('250', { timeout: 10_000 })
})

test('A spoken amount that may hide a "for" offers both amounts to choose from', async ({ page }) => {
  await fakeSpeech(page, ['groceries 254 apples'])
  await page.goto('/add')
  await page.getByRole('button', { name: 'Speak' }).click()
  await expect(page.getByLabel('Amount 1')).toHaveValue('254', { timeout: 10_000 })
  const choice = page.getByRole('group', { name: 'Which amount did you say for expense 1?' })
  await expect(choice.getByRole('button', { name: '₹254.00' })).toHaveAttribute('aria-pressed', 'true')
  await choice.getByRole('button', { name: '₹250.00' }).click()
  await expect(page.getByLabel('Amount 1')).toHaveValue('250', { timeout: 10_000 })
  await expect(choice.getByRole('button', { name: '₹250.00' })).toHaveAttribute('aria-pressed', 'true')
})

test('Typed text is taken as written', async ({ page }) => {
  await page.goto('/add')
  await page.getByRole('textbox', { name: 'Text to read' }).fill('groceries 254 apples')
  await page.getByRole('button', { name: 'Read' }).click()
  await expect(page.getByLabel('Amount 1')).toHaveValue('254')
  await expect(page.getByRole('group', { name: /Which amount/ })).toHaveCount(0)
})

test('A photo of a bill becomes a draft to check', async ({ page }) => {
  await page.goto('/add')
  // A 1x1 PNG is enough: the browser shrinks it, the server's AI "reads" it.
  const png = Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
    'base64',
  )
  await page.getByLabel('Photo of a bill or payment').setInputFiles({ name: 'bill.png', mimeType: 'image/png', buffer: png })
  await expect(page.getByLabel('Description 1')).toHaveValue('Toit Brewpub')
  await expect(page.getByLabel('Amount 1')).toHaveValue('1240.50')
  await expect(page.getByText('Read with AI: check it before saving.')).toBeVisible()
})

test('Listening goes on through a pause and stops on Stop', async ({ page }) => {
  await fakeSpeech(page, ['chai 40'])
  await page.goto('/add')
  await page.getByRole('button', { name: 'Speak' }).click()
  const stop = page.getByRole('button', { name: 'Stop' })
  await expect(stop).toBeVisible()
  await expect(page.getByRole('textbox', { name: 'Text to read' })).toHaveValue('chai 40')
  // Still listening after the words: a pause doesn't end it.
  await page.waitForTimeout(1000)
  await expect(stop).toBeVisible()
  await stop.click()
  await expect(page.getByLabel('Amount 1')).toHaveValue('40')
})
