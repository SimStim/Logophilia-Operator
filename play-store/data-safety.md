# Play Console — Data safety answers

These notes describe the free edition of **Logophilia Operator**
(`eu.logophilia.operator`, version 0.0.2, versionCode 3) and apply equally to
**Logophilia Operator Galore** (`eu.logophilia.operator.galore`). Review them
in Play Console before submitting; the developer is responsible for the final
declaration.

## Summary

Operator is offline-first, has no developer-operated account, no advertising
and no developer analytics. However, it integrates **Google Play Games
Services** for achievements and leaderboards. Google's Play Games Services
SDKs disclose data collection to Google (see Google's
[Play Games Services data disclosure guidance](https://developer.android.com/games/pgs/data-collection)).
Because the Play Games SDK is active in the app, the recommended honest
declaration is **Yes — some user data is collected/processed through Google
Play Games Services**; do not select "No data collected" unless Play Games
Services is removed from the build.

If you are preparing the Galore listing, use the same answers: Galore uses the
same Play Games project and has no additional SDKs or developer servers.

- **Does your app collect or share any of the required user data types?**
  **Yes — through Google Play Games Services only.** The developer receives no
  user data on a developer server. See the data types below and Google's
  guidance above.
- **Is all of the user data collected by your app encrypted in transit?**
  **Yes.** Play Games Services uses HTTPS, and the Logophilia API
  (`https://api.logophilia.eu`) uses HTTPS.
- **Do you provide a way for users to request that their data is deleted?**
  **No developer-held account data.** Local progress/settings are removed by
  uninstalling the app. Play Games data (gamer identity, achievements, scores)
  is held by Google and can be deleted by the user through their Google Play
  Games profile or Google Account settings; the developer cannot delete it.
  In the Play Console form, explain this rather than promising a developer
  deletion endpoint.
- **Has your app been independently validated against a global security
  standard?** **No.**
- **Ads:** Does the app contain ads? **No.**
- **App access:** All gameplay is available without special access or login.
  Google Play Games sign-in is optional; see `app-access-reviewer-notes.md`.

## Suggested data types

Review each row against your actual Play Games SDK behaviour. The Play Games
SDK runs on launch; the player can still play and progress locally if sign-in
is unavailable or declined.

| Play data type | Suggested collection | Suggested sharing | Purpose | Optional? | Notes |
|---|---|---|---|---|---|
| **Personal info → User IDs** | Yes | No developer sharing | App functionality | Yes (Play Games sign-in) | Google Play Games gamer/player identity (player ID and display name) used to show the player's highlighted leaderboard row and associate achievements/scores with the profile. Google's Play Games page describes gamer identity (gamertag, avatar) as collected automatically when a Games profile is used. |
| **App activity → Other actions** (or **App interactions** — use the closest Play label for achievements/scores) | Yes | No developer sharing | App functionality | Yes (Play Games sign-in) | Unlocked achievements, leaderboard scores and gameplay progress submitted to Google Play Games Services for achievements and leaderboards. |
| **App info and performance → Diagnostics** | Yes | No developer sharing | Analytics / App functionality | No (SDK automatic) | Google states that Play Games SDKs collect SDK analytics and diagnostics to improve SDK stability and performance. Select the diagnostics/analytics type that matches the Play Console form's definitions. |
| All location, financial, health, messages, photos/videos, audio files, files/docs, calendar, contacts, web browsing and device-ID types | No | No | — | — | The game requests none of these and contains no advertising/analytics/device-ID SDKs. |

Notes on the collection/sharing columns:

- Google Play Games Services is a Google platform service, not a developer
  server. The developer does not sell, rent or share Play Games data with any
  other party. If your compliance reading of the Play Console form treats the
  SDK's transfer to Google as "sharing", mark the same rows as shared with
  Google Play Games Services for App functionality. The information above is
  guidance, not a legal determination.
- The developer's own **Logophilia API** requests do not contain Play Games
  identity, personal info, advertising ID or usage analytics. The app access
  key, client marker and app version in those requests are application
  credentials/diagnostics, not a user identifier.
- **No ads or developer analytics:** there is no AdMob/ads SDK, no Firebase
  Analytics, no Crashlytics and no developer-operated analytics endpoint.

## Permissions and on-device storage

- Declared permissions: `INTERNET` and `ACCESS_NETWORK_STATE` only.
- No location, camera, microphone, contacts, calendar, SMS/call-log, storage/
  media or advertising-ID permissions are declared.
- `ConnectivityManager` is used only to check whether the current network is
  validated and unmetered before soundtrack synchronization.
- Local progress, scores, vaulted levels, achievement flags and settings are
  stored in private app storage (`save.json`, with a `.bak` copy).
- Cached soundtrack files, checksum sidecars, sync state and the application
  access key are stored in private app storage (`user://music`, sync state and
  key files).
- `android:allowBackup="false"` keeps app data out of Android cloud backup.
- Play Games sign-in is handled by Google Play services; the app does not
  store Google passwords or OAuth tokens in its save file.

## Network detail

- `https://api.logophilia.eu` — public availability greeting (`/`), free-
  edition announcement (`/operator/announcement`), soundtrack manifest
  (`/operator/manifest`) and soundtrack file downloads
  (`/operator/download`). No personal data or Play Games identity is sent.
- Google Play Games Services — sign-in, achievement unlocks, leaderboard score
  submissions and leaderboard/player reads through Google Play services.
- External links opened by the user (About/Licenses or announcement links) go
  to the user's browser or chosen app; the destination's own policy applies.
- No developer analytics endpoint and no developer crash-report upload.

## Hosting/server logs

As with any HTTPS service, the Logophilia server and its hosting provider may
process standard technical request data (such as IP address, request time and
HTTP headers) to deliver the soundtrack service and protect the server.
Google processes Play Games data under its own privacy policy and terms.
