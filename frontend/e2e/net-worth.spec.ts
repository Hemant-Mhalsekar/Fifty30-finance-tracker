import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('net worth: add accounts, pay from one, see its balance move, then type a new balance', async ({ page }) => {
  await page.goto('/net-worth')
  // No accounts: the form is open.
  const add = page.getByRole('article', { name: 'Add an account' })
  await add.getByLabel('Name').fill('HDFC savings')
  await add.getByLabel('Balance today (₹)').fill('50000')
  await add.getByRole('button', { name: 'Add account' }).click()
  await expect(page.getByRole('status')).toContainText('HDFC savings added.')

  await page.getByRole('button', { name: 'Add account' }).click()
  await add.getByLabel('Name').fill('Credit card')
  await add.getByLabel('Kind').selectOption('CREDIT_CARD')
  await add.getByLabel('Amount owed today (₹)').fill('10000')
  await add.getByRole('button', { name: 'Add account' }).click()

  const hero = page.getByRole('article', { name: 'Net worth' })
  await expect(hero).toContainText('₹40,000.00')

  // An expense paid from the bank account.
  await page.goto('/add')
  await page.getByLabel('Amount (INR)').fill('500')
  await page.getByLabel('Description').fill('Lunch')
  await page.getByRole('button', { name: 'Dining' }).click()
  await page.getByRole('group', { name: /Paid from/ }).getByRole('button', { name: 'HDFC savings' }).click()
  await page.getByRole('button', { name: 'Save Expense' }).click()
  await expect(page.getByRole('status')).toContainText('Saved ₹500.00')

  await page.goto('/net-worth')
  const bank = page.getByRole('listitem', { name: 'HDFC savings' })
  await expect(bank).toContainText('₹49,500.00')
  await expect(bank).toContainText('₹500 spent from it since')
  await expect(hero).toContainText('₹39,500.00')

  // Typing today's balance from the bank app starts again from there.
  await bank.getByRole('button', { name: 'Update' }).click()
  await page.getByLabel('Balance today (₹)').fill('49000')
  await page.getByRole('button', { name: 'Save' }).click()
  await expect(page.getByRole('listitem', { name: 'HDFC savings' })).toContainText('₹49,000.00')
  await expect(page.getByRole('listitem', { name: 'HDFC savings' })).not.toContainText('spent from it since')
})

test('Reports: Download PDF saves this cycle as a PDF file', async ({ page }) => {
  await page.goto('/reports')
  const download = page.waitForEvent('download')
  await page.getByRole('button', { name: 'Download PDF' }).click()
  expect((await download).suggestedFilename()).toBe('fifty30-report.pdf')
})
