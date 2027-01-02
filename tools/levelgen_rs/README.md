# levelgen_rs

Offline Rust level-generation/search engine for Logophilia Operator.

Read [SPEC.md](SPEC.md) for the full architecture, milestones and hard
boundaries. This crate is tooling-only; it must never be shipped in the game.
Rust candidates are always staged, never shipped directly; the canonical
GDScript sieve remains authoritative (M3+).

## Build / test

From the repository root:

```sh
cargo test --manifest-path tools/levelgen_rs/Cargo.toml --release
cargo build --release --manifest-path tools/levelgen_rs/Cargo.toml
```

## M1 commands

```sh
cargo run --release --manifest-path tools/levelgen_rs/Cargo.toml -- \
  verify-stored data/levels/all
cargo run --release --manifest-path tools/levelgen_rs/Cargo.toml -- \
  report data/levels/all/level-0001.json
```

Differential GDScript oracle comparison:

```sh
tools/levelgen_rs/run_differential.sh <level-json-or-dir>...
```

## M2 generation/search

Generate a ranked candidate pool into a staging directory:

```sh
tools/levelgen_rs/target/release/levelgen_rs generate \
  --specs tools/levelgen_rs/generator_specs.json \
  --out temp/staging \
  --seed 1 \
  --jobs-per-spec 50 \
  --top-per-tier 5 \
  --workers 12
```

Without `--specs` the built-in `generator_specs.json` is used. `--workers`
defaults to all logical CPUs. Explicit jobs (each with `job_id`, `spec_id`,
non-negative `seed`, optional `target_tier`) can be supplied with
`--jobs-file jobs.json`:

```json
{
  "jobs": [
    {"job_id": "epic-001", "spec_id": "epic-pressure", "seed": 101, "target_tier": "epic"},
    {"job_id": "rare-001", "spec_id": "rare-depth", "seed": 202}
  ]
}
```

Validate staged/raw gameplay JSON structurally and geometrically:

```sh
tools/levelgen_rs/target/release/levelgen_rs validate temp/staging/candidate-0001.json
tools/levelgen_rs/target/release/levelgen_rs validate data/levels/all
```

### Specs config (`generator_specs.json`)

Top-level fields: `schemaVersion`, optional `solutionCap`, optional
`topPerTier`, `tierTargets` (per-tier default target ranges merged into each
spec) and `specs`. A single spec object with `id` is also accepted.

Per spec fields:

- `id` (required, unique), `tier` (`common`/`uncommon`/`rare`/`epic`/`legendary`).
- `vehicles`: int or `[min, max]` (1..62).
- `colors`: int / `[min, max]` count or explicit colour ID array;
  `colorPalette` (default `color-1`..`color-6`); `colorAssignment`
  `balanced` (default) or `random`; optional `colorWeights` map.
- `vehicleTypes` or `vehicleTypeWeights`: string array or name->weight map
  over the frozen types (`car`, `minibus`, `coaster`, `long_bus`,
  `double_decker`).
- `parkingBays`, `waitingSlots`, `garage.width`, `garage.height`: int or
  `[min, max]` ranges.
- `feed`:
  - `queues`: int or range.
  - `strategy` string, `strategies` string array, or `strategyWeights` map.
    Supported: `shuffled`, `blocks`, `round_robin`, `per_queue_shuffle`
    (aliases `per_queue_local`, `local_shuffle`, `per_queue`).
  - `split` / `splits` / `splitWeights`: `chunks` or `interleave`.
  - `maxRun`: optional int or range; per-queue max consecutive same-colour
    constraint for `per_queue_shuffle` (returns
    `run_constraint_infeasible` when impossible).
  - `shufflePattern`: bool, `pattern`: explicit preferred queue indices,
    `seedOffset`: int.
- `layout`:
  - `algorithm` / `algorithms` / `algorithmWeights`: `random`,
    `constructive`, `backtracking`, `repair`, `annealing`.
  - `maxAttempts`, `placementAttempts`, `requireSomeBlocked`,
    `minClearance`, `backtrackNodes`, `repairIterations`,
    `annealIterations`, `annealTemperature`, `angleMode`
    (`any`/`cardinal`/`non_cardinal`).
  - `objectiveWeights`: optional int weights for `maxBlockerDepth`,
    `minDispatches`, `blockedVehicles`, `initialUnblocked`, `maxBlockers`,
    `distinctAngles`, `nonCardinalAngles` (snake_case aliases accepted).
