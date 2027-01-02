# Play Store submission materials — Logophilia Operator 0.0.3

This folder collects the assets needed to prepare a Google Play listing for
**Logophilia Operator** (`eu.logophilia.operator`), version **0.0.3 (versionCode
4)**, and its Play Games project **Logophilia Operator** (`501933055057`).
Everything here is based on Operator's own code and documentation and on
screen captures of the running free debug build on the API 36 Google Play emulator
(`medium_phone_36_play`, image `system-images;android-36;google_apis_playstore;x86_64`).

The paid edition **Logophilia Operator Galore**
(`eu.logophilia.operator.galore`) shares the same Play Games project and the
same achievement/leaderboard catalog. It is not yet present in Play Console;
its listing can reuse these materials with the Galore descriptions and
200-level copy.

## Contents

| Path | Purpose |
|---|---|
| `store-listing.md` | App identity, short/full description options, release notes and screenshot captions |
| `privacy-policy.md` | Privacy policy, hosted at https://logophilia.eu/operator/privacy/ |
| `data-safety.md` | Suggested answers and rationale for the Play Console Data safety form |
| `content-rating.md` | Suggested IARC content-rating answers and audience notes |
| `app-access-reviewer-notes.md` | App-access declaration and reviewer instructions (no account required) |
| `submission-checklist.md` | Ordered Play Console checklist, including artifact and technical notes |
| `graphics/app-icon-512.png` | 512×512 32-bit RGBA app icon — Frank headshot on the dark radial launcher background |
| `graphics/feature-graphic-1024x500.png` | 1024×500 24-bit RGB feature graphic (Bright Cobalt, Pearled Ivory, Rich Gold; “Hundreds of levels”, wordmark/title vertically centred) |
| `screenshots/features/phone-*.png` | 8-shot feature tour, 1080×1920 (9:16) RGB PNG, with designed frames |
| `screenshots/themes/phone-*.png` | 12 theme-showcase candidates across Light, Dark, C=64 and ZX Spectrum, 1080×1920 (9:16) RGB PNG |

## Screenshot design

All screenshots are composed in the app's own palette: Bright Cobalt dark
background (`#20324e`), Pearled Ivory text (`#f0e4d2`), Rich Gold accents
(`#c8b273`) and Cobalt borders (`#4c6e9e`), using the bundled JetBrains Mono
typeface. Each has a brand eyebrow, a gold view/theme pill, a headline and a
one-line description above the app screen, which sits inside a rounded cobalt
phone frame with a soft shadow. The same design runs across the series.

The emulator screens are 1080×2400 raw captures, scaled and framed into the
required 1080×1920 (9:16) Play Store format. The captures show seeded local
progress (saved/solved levels and unlocked achievements) so the achievements
and legendary level views are populated. The leaderboard capture shows the
in-app **local fallback row** because the emulator had no signed-in Google Play
Games profile at capture time; the same view shows live Play Games rankings
with the player highlighted/pinned once signed in. Re-capture that one screen
with a signed-in profile on the API 36 Google Play emulator before publishing
if live multiplayer rows are preferred. The project's emulator setup (image,
AVD, and commands) is documented in `AGENT.md` under **Android emulator (Play
Games testing)**.

## Choosing screenshots

Play accepts at most **8 phone screenshots** for the listing. There are two
series to choose from:

- **`screenshots/features/` — 8 captures.** A complete feature tour: Home,
  Legendary gameplay, Legendary level explorer, Achievements, Leaderboards,
  Settings (showing the fresh-install defaults: Sound 10%, Music 30%, Auto Play
  on, Weather Effects on, Auto-Resolve on), Light theme levels and C=64 levels.
  This is the recommended set to upload.
- **`screenshots/themes/` — 12 captures covering Light, Dark, C=64 and ZX
  Spectrum.** Each theme has Home, Legendary level explorer and Settings
  captures (plus a ZX Spectrum gameplay candidate), useful for swapping in
  retro-theme screenshots.

## Screenshots show

- Home with Frank and the circle buttons (Achievements, Soundtracker music note,
  Leaderboards on the extras row; Help centered on the row below). The existing
  screenshots predate the Soundtracker/Home-row update; re-capture before final
  release if desired.
- Legendary gameplay with the Better Call Frank billboard and the CRT garage.
- The legendary tier in the level explorer with the Font Awesome manuscript
  and car icons, stars-only tier tabs and populated scores.
- Achievements with unlocked rows first, locked greyscale icons after.
- Leaderboards with Free/Paid toggle, stars-only tier tabs and the highlighted
  player row (local fallback while signed out).
- Settings with the three centred toggles in one row (Auto Play on Idle,
  Weather Effects, Auto-Resolve), Music 30% and the five theme choices.
- Light, Dark, C=64 and ZX Spectrum palettes, including the Legendary set and
  Settings in each theme.

## Before submitting

- Contact/website/privacy-policy URL values are filled in `store-listing.md`
  and `privacy-policy.md`; the policy is hosted at
  https://logophilia.eu/operator/privacy/.
- Choose one short description, one full description and one release-notes
  option from `store-listing.md`; character counts are checked against Play's
  limits (the defaults are already uploaded to the Play Console draft).
- Review the declarations in `data-safety.md`, `content-rating.md` and
  `app-access-reviewer-notes.md`. They describe Operator's actual behaviour,
  including Google Play Games Services, but the developer is responsible for
  the final Play Console answers.
- Release **0.0.3** (`versionCode 4`) release artifacts are built, staged under
  `/home/Ed/Nextcloud-Logophilia/Logophilia.eu/Apps/Logophilia-Operator/`, and
  the free AAB was uploaded to Play Console internal testing with the native
  debug symbols. Paid Galore artifacts are staged; Galore is still not
  in Play Console.
- Upload the **Play AAB**, not a debug APK:
  `Logophilia.eu/Apps/Logophilia-Operator/LogophiliaOperator-0.0.3.aab`
  (see `submission-checklist.md` for details).
- Play Games project `501933055057` is still **Draft**. Its Properties fields
  are filled from these assets, but the project, achievements and leaderboards
  must not be published until the final release decision. Galore must still be
  linked to the Play Games project and its Android OAuth credential added.
- Operator is free with no ads and no in-app purchases. **Operator Galore** is
  a separate one-time paid edition with 200 levels (40 per tier); it is not an
  in-app purchase or subscription in the free app.
- The app icon uses Frank's headshot from `assets/app-icon.png`, matching the
  launcher icon. The feature graphic uses the same Frank headshot, the
  Logophilia wordmark, Bright Cobalt/Pearled Ivory/Rich Gold palette and the
  bundled JetBrains Mono typeface.

## Asset specifications checked

- **App icon:** 512×512 PNG, 32-bit RGBA, opaque background, 194 KB.
- **Feature graphic:** 1024×500 PNG, 24-bit RGB, no alpha, 314 KB.
- **Phone screenshots:** 1080×1920 PNG, 24-bit RGB, no alpha; 8 feature
  screenshots + 12 theme candidates; every file is well under Play's 8 MB
  per-screenshot limit.
