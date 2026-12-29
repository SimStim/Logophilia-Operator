# Tools

Offline level-generation pipeline, validation/reporting tools and release scripts. Run commands from the repository root. PHP 8+ CLI and Godot 4.8 (`$GODOT` or `--godot=...`) are required for level generation; Android export/templates are only needed for APK/AAB builds.

## Level generator (random ranges + persistent Godot bridge)

`tools/generate_levels.php` samples all level parameters from `tools/generator_ranges.json` (vehicle count/type mix, colours, parking bays, garage bounds, feed strategy/queue configuration, waiting-slot candidates), sends candidates to one persistent headless Godot process (`tools/rules_bridge.gd`) using length-framed base64 JSON over stdin/stdout, validates the oriented layout via the canonical GDScript rules/geometry/solver, checks W=1 as a cheap prefilter, then tests a shuffled copy of `waitingCandidates` (default 10..30). It writes a level only when a W candidate has a complete winning sequence set within `--max-solutions`, or when proven all-winnable (`losingStates == 0`; witness + `allWinnable` flag suffice and no full `solutions` list is stored).

```sh
GODOT=/tmp/opencode/godot/Godot_v4.8-stable_linux.x86_64 \
  php tools/generate_levels.php --count=10 --out-dir=data/levels --attempts=100
```

Key options: `--ranges=PATH`, `--max-solutions=N`, `--max-reachable-states=N` (default 100000), `--attempts=N`, `--seed=N`, `--request-timeout=N` (default 60 s per candidate; timeout kills/restarts bridge), `--quiet`, `--godot=PATH`, `--help/-h`.

`tools/generator_ranges.json` controls sampled candidates. `garage.width`/`height` are design-space bounds; generator places each bus centre inside them, rejects footprints leaving bounds, and sweeps forward exit corridors to boundary (camera fits the rectangle, scaling buses on screen). `layout.min_clearance` (default 20 design units) enforces minimum edge-to-edge gap; `placement_attempts`/`max_attempts` control placement effort. Each attempt prints a `TRY` line unless `--quiet`; reachable-state cap is checked before full solve/enumeration.

Generated levels use schema/rules v2 and solver metadata: `witness` (vehicle IDs), `solutionFormat: "vehicle_indices_v1"`, `allWinnable`, `metrics` (needed by `index_levels.php`/scoring); non-all-winnable levels also store complete `solutions` vehicle-index sequences (rejected above solution cap). Levels with `losingStates == 0` store empty `solutions` lists.

### Index and redistribute levels

```sh
php tools/index_levels.php [--dry-run]
```

`index_levels.php` reads every `data/levels/*.json`, requires `solver.winnable = true`, computes:

```text
baseScore = 1000 + floor((2000 * losingStates + winningStates) / (2 * winningStates))
```

It sorts easiest→hardest (`baseScore`, `reachableStates`, `losingStates`, old ID), splits into five balanced quantile tiers (`common`/`uncommon`/`rare`/`epic`/`legendary`), and renumbers sequentially as `level-0001.json`…. Without `--dry-run` it rewrites each level's `id`/`tier` and updates `data/packs/free.json` + `data/packs/paid.json` (newly generated levels not yet covered are added in new order). `--dry-run` prints mapping/tier distribution without changes.

**Caution:** renumbering changes IDs/filenames; saves/leaderboard records follow canonical gameplay `contentHash` (excludes id/title/tier), so surviving levels retain progress/scores and removed levels remain frozen orphans. Run `--dry-run` first.

## Validation, solving and reports

```sh
# Validate all data/levels/**/*.json + pack manifests (structure, geometry, peeling, bounds, hash, proof replay, solver checks)
"$GODOT" --headless --path . --script res://tools/validate_levels.gd
"$GODOT" --headless --path . --script res://tools/validate_levels.gd -- data/levels/level-0001.json

# Recompute and store contentHash + solver proof for a level (does not edit gameplay fields)
"$GODOT" --headless --path . --script res://tools/update_level_proof.gd -- data/levels/level-0001.json

# Solve a level and print proof/metrics/next winning action
"$GODOT" --headless --path . --script res://tools/solve_level.gd -- data/levels/level-0006.json

# Replay a stored witness through runtime Core.apply_action
"$GODOT" --headless --path . --script res://tools/replay_witness.gd -- data/levels/level-0006.json

# Layout calibration / difficulty reports
"$GODOT" --headless --path . --script res://tools/layout_calibration.gd
"$GODOT" --headless --path . --script res://tools/difficulty_report.gd
```

**Current proof state:** runtime/core boarding is the event-driven SQ/WA model; `Rules`/solver/validator/generator use the same transition. Existing shipped level proofs/solutions were produced under the earlier sweep-cycle rules and are stale — run `update_level_proof.gd` across levels and `index_levels.php` after re-solving. Newly generated levels with `generate_levels.php` have current-rule proofs.

## Remote music API config

`tools/generate_music_config.py` writes git-ignored `data/remote_music_config.json` for the Operator soundtrack API (`/`, `/operator/manifest`, `/operator/download`). It reads `OPERATOR_API_KEY`, then git-ignored `secrets.properties` (`API_KEY=...`), then `../hermes/secrets.properties`. Base URL defaults to `https://api.logophilia.eu`; override with `OPERATOR_API_BASE_URL` or `API_BASE_URL` in `secrets.properties` for local testing (`http://localhost:55555`; Android emulator `adb reverse tcp:55555 tcp:55555`). `tools/generate_export_presets.py` also invokes it; keys are never printed.

## Release/build scripts

- `tools/generate_export_presets.py` — generates git-ignored `export_presets.cfg` from `tools/export_presets.template.cfg` using `keystore.properties`/env overrides; sets Android version code/name and signing.
- `tools/build_release.sh <android-free|android-paid> <debug|release|aab> [output]` — exports, scans artifact isolation, copies R8 mapping beside AAB.
- `tools/scan_artifact.py <artifact> --edition <free|paid>` — enforces paid/free isolation and forbidden packaged music.
- `tools/ci_checks.sh` — full gate: core/UI tests, recursive validator, free/paid PCK dry-run exports + scans (no Android templates required).
