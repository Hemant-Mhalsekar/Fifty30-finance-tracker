// The website used to be an installable app with offline entry (until 13 Dec 2026). This removes
// what it left in browsers that used it: the service worker and the data kept for offline use.
// Best effort and safe to run on every start; it does nothing once everything is gone.

const OLD_KEYS = ['fifty30-me', 'fifty30-categories', 'fifty30-pending', 'fifty30-install-dismissed']

export function removeOldAppData(): void {
  try {
    OLD_KEYS.forEach((key) => localStorage.removeItem(key))
  } catch {
    // Storage blocked: nothing was kept either.
  }
  navigator.serviceWorker
    ?.getRegistrations()
    .then((registrations) => registrations.forEach((r) => void r.unregister()))
    .catch(() => {})
}
