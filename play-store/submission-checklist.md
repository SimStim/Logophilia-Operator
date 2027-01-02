# Play Console submission checklist — Logophilia Operator 0.0.3

## Current upload state (1 January 2027)

- **Play Console internal testing release:** **4 (0.0.3)** created, uploaded and
  released on 1 January 2027; status **Available to internal testers** (not
  reviewed). Free AAB `LogophiliaOperator-0.0.3.aab` (41 MB), release notes
  0.0.3 option 1, and native debug symbols `native-debug-symbols.zip` (796 MB)
  uploaded for bundle 4 (0.0.3). Production remains inactive; Galore is not yet
  in Play Console.
- **Release artifacts staged** in
  `/home/Ed/Nextcloud-Logophilia/Logophilia.eu/Apps/Logophilia-Operator/`:
  `LogophiliaOperator-0.0.3.{aab,apk}` and
  `LogophiliaOperator-paid-0.0.3.{aab,apk}`; R8 mappings remain beside the
  build artifacts in `build/`. The Godot native debug symbols are unchanged
  from 0.0.2 (same Godot 4.8 engine build), so no new 0.0.3 copy is staged;
  reuse the existing `LogophiliaOperator-0.0.2-debug-symbols.zip` in the Apps
  folder (the staging script only writes a new copy when the symbols change).
- **Play Console free store listing:** saved as **Draft** — app name
  `Logophilia Operator`, short description option 1, full description option A,
  app icon `app-icon-512.png`, replacement feature graphic
  `feature-graphic-1024x500.png` (“Hundreds of levels”, wordmark/title
  vertically centred), and all eight `screenshots/features/` phone screenshots
  in order `phone-01` … `phone-08`. Nothing was published.
- **Play Games project `501933055057` Properties:** description (2,872 chars),
  category `Puzzle`, app icon and the replacement feature graphic saved. The
  project still shows **Draft**; Configuration, Achievements and Leaderboards
  all show **Ready to publish**. Publish was not clicked.
- **Play Console App content:** privacy policy URL
  `https://logophilia.eu/operator/privacy/` saved (site verified live); change
  awaits sending for review in Publishing overview.
- **Play Console Store settings:** app category `Game → Puzzle` saved (draft;
  not sent for review). Store Listing contact details were left unchanged
  because that dialog only offers **Save and publish**; use
  `eduard.pech@logophilia.eu` and `https://logophilia.eu/operator/` when ready.
- **Still to do before public release:** complete the remaining App content
  declarations; create and link `Logophilia Operator Galore`; final production
  release approval before promoting from internal testing or publishing the
  store listing / Play Games project.

## Artifacts

- **Free edition package:** `eu.logophilia.operator`; current source version
  `0.0.3` (`versionCode 4`).
- **Paid edition package:** `eu.logophilia.operator.galore` (Logophilia
  Operator Galore); same version settings. It is **not yet present in Play
  Console** and must be created/linked to the Play Games project separately.
- Build the Play AABs after the latest UI changes with:

  ```sh
  GODOT=/tmp/opencode/godot/Godot_v4.8-stable_linux.x86_64 tools/build_release.sh android-free aab build/operator-free-release.aab
  GODOT=/tmp/opencode/godot/Godot_v4.8-stable_linux.x86_64 tools/build_release.sh android-paid aab build/operator-paid-release.aab
  ```

  Confirm the final version name/version code before building; current
  `build/operator-free-release.aab` and `build/operator-paid-release.aab`
  (0.0.3 / 4) are the release artifacts built for this cut.
- Signing: release/upload key from the git-ignored `keystore.properties`
  (`operator-release.keystore`, alias `operator`). R8 mapping is copied beside
  each AAB; official Godot native debug symbols zip is copied beside the AAB
  for Play Console upload.
