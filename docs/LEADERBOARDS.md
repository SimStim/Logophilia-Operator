# Leaderboards

Operator and Operator Galore share ten Google Play Games leaderboards on project **Logophilia Operator** (`501933055057`). Five internal `free_*` boards cover the Operator/free level set; five internal `paid_*` boards cover the complete Galore set. The frozen key → Play Games ID map is mirrored in `data/leaderboard_ids.json` for the Android backend.

## Catalog

| Order | Key | Play Console name | Play Games ID |
| ---: | --- | --- | --- |
| 1 | `free_common` | Common (Free) | `CgkI0biq7M0OEAIQIw` |
| 2 | `free_uncommon` | Uncommon (Free) | `CgkI0biq7M0OEAIQJA` |
| 3 | `free_rare` | Rare (Free) | `CgkI0biq7M0OEAIQJQ` |
| 4 | `free_epic` | Epic (Free) | `CgkI0biq7M0OEAIQJg` |
| 5 | `free_legendary` | Legendary (Free) | `CgkI0biq7M0OEAIQJw` |
| 6 | `paid_common` | Common (Paid) | `CgkI0biq7M0OEAIQKA` |
| 7 | `paid_uncommon` | Uncommon (Paid) | `CgkI0biq7M0OEAIQKQ` |
| 8 | `paid_rare` | Rare (Paid) | `CgkI0biq7M0OEAIQKg` |
| 9 | `paid_epic` | Epic (Paid) | `CgkI0biq7M0OEAIQKw` |
| 10 | `paid_legendary` | Legendary (Paid) | `CgkI0biq7M0OEAIQLA` |

Play Console configuration: number format, 0 decimal places, no custom units; sort largest first; tamper protection on; no score limit (levels may be added over time); list order as above. Internal board naming keeps `Free` / `Paid` in Play Console; the in-app toggle shows the game names **Operator** / **Galore**.

## Score definition: cumulative score per difficulty tier

`LeaderboardService` (`src/app/leaderboard_service.gd`) uses the generated free-level marker `data/achievement_sets/free_levels.json` (same marker as achievements) and the active level catalog:

- **Operator boards** (`free_<tier>`): sum of `Progression.best_score(level_id)` over active catalog levels in that tier whose `contentHash` is in the free-level marker.
- **Galore boards** (`paid_<tier>`): for a paid player in Galore, sum over **all active levels of the paid edition** in that tier (free subset + paid-exclusive levels), not only paid-exclusive levels.
- In the free build the catalog contains only free levels, so it submits to Operator boards only; it can still view Galore boards (view-only, no local score). In Galore a free-level win updates both Operator and Galore boards; a paid-exclusive win updates Galore only.
- **Only active catalog levels count.** Removed levels drop out of recalculated totals; frozen orphan save records do not count. Vaulting awards no score itself; solving and continuing to play raises cumulative totals.
- `Progression.best_score` prefers clean bests over hinted bests; if only hinted wins exist, the penalised hinted score counts. Demo/auto-play never submits.
- Submissions happen on real wins for the affected board set/tier when the cumulative total improves, and non-zero totals resync on startup after save/catalog load. `PlayGamesBackend` queues calls until Play Games sign-in succeeds; Play Games ignores lower scores and provides daily/weekly/all-time variants. Removed levels can leave a previously submitted higher historical total on Play Games; published leaderboards cannot normally be reset.

## In-app view

- Opened from the Home HUD icon row: Leaderboards button right of Music, above Press; aligned under the About top-menu icon. Trophy icon is Font Awesome Free 7.3.1 Solid via `IconArt`.
- `LeaderboardView` uses the standard app header/top menu (Vault / Levels / Flag / About / Settings; app title Home; no back button). Android Back returns to the underlying screen/level without forfeiting an active run; timer/demo pauses while the overlay is open and resumes on close.
- Content: centered localized title, always-visible **Operator / Galore** toggle in both editions (mapping to internal `free` / `paid` sets), five stars-only difficulty tabs, and the selected ranking panel.
- Rankings come from Play Games Services via `PlayGamesBackend`: `loadTopScores` all-time/public (25 entries) and `loadPlayerScore`, cached per board key. Rows show rank, display name and score; the current player is highlighted. If the public top list omits the player, their Play Games self score/rank is pinned on top. Self matching checks known player IDs, display name and rank+score fallback so the self row is never duplicated even when Play Games reports different player-ID formats or profile/score signals arrive out of order.
- When Play Games ranking entries are available, only Play Games rows are shown. Only when no Play Games data is available (offline/signed out/error/empty) does the local cumulative score appear as the player's own #1 fallback row on boards they can earn; an unscored Galore board in the free edition shows no local fallback. Local and Play Games rows are never mixed.
- Tapping a difficulty tab reloads that ranking; switching Operator/Galore switches the board set and reloads. `LeaderboardService.show_leaderboard` / `PlayGamesBackend.show_leaderboard` remain available for the native Play Games UI, while the in-app view renders rankings directly.

## Design note: no best single-level leaderboard

A best single-level leaderboard is intentionally not included. Play Games has no visible comment/remark field in its standard leaderboard UI, and the current plugin exposes only `submitScore(id, score)`; showing level names would require a custom score-tag UI or separate server, outside the current design.
