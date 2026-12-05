# The staff app (إدارة أوهارا)

One codebase, two Android apps, chosen by `--dart-define=APP_EDITION`:

| | `store` | `admin` |
|---|---|---|
| applicationId | `app.ohara` | `app.ohara.admin` |
| Published | Google Play | Never — installed by hand |
| Console screens | Not compiled in | Yes |
| Accounts admitted | Everyone except staff | Staff only |
| Shop links | Yes | No |

A release build with no define is a `store` build. A debug build with no define
is `full`: everything, as before. Release builds for web, Windows and iOS follow
the same rule, so a desktop console needs `APP_EDITION=admin` too.

This separation keeps the console out of the published file. It is not the
security boundary; the server authorises every request.

## Building

CI uploads `OHARA-Admin-APK` beside the store builds. Locally:

```
flutter build apk --release --target-platform android-arm64 --dart-define=APP_ENV=production --dart-define=APP_EDITION=admin --dart-define=API_BASE_URL=https://reem-api.onrender.com
```

Every build writes `app-release.apk`, so copy it out before building the other.

Updates install over the old app only when signed with the same key, with a
build number at least as high. Use one source — CI or local — and keep a backup
of the keystore.

## Push notifications

Register `app.ohara.admin` as a second Android app in the *same* Firebase
project (free), download `google-services.json`, replace
`android/app/google-services.json`, and update the
`GOOGLE_SERVICES_JSON_BASE64` secret. Until then the staff app builds and works
without push.

## Signing in

A staff account needs three things, and SMS is not one of them:

1. its phone number and a fixed code — `node scripts/fixed-login.mjs admin 90 +9639…`
   prints a random six-digit code that lasts up to 90 days;
2. the code from its authenticator app (Google Authenticator);
3. the phone it is bound to. The first complete sign-in binds the phone and
   signs every other session out; any other phone is refused.

The staff app also always asks for the phone's own fingerprint, face or PIN
when it opens, and that lock cannot be switched off.

## When something is lost

Run on a machine with the API's `DATABASE_URL` (and `TOTP_ENC_KEY` for the
second command):

| Lost | Command |
|---|---|
| The phone, or the app was reinstalled | `node scripts/staff-access.mjs unbind +9639…` — then sign in on the new phone |
| The authenticator app | `node scripts/staff-access.mjs authenticator +9639…` — add the printed key in Google Authenticator |
| The fixed code | `node scripts/fixed-login.mjs admin 90 +9639…` |
| Not sure | `node scripts/staff-access.mjs status +9639…` |

Updating the app over itself keeps the phone's key; uninstalling it does not.
