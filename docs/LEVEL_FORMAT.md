# Operator — Level Data Format v2

**Status:** `schemaVersion = 2`, `rulesVersion = 2` (provisional for the event-driven boarding and FIFO approach-lane revision). Format unchanged; runtime/core boarding uses the event-driven SQ/WA transition plus approach FIFO (`BoardingModel`). Current `data/levels/free/` and `data/levels/paid/` files are temporary development content; their proofs are not CI-gated, and the final campaign will be regenerated/proven after the generator is locked down. Levels live under edition-specific sets, indexed by `data/packs/free.json` and `paid.json` in five balanced ARPG tiers Common/Uncommon/Rare/Epic/Legendary; current dev sets follow the initial-launch 1:2 free:paid policy with 200 paid levels (`level-0001`…`level-0200`, 40 per tier) and 100 free levels (every 2nd indexed level starting at `level-0001`, 20 per tier). Any new levels generated in the future go to the paid edition first/only. Content bands: `waitingSlots` 2–30 (UI splits >14 into two rows inside the same height; generator ranges common 10–14, uncommon 12–18, rare 16–22, epic 20–26, legendary 24–30), `parkingBays` 4–7; capacities car 4, minibus 8, coaster 12, long bus 16, double-decker 24. Single-row 45° terminal/lane/waiting row are presentation-only.

---

## 1. Design principles

- **Self-contained gameplay data.** A level file plus the vehicle-type table contains everything the rules engine needs. Art/theme metadata is separate from logical blocking.
- **Oriented geometry drives blocking.** Each vehicle has an oriented rectangular footprint and facing angle in a rectangular garage design space. Its single forward exit corridor is the sweep of that footprint along its facing angle to the garage boundary. `exitPaths` records the exact blocker set derived from that geometry; the validator recomputes and verifies it.
- **Solver fields are build artefacts.** `solver`, `contentHash` and difficulty metrics are written by tooling and verified again in CI. The runtime rules never trust them to decide legality.
- **Immutable IDs / content identity.** A shipped level is never edited in place. Any gameplay data change produces a new `contentHash` and requires re-verification. Local saves and future leaderboard entries are keyed by `contentHash`, not by `id`/filename, so renumbering/retitling/re-tiering preserves records and old records for changed/removed content remain frozen under their old hash.
- **No hidden counts in presentation.** Numeric totals in the file are internal data and must never leak into the in-play HUD.
- **Theme-independent colours.** Levels refer only to logical colour IDs. Themes map those IDs to display colours and symbols; the level does not know which theme is active.

---

## 2. File locations and naming

