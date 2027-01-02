# Tools

Offline level-generation pipeline, validation/reporting tools and release scripts. Run commands from the repository root. PHP 8+ CLI and Godot 4.8 (`$GODOT` or `--godot=...`) are required for level generation; Android export/templates are only needed for APK/AAB builds.

## Level generator (random ranges + persistent Godot bridge)

`tools/generate_levels.php` samples all level parameters from `tools/generator_ranges.json` (vehicle count/type mix, colours, parking bays, garage bounds, feed strategy/queue configuration, waiting-slot candidates), sends candidates to one persistent headless Godot process (`tools/rules_bridge.gd`) using length-framed base64 JSON over stdin/stdout, validates the oriented layout via the canonical GDScript rules/geometry/solver, checks W=1 as a cheap prefilter, then tests a shuffled copy of `waitingCandidates` (default 10..30). For each W candidate it enumerates both the complete winning sequence set and the complete minimal losing-prefix cut within `--max-solutions` and stores the smaller complete cut; it rejects only when both cuts exceed the cap (or when proven all-winnable while capped is disallowed). All-winnable levels (`losingStates == 0`) store an empty losing cut (`witness` + `allWinnable` flag suffice).

```sh
php tools/generate_levels.php --count=10 --attempts=100   # default out-dir: data/levels/all
```

The script uses `--godot=PATH`, `$GODOT`, a suitable Godot 4.8 on `PATH`, or a cached official Godot 4.8 download if needed. New levels are written to `allDir` from `tools/level_config.json` (default `data/levels/all`). The generator checks duplicate `contentHash` values and the next `level-NNNN` number against the configured source/output directories. Run `tools/index_levels.php` afterwards to distribute all source levels into the edition sets.

Key options: `--ranges=PATH`, `--max-solutions=N`, `--max-reachable-states=N` (default 100000), `--min-losing-ratio=N` (only write levels whose `losingStates/winningStates` ratio is at least N; decimal e.g. `0.5` or `1.0`; default from `minLosingRatio` in the ranges file, usually `0.0`), `--require-losing` (require a positive losing ratio; discard all-winnable candidates and only write levels with `losingStates > 0`), `--attempts=N`, `--seed=N`, `--request-timeout=N` (default 60 s per candidate; timeout kills/restarts bridge), `--quiet`, `--godot=PATH`, `--help/-h`.

`tools/generator_ranges.json` controls sampled candidates and default limits (`maxSolutions`, `maxReachableStates`, `minLosingRatio`). `garage.width`/`height` are design-space bounds; generator places each bus centre inside them, rejects footprints leaving bounds, and sweeps forward exit corridors to boundary (camera fits the rectangle, scaling buses on screen). `layout.min_clearance` (default 20 design units) enforces minimum edge-to-edge gap; `placement_attempts`/`max_attempts` control placement effort. Each attempt prints a `TRY` line unless `--quiet`; reachable-state cap is checked before full solve/enumeration.

Generated levels use schema/rules v2 and solver metadata: `witness` (vehicle IDs), `solutionFormat`, `allWinnable`, `metrics` (needed by `index_levels.php`/scoring), and a single `solutions` list. `solutionFormat: "losing_indices_v1"` means `solutions` is the complete minimal losing-prefix antichain (empty when `allWinnable`; early doom triggers when a run extends one; anything off the trie is winning). `solutionFormat: "vehicle_indices_v1"` means complete winning full sequences. The generator stores whichever complete cut is smaller; `solutionCount` may be capped on losing-format non-all-winnable levels because the losing cut is independent of the solution count.

### Index and redistribute levels

```sh
php tools/index_levels.php [--dry-run]
```

Paths and the free/paid distribution ratio are configured in `tools/level_config.json`:

```json
{
  "allDir": "data/levels/all",
  "freeDir": "data/levels/free",
  "paidDir": "data/levels/paid",
  "freeStride": 2,
  "packs": { "free": "data/packs/free.json", "paid": "data/packs/paid.json" },
  "achievementSetsDir": "data/achievement_sets"
}
```

`index_levels.php` reads every source level in `allDir` (`data/levels/all/*.json`) and leaves that directory untouched. It requires `solver.winnable = true`, computes:

```text
baseScore = bounded composite scoreVersion 3 in 100..10000 from the stored solver
metrics (trap/critical-choice density, early traps, auto-finish triviality,
search/decision size and layout pressure; see docs/GAME_RULES.md section 9)
```

