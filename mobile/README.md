# Fifty30 for Android

The Flutter app for Fifty30, on the same API and accounts as the website (`backend/`).
Riverpod for state, go_router for screens, plain `http` for the API, Firebase Cloud Messaging
for notifications.

## What it does

- **Try the demo** (log-in screen): `POST /api/auth/app/demo` signs in to the shared, read-only demo
  account; a banner above every main screen says so and has Leave.
- **Home** (`lib/features/dashboard`): what you can spend today and the pace, needs, wants and
  savings with 80% and 100% warnings, recurring payments due with Add and Skip, the salary
  question on a new cycle, recent expenses, and waiting offline expenses. Pull down to refresh.
- **Smart add** (`lib/features/smart_add`, from Add expense): text, a mic (`speech_to_text`, Indian English,
  `lib/core/transcript.dart` joins Android's phrases), or text handed in by Share → Fifty30 or the
  "Add by voice" icon shortcut (`MainActivity.kt` → `lib/core/incoming.dart`). `POST /api/smart-add/read`
  reads it; saving goes through the offline queue. **Photo** (`image_picker`, camera or gallery, shrunk to
  1600 px) and shared screenshots (shrunk in `MainActivity.kt`) go to `POST /api/smart-add/image`.
- **Ask Fifty30** (`lib/widgets/ask_sheet.dart`, the Ask button on Expenses): a question, typed or said, to
  `POST /api/ask`; "Show these expenses" puts the answer's filter on the list.
- **Home screen widget** (`android/.../SpendWidget.kt`, `res/layout/spend_widget.xml`): AppShell sends
  today's number through the `fifty30/incoming` channel ("updateWidget") whenever the report loads, and
  clears it on sign-out. Add opens `fifty30://add`, Speak the voice link.
- **Catch payments** (`lib/features/catch_payments`, from More): explains and checks notification access.
  The work is `android/.../PaymentNotificationListener.kt`: SMS and UPI apps only, outgoing payments only,
  the same amount within 10 minutes asks once, and "Paid ₹450 to Zomato? Add it" opens Smart add.
- **Add expense** (`lib/features/add`): the form (`lib/widgets/expense_form.dart`, shared with
  edit) and "Log again" chips (`lib/core/quick_repeats.dart`).
- **Expenses** (`lib/features/expenses`): newest first, grouped by day with each day's total, 20
  at a time. Search (300 ms after typing stops), type chips, and a filter sheet for dates and
  category; it opens on this pay cycle. A link (`/expenses?categoryId=…&from=…&to=…&type=…`) opens
  it already filtered. Edit and delete in a bottom sheet.
- **Reports** (`lib/features/reports`, a tab): This cycle, Trends (weeks, cycles, categories,
  years with Year in review) and Savings. The maths is `lib/core/reports.dart`, a port of the
  website's `frontend/src/reports.ts` (same rounding as JavaScript's `Math.round`), so both show
  the same figures; keep them in step. Charts are `lib/widgets/column_chart.dart` (tap a column for
  its figures) and `lib/widgets/category_bars.dart`.
- **Budgets** (`lib/features/budgets`, from More): each bucket for any cycle by category, past
  cycles, and the previous cycle's overspend warning.
- **Settings** (`lib/features/settings`, from More): name, salary, split, bonus, opening balance,
  pay day, theme, reset data and account deletion.
- **More** (`lib/features/more`): account, log out, links to Settings, Budgets, recurring
  payments and categories, and notification settings.
- **Recurring payments** (`lib/features/recurring`): weekly, monthly or yearly; add, edit, pause
  and delete. Home asks to Add or Skip the ones that are due.
- **Categories** (`lib/features/categories`): add, rename, retype, archive or restore, delete
  (refused while expenses or a recurring payment use it; archive instead). "Other" cannot change.
- **CSV export**: the share icon on Expenses downloads the list's matches (`GET /api/expenses/export`,
  same filters, same file name as the website) and hands the file to Android's share menu
  (`share_plus`).

