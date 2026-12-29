import { lazy, type ComponentType } from 'react'

// Pages other than Home, Expenses and Add load when first opened, so the first screen downloads
// less. Once the app is up they are fetched quietly in the background (preloadPages), so opening
// one later is instant and still works if the connection drops.

const RELOADED = 'fifty30.reloaded-for-new-version'
const loaders: (() => Promise<unknown>)[] = []

export function lazyPage<P extends object>(load: () => Promise<{ default: ComponentType<P> }>) {
  loaders.push(load)
  return lazy(() =>
    load().then(
      (page) => {
        safeSession(() => sessionStorage.removeItem(RELOADED))
        return page
      },
      (error: unknown) => {
        // A new version was deployed and this tab asks for a file that no longer exists: reload
        // once to get the new version, rather than showing an error.
        if (safeSession(() => sessionStorage.getItem(RELOADED)) === null) {
          safeSession(() => sessionStorage.setItem(RELOADED, '1'))
          window.location.reload()
          return new Promise<{ default: ComponentType<P> }>(() => {})
        }
        throw error
      },
    ),
  )
}

/** Fetches every lazy page while the browser is idle, after the first screen is shown. */
export function preloadPages(): void {
  const run = () => loaders.forEach((load) => void load().catch(() => {}))
  if ('requestIdleCallback' in window) window.requestIdleCallback(run, { timeout: 4000 })
  else setTimeout(run, 2000)
}

function safeSession<T>(action: () => T): T | null {
  try {
    return action()
  } catch {
    return null
  }
}