- `target`: optional map of integer target bounds (`min<Metric>` /
  `max<Metric>`), e.g. `{"minTrapStates": 3, "maxReachableStates": 40000,
  "minCriticalStates": 1}`. Supported metric/layout keys include all solver
  metrics plus `choiceStates`, `criticalStates`, `riskyStates`,
  `minTrapDepth` (target keys `minMinTrapDepth` / `maxMinTrapDepth` or
  `minEarliestTrapDepth` / `maxEarliestTrapDepth`), `minAutoFinishDepth`
  (`minEarliestAutoFinishDepth` / `maxEarliestAutoFinishDepth`),
  `earlyAutoFinishStates`, `distinctAngles`, `nonCardinalAngles`,
  `initialUnblocked`, `blockedVehicles`, `maxBlockers`, `maxBlockerDepth`,
  `minDispatchesBeforeAllUnblocked`, plus `minSolutions`/`maxSolutions`.
- `solutionCap`: solution-count diagnostic cap (default 50000).

### Feed, layout and colour algorithms

- **Feed**: legacy `shuffled`, `blocks` and `round_robin`, plus new
  `per_queue_shuffle` which distributes each colour's tourists across queues
  with balanced queue capacities and shuffles each queue locally. Long
  same-genre runs remain valid by default (`blocks` and unconstrained
  strategies); `maxRun` is an optional per-queue constraint for
  `per_queue_shuffle`.
- **Balanced colours**: by default vehicle colours are assigned greedily to
  balance per-colour seat capacities while ensuring every declared colour is
  used on both sides; `colorWeights` can bias target shares.
- **Layout**: `random`, `constructive` (greedy blocker interaction),
  `backtracking` (bounded recursive search), `repair` (local repair of
  blocker cycles) and `annealing` (integer-scored local search over blocker
  depth, initial unblocked count and minimum dispatches before all-unblocked).
  All layouts derive blockers with the fixed-point `geometry` module and are
  validated for bounds, closed non-overlap/touching, exact `exitPaths` and
  peeling before solving.

### Tool-side metrics (manifest diagnostics)

Defined over the reachable canonical state graph:

- `choiceStates`: winnable, non-won states with at least 2 legal dispatches.
- `criticalStates`: winnable, non-won states with exactly 1 winning dispatch
  and at least 1 losing dispatch.
- `riskyStates`: winnable, non-won states with at least 2 winning dispatches
  and at least 1 losing dispatch.
- `minTrapDepth`: shortest dispatch count from the initial state to any
  unwinnable state (`-1` if none).
- `minAutoFinishDepth`: shortest dispatch count to any auto-finish state
  (`-1` if none).
- `earlyAutoFinishStates`: auto-finish states reachable within 2 dispatches.

The manifest also records the standard solver metrics and `layoutQuality`.
Per-tier target ranges are hard filters (after tier reachable-state budgets
and winnability). Surviving candidates are ranked deterministically within
each tier by score and the best `topPerTier` are kept. Ranking order/ties are
`score DESC, seed ASC, spec_id ASC, job_id ASC`; the integer ranking formula
is generator-local and the manifest includes `score_breakdown`.

### Staging output contract

`--out` receives:

- `candidate-NNNN.json` — raw schema/rules v2 gameplay JSON, ordered by
  `(score DESC, seed ASC, spec_id ASC, job_id ASC)`. No `solver`,
  `contentHash`, proof or verified final tier is present; `tier` is a
  schema-valid `"common"` placeholder only (the requested target tier is in
  the manifest).
- `manifest.json` — schema version, ranking/selection metadata, `candidates`
  (rank, tier rank, candidate file, job ID, spec ID, seed, target tier,
  score/breakdown, merged metrics, tool metrics, layout quality, layout/feed
  diagnostics, `solution_cap`/count), `tiers` summaries, `rejected_samples`
  and all `jobs` outcomes including rejection `stage`/`reason`.
- `rejected/rejected-NNNN.json` — deterministic sample of Rust-rejected
  candidate gameplay JSON (round-robin across rejection stages, controlled by
  `--rejected-sample N`, default 16) referenced by manifest
  `rejected_samples` for M3 false-negative auditing.

All job RNG state is worker-local and seeded from the explicit job seed, so
worker count/scheduling never changes output content or ordering. Stale
`candidate-*.json` and `rejected/rejected-*.json` files in the staging
directory not present in the new run are removed after writing.

The M3 GDScript sieve (`tools/levelgen_sieve.gd`) consumes this staging
directory, re-validates every candidate with canonical GDScript code, and
writes accepted verified levels into `data/levels/all/` atomically. See
`tools/README.md`.


## M4 scoring/tier calibration

The canonical game score is the bounded composite `scoreVersion = 3` integer
formula implemented identically in `src/app/scoring.gd`,
`tools/index_levels.php` and (for generator diagnostics) `src/metrics.rs`.
`tools/levelgen_sieve.gd` consumes `Scoring.base_score_from_metrics()` and
applies the calibrated tier bands: Common for zero-losing tutorial levels,
otherwise Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999, Legendary 4000+.
See `docs/GAME_RULES.md` section 9 for the full formula. Old levels in
`data/levels/old/` are not backfilled; a new corpus will be generated and
indexed with the new score version.
