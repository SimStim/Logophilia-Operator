# Tools

This folder contains the offline level-generation pipeline, validation and reporting tools, and release scripts. All commands below are run from the repository root.

## Remote music API config

`tools/generate_music_config.py` writes git-ignored `data/remote_music_config.json` for the Operator soundtrack API (`/`, `/operator/manifest`, `/operator/download`). It reads the shared Android app key from `OPERATOR_API_KEY`, then git-ignored `secrets.properties` (`API_KEY=...`), then `../hermes/secrets.properties`. The base URL defaults to `https://api.logophilia.eu`; set `OPERATOR_API_BASE_URL` or `API_BASE_URL` in `secrets.properties` for local testing (e.g. `http://localhost:55555`; on the Android emulator use `adb reverse tcp:55555 tcp:55555`). The script is also run automatically by `tools/generate_export_presets.py` (and therefore `tools/build_release.sh`); it never prints the key.

## Random range generator (new, PHP + persistent Godot bridge)

`tools/generate_levels.php` is the new template-free generator. It samples all
level parameters from `tools/generator_ranges.json` (vehicle count/type mix,
colors, parking bays, garage size, feed strategy/queue configuration), asks a
single persistent headless Godot process (`tools/rules_bridge.gd`) to build and
validate the oriented layout using the canonical GDScript rules/geometry/solver,
checks W=1 as a cheap prefilter, then tests a shuffled copy of
`waitingCandidates` (default 10..30) so the first valid W is selected uniformly
among passing W values rather than always preferring W=10.
It writes a level only when a W candidate has a complete winning sequence set
within `maxSolutions`, or when the level is proven `losingStates == 0`
(`allWinnable`; hints may then pick any legal move and no full sequence list is
needed).

```sh
GODOT=/tmp/opencode/godot/Godot_v4.8-stable_linux.x86_64 \
  php tools/generate_levels.php --count=10 --out-dir=data/levels --attempts=100
```

Key options: `--ranges=PATH`, `--max-solutions=N`,
`--max-reachable-states=N` (default 100000), `--attempts=N`, `--seed=N`,
`--request-timeout=N` (default 60 s per candidate; on timeout the bridge is
killed and restarted), `--quiet`, `--godot=PATH`.

`tools/generator_ranges.json` controls sampled candidates. `garage.width` and
`garage.height` are the design-space bounds in level units: the generator
places each bus centre randomly inside them, rejects rotated footprints that
leave those bounds, and sweeps forward exit corridors to the boundary. The
game fits that whole rectangle into the CRT camera feed, so larger bounds give
more layout area but also scale buses down on screen. `layout.min_clearance`
(default 20 design units here; 0 keeps touching-allowed packing) enforces a
minimum edge-to-edge gap between vehicle footprints; `placement_attempts` /
`max_attempts` control how hard the generator tries to satisfy it. Raising
`garage` bounds and/or `min_clearance` produces roomier future levels; it does
not modify existing level files. The bridge uses
length-framed base64 JSON-lines over stdin/stdout, so one Godot process handles
all requests in a batch (no per-attempt process startup). Each attempt prints a
`TRY` line unless `--quiet` is set; the bridge checks the reachable-state cap
before winnability/search so oversized W candidates are rejected quickly.

Each generated level keeps the v2 gameplay format and adds inside `solver`:
`witness` (vehicle IDs), `solutionFormat: "vehicle_indices_v1"`, `allWinnable`,
plus the usual `metrics` (`winningStates`/`losingStates`, etc.) needed by
`index_levels.php` and `src/app/scoring.gd`. Non-all-winnable levels also store
`solutions` (the complete list of winning vehicle-index sequences, rejected
above the solution cap). Levels with `losingStates == 0` (`allWinnable: true`)
store an empty `solutions` list: any legal move is proven winning, so Frank/
early-doom only need the flag + witness and no sequence list is searched or
kept.

`tools/index_levels.php` still redistributes generated levels into tiers by
`losingStates / winningStates` baseScore and updates pack manifests.

### Legacy template generator and indexing (PHP)

