# Level generation workflow (quick reference)

Two phases, always in this order:

```text
Rust generator (search/ranking)  ->  staging directory
GDScript sieve (authoritative)   ->  data/levels/all/level-NNNN.json
php tools/index_levels.php       ->  data/levels/free + paid + packs
```

Rust never ships a level directly. Only `data/levels/all/*.json` is read by the
indexer; staging directories are never read by the indexer.

## Commands

```sh
cd /home/Ed/Nextcloud-Logophilia/Logophilia.eu/repo/operator

GODOT="$HOME/.local/share/logophilia-operator/godot/Godot_v4.8-stable_linux.x86_64"

# 1. Build Rust tool
cargo build --release --manifest-path tools/levelgen_rs/Cargo.toml

# 2. Trial generation
tools/levelgen_rs/target/release/levelgen_rs generate \
  --specs tools/levelgen_rs/generator_specs.json \
  --out temp/staging-trial \
  --seed 1 \
  --jobs-per-spec 50 \
  --top-per-tier 5 \
  --workers 12 \
  --rejected-sample 16

# 3. Inspect accepted/rejected candidates without writing to data/levels/all
"$GODOT" --headless --path . --script res://tools/levelgen_sieve.gd -- \
  --staging temp/staging-trial \
  --out-dir data/levels/all \
  --dry-run \
  --audit-limit 16

# 4. Real validation/write pass (no --dry-run). This is the slow step because
#    GDScript recomputes exact solver metrics and complete proofs.
"$GODOT" --headless --path . --script res://tools/levelgen_sieve.gd -- \
  --staging temp/staging-trial \
  --out-dir data/levels/all \
  --audit-limit 16

# 5. Index into free/paid editions (run manually when the new set is ready)
php tools/index_levels.php --dry-run
php tools/index_levels.php

# 6. Final validation / CI
"$GODOT" --headless --path . --script res://tools/validate_levels.gd
GODOT="$GODOT" tools/ci_checks.sh
```

For a full new set, increase the Rust search pool, e.g.:

```sh
tools/levelgen_rs/target/release/levelgen_rs generate \
  --specs tools/levelgen_rs/generator_specs.json \
  --out temp/staging-001 \
  --seed 1000 \
  --jobs-per-spec 300 \
  --top-per-tier 50 \
  --workers 12 \
  --rejected-sample 32
```

Use different `--seed` values for additional batches. The GDScript sieve writes
accepted levels sequentially into `data/levels/all/`.

## What is in a staging directory

```text
temp/staging-trial/
  candidate-0001.json ... candidate-0021.json
      Selected Rust shortlist. Raw gameplay JSON only — no solver block,
      contentHash, proof or final tier. Sent to the GDScript sieve.

  rejected/rejected-0001.json ... rejected-0016.json
      Deterministic sample of jobs rejected by RUST during search. These are
      audit samples for false-negative pruning, NOT sieve-rejected candidates.
      They are never written to data/levels/all.

  manifest.json
      Full Rust generation manifest: selected candidates, diagnostics,
      ranking, rejected sample references and all job outcomes.

  sieve_report.json
      GDScript sieve report. Contains accepted and rejected lists for the
      selected candidate pool, audit results for the 16 Rust-rejected samples,
      Rust/GDScript disagreement counts and summary counts.

  (no accepted output files here: accepted levels are written directly to
   data/levels/all/level-NNNN.json by the sieve unless --dry-run is used)
```

### Why "2 rejected" and "16 rejected files" are different

Example from the trial run:

```text
SIEVE candidates=21 accepted=19 rejected=2 rust_disagreements=0 audited_rejected=16
```

- `candidates=21`: selected Rust shortlist files (`candidate-*.json`)
- `rejected=2`: two of those 21 failed the GDScript sieve (`over_tier_budget`)
- `audited_rejected=16`: the 16 `rejected/rejected-*.json` Rust audit samples,
  checked separately and confirmed as over budget / unwinnable / target-pruned

The console lines match:

- `REJECT ...` = one of the 21 sieve candidates rejected
- `AUDIT ...` = one of the 16 Rust-rejected audit samples

### `--dry-run` vs normal sieve

- `--dry-run`: full validation and report, **writes no levels** to
  `data/levels/all/`; `sieve_report.json` has `"dryRun": true` and accepted
  entries have `"written": false`.
- Normal: same validation, then writes accepted levels to `data/levels/all/`
  as `level-0001.json`, `level-0002.json`, …; `sieve_report.json` has
  `"dryRun": false`.

If a dry-run is interrupted or a normal sieve pass is interrupted, simply do
not treat staging candidates as accepted files: only files in
`data/levels/all/` with a complete `solver` block, `contentHash`, `tier`, `id`
and `title` are indexable. Re-run the normal sieve pass (preferably with a
clean output directory if resuming a partially written batch) rather than
copying raw `candidate-*.json` files.

### Target tier vs final tier

`target_tier` in the manifest/spec guides generation and tier budgets; the
final tier is assigned by the scoring formula in `src/app/scoring.gd`
(scoreVersion 3):

- `losingStates == 0` -> common
- base score <= 1999 -> uncommon
- score <= 2999 -> rare
- score <= 3999 -> epic
- score >= 4000 -> legendary

Base score is bounded to 100..10000. A candidate intended for epic can land in
rare/legendary; that is recorded as a `target_tier_mismatch` in the sieve
report. If a candidate lands in a lower tier whose reachable-state budget is
exceeded, the sieve rejects it as `over_tier_budget`.

Use `summary.acceptedByTier` in `sieve_report.json` for actual counts.

## Indexing and cleanup

`php tools/index_levels.php` reads `data/levels/all/` only. It:

- sorts levels by the new scoreVersion 3 baseScore and difficulty tier
- assigns final tiers
- renumbers sequentially as `level-0001.json`…
- writes `data/levels/paid/` and `data/levels/free/` (configured `freeStride`)
- updates `data/packs/free.json`, `data/packs/paid.json` and
  `data/achievement_sets/free_levels.json`
- removes stale files from paid/free

Staging directories and `sieve_report.json` can be deleted once the accepted
set is final.

Old levels were moved to `data/levels/old/`; they are ignored by the indexer.
Remember to remove `data/levels/old/` before release / export (or add it to
the export exclude filters in `tools/export_presets.template.cfg`) because the
current export presets only exclude `data/levels/all/**`.
