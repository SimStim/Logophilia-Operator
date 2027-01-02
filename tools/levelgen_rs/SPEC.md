# Rust offline level generator — working specification

This directory is the home of the Rust offline level-generation engine. It is a
**tooling-only** project: runtime rules, solver, validator, geometry and level
format remain the authoritative GDScript implementation under `src/core/`.

## Goals

- Generate significantly more difficult levels, reliably and clearly separated
  into Common/Uncommon/Rare/Epic/Legendary tiers.
- Search many candidates in parallel using a compiled implementation, with
  deterministic seeds and reproducible results.
- Keep the existing GDScript `Solver`/`Validator`/`ProofBuilder` as the
  authoritative final sieve for every accepted level. Rust never certifies a
  shipped level, proof, hash, score or tier by itself.
- Keep the existing PHP generator as a fallback until the new pipeline has
  proven itself.

## Non-goals / hard boundaries

- Do **not** modify `src/core/rules.gd`, `boarding_model.gd`, `solver.gd`,
  `geometry.gd`, `level_def.gd`, `validator.gd` or `src/core/` rules semantics.
- Do **not** change `rulesVersion = 2` / `schemaVersion = 2` or the stored
  `solver` proof format.
- Do **not** make the Rust binary part of the game/export.
- Do **not** accept Rust-generated candidates without the GDScript sieve.
- Do **not** duplicate game-rule logic in PHP/Python orchestration. Game-state
  transitions/analysis in Rust are allowed as the fast search implementation,
  but they are only trusted after differential verification and final GDScript
  re-validation.

## Milestones

### M1 — Rust core + differential verification (this stage)

- Standalone Rust crate under `tools/levelgen_rs/` with no runtime game
  modifications.
- Port read-only primitives needed by generation:
  - trig table / fixed-point integer geometry
  - feed construction, level parsing
  - `BoardingModel` + `Rules.dispatch_fast`
  - canonical state keys
  - `Solver`: winnability, witness, next winning action, solution counting,
    winning/losing enumeration, metrics
  - `ProofBuilder` complete-cut selection
- Differential verification against GDScript:
  - compare metrics/winnability/witness/solution counts on all existing levels
  - compare fresh GDScript oracle results (metrics + proof + geometry blockers)
    on a representative set, with a command to run larger sets
  - unit tests for fixed-point geometry and feed behavior
- Acceptance: zero unexplained mismatches against the GDScript oracle.

Rust CLI status in M1:

```sh
cargo run --release -- report <level.json> [<level.json> ...]
cargo run --release -- verify-stored <data/levels/all>
cargo test --release
```

### M2 — Rust generation/search phase

- Deterministic job model: each job carries an explicit seed and spec ID.
  Avoid global RNG; worker-local RNG state only.
- Parallel worker pool using all logical CPUs (std threads / rayon or scoped
  threads; no async runtime needed for CPU-bound work).
- New feed generation algorithms:
  - per-queue/local shuffles with optional run constraints
  - long same-genre runs remain a valid intentional style; do not eliminate
    them by requirement
  - balanced color capacities and configurable strategy weights
- New layout generation algorithms (lower-priority garage improvement):
  - constructive/backtracking/repair/annealing placement
  - optimize blocker depth, initial unblocked count and dispatch depth
  - still validate with existing geometry semantics
- Difficulty-directed candidate pool:
  - compute new tool-side metrics (`choiceStates`, `criticalStates`,
    `riskyStates`, `minTrapDepth`, early auto-finish, etc.)
  - per-tier target ranges and ranking; keep top candidates rather than first
    passing candidate
  - candidate budgets can be much higher than the PHP single-core generator
- Output contract:
  - write raw candidate gameplay JSON to a staging directory
  - candidates contain no trusted `solver`, `contentHash` or final tier/proof
  - manifest records job ID, seed, target tier, Rust-computed diagnostics and
    ranking information
  - deterministic output order/tie-breaking by `(score, seed, spec_id)`

### M3 — GDScript authoritative sieve

- New tooling script (under `tools/`) reads staged candidate gameplay JSON.
- Runs canonical GDScript parse/validation, `Solver`, `ProofBuilder`,
  `contentHash`, metrics, final score/tier.
- Accepts only verified levels into `data/levels/all/` atomically; records
  rejection reasons and Rust disagreement statistics.
- Log/audit a sample of Rust-rejected candidates through GDScript to monitor
  false-negative pruning.

### M4 — Scoring and tier calibration

- Replace the unbounded `losingStates / winningStates` score with a bounded
  composite difficulty score based on real decision difficulty (trap/critical
  choice density, early traps, auto-finish triviality, search/decision size,
  layout pressure), using deterministic integer math.
- Keep scoring/indexer formulas synchronized:
  - `src/app/scoring.gd` (`SCORE_VERSION` bump)
  - `tools/index_levels.php` (same base score + calibrated tier bands)
  - `tools/levelgen_sieve.gd` (final score/tier check and accepted level tier)