- **`tools/create_levels.php`** creates new, unique, solver-verified levels from spec templates and writes them as `data/levels/level-XXXX.json`.
- **`tools/index_levels.php`** redistributes all existing levels across the five tiers by difficulty and updates level IDs, pack manifests, and campaign specs.

### Requirements

- PHP 8+ CLI (`php --version`).
- A Godot 4.8 binary. Find order: `--godot=PATH`, the `GODOT` environment variable, `/tmp/opencode/godot/Godot_v4.8-stable_linux.x86_64`, then `godot`/`godot4` on `PATH`.
- The Godot Android export/tools setup is not required; the scripts invoke the headless level pipeline only.

### Create new levels

```sh
php tools/create_levels.php [count] [options]
```

`count` may also be passed as `--count=N` (default `1`).

| Option | Description |
| --- | --- |
| `--count=N` | Number of new levels to create (default `1`). If fewer matching templates exist than `N`, templates are reused cyclically. |
| `--tier=TIER` | Only use spec templates from one tier: `common`, `uncommon`, `rare`, `epic`, or `legendary`. |
| `--from-level=ID` | Use only the spec template whose `id` matches `ID` (for example `--from-level=level-0004`). IDs follow the current `tools/campaign_specs.json` after indexing. |
| `--specs=PATH` | Spec templates file, relative to the repository root or absolute (default `tools/campaign_specs.json`). |
| `--seed=N` | Starting seed. Seeds increment across every attempt; when omitted, random seeds are used. |
| `--attempts=N` | Maximum seed attempts per requested level (default `20`). Each attempt runs the Godot generator once for one seed. |
| `--min-waiting-slots=N` | Raise every generated candidate's `waitingSlots` to at least `N`. Must be `10..30` (template waiting-slot range). Templates/ranges already at or above `N` are unchanged. |
| `--godot=PATH` | Explicit Godot 4.8 binary path (overrides `$GODOT` and auto-detection). |
| `--help`, `-h` | Print the script's usage text. |

Both `--option=value` and `--option value` forms are accepted for value options.

#### Waiting-slot ranges and `--min-waiting-slots`

Template specs use a `waitingSlots` parameter that may be either a fixed integer or an inclusive `[min, max]` array. The default campaign specs use overlapping per-tier ranges across 10–30:

| Tier | Waiting-slots range |
| --- | --- |
| `common` | 10–14 |
| `uncommon` | 12–18 |
| `rare` | 16–22 |
| `epic` | 20–26 |
| `legendary` | 24–30 |

When a template omits `waitingSlots`, the pipeline uses the matching tier default range above (`tools/level_pipeline.gd` / `src/core/content_bounds.gd`). For each candidate seed, the pipeline samples an integer from the template range deterministically, so regenerating with the same seed chooses the same `waitingSlots`.

Passing `--min-waiting-slots=N` applies a floor to each candidate spec before generation:

- Fixed template value: `max(value, N)`.
- Range `[lo, hi]`: `[max(lo, N), max(hi, N)]`. For example, `uncommon` `[12, 18]` with `--min-waiting-slots=16` becomes `[16, 18]`; with `--min-waiting-slots=20` it becomes `[20, 20]`.

Notes:

- The template range is `10..30`; values outside that range are rejected by the script.
- The global validator content band is `waitingSlots` `2..30`, which keeps existing shipped levels (W 3–6) valid while allowing the new 10–30 template ranges.
- The validator also requires `waitingSlots <= total tourists`, so a minimum larger than the template's total seats cannot produce a valid candidate and will fail after the configured attempts.
- A higher waiting row generally changes solvability and the exact-solver search budget (`ContentBounds.TIER_MAX_REACHABLE_STATES`), so expect more rejected seeds or attempts on tight tiers.

#### Generation workflow

For each requested level and attempt, `create_levels.php`:

