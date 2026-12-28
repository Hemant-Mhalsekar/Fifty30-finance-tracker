import { expect, test } from '@playwright/test'
import { resetApi } from './helpers'

test('privacy, terms, delete-account and contact open without signing in, linked from the login page', async ({
  page,
  request,
}) => {
  await resetApi(request)
  await page.goto('/more')
  await page.getByRole('button', { name: 'Log out' }).click()
  const links = page.getByRole('navigation', { name: 'Legal and privacy' })
  await links.getByRole('link', { name: 'Privacy' }).click()
  await expect(page.getByRole('heading', { name: 'Privacy policy', level: 1 })).toBeVisible()
  await expect(page.getByRole('link', { name: 'hemantmhalsekar01@gmail.com' }).first()).toHaveAttribute(
    'href',
    'mailto:hemantmhalsekar01@gmail.com',
  )
  for (const [link, heading] of [
    ['Terms', 'Terms of use'],
    ['Delete your account', 'Delete your account'],
    ['Contact', 'Contact'],
  ]) {
    await page.getByRole('navigation', { name: 'Legal and privacy' }).getByRole('link', { name: link }).click()
    await expect(page.getByRole('heading', { name: heading, level: 1 })).toBeVisible()
  }
})

test('signed in, Settings links to the same pages', async ({ page, request }) => {
  await resetApi(request)
  await page.goto('/settings')
  await page.getByRole('navigation', { name: 'Legal and privacy' }).getByRole('link', { name: 'Terms' }).click()
  await expect(page.getByRole('heading', { name: 'Terms of use', level: 1 })).toBeVisible()
})
