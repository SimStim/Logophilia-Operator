# Privacy Policy — Logophilia Operator

**Effective date:** 1 January 2027

**Apps:** Logophilia Operator (`eu.logophilia.operator`) and Logophilia Operator Galore (`eu.logophilia.operator.galore`)  
**Developer:** Eduard Pech / Logophilia  
**Contact:** eduard.pech@logophilia.eu  
**Website:** https://logophilia.eu/operator/

> Hosted at https://logophilia.eu/operator/privacy/. This text is based on the
> apps' actual behaviour, not legal advice.

## In short

Logophilia Operator is an offline-first puzzle game. It has no Logophilia
account, no developer analytics, no advertising and no tracking. Your game
progress and settings stay in private app storage on your device.

The game uses two optional online services:

- **Google Play Games Services** for optional sign-in, achievements and
  leaderboards. Google processes your Play Games profile and game data under
  Google's own privacy policy.
- **The Logophilia API** (`https://api.logophilia.eu`) to check availability,
  download optional soundtrack tracks (and, in the free edition, announcements)
  over a validated unmetered connection.

The developer does not sell or share personal information.

## Google Play Games Services

The game includes the Google Play Games Services SDK. On launch it asks the
Play Games plugin to sign in with the Google Play Games profile already active
on your device.

- **Optional sign-in.** The game is fully playable without signing in. When
  Play Games sign-in is unavailable, declined, offline or has no profile,
  achievements and progress remain local and the leaderboard view shows your
  local score as a fallback row.
- **What Google processes.** Google Play Games Services handles the gamer
  identity associated with your Google Play Games profile (gamer ID, display
  name and avatar), your unlocked achievements, leaderboard scores and
  game-play data needed to provide achievements and leaderboards. Google also
  states that the Play Games SDKs automatically collect SDK analytics and
  diagnostics to improve their stability and performance.
- **What the game reads.** Through the Play Games plugin, the app receives
  whether sign-in succeeded, your Play Games player identifier and display
  name for highlighting your leaderboard row, top-score lists and player score
  entries for the ten leaderboards, and achievement unlock results. The app
  does not receive your Google account email address, password, contacts or
  payment information.
- **Public leaderboards.** Leaderboard entries show your Play Games display
  name and score. Who can see your Play Games profile and game data depends on
  the visibility settings in your Google Play Games profile.
- **Google's role.** Google provides Play Games Services and processes this
  data as described in Google's Privacy Policy and the Play Games Services
  terms. The developer cannot delete data held by Google. You can review,
  change visibility of or delete your Play Games data through your Google Play
  Games profile or your Google Account settings.
- **Developer visibility.** The developer may see aggregate statistics and
  leaderboard entries in Google Play Console for managing the game. The
  developer does not operate a separate server that receives your Play Games
  identity or scores.

## Logophilia API and soundtracks

The app talks to `https://api.logophilia.eu` only for these features:

- `GET /` — a public availability greeting (and optional application-key
  renewal);
- `GET /operator/announcement` — public announcement rows in the free edition
  (Galore skips this check);
- `GET /operator/manifest` — the public soundtrack manifest;
- `GET /operator/download` — listed soundtrack files, fetched smallest-first.

Requests carry an application access key in an HTTP header, an app client
marker (`X-Client`) and the app version, all used to authenticate and identify
the app. They do not include your name, email, Google Play Games identity,
contacts, location, photos, files, advertising ID or usage analytics.

Soundtrack files are downloaded only over a validated unmetered connection
(normally Wi-Fi), verified by size and SHA-256, and cached in private app
storage for offline playback. No music files are bundled in the app.

As with any HTTPS service, the Logophilia server and its hosting provider may
receive standard technical request information such as your IP address,
request time and HTTP headers to deliver the service and protect the server.
Logophilia does not use this information to build a personal profile of you.

## Data stored on your device

- Local progress, best scores, vaulted levels, achievement flags and settings
  (sound/music volume, theme, font size, language and play toggles) in the
  app's private `save.json` storage with a backup copy.
- Cached soundtrack files and their checksum sidecars, plus the soundtrack
  sync state journal and application access key.
- No Google password, OAuth token or Play Games credential is written to the
  app's save file; Play Games sign-in is managed by Google Play services on
  your device.

Android cloud backup is disabled (`android:allowBackup="false"`), so this app
data is not copied to Google cloud backup. Uninstalling the app removes its
private storage and settings from your device; Play Games achievements and
scores stay attached to your Google Play Games profile until you delete them
through Google.

## Permissions and device access

The app declares only `INTERNET` and `ACCESS_NETWORK_STATE`. Network-state
access is used to check whether a connection is validated and unmetered before
soundtrack synchronization. The Play Games SDK communicates with Google Play
services installed on your device. The app requests no location, camera,
microphone, contacts, calendar, SMS/call-log, media-library or advertising-ID
permissions, and does not browse or upload your files.

## Advertising, analytics and third parties

- The free edition contains **no ads** and **no in-app purchases**. Operator
  Galore is a separate paid app; neither edition contains advertising,
  consumable purchases, loot boxes or subscriptions.
- The developer uses **no** advertising SDK, analytics SDK, crash-reporting SDK
  or social-network SDK in the game.
- The only third-party service integrated into the game is Google Play Games
  Services, described above. Google's handling of Play Games data is governed
  by Google's privacy policy and terms.
- External links in About/Licenses or announcements open in your browser or
  another app you choose. The destination site or app is governed by its own
  privacy policy.

## Children

The game is not directed at children and does not knowingly collect personal
information from anyone, including children. There are no accounts created by
the developer, no chat, no comments and no user-generated content. Any Google
Play Games profile is provided and governed by Google under its own terms and
age requirements. If you believe a child has provided personal information to
the developer, contact us using the address below.

## Changes

If this policy changes, the updated version will be published at the same
public URL with a new effective date. Material changes will be reflected in the
game's store listing update notes where appropriate.

## Contact

Questions about this policy can be sent to eduard.pech@logophilia.eu.
