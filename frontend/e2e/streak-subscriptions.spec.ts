import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

const API = 'http://localhost:8080'

test.beforeEach(async ({ request }) => {
  await resetApi(request)
})

test('Home shows the no-spend streak with this week as seven days, and a want today resets it', async ({ page }) => {
  await page.goto('/')
  const card = page.getByRole('article').filter({ has: page.getByRole('heading', { name: /no-spend/i }) })
  await expect(card).toBeVisible()
  await expect(card.getByRole('list', { name: /This week: \d+ no-spend/ }).getByRole('listitem')).toHaveCount(7)

  await page.goto('/add')
  await page.getByLabel('Amount (INR)').fill('120')
  await page.getByRole('button', { name: 'Dining', exact: true }).click()
  await page.getByLabel('Description').fill('Ice cream')
  await page.getByRole('button', { name: 'Save Expense' }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Saved' })).toBeVisible()
  await page.goto('/')
  await expect(page.getByText('You spent on wants today. A new streak starts tomorrow.')).toBeVisible()
})

test('Subscriptions: empty at first, then every recurring want with its yearly cost, costliest first', async ({
  page,
  request,
}) => {
  await page.goto('/subscriptions')
  await expect(page.getByRole('heading', { name: 'No subscriptions yet' })).toBeVisible()
  await expect(page.getByRole('link', { name: 'Add a recurring expense' })).toHaveAttribute('href', '/recurring')

  const categories = (await (await request.get(`${API}/api/categories`)).json()) as { id: string; name: string }[]
  const id = (name: string) => categories.find((c) => c.name === name)!.id
  const add = (description: string, category: string, amountPaise: number, frequency: string) =>
    request.post(`${API}/api/recurring-expenses`, {
      data: {
        description,
        categoryId: id(category),
        amountPaise,
        frequency,
        dayOfMonth: frequency === 'WEEKLY' ? null : 5,
        dayOfWeek: frequency === 'WEEKLY' ? 6 : null,
        monthOfYear: frequency === 'YEARLY' ? 3 : null,
      },
    })
  await add('Netflix', 'Dining', 64_900, 'MONTHLY')
  await add('Prime', 'Shopping', 149_900, 'YEARLY')
  await add('House rent', 'Rent', 2_200_000, 'MONTHLY')

  await page.reload()
  await expect(page.getByText('₹9,287', { exact: true })).toBeVisible()
  // One row each (the column titles are hidden from screen readers).
  const rows = page.getByRole('list', { name: 'Subscriptions' }).getByRole('listitem')
  await expect(rows).toHaveCount(2)
  await expect(rows.first()).toContainText('Netflix')
  await expect(rows.first()).toContainText('₹7,788')
  await expect(page.locator('main')).not.toContainText('House rent')
  await expect(page.getByText(/Stopping Netflix keeps/)).toBeVisible()

  // Filters, search and sort.
  await page.getByRole('button', { name: /^Yearly/ }).click()
  await expect(rows).toHaveCount(1)
  await expect(rows.first()).toContainText('Prime')
  await page.getByRole('button', { name: /^All/ }).click()
  await page.getByLabel('Search subscriptions').fill('net')
  await expect(rows).toHaveCount(1)
  await page.getByLabel('Search subscriptions').fill('')
  await page.getByLabel('Sort').selectOption('NAME')
  await expect(rows.first()).toContainText('Netflix')
  await expect(rows.nth(1)).toContainText('Prime')
})
