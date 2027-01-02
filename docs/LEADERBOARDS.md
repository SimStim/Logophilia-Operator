# Leaderboards

Editable source of truth for the Google Play Games Services leaderboard catalog, score rules and UI.

## Catalog

Ten shared Play Games leaderboards on project `501933055057`: five **Free** boards (cumulative over the canonical 100-level free subset) and five **Paid** boards (cumulative over the paid-exclusive 100-level subset in Galore). Both editions link to the same PGS project.

| Order | Key | Play Console name | Play Games ID |
| --- | --- | --- | --- |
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

Play Console configuration for all ten:

- Format: number, 0 decimal places, no custom units.
- Sort order: **largest first** (fixed once published).
- Tamper protection: on.
- Limits: unset (paid levels are added over time, so a tight upper bound would reject legitimate future cumulative scores).
- List order 1–10 as above.
- Icons: existing tier editor portraits (Free) and distinct bronze/gold-ring variants (Paid) for internal testing; final art deferred with listing assets.
- Status: Draft, **Ready to publish**; publishing waits for the Play Games project Properties fields.

IDs are mirrored in `data/leaderboard_ids.json` for the Android backend.

## Score definition: cumulative score per difficulty tier, split Free / Paid

`LeaderboardService` (`src/app/leaderboard_service.gd`) uses the canonical free-level marker `data/achievement_sets/free_levels.json` (also used by achievements):

- **Free boards** (`free_<tier>`): sum over active catalog levels in that tier whose `contentHash` is in the free-level marker — i.e. all free levels.
- **Paid boards** (`paid_<tier>`): for a paid player in Galore, the sum over **all levels of the paid edition** (the 100 free-subset levels + the 100 paid-exclusive levels), not just the paid-exclusive levels.
- Free build: its catalog is only the 100 free levels, so it submits to Free boards only; it can still view both Free and Paid boards (Paid is view-only, no local fallback score).
- Galore: a free-subset win updates both Free and Paid boards (because the paid total includes all levels); a paid-exclusive win updates Paid only. Players therefore compete with free players on equal footing on the 100-level Free boards, while Paid boards rank full paid-edition totals.
- Both editions always expose both Operator (internal `free`) and Galore (internal `paid`) leaderboards in the UI.
- Only levels in the active catalog are summed. Removed levels are excluded from newly computed totals; frozen orphan save records do not count.
- `Progression.best_score(level_id)` is the local headline best (clean best preferred over hinted best; if only hinted wins exist, the penalised hinted score counts).
- Vaulting a level awards no score, but vaulting lets the player continue to later levels; cumulative totals reward solving/vaulting across many levels rather than maxing one level.
- Demo/auto-play never submits scores.
- Submissions happen on real level wins for the affected board set/tier (only when the cumulative total improves) and resync all non-zero board totals on startup after save/catalog load. `PlayGamesBackend` queues calls until Play Games sign-in succeeds; Play Games ignores scores lower than the player's existing best and automatically provides daily/weekly/all-time variants.
- Play Games cannot decrease a player's best submitted score later. If a level is removed after release, local recomputation excludes it, but any already-submitted higher historical total remains on Play Games; resetting a published leaderboard is not normally available.

## In-app visualization

- The leaderboard view is opened from the Home HUD icon row circle button right of the centre Music note above the Press button (vertically aligned under the About top-menu icon; same circle style as the help button). The top app header stays free of achievement/leaderboard/music icons. The trophy icon is Font Awesome Free 7.3.1 Solid (`\uF091`) via `IconArt`, not generated artwork.
- `LeaderboardView` (`src/presentation/leaderboard_view.gd`) reuses the standard app layout template: app header on the title row, the persistent top menu row (**Vault / Levels / Flag / About / Settings**) always visible, and the app name acting as the Home target. There is no back button; navigation uses the top menu, title/Home target, and Android Back. Android Back still returns to the underlying screen/level without forfeiting it (timer/demo pauses while the leaderboard overlay is open and resumes on close).
- Content has a centered localized Leaderboards title, an always-visible **Operator / Galore** toggle in **both** editions (mapping to the internal `free` / `paid` board sets), five stars-only difficulty tabs matching the Level Explorer tab style (no text labels), and a ranking list for the selected board set/tier.
- The ranking list is fetched from Play Games Services: `PlayGamesBackend.request_leaderboard_scores(key)` calls native `loadTopScores(..., TimeSpan all-time, Collection public, 25)` and `loadPlayerScore(...)`, parses the `topScoresLoaded` / `scoreLoaded` / `currentPlayerLoaded` signals, and caches entries per leaderboard key. Rows show rank, player display name and score; the current player is highlighted, and if the public top list omits them their own Play Games score/rank is pinned on top (matched by player id or display name so the self row is never duplicated). When Play Games entries are available, only Play Games rows are shown. Only when no Play Games ranking data is available (offline/signed out/empty) does the player's local cumulative score appear as their own #1 fallback row on boards they can earn; an unscored Paid board in the free edition shows no local fallback. Local and Play Games rows are never mixed.
- Tapping a difficulty tab switches the ranking; switching Operator/Galore switches the board set and reloads. `LeaderboardService.show_leaderboard(board_set, tier)` / `PlayGamesBackend.show_leaderboard(key)` remains available for launching the native Play Games leaderboard UI when needed, but the in-app view fetches and renders rankings directly.

## No best single-level leaderboard

A best single-level leaderboard was intentionally omitted. Play Games has no visible comment/remark field on the standard leaderboard screen. The Android API supports an opaque `scoreTag` (up to 64 URI-safe characters) attached to a score submission, but it is metadata for validation/custom leaderboards and is **not shown** in the default Play Games leaderboard UI; the current Godot plugin also exposes only `submitScore(id, score)`. Showing the level name would require building a custom in-game leaderboard view that reads score tags, which is deferred.

## Internal testing / publication

- Play Games project `501933055057` is still Draft; achievements and all ten leaderboards are Draft / **Ready to publish**, and the only remaining publication blockers are the four Play Games **Properties** fields (description, game category, icon, feature graphic).
- Testers explicitly allowlisted under Play Games Services → Testers can access the unpublished PGS project (tester accounts propagate within a couple of hours; add yourself too). They also need a Play Games profile and a build from the internal test track signed with the registered credentials.
- Before public release, complete the Play Games Properties and publish the PGS project (and the achievement/leaderboard changes). The Paid edition (`eu.logophilia.operator.galore`) must also be added/linked to PGS project `501933055057` and have its Android OAuth credential added; until then only the free app is linked.
