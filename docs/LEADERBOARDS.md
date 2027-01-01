# Leaderboards

Editable source of truth for the Google Play Games Services leaderboard catalog.

## Catalog

Five shared Play Games leaderboards (both free and Galore editions use the same PGS project `501933055057`), named simply after the difficulty tier:

| Order | Key | Play Console name | Play Games ID |
| --- | --- | --- | --- |
| 1 | `common` | Common | `CgkI0biq7M0OEAIQIw` |
| 2 | `uncommon` | Uncommon | `CgkI0biq7M0OEAIQJA` |
| 3 | `rare` | Rare | `CgkI0biq7M0OEAIQJQ` |
| 4 | `epic` | Epic | `CgkI0biq7M0OEAIQJg` |
| 5 | `legendary` | Legendary | `CgkI0biq7M0OEAIQJw` |

Play Console configuration for all five:

- Format: number, 0 decimal places, no custom units.
- Sort order: **largest first** (fixed once published).
- Tamper protection: on.
- Limits: unset (paid levels are added over time, so a tight upper bound would reject legitimate future cumulative scores).
- List order: Common, Uncommon, Rare, Epic, Legendary.
- Icons: existing tier editor portraits (internal testing art); final art deferred with listing assets.
- Status: Draft, **Ready to publish**; publishing waits for the Play Games project Properties fields.

IDs are mirrored in `data/leaderboard_ids.json` for the Android backend.

## Score definition: cumulative score per difficulty tier

`LeaderboardService` (`src/app/leaderboard_service.gd`) computes each tier's score as:

```text
sum over active catalog levels in that tier of Progression.best_score(level_id)
```

- Only levels in the active edition catalog are summed. Removed levels are excluded from newly computed totals; frozen orphan save records do not count.
- `best_score()` is the local headline best (clean best preferred over hinted best; if only hinted wins exist, the penalised hinted score counts).
- Vaulting a level awards no score, but vaulting lets the player continue to later levels; cumulative totals reward solving/vaulting across many levels rather than maxing one level.
- Demo/auto-play never submits scores.
- Submissions happen on real level wins for that tier (only when the cumulative total improves) and resync all non-zero tier totals on startup after save/catalog load. The backend queues calls until Play Games sign-in succeeds; Play Games ignores scores lower than the player's existing best and automatically provides daily/weekly/all-time variants.
- Play Games cannot decrease a player's best submitted score later. If a level is removed after release, local recomputation excludes it, but any already-submitted higher historical total remains on Play Games; resetting a published leaderboard is not normally available.

## No best single-level leaderboard

A sixth "best single-level score" leaderboard was intentionally omitted. Play Games has no visible comment/remark field on the standard leaderboard screen. The Android API supports an opaque `scoreTag` (up to 64 URI-safe characters) attached to a score submission, but it is metadata for validation/custom leaderboards and is **not shown** in the default Play Games leaderboard UI; the current Godot plugin also exposes only `submitScore(id, score)`. Showing the level name would require building a custom in-game leaderboard view that reads score tags, which is deferred.
