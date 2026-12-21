# Fifty30 for Android

The Flutter app for Fifty30, on the same API and accounts as the website (`backend/`).
Riverpod for state, go_router for screens, plain `http` for the API, Firebase Cloud Messaging
for notifications.

## What it does

- **Home** (`lib/features/dashboard`): what you can spend today and the pace, needs, wants and
  savings with 80% and 100% warnings, recurring payments due with Add and Skip, the salary
  question on a new cycle, recent expenses, and waiting offline expenses. Pull down to refresh.
- **Add expense** (`lib/features/add`): the form (`lib/widgets/expense_form.dart`, shared with
  edit) and "Log again" chips (`lib/core/quick_repeats.dart`).
- **Expenses** (`lib/features/expenses`): newest first, grouped by day, 20 at a time; edit and
  delete in a bottom sheet.
- **More** (`lib/features/more`): account, log out, recurring payments, categories, and
  notification settings.
- **Recurring payments** (`lib/features/recurring`): weekly, monthly or yearly; add, edit, pause
  and delete. Home asks to Add or Skip the ones that are due.
- **Categories** (`lib/features/categories`): add, rename, retype, archive or restore, delete
  (refused while expenses or a recurring payment use it; archive instead). "Other" cannot change.
- Still website-only: reports, budgets, salary and pay day settings, CSV export, reset and
  deletion.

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
- The main manifest declares `INTERNET` (Flutter adds it only to debug builds) and
  `POST_NOTIFICATIONS` (Android 13+).