- Backfill/recompute metrics on existing levels, reindex, update tests/docs.
- Leaderboards can be reset before launch; score-version migration resets
  saved bests by design.

### M5 — Integration, CI, documentation, benchmarks

- Add differential verification to CI gates.
- Benchmark old vs new generation yield/time on available cores.
- Generate a trial corpus, validate all levels, inspect tier separation.
- Update `tools/README.md`, `AGENT.md`, docs.
- Keep fallback path documented.

## Determinism and verification rules

- Every candidate job has an explicit deterministic seed. Parallel scheduling
  must not affect output ordering or content.
- Rust output is always re-parsed and re-validated by canonical GDScript code.
- Any Rust/GDScript disagreement is a hard failure to investigate; never
  silently ship a candidate.
- When rules eventually change, both implementations must be updated together
  and the differential gate must pass before generation resumes.
- GDScript final sieve computes the canonical `contentHash` and stored proof;
  Rust never writes those fields.

## M1 implementation notes

- All arithmetic ported to `i64` / fixed-point matching GDScript integer rules
  (not floats).
- GDScript JSON numbers may be integers or integral floats in legacy files;
  parsing normalizes integral values to integers.
- Legacy stored proofs may use older all-winnable formatting; fresh GDScript
  oracle comparison is authoritative for `ProofBuilder` parity, while stored
  `solver.metrics`/witness/count comparison is a broad corpus check.

### M1 status — completed

Implemented modules in `tools/levelgen_rs/src/`:

- `trig.rs` — trig table generated from `src/core/trig_table.gd`
- `level.rs` — level parser + deterministic feed construction
- `state.rs` — state snapshot types
- `geometry.rs` — fixed-point corners, SAT, convex hull, sweep blockers, peel,
  contact distance/nearest blocker
- `boarding.rs` — quiescent reconstruction + dispatch/SQ/WA/feed/approach model
- `rules.rs` — legal actions, `dispatch_fast`, canonical keys, auto-finish
- `solver.rs` — winnability, witness, next winning action, decimal solution
  counting, sequence/condition enumeration, metrics
- `proof.rs` — complete-cut `ProofBuilder` selection parity
- `main.rs` — `report` and `verify-stored` CLI commands

Verification artifacts:

- `tests/unit.rs` — fixed-point/feed/geometry/canonical-key unit tests
- `diff_oracle.gd` — fresh GDScript oracle report generator
- `compare_reports.py` — normalized exact JSON report comparator
- `run_differential.sh` — one-command differential runner

M1 verification results:

- `cargo test --release`: 4/4 unit tests pass.
- Fresh GDScript differential check: 29/29 levels match exactly (the 20 legacy
  levels whose stored metrics are stale relative to the current GDScript rules,
  plus 9 recent/hard/representative levels).
- State-graph digest differential check: `level-0001` and `level-0370` match
  exactly.
- `verify-stored` over all 257 source levels: 237 exact stored matches; 20
  mismatches are all legacy levels (`level-0020` … `level-0155`) whose stored
  metrics predate the current GDScript solver; fresh GDScript oracle matches
  the Rust values exactly on those levels.

M1 is ready to unblock M2 (Rust generator/search phase). Keep this crate and
its differential gate alive; do not modify canonical GDScript core.

### M2 status — completed

Implemented modules in `tools/levelgen_rs/src/`:

- `rng.rs` — deterministic SplitMix64 worker-local RNG (no global state)
- `spec.rs` — specs/config/jobs parsing, deterministic job expansion,
  balanced colour-capacity assignment and per-job template sampling
- `feedgen.rs` — `shuffled`/`blocks`/`round_robin` plus `per_queue_shuffle`
  with balanced queue distribution, optional per-queue `maxRun` constraint
  and configurable strategy weights
- `layout.rs` — `random`, `constructive`, `backtracking`, `repair` and
  `annealing` placement using fixed-point geometry; blocker depth, initial
  unblocked and dispatch-depth layout quality/objective
- `metrics.rs` — new tool metrics (`choiceStates`, `criticalStates`,
  `riskyStates`, `minTrapDepth`, `minAutoFinishDepth`,
  `earlyAutoFinishStates`), tier target evaluation, deterministic ranking
- `validate.rs` — structural/geometry validator mirroring canonical
  GDScript checks (bounds, closed non-overlap, exact `exitPaths`, peel,
  colours/feed/capacity equality, content bounds, initial auto-finish)
- `generate.rs` — scoped-thread parallel worker pool, target-filtered
  candidate pool, top-per-tier selection, deterministic staged output and
  manifest (`jobs`, diagnostics, ranking/rejection summaries)
- `generator_specs.json` — default per-tier specs/target ranges (overridable)
- `main.rs` — `generate` and `validate` commands alongside M1 `report` and
  `verify-stored`

M2 verification results:

- `cargo test --release`: 4 M1 unit tests + 7 M2 tests pass.
- `validate data/levels/all`: 257/257 existing levels pass structural
  validation with the Rust validator.
