import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

function ist(offsetDays = 0): string {
  const d = new Date(Date.now() + 5.5 * 3600_000 - offsetDays * 86_400_000)
  return `${String(d.getUTCDate()).padStart(2, '0')}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${d.getUTCFullYear()}`
}

test('a bank statement CSV: columns guessed, categories guessed, money in skipped, imported once', async ({ page }) => {
  const csv = [
    'Date,Narration,Ref,Withdrawal Amt.,Deposit Amt.,Closing Balance',
    `${ist(1)},UPI-ZOMATO-ORDER,1,450.00,,9550.00`,
    `${ist(1)},SALARY,2,,50000.00,59550.00`,
    `${ist(0)},Corner shop,3,"1,200.00",,58350.00`,
  ].join('\n')

  await page.goto('/expenses')
  await page.getByRole('link', { name: 'Import CSV' }).click()
  await expect(page.getByRole('heading', { name: 'Import a statement' })).toBeVisible()
  await page.getByLabel('Statement CSV file').setInputFiles({ name: 'hdfc.csv', mimeType: 'text/csv', buffer: Buffer.from(csv) })

  const columns = page.getByRole('article', { name: '2. Check the columns' })
  await expect(columns).toContainText('2 payments found, 1 money in skipped')
  await expect(columns.getByLabel('Money out (debit)')).toHaveValue('3')
  await columns.getByRole('button', { name: 'Check the rows' }).click()

  const rows = page.getByRole('list', { name: 'Rows to import' })
  await expect(rows.getByRole('listitem')).toHaveCount(2)
  await expect(page.getByLabel('Category for UPI-ZOMATO-ORDER')).toHaveValue(/.+/)
  // No guess for the corner shop: it has to be picked before importing.
  await expect(page.getByText('1 ticked row needs a category first.')).toBeVisible()
  await expect(page.getByRole('button', { name: 'Import 2 expenses' })).toBeDisabled()
  await page.getByLabel('Category for Corner shop').selectOption({ label: 'Groceries' })
  await page.getByRole('button', { name: 'Import 2 expenses' }).click()
  await expect(page.getByRole('status')).toContainText('Imported 2 expenses.')

  // The same file again: both rows start unticked as already logged.
  await page.getByLabel('Statement CSV file').setInputFiles({ name: 'hdfc.csv', mimeType: 'text/csv', buffer: Buffer.from(csv) })
  await page.getByRole('button', { name: 'Check the rows' }).click()
  await expect(rows.getByText('already logged')).toHaveCount(2)
  await expect(page.getByRole('button', { name: 'Import 0 expenses' })).toBeDisabled()

  await page.goto('/expenses')
  await expect(page.locator('.tx-row', { hasText: 'Corner shop' })).toContainText('₹1,200')
})
