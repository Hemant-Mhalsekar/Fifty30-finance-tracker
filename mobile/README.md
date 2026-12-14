# Fifty30 for Android

The Flutter app for Fifty30, on the same API as the website (`backend/`). Riverpod for state,
go_router for screens, plain `http` for the API.

## Install on a phone

Releases are built on GitHub (`.github/workflows/android-release.yml`): open the repository's
**Releases** page on the phone, download the latest `fifty30-v….apk` and open it to install.

For now each build is signed with a throwaway debug key, so Android refuses to update an
installed copy: uninstall the old one first (you only need to log in again). A permanent signing
key, stored as a GitHub secret, comes before any Play Store release.

## Run from a Mac

```sh
flutter pub get
flutter run            # a phone with USB or wireless debugging, or an emulator
flutter analyze
flutter test
```

The app talks to the live API through Vercel by default. For a local backend on the emulator:
`flutter run --dart-define=API_BASE=http://10.0.2.2:8080`.

## How sign-in works

The app uses `/api/auth/app/*`: the refresh token comes back in the JSON body and is kept in
Android's encrypted storage (`flutter_secure_storage`); the 15-minute access token lives only in
memory. Renewal follows the website's rules (`lib/data/api_client.dart`): one refresh at a time,
a 4xx ends the session, a network error or 5xx is retried once with the same token and does not
log out.
