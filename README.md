<h1 align="center">
  <img src="docs/app-icon.png" alt="" width="72"><br>
  Fifty30
</h1>

<p align="center">
  A pay-cycle budget tracker for salaried people in India, built on the 50/30/20 rule.<br>
  A <b>website</b> and an <b>Android app</b> on one <b>Spring Boot API</b>.
</p>

<p align="center">
  <a href="https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/actions/workflows/ci.yml"><img src="https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Java-25-orange" alt="Java 25">
  <img src="https://img.shields.io/badge/Spring_Boot-4.1-6DB33F" alt="Spring Boot 4.1">
  <img src="https://img.shields.io/badge/React-19-61DAFB" alt="React 19">
  <img src="https://img.shields.io/badge/Flutter-3.50-02569B" alt="Flutter 3.50">
  <img src="https://img.shields.io/badge/PostgreSQL-17-336791" alt="PostgreSQL 17">
</p>

<p align="center">
  <a href="https://fifty30-finance-tracker.vercel.app"><b>Live site</b></a> (tap <b>Try the demo</b>, no sign-up) ·
  <a href="https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/releases/latest"><b>Download the app</b></a> ·
  <a href="https://fifty30-finance-tracker.vercel.app/api/docs"><b>API docs</b></a>
</p>

<table>
  <tr>
    <th>Website</th>
    <th>Android app</th>
  </tr>
  <tr>
    <td valign="top"><img src="docs/screenshots/dashboard.png" alt="Website Home on a laptop: safe to spend today, bills due this week, recent expenses, and the plan, streak and top goal beside them"></td>
    <td valign="top" width="230"><img src="docs/screenshots/app-home.png" alt="Android app Home: safe to spend today on a black card with Add, Say it and Scan bill, bills due this week and the plan" width="220"></td>
  </tr>
</table>

Both use the same account and the same API, so an expense logged on the phone is on the website too.

## What it does

You enter your take-home salary and pay day. Every pay cycle (pay day to the day before the next, not a calendar month) is split into **needs 50%**, **wants 30%** and **savings 20%**, or one of three other presets, and each expense you log is measured against that plan.

- **Know what you can spend today:** Home opens on one number, safe to spend today, with Add, Say it and Scan bill beside it, bills due this week, the plan, a no-spend streak and your top goal. Alerts at 80% and 100% of a bucket, or of a limit you set on any category.
- **Smart add:** paste a bank or UPI message, or type or *say* "chai 40, uber 230 yesterday", and get the expenses ready to check and save.
- **Catch payments automatically** (Android): after you pay, it asks "Paid ₹450 to Zomato? Add it". It reads bank SMS (grouped conversations too), UPI and bank apps; a payment you miss waits on Home for 7 days; and an optional switch reads bank SMS directly, so muted notifications aren't missed.
- **Import a bank statement:** any bank or UPI CSV; columns, categories and duplicates are worked out for you, and only the rows you pick are sent.
- **AI that never does the maths:** a **photo** of a bill or a GPay screenshot becomes an expense; **Ask Fifty30** answers "How much did I spend on Swiggy this month?" from your own totals; **your last cycle** in three plain lines; and a **saving-goal coach**. Fifty30 works out every number; the AI only reads text and pictures or words the results, and an answer with a number Fifty30 didn't produce is thrown away.
- **Saving goals that plan themselves:** what to put aside each pay cycle for "Goa trip, ₹40,000 by May", with a planner, a timeline, a pay-day split across goals, "what if" and milestones at 25/50/75/100%. Drop a goal, restore it, or mark it bought.
- **Split with friends:** split a bill, keep only your share in the budget, and see who owes what until they settle up. Friends don't need Fifty30.
- **Net worth:** your accounts, cash, investments, cards and loans; an expense paid from an account moves its balance by itself, with a line month by month.
- **Subscriptions:** every recurring want with its yearly cost, and payments that look monthly (Netflix, the gym) offered as recurring ones.
- **A home screen widget** (Android): what you can spend today, with Add and Speak buttons.
- **Log in seconds, even offline:** category chips by recent use, one-tap "Log again", and an offline queue in the app.
- **Recurring payments:** weekly, monthly or yearly ones come due on their day; one tap adds or skips them.
- **Reports:** this cycle against the same day of the last one, trends by week, cycle, category and year, savings over time and a Year in review. Any cycle downloads as a **one-page PDF**.
- **Push notifications:** payments due, budget alerts, an evening nudge, pay day and a Sunday summary.
- **History that never changes:** a raise, a bonus or a new pay day only affects cycles from then on.

[All features →](docs/features.md)

<details>
<summary><b>More screenshots</b></summary>
<br>

**Website**