1. Picks the next matching template and assigns a temporary candidate ID, title, seed, and optional `waitingSlots` floor.
2. Runs `tools/generate_levels.gd` headlessly with `--write --max-seeds 1`, which samples the waiting-slot range for that seed, builds the oriented layout, and runs structural validation plus the exact solver.
3. Rejects failed candidates and duplicate `contentHash` values (including duplicates already present in `data/levels` and earlier levels created in the same run).
4. Writes the next free number as `data/levels/level-XXXX.json`, replacing the temporary ID/title with `level-XXXX` / `Level XXXX`.
5. Cleans up its temporary spec/output directories under the system temp directory.

The script prints `CREATED ...` lines with seed/vehicle/solver metrics and exits non-zero if any requested level failed. Existing shipped level files are never overwritten.

Run `php tools/index_levels.php` after creating levels to redistribute tiers and update pack manifests and specs.

#### Examples

```sh
# Create one level from any template
php tools/create_levels.php

# Create 5 uncommon levels with at least 16 waiting slots and deterministic
# seeds starting at 12345
php tools/create_levels.php --count=5 --tier=uncommon --seed=12345 --min-waiting-slots=16

# Create 3 levels from a specific template, allowing more attempts per level
php tools/create_levels.php --count=3 --from-level=level-0007 --attempts=50 --min-waiting-slots=20

# Use a custom specs file and an explicit Godot binary
php tools/create_levels.php --specs=tools/my_specs.json --godot=/path/to/godot
```

### Index and redistribute levels

```sh
php tools/index_levels.php [--dry-run]
```

`index_levels.php` reads every `data/levels/*.json` file, requires a stored solver proof with `solver.winnable = true`, and computes:

```text
baseScore = 1000 + floor((2000 * losingStates + winningStates) / (2 * winningStates))
```

It sorts levels easiest to hardest (`baseScore`, then `reachableStates`, `losingStates`, and old ID), splits them into five balanced quantile buckets (`common`, `uncommon`, `rare`, `epic`, `legendary`), and renumbers them sequentially as `level-0001.json`, `level-0002.json`, ...

Without `--dry-run`, it:

- Rewrites each level's `id` and `tier` fields.
- Updates `data/packs/free.json` and `data/packs/paid.json` so pack level lists follow the new IDs.
- Updates matching `id` and `tier` values in `tools/campaign_specs.json`, and resets each matched template's `waitingSlots` to its new tier's range (common 10–14, uncommon 12–18, rare 16–22, epic 20–26, legendary 24–30).

`--dry-run` prints the mapping and tier distribution without changing files. `--help` / `-h` prints the script usage.

**Caution:** renumbering changes level IDs/filenames. Local saves and future leaderboard records are keyed by each level's canonical gameplay `contentHash` (which excludes `id`, `title` and `tier`), so surviving levels keep their progress and scores across a re-index. Removed levels' records remain in saves/leaderboards as inert frozen entries (not displayed, not challengeable) because no active level matches their hash. This is still a pre-release utility; run `--dry-run` first and prune stale `campaign_specs.json` entries for deleted levels before indexing.

### Related Godot level tools

The PHP wrapper calls the same pipeline used directly by these headless tools:

```sh
# Generate/verify levels directly from specs (use --write to emit <id>.json files)
"$GODOT" --headless --path . --script res://tools/generate_levels.gd -- \
  --specs tools/campaign_specs.json [--only level-0004] [--max-seeds 20] [--write]

# Validate all levels, proofs, hashes, tier budgets and pack manifests
"$GODOT" --headless --path . --script res://tools/validate_levels.gd

# Validate one level
"$GODOT" --headless --path . --script res://tools/validate_levels.gd -- data/levels/level-0001.json

# Recompute and store contentHash + solver proof for a level
"$GODOT" --headless --path . --script res://tools/update_level_proof.gd -- data/levels/level-0001.json

# Solve a level and print proof/metrics/next winning action
"$GODOT" --headless --path . --script res://tools/solve_level.gd -- data/levels/level-0006.json

# Replay a stored witness through runtime Core.apply_action
"$GODOT" --headless --path . --script res://tools/replay_witness.gd -- data/levels/level-0006.json
```

See `AGENT.md` and `docs/LEVEL_FORMAT.md` for the specs schema, schema/rules versions, content bounds, and full validation rules.
