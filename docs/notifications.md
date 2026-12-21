# Push notifications

Back to the [README](../README.md).

Fifty30 sends real push notifications to the Android app, even when it is closed, through Firebase Cloud Messaging (FCM). The server talks to FCM over plain HTTPS with the JDK's own HTTP client and crypto: no Firebase or Google library.

## What is sent

| Notification | When (India time) | Example | Tapping opens |
| --- | --- | --- | --- |
| Recurring payment due | From 09:00, on the day a payment comes due | "House rent is due today", "₹15,000. Tap to add it, change the amount or skip it." | Recurring |
| New pay cycle | From 09:00 on pay day (not for the very first cycle) | "₹25,000 for needs, ₹15,000 for wants and ₹10,000 to save. Did your salary change?" | Dashboard |
| Weekly summary | Sunday from 19:00 | "₹4,250 on needs and wants across 12 expenses. ₹9,800 left for 11 days of this cycle." | Weekly report |
| Evening reminder | From 21:00, only if nothing was logged that day | "Log today's spending?" | Add expense |
| Budget alert | Right after the expense that crosses 80% or 100% of needs or wants, from any device | "Needs at 82% of the plan", "Wants are over plan" | That bucket's expenses |

Nothing is sent after 23:30. A payment left waiting is not repeated every day, and each budget level is sent once per cycle. People switch each kind on or off in Settings → Notifications; the choice applies to all their devices.

## How it works

1. **Turning it on.** The app asks Android for permission, gets an FCM registration token for this installation and sends it to `POST /api/notifications/devices`. It sends it again whenever FCM issues a new one, and removes it with `POST /api/notifications/devices/remove` before logging out.
2. **Storing the device.** The server keeps up to 10 devices per person. A shared phone belongs to whoever turned notifications on last.
3. **Deciding what to send.** A job runs every 10 minutes. It doesn't fire at exact times, because the free server sleeps when idle and a missed minute would never come back; each run checks what is due now. Budget alerts react to a new expense instead, after its transaction commits, on a background thread, so saving an expense never waits on FCM.
4. **Sending once.** Before sending, the server claims a row in `notification_log` (person, kind, day or cycle) with `INSERT … ON CONFLICT DO NOTHING`. Only the first claim sends, so restarts, redeploys and overlapping runs can't send the same reminder twice. If no device accepted the message, the claim is released and the next run tries again.
5. **Authenticating to Google.** The server signs a short JWT with the Firebase service account's RSA key (RS256) and swaps it at Google's token endpoint for an OAuth access token (RFC 7523), which it reuses until 5 minutes before it expires. A 401 from FCM gets one fresh token and one retry.
6. **Showing it.** Each message carries a title, text, an Android channel and tag (a newer one replaces an older one of the same kind), a time to live, and the app screen to open when tapped.

## Engineering details

- **No Google library.** [`FcmServiceAccount`](../backend/src/main/java/com/financetracker/notification/FcmServiceAccount.java) reads the service account and signs the JWT; [`FcmSender`](../backend/src/main/java/com/financetracker/notification/FcmSender.java) gets and caches the access token and calls the FCM HTTP v1 API. Tests run both against a local stand-in for Google's token endpoint and FCM and verify the JWT signature with the public key.
- **The key only goes to Google.** The signed request is only ever posted to `https://oauth2.googleapis.com/token`; a service account file pointing anywhere else stops the server at startup.
- **Dead devices clean themselves up.** FCM answering `UNREGISTERED` (or a 400 about the token) means the app was uninstalled or its token replaced, and the server deletes it.
- **Privacy.** Logs only show the HTTP status, never the device token, which FCM may echo back. Messages are short and carry no account data beyond the amounts shown.
- **Fails safe.** Without a service account the app runs normally and sends no notifications. One that is set but unusable stops the server at startup instead of failing every notification later.
- **History.** Until December 2026 the website was an installable PWA and the server sent Web Push itself, with message encryption (RFC 8291) and VAPID signing (RFC 8292) written on the JDK and checked against the RFC's worked example. That code is in pull requests #50–#52.

## Setting it up

1. Create a Firebase project, add an Android app with the app's package name, and download `google-services.json` for the app.
2. In Firebase console → Project settings → Service accounts, generate a private key. Put the file's contents in `FIREBASE_SERVICE_ACCOUNT` in `backend/.env` locally and in the Render dashboard: the JSON itself, or base64 of it as one line (`base64 -i key.json | tr -d '\n'`).
3. Keep the file secret and out of the repository. If it leaks, delete that key in the Google Cloud console and make a new one; devices stay registered.

## Limits

- **Android only.** There is no iPhone app.
- **Timing follows the free server.** Reminders go out within about 10 minutes of their time while the server is awake (the keep-alive covers roughly 08:00 to 01:05). FCM keeps a message for a few hours if the phone is offline.
- **Budget alerts also reach the phone that logged the expense**, next to the in-app note.
