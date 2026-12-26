import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

const API = 'http://localhost:8080'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('split an expense with a new friend, see your share, then settle up', async ({ page, request }) => {
  const categories = (await (await request.get(`${API}/api/categories`)).json()) as { id: string; name: string }[]
  const dining = categories.find((c) => c.name === 'Dining')!.id
  await request.post(`${API}/api/expenses`, {
    data: { amountPaise: 120_000, categoryId: dining, description: 'Team dinner', expenseDate: new Date().toISOString().slice(0, 10) },
  })

  await page.goto('/expenses')
  await page.getByRole('button', { name: 'Split Team dinner' }).click()
  const sheet = page.getByRole('dialog', { name: 'Split with friends' })
  await expect(sheet).toContainText('₹1,200')
  await sheet.getByLabel("Friend's name").fill('Asha')
  await sheet.getByRole('button', { name: 'Add', exact: true }).click()
  // Added and ticked, split equally: ₹600 each.
  await expect(sheet.getByLabel("Asha's share")).toHaveValue('600')
  await expect(sheet).toContainText('Your share: ₹600.00')
  await sheet.getByRole('button', { name: 'Save split' }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Split. Your share is ₹600.00' })).toBeVisible()
  await expect(page.locator('.tx-row', { hasText: 'Team dinner' })).toContainText('Your share of ₹1,200')
  await expect(page.locator('.tx-row', { hasText: 'Team dinner' })).toContainText('₹600')

  await page.getByRole('link', { name: 'Friends' }).first().click()
  const asha = page.getByRole('article', { name: 'Asha' })
  await expect(asha).toContainText('Owes you ₹600.00')
  await asha.getByLabel('Part Asha paid back').fill('200')
  await asha.getByRole('button', { name: 'Paid part' }).click()
  await expect(page.getByRole('status')).toContainText('₹400.00 to go')
  await asha.getByRole('button', { name: 'Settle up' }).click()
  await expect(asha).toContainText('All settled')
  await asha.getByRole('button', { name: 'History' }).click()
  await expect(asha.getByRole('list', { name: "Asha's history" }).getByRole('listitem')).toHaveCount(3)
})
