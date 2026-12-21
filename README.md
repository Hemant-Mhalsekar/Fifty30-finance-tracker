# Fifty30

[![CI](https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/actions/workflows/ci.yml/badge.svg)](https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/actions/workflows/ci.yml)

**Live:** https://fifty30-finance-tracker.vercel.app
**API docs:** https://fifty30-finance-tracker.vercel.app/api/docs (Swagger UI; log in through the page to try the endpoints)

A personal finance tracker for salaried people in India, named after the 50/30/20 budgeting rule. You enter your take-home salary and pay day; every pay cycle is split into **needs (50%)**, **wants (30%)** and **savings (20%)** (or one of three other presets), and each expense you log is measured against that plan. It runs in any browser, and as an **Android app** (Flutter) on the same API.

Built as a portfolio project: a Java 25 / Spring Boot 4 API, a React + TypeScript website, a Flutter Android app, and PostgreSQL on Supabase.

**Android app:** download the latest `fifty30-v….apk` from [Releases](https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/releases) on your phone and open it to install. See [The Android app](#the-android-app).

![Dashboard on a laptop](docs/screenshots/dashboard.png)

| Phone dashboard | Adding an expense | This cycle report |
| --- | --- | --- |
| <img src="docs/screenshots/phone-dashboard.png" alt="Dashboard on a phone, leading with what you can spend today" width="260"> | <img src="docs/screenshots/phone-add.png" alt="Add expense on a phone with Log again chips" width="260"> | <img src="docs/screenshots/phone-reports.png" alt="This cycle report on a phone" width="260"> |

| Weekly, monthly and yearly payments | Push notifications | Year in review |
| --- | --- | --- |
| <img src="docs/screenshots/phone-recurring.png" alt="Recurring expenses on a phone: a weekly payment due today with Add and Skip, and monthly and yearly ones" width="260"> | <img src="docs/screenshots/phone-notifications.png" alt="Notification settings on a phone: on for this phone, a test button and a switch per kind" width="260"> | <img src="docs/screenshots/phone-year-review.png" alt="Year in review on a phone: income, spending, savings rate, highlights and top categories" width="260"> |

| Expenses | Budget details |
| --- | --- |
| ![Expenses with search and filters](docs/screenshots/expenses.png) | ![Budget details](docs/screenshots/budgets.png) |

| Reports: this cycle so far | Settings: split presets, bonus, opening balance |
| --- | --- |
| ![This cycle report with a comparison to the same day last cycle and spending by category](docs/screenshots/reports-cycle.png) | ![Settings with the split picker](docs/screenshots/settings.png) |

<details>
<summary>Trends: weekly report</summary>

![Weekly report](docs/screenshots/reports-weekly.png)

</details>

<details>
<summary>Dark mode</summary>

![Dashboard in dark mode](docs/screenshots/dashboard-dark.png)

</details>

_Screenshots use sample data._

## Features

- **Pay cycles, not calendar months.** A cycle runs from one pay day to the day before the next (the 29th–31st fall back to the last day of shorter months). Changing your pay day waits one full cycle, so no cycle is cut short without warning.
- **A split plan per cycle.** 50/30/20 by default, or one of three presets (High rent 60/20/20, Saver 50/20/30, Low cost 40/30/30). "Left to spend" on needs and wants, a daily allowance, overspending and deficit warnings, and budget alerts when needs or wants reach 80% and 100% of the plan (on the dashboard, and right after the expense that crossed the line).
- **Bonus and opening balance.** Add a bonus to the current cycle and it is split like salary. Savings you already had can be added once, and count toward total savings.
- **Fast expense entry on a phone.** Big amount field, category chips (with icons) ordered by recent use, Today/Yesterday buttons, a note of which bucket the expense counts toward, and "Log again" chips for things you buy often (one tap logs it for today, with Undo).
- **Expense list.** Search by description, filter by type, dates and category, daily totals that stay right across pages, and the time each expense was logged.
- **Budget details.** Each bucket for any cycle, broken down by category, with a warning when the previous cycle went over.
- **Push notifications** in the Android app (Firebase Cloud Messaging). A recurring payment on the morning it is due, an evening nudge only on days nothing was logged, an alert when needs or wants cross 80% or 100% of the plan, the new cycle on pay day and a Sunday summary of the week. Each kind can be switched off in Settings. [How it works](#push-notifications).

- **Recurring expenses.** Weekly (a maid on Saturdays), monthly (rent, SIPs, EMIs) or yearly (insurance, a domain) come due on their day; one tap adds them (with the amount actually paid) or skips that one.
- **"Did your salary change?"** asked once at the start of each new cycle.
- **Charts.** Spent vs plan, spending by category, spending over the cycle against an even pace, and past cycles (on the Budgets page).
- **Reports in three tabs.** This cycle: a statement of income, needs, wants, saved so far and the daily limit, each compared with the same day of the last cycle, plus "where it went" by category (tap one to see its expenses). Trends: weekly (against a plan prorated per day), per pay cycle, by category across cycles, and yearly, each with a table view. Savings: saved per finished cycle and in total. Year in review: income, spending, savings rate, best and toughest cycle and the top categories of any calendar year. Short highlights sum it up in plain sentences ("You saved 24% of your income in Oct 2026, your best in the last 4 cycles"), and the savings rate is shown next to every saved amount.
- **Built for the phone.** Pages you just visited open instantly, pull down to refresh, filters and editing open in bottom sheets, and the dashboard leads with what you can spend today (charts sit under "More details").
- **Documented API.** Swagger UI lists every endpoint with its real status codes and the exact error messages it can return; a test fails if an endpoint is added without them.
- **CSV export.** Download the filtered expense list for a spreadsheet; cells that would run as formulas are neutralised.
- **Feels good on a phone.** Pages fade in and open at the top, buttons and tabs press in and never select text, and a dark-mode start never flashes white.
- **Light/dark/system theme**, and keyboard and screen-reader support for every chart (each also has a table view or a text legend).
- **Personal greeting.** Your name is asked when you sign up and used in the greeting; Settings can hide it (it stays saved) or change it.
- **Accounts.** Name, email and password, password reset by email, short-lived access tokens with rotating refresh tokens, a data reset that starts over on the same account (password required), and account deletion (password required, data removed after a 7-day grace period that a login cancels).

## The Android app

A Flutter app in [`mobile/`](mobile/README.md) for logging expenses where they happen. It uses the same API and the same accounts as the website.

<p>
<img src="docs/screenshots/app-home.png" alt="Android app Home: what you can spend today, needs, wants and savings against the plan, and recent expenses" width="180">
<img src="docs/screenshots/app-expenses.png" alt="Android app Expenses: search, a cycle filter, type chips, and expenses grouped by day with each day's total" width="180">
<img src="docs/screenshots/app-reports.png" alt="Android app Reports, This cycle: income, needs, wants, saved so far, invested and the daily limit" width="180">
<img src="docs/screenshots/app-weeks.png" alt="Android app Reports, Trends by week: this week so far, the weekly average and a column chart against the weekly plan" width="180">
<img src="docs/screenshots/app-budgets.png" alt="Android app Budgets: each bucket against its plan and where it went by category" width="180">
</p>

_App screenshots are from a demo account with sample data._

- **Home:** what you can spend today with the pace (On track, Ahead of pace, Over plan), needs, wants and savings with 80% and 100% warnings, recurring payments due with Add and Skip, the "did your salary change?" question on a new cycle, and recent expenses. Pull down to refresh.
- **Add expense:** amount, category chips ordered by recent use, the type for Other, description and date, plus one-tap "Log again" chips.
- **Works offline.** An expense added without a connection, or while the free server is waking up, is kept on the phone and sent later: on start, every minute, when the app comes back to the front and on pull to refresh. Each carries its own id, so the server stores it once however often it is sent. One the server refuses waits with Try again and Discard. Categories are kept on the phone too, so Add expense works offline.
- **Expenses:** newest first, grouped by day with each day's total. Search by description, filter by type, dates and category (it opens on this pay cycle), and edit or delete in a bottom sheet.
- **Reports** (its own tab): the same three views as the website. This cycle as a statement compared with the same day of the last cycle, with "where it went" by category (tap one to see its expenses). Trends by week, pay cycle, category and year, with Year in review. Savings per finished cycle and in total. Tap a chart column to see its figures. The figures come from a line-for-line port of the website's report maths, with tests.
- **Budgets:** each bucket against its plan for any cycle, broken down by category, the last six cycles, and a warning when the previous cycle went over.
- **Settings:** name, salary, split, bonus, opening balance, pay day, light/dark/system theme, reset data and account deletion (both ask for the password).
- **Recurring payments and categories:** add, edit, pause, archive and delete, as on the website.
- **Notifications:** turn them on per phone under More, send a test, and choose the kinds. Tapping one opens the right screen (the weekly summary opens Reports on the weekly view).
- **Its own icon and splash screen** (an adaptive icon with a themed variant for Android 13+, and a splash that follows dark mode).
- **Sign-in built for a phone.** The app has its own sign-in endpoints (`/api/auth/app/*`) that return the refresh token in the body instead of a cookie. The app keeps it in Android's encrypted storage and the 15-minute access token only in memory, with the same rotation, retry grace and theft detection as the website. A network error never logs you out.
- **Waits for the free server.** The start screen shows "Waking up the server…" for up to three minutes instead of failing.
- **Built and released by CI.** Tagging a commit `app-v…` makes GitHub Actions run analyze and the tests, build the APK and publish it as a release.

Only CSV export is still website-only.

## Tech stack

| Part | Choices |
| --- | --- |
| Backend | Java 25, Spring Boot 4.1 (Web MVC, Data JPA, Security, OAuth2 resource server for JWT), Hibernate 7, Flyway, Bucket4j, Sentry, springdoc-openapi; Firebase Cloud Messaging over plain HTTPS (no Google library) |
| Database | PostgreSQL 17 on Supabase (row-level security on, accessed only through the API) |
| Frontend | React 19, TypeScript, Vite, React Router, plain CSS (no UI library), hand-drawn SVG charts and icons, Inter (self-hosted) |
| Android app | Flutter (Dart), Riverpod, go_router, `http`, flutter_secure_storage, Firebase Cloud Messaging, flutter_local_notifications |
| Tests | JUnit 5, Mockito, Testcontainers (real PostgreSQL), Vitest, Playwright, flutter_test |
| Hosting | Render (API, Docker, Singapore, next to the Mumbai database), Vercel (frontend, also proxies `/api` so the browser sees one origin), GitHub Actions CI |

## Architecture

- **One origin for the browser.** Vercel serves the React app and forwards `/api/*` to the Spring Boot API on Render, so the refresh-token cookie can be `HttpOnly`, `SameSite=Strict` and scoped to `/api/auth`, with no CORS setup.
- **Backend in feature packages** (`auth`, `cycle`, `expense`, `recurring`, `report`, `settings`, …). Controllers only map HTTP and read the user id from the JWT; services hold the rules and the transactions; repositories are user-scoped queries. Errors leave through one handler as `{"error", "message"}`.
- **The pay cycle is the core entity.** A cycle stores its own salary, bonus, split percentages and the three allocations, so changing a salary, split or pay day never rewrites history. Missing cycles are created on demand when a request needs today's cycle, because the free server sleeps and cannot rely on a nightly job.
- **Thin reports API, logic in tested client code.** The API returns raw totals per cycle or per day from `GROUP BY` queries; grouping into weeks, months and years, prorating weekly plans and running savings totals happen in `reports.ts`, which has unit tests.
- **Schema owned by Flyway.** Every change is a new migration; Hibernate only validates. Database `CHECK` constraints repeat the key rules (allocations add up to income, amounts in range), so a bug in Java cannot store an impossible budget.
- **Background work without a scheduler service.** Reminders run inside the API every 10 minutes and decide what is due right now; a send log in the database makes each one go out once, even across restarts. Budget alerts listen for new expenses after their transaction commits and send on a background thread.
- **Testing in layers.** Unit tests for the calculations, integration tests against real PostgreSQL in Docker for SQL, locking and security rules, and Playwright tests that drive the real UI against a small mock API.

## Push notifications

Fifty30 sends real push notifications to the Android app, even when it is closed, through Firebase Cloud Messaging (FCM). The server talks to FCM over plain HTTPS with the JDK's own HTTP client and crypto: no Firebase or Google library.

### What is sent

| Notification | When (India time) | Example | Tapping opens |
| --- | --- | --- | --- |
| Recurring payment due | From 09:00, on the day a payment comes due | "House rent is due today", "₹15,000. Tap to add it, change the amount or skip it." | Recurring |
| New pay cycle | From 09:00 on pay day (not for the very first cycle) | "₹25,000 for needs, ₹15,000 for wants and ₹10,000 to save. Did your salary change?" | Dashboard |
| Weekly summary | Sunday from 19:00 | "₹4,250 on needs and wants across 12 expenses. ₹9,800 left for 11 days of this cycle." | Weekly report |
| Evening reminder | From 21:00, only if nothing was logged that day | "Log today's spending?" | Add expense |
| Budget alert | Right after the expense that crosses 80% or 100% of needs or wants, from any device | "Needs at 82% of the plan", "Wants are over plan" | That bucket's expenses |

Nothing is sent after 23:30. A payment left waiting is not repeated every day, and each budget level is sent once per cycle. People switch each kind on or off in Settings → Notifications; the choice applies to all their devices.

### How it works

1. **Turning it on.** The app asks Android for permission, gets an FCM registration token for this installation and sends it to `POST /api/notifications/devices`. It sends it again whenever FCM issues a new one, and removes it with `POST /api/notifications/devices/remove` before logging out.
2. **Storing the device.** The server keeps up to 10 devices per person. A shared phone belongs to whoever turned notifications on last.
3. **Deciding what to send.** A job runs every 10 minutes. It doesn't fire at exact times, because the free server sleeps when idle and a missed minute would never come back; each run checks what is due now. Budget alerts react to a new expense instead, after its transaction commits, on a background thread, so saving an expense never waits on FCM.
4. **Sending once.** Before sending, the server claims a row in `notification_log` (person, kind, day or cycle) with `INSERT … ON CONFLICT DO NOTHING`. Only the first claim sends, so restarts, redeploys and overlapping runs can't send the same reminder twice. If no device accepted the message, the claim is released and the next run tries again.
5. **Authenticating to Google.** The server signs a short JWT with the Firebase service account's RSA key (RS256) and swaps it at Google's token endpoint for an OAuth access token (RFC 7523), which it reuses until 5 minutes before it expires. A 401 from FCM gets one fresh token and one retry.
6. **Showing it.** Each message carries a title, text, an Android channel and tag (a newer one replaces an older one of the same kind), a time to live, and the app screen to open when tapped.

### Engineering details

- **No Google library.** [`FcmServiceAccount`](backend/src/main/java/com/financetracker/notification/FcmServiceAccount.java) reads the service account and signs the JWT; [`FcmSender`](backend/src/main/java/com/financetracker/notification/FcmSender.java) gets and caches the access token and calls the FCM HTTP v1 API. Tests run both against a local stand-in for Google's token endpoint and FCM and verify the JWT signature with the public key.
- **The key only goes to Google.** The signed request is only ever posted to `https://oauth2.googleapis.com/token`; a service account file pointing anywhere else stops the server at startup.
- **Dead devices clean themselves up.** FCM answering `UNREGISTERED` (or a 400 about the token) means the app was uninstalled or its token replaced, and the server deletes it.
- **Privacy.** Logs only show the HTTP status, never the device token, which FCM may echo back. Messages are short and carry no account data beyond the amounts shown.
- **Fails safe.** Without a service account the app runs normally and sends no notifications. One that is set but unusable stops the server at startup instead of failing every notification later.
- **History.** Until December 2026 the website was an installable PWA and the server sent Web Push itself, with message encryption (RFC 8291) and VAPID signing (RFC 8292) written on the JDK and checked against the RFC's worked example. That code is in pull requests #50–#52.

### Setting it up

1. Create a Firebase project, add an Android app with the app's package name, and download `google-services.json` for the app.
2. In Firebase console → Project settings → Service accounts, generate a private key. Put the file's contents in `FIREBASE_SERVICE_ACCOUNT` in `backend/.env` locally and in the Render dashboard: the JSON itself, or base64 of it as one line (`base64 -i key.json | tr -d '\n'`).
3. Keep the file secret and out of the repository. If it leaks, delete that key in the Google Cloud console and make a new one; devices stay registered.

### Limits

- **Android only.** There is no iPhone app.
- **Timing follows the free server.** Reminders go out within about 10 minutes of their time while the server is awake (the keep-alive covers roughly 08:00 to 01:05). FCM keeps a message for a few hours if the phone is offline.
- **Budget alerts also reach the phone that logged the expense**, next to the in-app note.

## Engineering notes

The parts I would point a reviewer to:

- **Money is never a float.** Amounts are whole paise in `BIGINT` columns and JSON integers. The UI parses typed rupees as text; fractional JSON numbers are rejected with a 400.
- **Stored cycles beat the formula.** Cycles are created lazily ("roll-forward") under a `SELECT … FOR UPDATE` lock on the user with `INSERT … ON CONFLICT DO NOTHING`, so concurrent requests cannot create overlapping cycles. Past cycles keep their salary and pay day forever.
- **Races are handled in SQL.** Refresh-token rotation is one conditional `UPDATE`; presenting a used refresh token again revokes every session of that user (reuse detection), except one retry within two minutes, so a reply lost on a weak mobile network or two tabs refreshing together do not log anyone out. The app only treats a clear refusal as "logged out"; a network error keeps the user signed in. Confirming a recurring expense locks its row and checks the due date the user was looking at, so two taps or two devices add it once.
- **Idempotent expense create.** A client can send its own UUID with each new expense; a partial unique index on `(user_id, client_id)` makes retries safe (used by the mobile app).
- **Reports come from `GROUP BY` queries**, never from loading expenses into memory. Expenses are matched to cycles by date range in one JPQL join.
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

## Running it locally

You need JDK 25, Node 24 and Docker (for the backend tests).

```bash
# Backend: needs a PostgreSQL connection and a JWT secret, see backend/README.md
cd backend
set -a; source .env; set +a
./mvnw spring-boot:run

# Frontend: proxies /api to localhost:8080
cd frontend
npm install
npm run dev
```

Details, environment variables and the API overview: [backend/README.md](backend/README.md) and [frontend/README.md](frontend/README.md).

## Tests

Every pull request runs everything in GitHub Actions ([ci.yml](.github/workflows/ci.yml)):

- **Backend:** unit tests and integration tests against a real PostgreSQL 17 in Docker (Testcontainers), covering auth and token rotation, roll-forward races, reports, recurring expenses, safe retries, row-level security on every table, the FCM client (against a local stand-in for Google's token endpoint and FCM) and reminders run at chosen times.
  ```bash
  cd backend && ./mvnw test
  ```
- **Frontend:** lint, type check, build, unit tests (Vitest) and browser tests (Playwright, phone-sized) against an in-memory mock API.
  ```bash
  cd frontend && npm test && npm run test:e2e
  ```
- **Android app:** `flutter analyze` and unit tests for money and dates, the daily allowance and alerts, Log again, the offline queue, sign-in renewal (one refresh at a time, retry on a network error, log out only on a refusal) and the waking-server check.
  ```bash
  cd mobile && flutter analyze && flutter test
  ```

Deploys happen on every push to `main` and do not run tests, so pull requests are merged only when CI is green.

## Deployment

| Where | What | Settings |
| --- | --- | --- |
| Render (free web service, Docker) | `backend/` | `DB_URL`, `DB_USER`, `DB_PASSWORD`, `JWT_SECRET`, `APP_BASE_URL`; optional `BREVO_API_KEY` + `MAIL_FROM_ADDRESS` (reset emails), `FIREBASE_SERVICE_ACCOUNT` (push notifications), `SENTRY_DSN` |
| Vercel | `frontend/` | optional `VITE_SENTRY_DSN` |
| GitHub Releases | `mobile/` APK | push a tag `app-v<version>`; [android-release.yml](.github/workflows/android-release.yml) builds and publishes it |
| Supabase | PostgreSQL | connect through the session pooler; Flyway runs the migrations on start |

## Limitations

Known trade-offs, mostly from keeping it a free, single-person project:

- **Savings only know what you log.** There is no bank sync. Unspent money counts as saved, so early in a cycle "saved so far" is high and falls as you spend.
- **Four split presets, no custom percentages**, and one bonus amount per cycle (it does not repeat in later cycles).
- **"Monthly" means pay cycle.** The monthly report has one column per pay cycle, named after the month most of it falls in, not calendar months.
- **India only:** rupees, Indian number formatting, and dates in India time.
- **Recurring expenses repeat weekly, monthly or yearly**; nothing in between (such as every two weeks or quarterly), and nothing is logged without a tap.
- **Notifications depend on the free server being awake** (see [Push notifications](#push-notifications)).
- **Signing up with an email that is already used says so**, which reveals that the account exists.
- **Free hosting:** the Render server sleeps when idle, so the first visit after a quiet spell can take up to about three minutes while it wakes. Rate limits are kept in memory on that single server and reset when it restarts.
- **The theme choice is per device**, not saved to the account.
- **The Android app is installed from GitHub, not the Play Store.** Each build is signed with a temporary key, so a new version means uninstalling the old one first. A permanent signing key comes before any store release. There is no iPhone app.
