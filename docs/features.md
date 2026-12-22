# Fifty30: all features

Everything the website and the Android app do. Back to the [README](../README.md).

- **Pay cycles, not calendar months.** A cycle runs from one pay day to the day before the next (the 29th–31st fall back to the last day of shorter months). Changing your pay day waits one full cycle, so no cycle is cut short without warning.
- **A split plan per cycle.** 50/30/20 by default, or one of three presets (High rent 60/20/20, Saver 50/20/30, Low cost 40/30/30). "Left to spend" on needs and wants, a daily allowance, overspending and deficit warnings, and budget alerts when needs or wants reach 80% and 100% of the plan (on the dashboard, and right after the expense that crossed the line).
- **Bonus and opening balance.** Add a bonus to the current cycle and it is split like salary. Savings you already had can be added once, and count toward total savings.
- **Smart add.** Paste a bank or UPI message (SBI/HDFC-style debits, card spends, "₹450 paid to Zomato"), or type or say a quick line ("chai 40, uber 230 yesterday"). Fifty30 reads the amount, who was paid and the date, guesses the category from your own history and a list of common Indian merchants, and shows the expenses to check and save together. Credits, refunds and OTPs are recognised and left out. Reading is done by Fifty30's own patterns; only what they can't settle goes to an AI model (NVIDIA's API), with account, card, phone and reference numbers masked first, within a daily limit. Without an AI key it still works. Spoken lines are tidied ("okay so I paid for coffee, that was 350" → Coffee, ₹350), and because speech recognition can hear "250 for groceries" as "254 groceries", Fifty30 prefers the recognizer's guess that kept the "for", and otherwise asks "Which did you say? ₹250 · ₹254" instead of guessing.
- **Catch payments automatically** (Android). With notification access on, Fifty30 notices payments in bank SMS and UPI apps (Google Pay, PhonePe, Paytm, BHIM and more) and asks "Paid ₹450 to Zomato? Add it"; a tap opens Smart add with the message. Everything else is ignored on the phone, nothing is stored or sent until you tap, and the same payment from the UPI app and the bank's SMS asks once. Also **Share → Fifty30** from any message, and an **Add by voice** shortcut on the app icon.
- **Fast expense entry on a phone.** Big amount field, category chips (with icons) ordered by recent use, Today/Yesterday buttons, a note of which bucket the expense counts toward, and "Log again" chips for things you buy often (one tap logs it for today, with Undo).
- **Expense list.** Search by description, filter by type, dates and category, daily totals that stay right across pages, and the time each expense was logged.
- **Budget details.** Each bucket for any cycle, broken down by category, with a warning when the previous cycle went over.
- **Push notifications** in the Android app (Firebase Cloud Messaging). A recurring payment on the morning it is due, an evening nudge only on days nothing was logged, an alert when needs or wants cross 80% or 100% of the plan, the new cycle on pay day and a Sunday summary of the week. Each kind can be switched off in Settings. [How it works](notifications.md).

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
- **Try the demo.** One tap on the login page (website and app) opens a read-only sample account, no sign-up. While the free server wakes up, the website shows how long it has been, a progress estimate and a preview of the app.
- **Accounts.** Name, email and password, password reset by email, short-lived access tokens with rotating refresh tokens, a data reset that starts over on the same account (password required), and account deletion (password required, data removed after a 7-day grace period that a login cancels).

## In the Android app

The app does everything above, CSV export included (it opens Android's share menu). On top of that:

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
