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