- Generated pool candidates validate structurally, are deterministic across
  `--workers 1` and `--workers 4`, and contain no `solver`/`contentHash`/
  proof fields.
- CLI examples:
  `levelgen_rs generate --out <staging> --specs tools/levelgen_rs/generator_specs.json
  --seed 1 --jobs-per-spec 50 --top-per-tier 5`
  and `levelgen_rs validate <level.json|dir>`.
- Output staging contract and config/ranking details are documented in
  `tools/levelgen_rs/README.md`.

M2 is ready to unblock M3 (GDScript authoritative sieve). Rust remains
tooling-only; candidates are never shipped without the canonical GDScript
parse/validation/solver/proof/hash/tier sieve.

### M3 status — completed

Implemented tooling:

- `tools/levelgen_sieve.gd` — headless GDScript SceneTree sieve consuming
  `<staging>/manifest.json` + candidate gameplay JSON.
- M2 staging now also writes `rejected/rejected-NNNN.json` deterministic
  audit samples (`--rejected-sample N`, default 16) referenced from manifest
  `rejected_samples`, and records `solution_cap` per candidate for exact
  solution-count agreement checks.

M3 sieve behavior:

- Verifies candidate contract (no trusted `solver`/`contentHash`/proof fields),
  runs canonical `LevelDef.from_dict`, `Validator.validate_level` structural
  checks, exact `Solver` winnability/metrics/counts, `ProofBuilder` complete
  cut, canonical `contentHash`, and full `Validator.validate_dict` on the
  final proof/hash payload.
- Uses the manifest target tier for initial parse/validation context, then
  computes canonical current score/tier (`src/app/scoring.gd` base score +
  `tools/index_levels.php` bands) and writes the final tier into accepted
  levels. Canonical tier reachable-state budgets are enforced unless
  `--no-tier-budget`.
- Compares Rust manifest diagnostics including standard metrics, new M2 tool
  metrics, layout quality, winnability, solution count/cap against fresh
  GDScript recomputation. Any disagreement rejects the candidate, is recorded
  in `rust_disagreements`/summary categories, and causes a nonzero exit.
- Assigns sequential `level-NNNN` IDs/titles, rejects duplicate `contentHash`
  across all/free/paid/out directories, writes each accepted level atomically
  via temp file + rename into `data/levels/all/` (default, configurable with
  `--out-dir`; `--dry-run` verifies only), and writes
  `<staging>/sieve_report.json` with accepted/rejected records, rejection
  reason buckets, tier mismatches, Rust disagreement statistics and audit
  results.
- Audits manifest `rejected_samples` through GDScript (structural validity,
  winnability, reachable cap, disposition, and available Rust diagnostics
  comparison), recording false-negative/unexpected-valid disposition counts
  and logging `AUDIT` lines.
- Verified against a 25-job default-config M2 staging: 5 candidates -> 3
  accepted, 2 rejected recorded with reasons, 8 rejected samples audited, 0
  Rust/GDScript disagreements; accepted levels pass both canonical
  `tools/validate_levels.gd` and `levelgen_rs validate`. Tampered manifest
  metric test produced `rust_disagreement` rejection, report stats and exit 1.
- Usage and report contract documented in `tools/README.md`; M4 scoring
  synchronization note updated to include `tools/levelgen_sieve.gd`.

M3 is ready to unblock M4 (scoring/tier calibration). Rust remains tooling-only
and the canonical GDScript sieve is the sole acceptance gate.


### M4 status — completed

Implemented scoring and tier calibration:

- `src/app/scoring.gd` now uses `SCORE_VERSION = 3` and a bounded composite
  integer base score (`100..10000`, deterministic integer math only) built from
  stored solver metrics: trap density, critical-choice density (approximated
  from trap/forced states), early root traps, auto-finish triviality penalty,
  logarithmically compressed search/decision size and layout pressure
  (initial blocking + dispatch depth).
- `tools/index_levels.php` implements the identical `base_score()` formula and
  calibrated tier bands: Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999,
  Legendary 4000+ (zero-losing levels remain Common).
- `tools/levelgen_sieve.gd` uses the same scoring module and calibrated tier
  bands for final score/tier and accepted level tiers; reports record
  `scoreVersion = 3`.
- `tools/levelgen_rs/src/metrics.rs` mirrors the canonical base score formula
  for generator diagnostics/ranking (unit-tested against the GDScript vectors).
- The old source levels were moved to `data/levels/old/`; per task instruction
  the legacy-corpus metric backfill/reindex and old-level test/doc data updates
  were skipped because a new level set will be generated and indexed.
- Scoring contract tests (`tests/test_scoring.gd`), UI flow score expectations
  and the scoring formula documentation (`GAME_RULES.md`, `ARCHITECTURE.md`,
  `MEASUREMENTS.md`, `LEVEL_FORMAT.md`, `tools/README.md`, `AGENT.md`,
  `README.md`) were updated to scoreVersion 3. Existing save records bound to
  older score versions reset by design.
