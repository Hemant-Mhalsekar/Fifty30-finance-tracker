# Fifty30 Frontend

React + TypeScript app built with Vite.

## Run locally

Requires Node.js. Start the backend on port 8080 first (the dev server proxies `/api` to it).

```sh
cd frontend
npm install
npm run dev
```

Then open the URL printed in the terminal (usually http://localhost:5173).

Other commands:

```sh
npm run build   # type-check and build to dist/
npm run lint    # run Oxlint
```

## Deployment

`vercel.json` sends `/api/*` to the backend on Render, so the browser sees one origin and the refresh cookie works. Every other path goes to `index.html` so deep links such as `/expenses` survive a reload.

## Error monitoring

Set `VITE_SENTRY_DSN` in Vercel (Project settings > Environment variables) and redeploy. Only production builds with a DSN load the Sentry SDK, on demand; without it nothing is added to the app. No personal data, cookies, headers, bodies or query strings are sent, and reset tokens are removed from URLs (`src/monitoring.ts`). A crash shows a "Something went wrong" screen with a Reload button instead of a blank page.

## Tests

```sh
npm test            # unit tests (Vitest): money, dates, charts, reports, display rules
npm run test:e2e    # browser tests (Playwright) against a mock API
```

The browser tests start two servers themselves: `e2e/mock-api.mjs` (an in-memory stand-in for the backend) on port 8080 and the Vite dev server on port 5173. Stop a locally running backend first, since both use port 8080. The first run needs a browser: `npx playwright install chromium`.

The mock API follows the real API's shapes and the rules the screens depend on, but it is not the backend. Backend rules are tested in `backend/` with a real PostgreSQL database.

## No longer an installable app

Until 13 Dec 2026 the site was a PWA (install, offline entry, web push). That moved to the Android app. `public/sw.js` is now a worker that removes itself: browsers that installed the old one fetch it on their next update check, and it deletes the old caches, unregisters and reloads the page. `src/legacyCleanup.ts` also unregisters any worker and clears the old offline data on start. Keep both for a few months.
