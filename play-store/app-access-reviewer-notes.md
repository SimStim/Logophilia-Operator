# App access and reviewer notes

## App access declaration in Play Console

- **All functionality in this app is available without special access** —
  select this option.
- **No login or account is required.** Google Play Games sign-in is optional
  and handled by Google Play services; it is used only for achievements and
  leaderboards. Without it, the game is fully playable, achievements progress
  is tracked locally and the leaderboard view shows the local fallback row.
- There are no test credentials to provide.

## Reviewer instructions (paste into the review notes field)

> Logophilia Operator is an offline-first portrait puzzle game with optional
> Google Play Games features. No account or login is required.
>
> 1. Launch the app. A short plain spinner may appear while availability and
>    soundtrack metadata are checked; in the free edition an announcement modal
>    may appear if the Logophilia API returns one (tap Close). Home shows Frank,
>    the app name and three circle buttons on the extras row under "Press on
>    Tape" (Achievements, Soundtracker music note, Leaderboards), with the "?"
>    help button centered on the row below.
> 2. Tap a level card in the level explorer to play. Choose an unblocked vehicle
>    in the garage; it exits forward to a free parking bay (or waits in the
>    approach lane if parking is full), fills with matching tourists and
>    departs when full. Fill all vehicles to win. After 15 seconds without
>    input, Auto Play on Idle demonstrates a level; tap the board to take over.
>    Restart and Vault are in the top bar; Settings is the gear icon.
> 3. Tap the left circle button on Home for Achievements, the centre music note
>    for the Soundtracker music player/playlist, the right trophy for
>    Leaderboards, and the "?" button on the row below for the three instruction
>    pages. The Leaderboards view has Free/Paid toggles and five stars-only tier
>    tabs; it reads Google Play Games rankings when signed in and falls back to
>    the local cumulative score when signed out or offline. Soundtracker opens a
>    retro three-deck player with a live spectrum, real EQ presets and a cached
>    playlist; it is optional and does not affect play-count rotation.
> 4. Open Settings (top-bar gear) to choose System, Light, Dark, C=64 or ZX
>    Spectrum theme, adjust Sound/Music and Font size, and toggle Auto Play on
>    Idle, Weather Effects and Auto-Resolve. The free edition's fresh-install
>    defaults are Sound 10%, Music 30%, Normal font, all three toggles on.
> 5. Tap the language flag in the top bar to switch between English, German,
>    Spanish and Brazilian Portuguese. The info icon opens About/Licenses.
> 6. Soundtrack tracks download from `https://api.logophilia.eu` only over a
>    validated unmetered connection and are cached offline; the game does not
>    require any soundtrack to play.
>
> Optional Google Play Games check: sign in to Google Play Games with an
> allowlisted tester account for Play Games project `501933055057` (the project
> is currently Draft, so testers must be added under Play Games services →
> Testers). Unlock an achievement by completing a level, and open
> Leaderboards/Free/Common to see the submitted cumulative score.

## Notes for store review

- Free edition: no ads, no in-app purchases, no consumable purchases, no
  subscriptions. **Logophilia Operator Galore** (`eu.logophilia.operator.galore`)
  is a separate one-time paid app, not an in-app purchase in this app.
- No sensitive runtime permissions: manifest declares only `INTERNET` and
  `ACCESS_NETWORK_STATE`. No location, camera, microphone, contacts, calendar,
  storage/media or advertising-ID permission is requested.
- Local progress and settings are stored in private app storage with Android
  cloud backup disabled (`android:allowBackup="false"`).
- Network use: Google Play Games Services (achievements/leaderboards),
  `https://api.logophilia.eu` (greeting, optional soundtrack downloads and
  free-edition announcements) and user-initiated external links. No developer
  analytics, crash reporting or advertising endpoint.
- The Play Games project `501933055057` is still **Draft** and must not be
  published until the release decision; achievements and leaderboards are
  configured and ready.
- Requires Android 7.0 (API 24) or newer.
- The Play Games integration degrades silently when no Play Games profile or
  network is available; the game never blocks access to gameplay because of
  Google Play Games.
