// Fifty30 is no longer an installable app on the web (13 Dec 2026): the Android app took over.
// Browsers that installed the old service worker keep checking this address for updates, so it
// now holds a worker that removes itself: it deletes the old caches, unregisters, and reloads
// open pages so they come straight from the network. Keep this file for a few months.

self.addEventListener('install', () => self.skipWaiting())

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const names = await caches.keys()
      await Promise.all(names.filter((n) => n.startsWith('fifty30-')).map((n) => caches.delete(n)))
      await self.registration.unregister()
      const pages = await self.clients.matchAll({ type: 'window' })
      pages.forEach((page) => page.navigate(page.url).catch(() => {}))
    })(),
  )
})