All levels with `losingStates == 0` go into the `common` (tutorial) tier in both editions with no ratio filtering. Remaining levels are sorted easiest→hardest by the game's score algorithm (`baseScore`, `reachableStates`, `losingStates`, old ID) and assigned to tiers by `baseScore`: 0–1999 `uncommon`, 2000–2999 `rare`, 3000–3999 `epic`, 4000+ `legendary`. Levels are renumbered sequentially as `level-0001.json`… (common first, then remaining tiers easiest→hardest) and both edition directories are regenerated: the full set into `paidDir`, while `freeDir` receives all Common levels plus every `freeStride`-th non-Common level (default every 2nd, so the ratio applies only to the non-Common tiers). Stale files in both output directories are removed. It then updates the configured pack manifests with ordered `levels` and `levelsDir` (`res://data/levels/free` / `res://data/levels/paid`) and `data/achievement_sets/free_levels.json`. `--dry-run` prints mapping/tier/free selection without changes.

**Caution:** renumbering changes IDs/filenames; saves/leaderboard records follow canonical gameplay `contentHash` (excludes id/title/tier), so surviving levels retain progress/scores and removed levels remain frozen orphans. Run `--dry-run` first.

### Rust generator/search staging (M2)

`tools/levelgen_rs/` contains the offline Rust search engine. M2 writes ranked
raw candidates to a staging directory; candidates have no trusted `solver`,
`contentHash`, proof or verified tier, and are not shipped until the future
GDScript sieve (M3) re-validates them. Default per-tier specs/targets live in
`tools/levelgen_rs/generator_specs.json`; see `tools/levelgen_rs/README.md`
for config fields, feed/layout algorithms, new tool metrics and the manifest
contract.

```sh
cargo build --release --manifest-path tools/levelgen_rs/Cargo.toml
tools/levelgen_rs/target/release/levelgen_rs generate \
  --specs tools/levelgen_rs/generator_specs.json \
  --out temp/staging --seed 1 --jobs-per-spec 50 --top-per-tier 5
tools/levelgen_rs/target/release/levelgen_rs validate temp/staging/candidate-0001.json
```

The existing PHP/GDScript generator (`tools/generate_levels.php`) remains the
fallback path until the new pipeline is integrated.

### GDScript authoritative sieve (M3)

`tools/levelgen_sieve.gd` is the authoritative sieve for staged Rust
candidates. It reads `<staging>/manifest.json` and raw candidate gameplay JSON,
runs canonical GDScript parse/structural validation, exact `Solver`,
`ProofBuilder`, `contentHash`, metrics and current final score/tier, and
atomically accepts only fully verified levels into `data/levels/all/` (or
`--out-dir`). Candidates are assigned the next `level-NNNN` IDs and checked
against existing hashes in all/free/paid directories. It also compares Rust
manifest diagnostics against fresh GDScript recomputations (standard solver
metrics, new M2 tool metrics, layout quality, winnability, solution count/cap)
and records any disagreement as a hard failure with the candidate rejected.
The manifest's deterministic `rejected_samples` (`rejected/*.json`) are
audited through GDScript to monitor false-negative pruning.

```sh
GODOT=/path/to/godot
"$GODOT" --headless --path . --script res://tools/levelgen_sieve.gd -- \
  --staging temp/staging
# Options: --out-dir <dir> --report <path> --max-solutions N
#          --audit-limit N --dry-run --no-tier-budget
```

The default report is `<staging>/sieve_report.json` and contains `summary`
(accepted/rejected counts, rejection reason buckets, tier mismatches, Rust
disagreement counts/categories, rejected-audit outcome counts), `accepted`
(level ID/path/hash/final tier/base score/proof summary/metrics), `rejected`
(reason and stage per candidate), `rust_disagreements`, and `rejected_audit`.
The script exits nonzero if any Rust/GDScript disagreement or write failure is
found. The final score/tier calculation mirrors `src/app/scoring.gd` and
`tools/index_levels.php` (bounded composite `scoreVersion = 3`; tier bands
Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999, Legendary 4000+); keep all
three synchronized.

## Validation, solving and reports

```sh
# Validate levels/pack manifests
"$GODOT" --headless --path . --script res://tools/validate_levels.gd
"$GODOT" --headless --path . --script res://tools/validate_levels.gd -- data/levels/paid/level-0001.json

# Recompute and store contentHash + adaptive winning/losing solver proof (does not edit gameplay fields)
"$GODOT" --headless --path . --script res://tools/update_level_proof.gd -- data/levels/paid/level-0001.json

# Solve a level and print proof/metrics/next winning action
"$GODOT" --headless --path . --script res://tools/solve_level.gd -- data/levels/paid/level-0001.json

# Replay a stored witness through runtime Core.apply_action
"$GODOT" --headless --path . --script res://tools/replay_witness.gd -- data/levels/paid/level-0001.json

# Layout calibration / difficulty reports
"$GODOT" --headless --path . --script res://tools/layout_calibration.gd
"$GODOT" --headless --path . --script res://tools/difficulty_report.gd
```

