// The public legal pages (pages/Legal.tsx): where they live and who to contact.

export const CONTACT_EMAIL = 'hemantmhalsekar01@gmail.com'
export const LEGAL_UPDATED = '28 December 2026'

export const LEGAL_PAGES = [
  { path: '/privacy', label: 'Privacy' },
  { path: '/terms', label: 'Terms' },
  { path: '/delete-account', label: 'Delete your account' },
  { path: '/contact', label: 'Contact' },
] as const

export type LegalPath = (typeof LEGAL_PAGES)[number]['path']

export function isLegalPath(path: string): path is LegalPath {
  return LEGAL_PAGES.some((p) => p.path === path)
}