## Install on a phone

Releases are built on GitHub (`.github/workflows/android-release.yml`): open the repository's
**Releases** page on the phone, download the latest `fifty30-v….apk` and open it to install.
To publish one, tag a commit `app-v<version>` and push the tag.

Releases are signed with a permanent upload key, so a new version installs over the old one.
The key is a keystore made once with `keytool` and kept safe outside the repo (losing it means the
app can never be updated in place again). GitHub Actions gets it from three repository secrets:
`ANDROID_KEYSTORE_BASE64` (the keystore, base64), `ANDROID_KEYSTORE_PASSWORD` and
`ANDROID_KEY_ALIAS`; the release job writes `android/key.properties` and the keystore from them
and refuses to publish without them. Locally, without `android/key.properties` (gitignored),
release builds use the debug key. Builds up to v0.3.0 were debug-signed: uninstall one of those
once before installing a newer version.

## Run from a Mac

```sh
flutter pub get
flutter run            # an emulator (Android Studio → Device Manager) or a phone with USB/wireless debugging
flutter analyze
flutter test
```

The app talks to the live API through Vercel by default. For a local backend on the emulator:
`flutter run --dart-define=API_BASE=http://10.0.2.2:8080`. Debug builds log failed requests
(method, path and the error, never bodies or headers) to the console.

## How it works

- **Sign-in** (`lib/data/api_client.dart`): `/api/auth/app/*` returns the refresh token in the
  JSON body; it is kept in Android's encrypted storage (`flutter_secure_storage`) and the
  15-minute access token only in memory. Renewal follows the website's rules: one refresh at a
  time, a 4xx ends the session, a network error or 5xx is retried once with the same token (the
  server allows one extra use within 2 minutes) and does not log out. Sign-in calls never send an
  `Authorization` header.
- **Waking the server**: the start screen polls `/api/ping` for up to 3 minutes. A timeout means
  the free server is still starting; only two refused connections in a row mean "offline".
- **Offline expenses** (`lib/data/offline_queue.dart`, `PendingController` in
  `lib/state/data.dart`): each expense gets a UUID `clientId`; if it cannot be sent it waits in
  `shared_preferences` (per user, never tokens) and is sent on start, every minute, when the app
  comes back to the front and on pull to refresh. The server stores one expense per `clientId`,
  so a retry never doubles it. A refused one keeps the server's message and waits for Try again
  or Discard. Categories are cached the same way, so Add expense opens offline.
- **Notifications** (`lib/notifications/push_service.dart`): Firebase starts before the first
  frame (the app still runs without it). Turning them on asks Android's permission and sends the
  FCM token to `POST /api/notifications/devices`; the token is sent again on every start and when
  FCM replaces it, and removed before logging out. Android shows notifications itself while the
  app is closed (channel `reminders`, icon `ic_stat_fifty30`); while it is open,
  flutter_local_notifications shows them. A tap opens a screen of the app only (`appPath`).
  `android/app/google-services.json` identifies the app to Firebase and is not a secret; the
  server's service-account key is (it lives only on Render).

## Android build notes

- `compileSdk = 37`: flutter_local_notifications and androidx.core 1.19 need it; minSdk and
  targetSdk stay Flutter's defaults.
- Core library desugaring is on (flutter_local_notifications needs it).
- The Google services Gradle plugin reads `google-services.json`, so `Firebase.initializeApp()`
  needs no options.
- Icon and splash: an adaptive icon (`mipmap-anydpi-v26/ic_launcher.xml`, dark background and
  three-bar vector foreground, plus a monochrome layer for themed icons), PNG fallbacks for older
  Android, and a splash in `drawable/launch_background.xml` with the Android 12+ splash attributes
  in `values-v31` / `values-night-v31`. `docs/app-icon.png` is the 512 px version.
- The main manifest declares `INTERNET` (Flutter adds it only to debug builds) and
  `POST_NOTIFICATIONS` (Android 13+).