| Expenses | Budget details |
| --- | --- |
| ![Expenses with search, filters and day totals](docs/screenshots/expenses.png) | ![Budget details by category](docs/screenshots/budgets.png) |

| Reports: this cycle | Dark mode |
| --- | --- |
| ![This cycle report compared with the same day last cycle, and spending by category](docs/screenshots/reports-cycle.png) | ![Dashboard in dark mode](docs/screenshots/dashboard-dark.png) |

**Android app**

| Reports | Budgets | Expenses | Weekly trend |
| --- | --- | --- | --- |
| <img src="docs/screenshots/app-reports.png" alt="This cycle as a statement of income, spending, savings and the daily limit" width="180"> | <img src="docs/screenshots/app-budgets.png" alt="Each bucket against its plan, by category" width="180"> | <img src="docs/screenshots/app-expenses.png" alt="Expenses with search, filters and day totals" width="180"> | <img src="docs/screenshots/app-weeks.png" alt="Spending by week against the weekly plan" width="180"> |

_Screenshots use sample data._

</details>

## Tech stack

| Part | Built with |
| --- | --- |
| API | Java 25, Spring Boot 4.1 (Web MVC, Data JPA, Security with JWT), Hibernate 7, Flyway, Bucket4j, springdoc-openapi |
| Database | PostgreSQL 17 on Supabase, row-level security on |
| Website | React 19, TypeScript, Vite, plain CSS, hand-drawn SVG charts |
| Android app | Flutter, Riverpod, go_router, Firebase Cloud Messaging |
| Tests and CI | JUnit 5, Testcontainers, Vitest, Playwright, flutter_test, GitHub Actions |
| Hosting | Render (API, Docker), Vercel (website, proxies `/api`), GitHub Releases (APK) |

## Engineering highlights

- **Money is never a float.** Whole paise end to end, and database `CHECK` constraints keep every budget equal to its income.
- **Races are solved in SQL.** Cycles are created on demand under a row lock with `INSERT … ON CONFLICT`; token rotation and recurring confirmations are single conditional `UPDATE`s.
- **Rotating refresh tokens with reuse detection,** plus a 2-minute grace so a reply lost on a weak network never logs anyone out.
- **Offline without duplicates.** Each expense carries a client UUID, and a unique index makes retries safe.
- **AI with a fact check.** The AI turns questions into filters Fifty30 validates, and words summaries from facts Fifty30 computed; any number in its reply that isn't in those facts discards the reply. Long numbers are masked before anything is sent, and photos are shrunk on the device, read once and never stored.
- **Push notifications without Google's library.** The server signs its own service-account JWT on the JDK, and a send log means a restart never sends a reminder twice. [How it works →](docs/notifications.md)
- **A split keeps every report honest.** A split expense stores only your share as its amount, so budgets, reports and alerts stay right without changing a query; friends' parts are what they owe.
- **A PDF without a library.** The one-page cycle report is written by a small PDF writer of its own (objects, cross-reference table, Helvetica).
- **One set of numbers on two clients.** The app's report maths is a tested, line-for-line port of the website's.

[Architecture and all engineering notes →](docs/engineering.md)

## Run it locally

You need JDK 25, Node 24, Docker (for the backend tests) and Flutter (for the app).

```bash
cd backend && ./mvnw spring-boot:run        # needs a database and a JWT secret, see backend/README.md
cd frontend && npm install && npm run dev   # proxies /api to localhost:8080
cd mobile && flutter run                    # an emulator or a phone, see mobile/README.md
```

Each part's README has the details: [backend](backend/README.md) · [frontend](frontend/README.md) · [mobile](mobile/README.md).

## Tests

Every pull request runs all of them in [GitHub Actions](.github/workflows/ci.yml):

| Part | What runs | Command |
| --- | --- | --- |
| API | Unit tests, and integration tests on a real PostgreSQL 17 (Testcontainers): auth, races, reports, row-level security, the FCM client | `./mvnw test` |
| Website | Lint, type check, unit tests (Vitest), phone-sized browser tests (Playwright) | `npm test && npm run test:e2e` |
| Android app | `flutter analyze` and unit tests: money, reports, offline queue, sign-in renewal | `flutter analyze && flutter test` |

Pushing to `main` deploys the API and website. Tagging `app-v<version>` builds, signs and publishes the APK.

## Limitations

- No bank sync: savings only know what you log, catch from notifications or import from a CSV.
- Free hosting: the server sleeps when idle, so the first visit can take up to three minutes to wake it, and notifications depend on it being awake.
- India only (rupees, Indian time), four split presets with no custom percentages, and Android only (installed from GitHub Releases, not the Play Store).
- Rate limits live in memory on one server, and signing up with a used email says so.