**Proof state:** runtime/core boarding is the event-driven SQ/WA + FIFO approach-lane model; `Rules`/solver/validator/generator use the same transition. `data/levels/all/` is the source pool; `index_levels.php` derives the paid set (zero-losing levels in Common, remaining levels tiered by `baseScore`: Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999, Legendary 4000+) and the free set (all Common levels plus every `freeStride`-th non-Common level). Levels generated with `generate_levels.php` include verified proofs and witnesses under these rules.

## Art import

Editable GIMP `.xcf` ground-truth masters live alongside the source sprites under `art-src/images/` (excluded from exports).

`python3 tools/import_editor_sprites.py` (requires Pillow) resizes the five `art-src/images/editors/*.webp` portraits into 512×512 lossless `assets/editors/{intern,junior,editor,senior,chief}.webp` for the home instructions view.

`python3 tools/import_genre_sprites.py` (requires Pillow) resizes the six genre illustrations into 512×512 lossless `assets/genres/*.webp` and alpha-crops the `manuscript alpha <color>.webp` sources into `assets/genres/manuscript_<color>.webp`.

`python3 tools/import_car_sprites.py` (requires Pillow) crops the alpha bounding box of every car sprite in `art-src/images/cars/` (accepts `<Design> alpha <color>.webp` and `<Design> <color>.webp`) and writes lossless `assets/cars/<design>_<color>.webp` using the source hue suffix. `art-src/` has a `.gdignore` so Godot never imports it or creates sidecars there. Logical colour IDs are generic `color-1`…`color-6`; `src/themes/default_palette.gd` centrally maps them to visible hues (red, blue, green, yellow, teal, purple). Run `godot --headless --path . --import` afterwards to regenerate `.import` sidecars (the committed sidecars enable mipmaps for downscaled sprites). `assets/genres/manuscript_*.webp` are used both as the six coloured tourist tokens on the board and as the Genres-page manuscript sprites.

## Remote music API config

`tools/generate_music_config.py` writes git-ignored `data/remote_music_config.json` for the Operator API (`/`, `/operator/manifest`, `/operator/download`, `/operator/announcement`; the announcement endpoint is checked only by the free edition after greeting; the app boots to a plain-color centered spinner page first, removes/stops the spinner and shows the centered “Announcement” modal if rows exist (links tappable), waits for Close, then shows Home). It reads `OPERATOR_API_KEY`, then git-ignored `secrets.properties` (`API_KEY=...`), then `../hermes/secrets.properties`. Base URL defaults to `https://api.logophilia.eu`; override with `OPERATOR_API_BASE_URL` or `API_BASE_URL` in `secrets.properties` for local testing (`http://localhost:55555`; Android emulator `adb reverse tcp:55555 tcp:55555`). `tools/generate_export_presets.py` also invokes it; keys are never printed.

## Release/build scripts

- `tools/generate_export_presets.py` — generates git-ignored `export_presets.cfg` from `tools/export_presets.template.cfg` using `keystore.properties`/env overrides; sets Android version code/name and signing. Free presets select `data/packs/free.json` + `data/levels/free/**` (excluding paid and source `all`), paid presets select `data/packs/paid.json` + `data/levels/paid/**` (excluding free and source `all`).
- `tools/build_release.sh <android-free|android-paid> <debug|release|aab> [output]` — exports the flavor's selected level set, scans artifact isolation, copies R8 mapping beside AAB, and puts the matching official Godot Android release native debug symbols (`Godot_v<tag>_debugsymbols_android_release.zip`, cached in `build/debug-symbols/` or `OPERATOR_DEBUG_SYMBOLS_PATH`) beside every release APK/AAB as `<artifact>-debug-symbols.zip` for Play Console upload. The debug-symbols zip is only rewritten when its contents change (i.e. when the Godot engine version changes).
- `tools/stage_release.sh <version>` — copies the built free/paid release APKs and AABs to `../Apps/Logophilia-Operator/LogophiliaOperator[-paid]-<version>.{apk,aab}`. It compares native debug symbols with existing `*debug-symbols.zip` files in the destination and only writes new debug-symbols copies when the contents actually changed (normally only with a Godot engine upgrade).
- `tools/scan_artifact.py <artifact> --edition <free|paid>` — enforces paid/free level-set/code isolation (free forbids `data/levels/paid/`, paid requires it, both forbid the source `data/levels/all/`) and forbidden packaged music.
- `tools/ci_checks.sh` — CI gate: core/UI tests, free/paid PCK dry-run exports + scans (no Android templates required).
