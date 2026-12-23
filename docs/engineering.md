# Fifty30: how it is built

The design decisions behind the API, the website and the Android app. Back to the [README](../README.md).

## Architecture

- **One origin for the browser.** Vercel serves the React app and forwards `/api/*` to the Spring Boot API on Render, so the refresh-token cookie can be `HttpOnly`, `SameSite=Strict` and scoped to `/api/auth`, with no CORS setup.
- **Backend in feature packages** (`auth`, `cycle`, `expense`, `recurring`, `report`, `settings`, …). Controllers only map HTTP and read the user id from the JWT; services hold the rules and the transactions; repositories are user-scoped queries. Errors leave through one handler as `{"error", "message"}`.
- **The pay cycle is the core entity.** A cycle stores its own salary, bonus, split percentages and the three allocations, so changing a salary, split or pay day never rewrites history. Missing cycles are created on demand when a request needs today's cycle, because the free server sleeps and cannot rely on a nightly job.
- **Thin reports API, logic in tested client code.** The API returns raw totals per cycle or per day from `GROUP BY` queries; grouping into weeks, months and years, prorating weekly plans and running savings totals happen in `reports.ts`, which has unit tests.
- **Schema owned by Flyway.** Every change is a new migration; Hibernate only validates. Database `CHECK` constraints repeat the key rules (allocations add up to income, amounts in range), so a bug in Java cannot store an impossible budget.
- **Background work without a scheduler service.** Reminders run inside the API every 10 minutes and decide what is due right now; a send log in the database makes each one go out once, even across restarts. Budget alerts listen for new expenses after their transaction commits and send on a background thread.
- **Testing in layers.** Unit tests for the calculations, integration tests against real PostgreSQL in Docker for SQL, locking and security rules, and Playwright tests that drive the real UI against a small mock API.

## Engineering notes

The parts I would point a reviewer to:

- **Money is never a float.** Amounts are whole paise in `BIGINT` columns and JSON integers. The UI parses typed rupees as text; fractional JSON numbers are rejected with a 400.
- **Stored cycles beat the formula.** Cycles are created lazily ("roll-forward") under a `SELECT … FOR UPDATE` lock on the user with `INSERT … ON CONFLICT DO NOTHING`, so concurrent requests cannot create overlapping cycles. Past cycles keep their salary and pay day forever.
- **Races are handled in SQL.** Refresh-token rotation is one conditional `UPDATE`; presenting a used refresh token again revokes every session of that user (reuse detection), except one retry within two minutes, so a reply lost on a weak mobile network or two tabs refreshing together do not log anyone out. The app only treats a clear refusal as "logged out"; a network error keeps the user signed in. Confirming a recurring expense locks its row and checks the due date the user was looking at, so two taps or two devices add it once.
- **Idempotent expense create.** A client can send its own UUID with each new expense; a partial unique index on `(user_id, client_id)` makes retries safe (used by the mobile app).
- **Reports come from `GROUP BY` queries**, never from loading expenses into memory. Expenses are matched to cycles by date range in one JPQL join.
- **A demo nobody can break.** "Try the demo" signs in to one shared account without a password. A request interceptor refuses every change from that account (whatever signed it in) with a 403, and visits fill it under the user lock: a year of pay-cycle history with realistic, seasonal months (a Diwali bonus, a year-end trip), three saving goals and five recurring payments the first time, and the current cycle's expenses up to today whenever it is empty. Each part is only added when missing, so it never looks empty or gets filled twice.
- **Every query is scoped to the user.** Repositories extend Spring Data's bare `Repository`, so there is no `findById` without a user id; another user's data always answers 404.
- **Privacy-minded logging and monitoring.** No request bodies, tokens, emails or SQL parameters in logs. Sentry is off unless configured, sends no personal data, strips reset tokens from URLs, and is loaded on demand in the browser.
- **Totals that stay right across pages.** The expense list returns the total for every match and per-day totals counted over all matches, so a day split across two pages still shows its real total. Search, type and date filters share one JPQL fragment with the CSV export.
- **Notifications without a push library.** FCM is called over plain HTTPS with a hand-signed service-account JWT, and every reminder first claims a row in a send log (`INSERT … ON CONFLICT DO NOTHING`), so restarts, redeploys and a sleeping free server never send the same reminder twice.
- **Instant page switches without stale data.** GET answers are kept in memory for two minutes and shared between components asking at once; any change (POST/PUT/DELETE) or a new access token clears them, so edits show at once and one person's data never shows for the next. Nothing is written to browser storage.
- **Accessibility.** 44 px touch targets and 16 px inputs (both checked by a browser test), all text at 4.5:1 contrast in both themes, colour never the only signal in charts (every chart prints its values).

## Project layout

```
backend/    Spring Boot API (feature packages: auth, cycle, expense, recurring, report, notification, …)
frontend/   React website (pages, components, charts)
mobile/     Flutter Android app (screens, API client, offline queue, notifications)
docs/       Screenshots
.github/    CI and the Android release workflow
```

## Deployment

| Where | What | Settings |
| --- | --- | --- |
| Render (free web service, Docker) | `backend/` | `DB_URL`, `DB_USER`, `DB_PASSWORD`, `JWT_SECRET`, `APP_BASE_URL`; optional `BREVO_API_KEY` + `MAIL_FROM_ADDRESS` (reset emails), `FIREBASE_SERVICE_ACCOUNT` (push notifications), `DEMO_EMAIL` ("Try the demo"), `SENTRY_DSN` |
| Vercel | `frontend/` | optional `VITE_SENTRY_DSN` |
| GitHub Releases | `mobile/` APK | push a tag `app-v<version>`; [android-release.yml](../.github/workflows/android-release.yml) builds and publishes it |
| Supabase | PostgreSQL | connect through the session pooler; Flyway runs the migrations on start |

## Limitations

Known trade-offs, mostly from keeping it a free, single-person project:

- **Savings only know what you log.** There is no bank sync. Unspent money counts as saved, so early in a cycle "saved so far" is high and falls as you spend.
- **Four split presets, no custom percentages**, and one bonus amount per cycle (it does not repeat in later cycles).
- **"Monthly" means pay cycle.** The monthly report has one column per pay cycle, named after the month most of it falls in, not calendar months.
- **India only:** rupees, Indian number formatting, and dates in India time.
- **Recurring expenses repeat weekly, monthly or yearly**; nothing in between (such as every two weeks or quarterly), and nothing is logged without a tap.
- **Notifications depend on the free server being awake** (see [Push notifications](notifications.md)).
- **Signing up with an email that is already used says so**, which reveals that the account exists.
- **Free hosting:** the Render server sleeps when idle, so the first visit after a quiet spell can take up to about three minutes while it wakes. Rate limits are kept in memory on that single server and reset when it restarts.
- **The theme choice is per device**, not saved to the account.
- **The Android app is installed from GitHub, not the Play Store.** Releases are signed with a permanent key, so a new version installs over the old one. There is no iPhone app.
