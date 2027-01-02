# Play Store submission materials — Logophilia Operator

This folder contains store-listing copy, privacy/declaration notes, graphical assets and the Play Console checklist for **Logophilia Operator** (`eu.logophilia.operator`) and its paid edition **Logophilia Operator Galore** (`eu.logophilia.operator.galore`). Both share the Play Games project **Logophilia Operator** (`501933055057`).

## Contents

| Path | Purpose |
|---|---|
| `store-listing.md` | App identity, short/full descriptions, release-note options, screenshot captions and Galore listing copy |
| `privacy-policy.md` | Privacy policy hosted at https://logophilia.eu/operator/privacy/ |
| `data-safety.md` | Play Console Data safety answers and rationale |
| `content-rating.md` | Suggested IARC content-rating answers and audience notes |
| `app-access-reviewer-notes.md` | App-access declaration and reviewer instructions (no account required) |
| `submission-checklist.md` | Play Console publication checklist and current publication state |
| `graphics/app-icon-512.png` | 512×512 32-bit RGBA app icon — Frank headshot on dark radial background |
| `graphics/feature-graphic-1024x500.png` | 1024×500 24-bit RGB feature graphic (Bright Cobalt, Pearled Ivory, Rich Gold; “Hundreds of levels”) |
| `screenshots/features/phone-*.png` | 8-shot feature tour, 1080×1920 (9:16) RGB PNG with designed frames |
| `screenshots/themes/phone-*.png` | 12 theme-showcase captures across Light, Dark, C=64 and ZX Spectrum |

## Screenshot design

Screenshots are composed in the app palette: Bright Cobalt dark background (`#20324e`), Pearled Ivory text (`#f0e4d2`), Rich Gold accents (`#c8b273`) and Cobalt borders (`#4c6e9e`), using JetBrains Mono. Each has a brand eyebrow, a gold view/theme pill, a headline and a one-line description above an emulator capture inside a rounded cobalt phone frame with a soft shadow.

The captures came from the API 36 Google Play emulator and show seeded local progress. Refresh captures from the current build before final publication if UI or copy has changed; the leaderboard capture shows the signed-out local fallback row unless re-captured with a signed-in Play Games profile.

## Choosing screenshots

Play accepts at most **8 phone screenshots** for the listing.

- **`screenshots/features/` — 8 captures (recommended set):** Home, Legendary gameplay, Legendary level explorer, Achievements, Leaderboards, Settings, Light-theme levels and C=64 levels. Settings shows the fresh-install defaults: Sound 10%, Music 30%, Auto Play on, Weather Effects on, Auto-Resolve on.
- **`screenshots/themes/` — 12 theme captures:** Light, Dark, C=64 and ZX Spectrum views (Home, Legendary level explorer, Settings, plus ZX gameplay), useful for swapping in retro-theme screenshots.

## Screenshots show

- Home with Frank, the HUD icon row (Achievements, Music note, Leaderboards), Press button and Help.
- Legendary gameplay with the Better Call Frank billboard and CRT garage.
- Level explorer with tier tabs, manuscript/car icons and populated scores.
- Achievements with unlocked rows first and locked rows in greyscale.
- Leaderboards with Operator/Galore toggle, stars-only tier tabs and player row / local fallback when signed out.
- Settings with the three centered toggles (Auto Play on Idle, Weather Effects, Auto-Resolve), volume sliders and five themes.
- Light, Dark, C=64 and ZX Spectrum palettes.

## Before publishing

- Confirm contact details (`eduard.pech@logophilia.eu`, `https://logophilia.eu/operator/`), privacy policy URL and final descriptions/release notes from `store-listing.md`.
- Review `data-safety.md`, `content-rating.md` and `app-access-reviewer-notes.md`; the developer is responsible for final Play Console answers.
- Build fresh signed AABs/APKs for both editions and refresh screenshots if the UI has changed since capture.
- Galore must be created in Play Console, linked to Play Games project `501933055057`, and given its Android OAuth credential.
- Play Games project/catalog publication and Play Store publication are separate Play Console actions; see `submission-checklist.md`.

## Asset specifications checked

- **App icon:** 512×512 PNG, 32-bit RGBA, opaque background.
- **Feature graphic:** 1024×500 PNG, 24-bit RGB, no alpha.
- **Phone screenshots:** 1080×1920 PNG, 24-bit RGB, no alpha; every file is below Play's 8 MB per-screenshot limit.
