import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

const API = 'http://localhost:8080'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('Ask Fifty30 answers a question and shows exactly the expenses it counted', async ({ page, request }) => {
  const categories = (await (await request.get(`${API}/api/categories`)).json()) as { id: string; name: string }[]
  const dining = categories.find((c) => c.name === 'Dining')!
  for (const amountPaise of [45_000, 30_000]) {
    await request.post(`${API}/api/expenses`, { data: { amountPaise, categoryId: dining.id, description: 'Swiggy' } })
  }

  await page.goto('/expenses')
  const ask = page.getByRole('region', { name: 'Ask Fifty30' })
  await ask.getByRole('textbox', { name: 'Your question' }).fill('How much did I spend on swiggy this month?')
  await ask.getByRole('button', { name: 'Ask', exact: true }).click()
  await expect(ask.getByRole('status')).toContainText('You spent ₹750 on "swiggy", across 2 expenses.')

  await ask.getByRole('button', { name: 'Show these expenses' }).click()
  await expect(page.getByRole('searchbox', { name: 'Search expenses' })).toHaveValue('swiggy')
  await expect(page.getByText('spent across 2 expenses')).toBeVisible()

  await ask.getByRole('button', { name: 'Clear' }).click()
  await expect(ask.getByRole('textbox', { name: 'Your question' })).toHaveValue('')
  await expect(ask.getByRole('status')).toHaveCount(0)
})

test('Ask Fifty30 says so when a question is not about spending', async ({ page }) => {
  await page.goto('/expenses')
  const ask = page.getByRole('region', { name: 'Ask Fifty30' })
  await ask.getByRole('textbox', { name: 'Your question' }).fill('What is the weather like?')
  await ask.getByRole('button', { name: 'Ask', exact: true }).click()
  await expect(ask.getByRole('status')).toContainText("Couldn't turn that into a search")
  await expect(ask.getByRole('button', { name: 'Show these expenses' })).toHaveCount(0)
})