- Technical gates checked on the current build setup:
  - `minSdk 24` (Android 7.0+), `targetSdk 36` (meets Play's API 36+ gate),
    `compileSdk 36`.
  - Manifest declares only `INTERNET` and `ACCESS_NETWORK_STATE`;
    `android:allowBackup="false"`; no `REQUEST_INSTALL_PACKAGES`.
  - Play Games metadata `com.google.android.gms.games.APP_ID` is present and
    resolves to project `501933055057`; Android exports package the Play Games
    plugin.
  - Native library `libgodot_android.so` `LOAD` segments are 16 KB-aligned
    (`0x4000`), and the debug APK passes 16 KB zipalign verification
    (`zipalign -c -P 16 -v 4`).
  - Free/paid isolation scan passes in `tools/build_release.sh`
    (`tools/scan_artifact.py`).
  - Latest local suites: core 13,615 checks and UI 9,309 checks, 0 failures.

## Play Console — App content

Complete each section for the free app (`4971979729557200900`):

- [x] **Privacy policy:** hosted at
  `https://logophilia.eu/operator/privacy/`; URL saved in Play Console App
  content (change saved, not published).
- [ ] **App access:** select "All functionality available without special
  access"; optionally paste `app-access-reviewer-notes.md`.
- [ ] **Ads:** No ads.
- [ ] **Content rating:** complete the IARC game/puzzle questionnaire using
  `content-rating.md`; apply the resulting rating.
- [ ] **Target audience and content:** choose general/13+ audience, not
  Families unless deliberately targeting children; confirm not designed for
  children.
- [ ] **Data safety:** use `data-safety.md`. Answer **Yes** for data processed
  through Google Play Games Services (gamer identity/User IDs, achievements/
  scores, SDK diagnostics/analytics); no developer server, no ads/analytics,
  HTTPS in transit, deletion via Google Play Games/Google Account and
  uninstall for local data.
- [ ] **Government app:** No.
- [ ] **Financial features / Health / VPN / other declarations:** No (see
  `content-rating.md`).
- [ ] **News app / COVID / other declarations:** not applicable.
- [ ] **Play Games services:** project `501933055057` is linked to the free
  app; Galore still needs linking.

## Play Console — Store listing (uploaded as draft; not published)

- [x] **App name:** `Logophilia Operator` (19 chars; short alternative
  `Operator`).
- [x] **Short description:** option 1 from `store-listing.md` (or another
  option; ≤80 chars).
- [x] **Full description:** option A from `store-listing.md` (≤4000 chars).
- [x] **App icon:** `graphics/app-icon-512.png` (512×512, 32-bit RGBA, Frank
  headshot on the dark radial launcher background).
- [x] **Feature graphic:** `graphics/feature-graphic-1024x500.png` (1024×500,
  24-bit RGB, Frank headshot + Logophilia wordmark + Operator copy).
- [x] **Phone screenshots:** upload the eight files in
  `screenshots/features/` in order (`phone-01-home-dark.png` …
  `phone-08-levels-c64.png`), 1080×1920 PNG RGB. `screenshots/themes/` holds
  12 alternative theme captures if you prefer swapping in more retro/light
  views.
- [x] **Category:** Games → Puzzle saved in Play Console Store settings
  (saved as draft; not sent for review).
- [ ] **Contact details:** use `eduard.pech@logophilia.eu` and
  `https://logophilia.eu/operator/` in Store settings → Store Listing contact
  details. Deliberately not saved yet because that dialog requires
  **Save and publish**; apply when ready to publish the listing.
- [x] **Release notes / What's new:** 0.0.3 option 1 used in internal testing
  release 4 (≤500 chars).
- [x] **English (default) language:** app name and descriptions filled.
- [x] **Save as draft** — not published.

## Play Games project `501933055057` (Logophilia Operator)

Status: **Draft** — do not publish the project/achievements/leaderboards
until the release decision is made.

- [x] **Properties — display name:** `Logophilia Operator`.
- [x] **Properties — description:** pasted the recommended full description
  from `store-listing.md` (2,872 chars).
- [x] **Properties — game category:** `Puzzle`.
- [x] **Properties — game icon:** uploaded `graphics/app-icon-512.png` (same
  as the Play app icon).
- [x] **Properties — feature graphic:** uploaded
  `graphics/feature-graphic-1024x500.png` (24-bit PNG, 1024×500).
- [x] **Save changes** on Properties. Configuration, Achievements and
  Leaderboards show **Ready to publish**; the project remains **Draft** — no
  Publish click.
- [ ] **Galore:** create `eu.logophilia.operator.galore` in Play Console, link
  it to project `501933055057`, and add its Android OAuth credential.
- [x] **Testers:** `indologie@gmail.com` (and developer account
  `vidyapitha@proton.me`) allowlisted in Play Games services → Testers;
  testers need a Play Games profile to access the Draft project's
  achievements/leaderboards before publication.

## Testing and rollout

- [x] Upload the rebuilt free AAB to the internal testing track (release
  4 / 0.0.3) with the native debug symbols; do not publish to production yet.
- [ ] Install the Play-signed build on a device with a Google Play Games
  profile: verify sign-in, achievements unlocking, leaderboard submissions and
  rankings, own-row highlight/pinning, Free/Paid toggles and stars-only tabs.
- [ ] Verify signed-out/offline behaviour: local fallback leaderboard row,
  local achievements progress, offline gameplay and cached soundtrack.
- [ ] Check Play Console pre-launch report and policy status.
- [ ] Review that the eight uploaded screenshots, icon and feature graphic
  render correctly in the listing preview.
- [ ] Promote/publish only after the explicit final release decision.

## Known notes

- Operator (`eu.logophilia.operator`) is free with no ads and no in-app
  purchases. Operator Galore is a separate paid app, not an IAP.
- Release 0.0.3 artifacts are built and staged; the free AAB is released on
  internal testing. Paid Operator Galore artifacts are staged only (not yet in
  Play Console).
- `phone-05-leaderboards-dark.png` was captured before a Google Play Games
  profile was signed in, so it shows the local fallback row rather than live
  multiplayer rows. Re-capture on the API 36 Google Play AVD
  `medium_phone_36_play` (`system-images;android-36;google_apis_playstore;x86_64`)
  after signing in if desired; it is not a functional defect. See `AGENT.md`
  under **Android emulator (Play Games testing)** for the standard image,
  setup, and launch commands.
- Google Play Games Services uses Google's servers; see `data-safety.md` and
  `privacy-policy.md`. The developer does not operate an account server.
- Soundtrack sync is gated to validated unmetered connections and is optional;
  the game remains playable offline.
