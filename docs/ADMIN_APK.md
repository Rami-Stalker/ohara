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