- Levels live under edition-specific directories: `data/levels/free/<id>.json` and `data/levels/paid/<id>.json` (paid is the full indexed pool; free is the initial-launch 1:2 subset; future generated levels go to paid first/only).
- IDs are lowercase kebab-case and stable; the current indexed sets use sequential generic IDs `level-0001`…`level-0200` for paid and every 2nd ID (`level-0001`, `level-0003`, … `level-0199`) for free (difficulty is stored in `tier`, not encoded in filenames).
- Level packs are ordered manifests under `data/packs/<pack>.json`: currently `free.json` (base pack) and `paid.json` (marked `paidOnly`, superset of free levels). Free and paid editions use different pack manifests and `levelsDir` directories, not different level formats. Shared `src/app/level_pack.gd` discovers manifests dynamically and `src/app/level_catalog.gd` resolves the active manifest's `levelsDir`; free exports physically omit the paid manifest and `data/levels/paid/**`, paid exports omit the free manifest and `data/levels/free/**`.
- Vehicle type definitions live in `data/vehicle_types.json` (art + capacity class: frozen types car, minibus, coaster, long bus and double-decker).
- Offline placement helper: `tools/layout_generator.gd` procedurally places vehicle footprints at arbitrary integer angles, checks non-overlap/bounds, derives `exitPaths` and filters for the peeling invariant. Generated or manually edited poses still pass the normal validator and solver.
- Content tooling: `tools/generate_levels.php` (default `--out-dir=data/levels/paid`) + persistent `tools/rules_bridge.gd` sample candidates from `tools/generator_ranges.json`, build/solve them with `tools/level_pipeline.gd`/`layout_generator.gd` and the canonical core rules/solver; `tools/index_levels.php` reads the paid pool, sorts by `baseScore` into equal ~20% Common/Uncommon/Rare/Epic/Legendary tiers, renumbers the paid set in place, writes the free subset (stride 10, starting at index 0), and updates both pack manifests with ordered IDs and `levelsDir` (saves/leaderboards follow `contentHash`, so surviving levels keep records; removed levels' records stay frozen/inert).
- Active theme tokens live in `src/themes/default_palette.gd` (System, Light Pearled Ivory, Dark Bright Cobalt, C=64 exact Pepto, ZX Spectrum exact palette; default System) and map logical colour IDs to display colours/shapes without changing level data.

---

## 3. Top-level schema

| Field | Type | Required | Description |
| --- | --- | --- | --- |
| `schemaVersion` | int | yes | Format version; `2` for this format. |
| `rulesVersion` | int | yes | Gameplay rules version; `2` for oriented-garage rules. |
| `id` | string | yes | Stable lowercase kebab-case level ID. |
| `title` | string | yes | Internal/debug title for editors, packs and QA. Not shown during play. |
| `tier` | string | yes | ARPG difficulty tier: `common`, `uncommon`, `rare`, `epic` or `legendary`. |
| `colors` | string[] | yes | Logical colour IDs used in this level, in canonical order. |
| `garage` | object | yes | Rectangular garage camera-viewport design space: `{"width": int, "height": int}`, both positive. Footprints must lie inside this rectangle; forward corridors sweep to its boundary. |
| `feed` | object | yes | Queue definitions and feed pattern. |
| `waitingSlots` | int | yes | `W`, number of waiting slots. Content band: 2–30 (two-row UI above 14). Generator template specs accept an int or inclusive `[min, max]` range and currently use overlapping per-tier ranges across 10–30 (common 10–14, uncommon 12–18, rare 16–22, epic 20–26, legendary 24–30). |
| `parkingBays` | int | yes | `P`, number of parking bays. Frozen content band: 4–7. |
| `vehicles` | object[] | yes | All vehicles in the level. |
| `contentHash` | string | shipped | Canonical hash of gameplay-relevant level data + `rulesVersion`. Generated by tooling. |
| `solver` | object | shipped | Proof, witness and difficulty metrics generated offline. |

### 3.1 `feed`

| Field | Type | Description |
| --- | --- | --- |
| `pattern` | int[] | Non-empty cyclic list of **preferred** queue indices (see GAME_RULES §2.1). |
| `queues` | string[][] | One array per queue; each array lists tourist colour IDs from front/next to back. All queues must be non-empty. |

The feed stream is not stored in the shipped file; it is deterministically derived from `feed` at load time. Each draw uses the next pattern entry; if that preferred queue is empty, queues are scanned in cyclic index order until a non-empty one is found. The merged stream length is the total number of tourists `N`.

### 3.2 `vehicles[]`

| Field | Type | Description |
| --- | --- | --- |
| `id` | string | Unique non-empty vehicle ID, e.g. `v0`. Stable within the level. |
| `type` | string | Vehicle type ID from `data/vehicle_types.json` (art + capacity class). |
| `color` | string | Logical colour ID; must be listed in `colors`. |
| `capacity` | int | Seats. Must equal the capacity for `type` in the type table. |
| `pose` | object | Oriented garage footprint: `x`, `y`, `angle`, `length`, `width`. See below. |
| `exitPaths` | string[] | Flat list of every other garage vehicle whose footprint intersects this vehicle's forward swept corridor. Empty array = initially clear corridor. |

**`pose` fields**

| Field | Type | Description |
| --- | --- | --- |
| `x`, `y` | int | Footprint center in garage design coordinates (integers; no grid required). |
| `angle` | int | Facing angle in degrees, `0..359`. `0` points screen right/east; angles increase clockwise in screen coordinates (`90` = down, `180` = left, `270` = up). The bus moves forward along this angle only. |
| `length` | int | Positive footprint length along the facing angle. |
| `width` | int | Positive footprint width perpendicular to the facing angle. |

The footprint is the oriented rectangle centered at `(x, y)`, rotated by `angle`, with half-extents `length/2` along the heading and `width/2` across. It must lie fully inside the `garage` rectangle; footprints of different vehicles must not overlap or touch.

**Forward corridor / `exitPaths` semantics**

- Each vehicle has exactly one forward corridor: the convex swept region of its oriented footprint translated forward along `angle` from distance 0 until it leaves the garage rectangle.
- Another vehicle blocks the corridor iff its oriented footprint intersects that swept region (closed polygon intersection; boundary contact counts). Arbitrarily many vehicles may block one corridor.
- Removing a vehicle can only clear corridors, never add blockers. Peeling repeatedly removes unblocked vehicles; every vehicle must be removed (equivalently, each non-empty remaining subset has at least one unblocked vehicle). With one forward corridor per vehicle this is the blocker DAG acyclicity condition.
- `exitPaths` must equal the set of intersecting blockers computed from the poses. Order inside the array is not gameplay-significant; the validator compares sets while rejecting duplicates, self-references and unknown IDs. Tooling writes blockers in level vehicle order.
- `length`/`width` are footprint data, not necessarily the same numbers used to draw art; renderers scale the pose into the garage viewport.

### 3.3 `solver`

| Field | Type | Description |
| --- | --- | --- |
| `solvedWithRulesVersion` | int | Rules version used for this proof. Must equal `rulesVersion` (`2`). |
| `winnable` | bool | Must be `true` for every shipped level. |
| `witness` | string[] | Full vehicle dispatch order that wins from the initial state under normal single-dispatch rules. Replayed by the engine in CI. |
| `solutionFormat` | string | Stored-proof cut format: `"losing_indices_v1"` or `"vehicle_indices_v1"`. |
| `allWinnable` | bool | True iff `metrics.losingStates == 0`; the losing-condition cut is empty and any legal move wins. |
| `solutions` | array | The single stored result set for `solutionFormat`: for `"losing_indices_v1"` the complete minimal losing-prefix vehicle-index antichain (empty for `allWinnable`); for `"vehicle_indices_v1"` the complete winning full vehicle-index sequences. |
| `solutionCount` | string | Exact count of winning dispatch sequences as a decimal string, or the configured cap value when `solutionCountCapped` is true (default validation/tooling cap: `1000000`). |
| `solutionCountCapped` | bool | True if counting stopped at the configured cap. Allowed for `allWinnable` levels and for non-all-winnable `losing_indices_v1` levels (the losing cut is independent of the solution count); rejected for non-all-winnable `vehicle_indices_v1` levels. |
| `metrics` | object | Difficulty/search statistics from the exact solver. |

The offline generator enumerates both the complete winning sequence set and the complete minimal losing-prefix cut (each capped by the same `--max-solutions` limit) and stores the smaller complete cut in `solutions`; `solutionFormat` identifies which one it is. Losing conditions cut losing subtrees at their first unwinnable dispatch: a run is doomed exactly when its dispatch prefix extends one, while reaching an internal trie node is still winning and diverging from the trie is safe. A level whose shrinking cut exceeds the cap on both sides is rejected, never truncated. Older proofs without `solutionFormat`/`solutions` remain valid legacy proofs and are checked by exact solver recomputation.

Metrics keys (written by tooling; the validator requires every key below to be present and equal to a fresh recomputation; unknown extra keys are allowed):

| Key | Meaning |
| --- | --- |
| `legalFirstMoves` | Legal dispatches in the initial state. |
| `winningFirstMoves` | Initial legal dispatches that leave a winnable state. |
| `losingFirstMoves` | Initial legal dispatches that leave an unwinnable state. |
| `reachableStates` | Distinct reachable canonical states explored from the initial state. |
| `winningStates` | Reachable states from which a win is still possible. |
| `losingStates` | Reachable non-won states from which no win is possible (includes terminal deadlocks). |
| `decisionStates` | Winnable, non-terminal reachable states with at least one legal dispatch. |
| `forcedStates` | Decision states with exactly one winning legal dispatch. |
| `trapStates` | Decision states with at least one losing legal dispatch. |
| `autoFinishStates` | Reachable ongoing states that satisfy the auto-finish condition (all remaining garage vehicles unblocked and free bays ≥ garage count). |
| `maxSolutionDepth` | Maximum number of dispatches in a winning sequence (always the vehicle count when every vehicle must be dispatched). |

`metrics` may grow in later schema versions; unknown extra keys are allowed.

### 3.4 `data/vehicle_types.json` (frozen)

Frozen capacity table (schema unchanged):

```json
{
  "schemaVersion": 1,
  "types": {
    "car": { "capacity": 4 },
    "minibus": { "capacity": 8 },
    "coaster": { "capacity": 12 },
    "long_bus": { "capacity": 16 },
    "double_decker": { "capacity": 24 }
  }
}
```

The validator loads this table and requires each vehicle's `type` to exist and its `capacity` to match. Capacities are frozen for the current content pipeline: car 4, minibus 8, coaster 12, long bus 16, double-decker 24 (double-decker remains the candidate top class to validate in playtests). Changing a capacity requires re-validating every affected level and updating its `contentHash`; rules-semantics changes still require a `rulesVersion` bump.

### 3.5 Pack manifests

`data/packs/<id>.json` files are ordered level indexes:

| Field | Type | Description |
| --- | --- | --- |
| `schemaVersion` | int | `1` for pack manifests. |
| `id` | string | Stable pack ID (`free`, `paid`). |
| `title` | string | Internal/store-facing pack title. |
| `priority` | int | Optional active-pack priority (default `0`); the highest-priority manifest present in the artifact is active (free artifact ships only `free.json` priority 0; paid artifacts ship `paid.json` priority 10). |
| `paidOnly` | bool | Optional; true only on paid-edition manifests. |
| `levelsDir` | string | Optional `res://` directory resolving `levels` files (`res://data/levels/free` / `res://data/levels/paid`); defaults to `res://data/levels` when omitted. |
| `levels` | string[] | Ordered level IDs; each must resolve to `<levelsDir>/<id>.json`. |

Free artifacts bundle only `data/packs/free.json` and `data/levels/free/**`; paid artifacts bundle only `data/packs/paid.json` and `data/levels/paid/**` (each excludes the other edition's manifest and directory). The current dev sets have 100 free levels (every 2nd indexed level, initial-launch 1:2 free:paid split) and all 200 paid levels; any new levels generated in the future are paid-first/only, and final campaign sets will be regenerated after the generator is locked. Paid build-isolation placeholder fields live only in the paid manifest/isolated `src/paid/**` tree and are scanned out of free artifacts by `tools/scan_artifact.py`.

### 3.6 `contentHash` canonicalisation

`contentHash` is the SHA-256 hex digest (lowercase) of a canonical JSON string over gameplay-relevant data plus `rulesVersion`:

- `rulesVersion`, `colors` (stored order), `garage.width`, `garage.height`
- `feed.pattern`, `feed.queues`
- `waitingSlots`, `parkingBays`
- `vehicles` in file order, each with `id`, `type`, `color`, `capacity`, `exitPaths`, and `pose` (`x`, `y`, `angle`, `length`, `width`)

`id`, `title`, `tier`, `contentHash` and `solver` are excluded, so a title/ID/tier-only edit leaves the hash unchanged while any gameplay data edit changes it. The implementation is `LevelDef.canonical_gameplay_json()` / `LevelDef.content_hash()`.

`contentHash` is also the runtime identity for local saves (`user://save.json`, `saveVersion = 3`) and future leaderboard records: renumbering, retitling or re-tiering a level keeps its hash and therefore its saved progress/scores; changing gameplay content creates a new identity with a fresh record; removing a level leaves its old hash-keyed record present in saves/leaderboards but unrouted/unshown and unchallengeable (frozen in time).

---

## 4. Illustrative example

This tiny hand-checked example is an illustrative schema/rules v2 level, generated with `tools/update_level_proof.gd` and checked by `tools/validate_levels.gd`.

```json
{
  "schemaVersion": 2,
  "rulesVersion": 2,
  "id": "example-level",
  "title": "Example Level",
  "tier": "common",
  "colors": [
    "color-1",
    "color-2",
    "color-3"
  ],
  "garage": {
    "width": 1000,
    "height": 1000
  },
  "feed": {
    "pattern": [
      0,
      1
    ],
    "queues": [
      [
        "color-1",
        "color-2",
        "color-1",
        "color-3",
        "color-1",
        "color-2",
        "color-1",
        "color-3"
      ],
      [
        "color-1",
        "color-2",
        "color-1",
        "color-3",
        "color-1",
        "color-2",
        "color-1",
        "color-3"
      ]
    ]
  },
  "waitingSlots": 3,
  "parkingBays": 4,
  "vehicles": [
    {
      "id": "v0",
      "type": "car",
      "color": "color-1",
      "capacity": 4,
      "exitPaths": [],
      "pose": {
        "x": 500,
        "y": 130,
        "angle": 270,
        "length": 200,
        "width": 80
      }
    },
    {
      "id": "v1",
      "type": "car",
      "color": "color-2",
      "capacity": 4,
      "exitPaths": [
        "v0"
      ],
      "pose": {
        "x": 500,
        "y": 360,
        "angle": 270,
        "length": 200,
        "width": 80
      }
    },
    {
      "id": "v2",
      "type": "car",
      "color": "color-3",
      "capacity": 4,
      "exitPaths": [
        "v0",
        "v1"
      ],
      "pose": {
        "x": 500,
        "y": 590,
        "angle": 270,
        "length": 200,
        "width": 80
      }
    },
    {
      "id": "v3",
      "type": "car",
      "color": "color-1",
      "capacity": 4,
      "exitPaths": [
        "v0",
        "v1",
        "v2"
      ],
      "pose": {
        "x": 500,
        "y": 820,
        "angle": 270,
        "length": 200,
        "width": 80
      }
    }
  ],
  "contentHash": "71c46d5c244e27ecaae639142a24231586d2eeee3f052120944d231303bbd515",
  "solver": {
    "solvedWithRulesVersion": 2,
    "winnable": true,
    "witness": [
      "v0",
      "v1",
      "v2",
      "v3"
    ],
    "solutionCount": "1",
    "solutionCountCapped": false,
    "metrics": {
      "legalFirstMoves": 1,
      "winningFirstMoves": 1,
      "losingFirstMoves": 0,
      "reachableStates": 5,
      "winningStates": 5,
      "losingStates": 0,
      "decisionStates": 4,
      "forcedStates": 4,
      "trapStates": 0,
      "autoFinishStates": 1,
      "maxSolutionDepth": 4
    }
  }
}
```

Feed produced by the example: `red, red, blue, blue, red, red, green, green, red, red, blue, blue, red, red, green, green`.

- Totals: 16 seats, 16 tourists; color-1 8/8, color-2 4/4, color-3 4/4.
- Garage: four cars in a vertical lane at angle `270°` (up), centers `y = 130, 360, 590, 820`, length `200`, width `80`, in a `1000×1000` garage. `v0`'s forward corridor is clear; `v1` is blocked by `v0`, `v2` by `v0` and `v1`, and `v3` by `v0`, `v1` and `v2`. Only `v0` is initially unblocked, so the only legal dispatch order is `v0, v1, v2, v3`. Once dispatched, a car leaves the garage set and no longer blocks remaining garage vehicles even while parked.
- Initial waiting row: `color-1, color-1, color-2`.
- The example witness/proof is illustrative of the event-driven SQ/WA transition (existing shipped level proofs still need re-solving; schema/data unchanged):
  - During `v2`'s dispatch, `v1` (color-2, older) boards a color-2 tourist produced by a refill, fills and departs before the cascade ends.
  - During `v3`'s dispatch, `v3` and the already-parked `v2` are both eligible; SQ FIFO serves older `v2` seats first, `v2` fills/departs, then `v3` finishes and departs. See GAME_RULES §4.
- **Auto-finish in real UI play:** after `v2`'s cascade completes, `v0` and `v1` are gone from the garage and only unblocked `v3` remains with free parking space. The game stops the timer and automatically sends `v3` (overlapped exit animation), then plays the final cascade to a win. The stored witness remains the full four-dispatch sequence for solver validation.
- The initial state does **not** satisfy auto-finish (three of four vehicles are blocked), so the example is valid.
- Unit/UI test fixtures under `tests/fixtures/` cover synthetic gameplay layouts using individually placed rotated poses.

---

## 5. Validation phases

### 5.1 Structural and geometry validation (before any solving)

- JSON parses; required fields exist with correct types; no unknown critical fields.
- `schemaVersion` and `rulesVersion` are supported (`2`).
- `id` matches filename and ID pattern; `tier` is known.
- `colors` has no duplicates; every colour used by a tourist or vehicle is listed and used at least once on both sides.
- `feed.pattern` is non-empty; every index is in range; all queues are non-empty; feed stream length `N >= waitingSlots`.
- `waitingSlots` in content band 2–30; `parkingBays` in content band 4–7. The validator enforces these content bounds by default; synthetic unit-test fixtures may pass `{"enforce_content_bounds": false}`. Per-tier template guidance in `src/core/content_bounds.gd` uses the ARPG tier keys common/uncommon/rare/epic/legendary with overlapping `waitingSlots` ranges across 10–30 (common 10–14, uncommon 12–18, rare 16–22, epic 20–26, legendary 24–30); the validator enforces the global bands while the pipeline samples the template range deterministically per seed.
- Tier reachable-state solver budgets are enforced by the validator/generator (`ContentBounds.TIER_MAX_REACHABLE_STATES`): common 500, uncommon 3,000, rare 12,000, epic 40,000, legendary 60,000. Over-budget levels are rejected offline and in CI.
- Vehicle IDs are unique; capacities are positive and match the type table.
- Every vehicle has a `pose` with integer `x`, `y`, `angle` in `0..359`, and positive integer `length`/`width`.
- Each rotated footprint lies inside the garage rectangle; distinct footprints do not overlap or touch (separating-axis test on oriented rectangles).
- Recomputing each forward swept corridor's blockers from pose geometry produces exactly the flat `exitPaths` set; all referenced IDs exist, exclude self, and each blocker list has no duplicates. Old nested v1 `exitPaths` are rejected.
- `sum(vehicles[*].capacity) == N`.
- For every colour: vehicle capacity sum equals tourist count sum.
- Peeling check: repeatedly remove any vehicle whose forward blocker set intersects neither remaining set; all vehicles must be removed. In particular, at least one vehicle is unblocked initially.
- Initial auto-finish check: the initial state must **not** satisfy `garage non-empty AND all garage vehicles unblocked AND free bays >= garage count`.

### 5.2 Solver validation

- Initial state is winnable under `rulesVersion`.
- Stored `witness` is the full dispatch sequence; it is legal at every step and ends in a win under normal single-dispatch semantics. (The UI auto-finish shortcut is presentation automation and does not rewrite the witness.)
- Stored proofs (`solutionFormat`/`allWinnable`/`solutions` present): replay every `solutions` sequence through the rules core. For `"vehicle_indices_v1"` each must be legal, complete (length = vehicle count), end in WIN, and be duplicate-free; for `"losing_indices_v1"` each must be legal, non-empty, length ≤ vehicle count, not end in WIN, and the list must be a duplicate-free antichain (no condition is a prefix of another). `allWinnable == true` requires an empty losing-condition list and `metrics.losingStates == 0`; `allWinnable == false` requires a non-empty complete list and `metrics.losingStates > 0`. `vehicle_indices_v1` compares `solutionCount` to the stored list length when the list is required/uncapped; `losing_indices_v1` accepts a capped `solutionCount`. Completeness/minimality of stored cuts is guaranteed by offline generation and exact solver verification.
- Legacy proofs without stored cut fields: recomputing `contentHash` matches stored `contentHash`; `solutionCount`, `solutionCountCapped` and all required `metrics` keys match a fresh exact recomputation (or report a stale artefact).
- If metrics are recorded, `losingStates > 0` for non-trivial levels; tutorial levels may have only forced moves.
- `solvedWithRulesVersion == rulesVersion`.

### 5.3 CI validation

For every level in the repository, CI must:

1. Parse and structurally/geometrically validate the file, including pose bounds/overlap, forward-sweep blocker derivation and peeling.
2. Recompute the content hash and compare it with `contentHash`.
3. Replay `witness` through the **real runtime engine** with normal dispatch semantics (auto-finish disabled during witness replay) and assert a win with no rejected action.
4. Re-run the exact solver and compare winnability, solution count and metrics.
5. Reject the build if any level fails or is missing a proof.

---

## 6. Versioning and change control

| Change | Required action |
| --- | --- |
| Typo in `title` only | Update title; proof/hash unaffected. |
| Any gameplay data change (capacity, queues, poses/angles/footprints, exitPaths, garage bounds, bays, waiting slots, colours) | New `contentHash`, re-run solver + witness + CI. Old hash-keyed saves/leaderboard records stay frozen under the old hash; the new content starts with a fresh record. If players could have solved the old version, give it a new level ID too for clarity. |
| Vehicle-type capacity change | Re-validate every level using that type; update `contentHash`; bump `rulesVersion` only if the rules engine semantics changed. |
| Gameplay rule or format geometry change | Lock a new `rulesVersion`/`schemaVersion`; regenerate/prove final campaign levels and solver artefacts (temporary dev levels are replaced). |
| Scoring formula change | Bump `scoreVersion`; keep old leaderboards separate. |

The runtime will reject levels whose `rulesVersion` is not supported or whose `contentHash` does not match the bundled manifest.
