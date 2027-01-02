# AGENT.md — Operator developer reference

Project documentation: `README.md`, `docs/GAME_RULES.md`, `docs/LEVEL_FORMAT.md`, `docs/ACHIEVEMENTS.md`, `docs/LEADERBOARDS.md`, `docs/SOUNDTRACKER.md`, `docs/ARCHITECTURE.md`, `docs/ASSET_HANDOFF.md`, `docs/MEASUREMENTS.md`, `tools/README.md`.

## What this project is

**Logophilia Operator** is a portrait Android puzzle game built in **Godot 4.8 / GDScript**: an exit-only Rush Hour-style garage, colour-matching vehicles and automatic boarding cascades. The game is offline-first, deterministic, data-driven and solver-verified. The paid edition is **Logophilia Operator Galore** (short **Operator Galore**); the free edition uses short **Operator**.

## Architecture overview

- **Rules core:** `src/core/` is pure deterministic GDScript (no scene nodes, time, floats or randomness). `BoardingModel` owns SQ/WA/feed and FIFO approach-lane state; `Rules` settles it deterministically; `Solver`, validator, generator and runtime use the same transitions. `rulesVersion = 2` / `schemaVersion = 2`.
- **Levels:** source pool `data/levels/all/` → offline generator → indexer → edition sets `data/levels/free/` and `data/levels/paid/` plus pack manifests under `data/packs/`. `tools/level_config.json` defines paths, `freeStride`, pack paths and achievement-set directory.
- **Indexer:** zero-losing levels go to Common in both editions; remaining levels are sorted by the bounded composite game `baseScore` (scoreVersion 3, `100..10000`) and tiered by score: Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999, Legendary 4000+. Free receives all Common levels plus every `freeStride`-th non-Common level.
- **Saves:** `saveVersion = 3`; records are keyed by canonical gameplay `contentHash`, so renumbering/retitling preserves progress and removed levels remain frozen orphan records. Settings persist volumes, `autoPlay`, `weatherEffects`, `autoResolve`, `fontScale`, `theme`, `language`, `musicEqEnabled` and `musicEqPreset`.
- **Presentation:** `src/presentation/` owns all rendering/input/animation. Runtime boarding animation is driven by `BoardingDirector` (concurrent tourist token Tweens, immediate non-animated queue shifts, FIFO event drain). `AppRoot` owns shared `SaveStore`, `LevelCatalog`, `Progression`, audio, services and overlays.
- **Audio and Soundtracker:** `AudioService` synthesizes SFX and plays the remote-cached music playlist on a dedicated `Music` bus with `AudioEffectEQ10` and `AudioEffectSpectrumAnalyzer`. `docs/SOUNDTRACKER.md` documents the player, EQ presets, playlist and delayed mini spectrum.
- **Play Games:** `PlayGamesBackend` wraps the `GodotPlayGameServices` plugin, queues calls until sign-in, and backs local achievements/leaderboards. Achievement and leaderboard catalogs are frozen in `docs/ACHIEVEMENTS.md` / `docs/LEADERBOARDS.md` with IDs in `data/*_ids.json`.
- **Exports:** free and paid builds use compile-time export excludes; `tools/scan_artifact.py` enforces isolation including forbidding `data/levels/all/` in both editions. No bundled music is packaged.

## Non-negotiables

- **Single rules core:** never duplicate game rules in presentation or tools; `src/core/` remains pure and deterministic.
- **Rules/format:** oriented garage geometry (integer angles 0–359°, forward-only corridors, flat `exitPaths`, peeling invariant), schema/rules version 2. Gameplay edits change `contentHash`; no runtime level generation.
- **Boarding:** per-colour seats equal tourist counts; event-driven SQ/WA/feed settling with FIFO approach lane; full parking still accepts unblocked dispatches into approach. Win = all vehicles departed; auto-finish triggers when remaining garage vehicles are unblocked, approach is empty and free bays suffice; early doom only with full terminal parking; losses freeze the board and never auto-reset.
- **No undo, recall, boosters, cheats or decoy vehicles.** Unlimited restart; no mid-level save; active-run leave/Vault requires confirmation.
- **Timer:** hidden during play; starts on first legal dispatch; pauses in background and at steady idle under modals; stops on win/loss/auto-finish trigger.
- **Solver/hints:** exact solver required for early doom and Frank hints. Stored proofs keep one complete cut in `solver.solutions`: smaller of complete winning sequences (`vehicle_indices_v1`) or complete minimal losing-prefix conditions (`losing_indices_v1`; empty for allWinnable). Never truncate a stored cut.
- **Editions:** free gets Common levels plus configured subset of non-Common tiers; paid gets the complete indexed pool. Free/paid directories and manifests are derived from `data/levels/all/`; source `all/` is excluded from both builds. App IDs `eu.logophilia.operator` / `eu.logophilia.operator.galore`.
- **Frozen content:** vehicle capacities car 4 / minibus 8 / coaster 12 / long_bus 16 / double_decker 24; content bounds W 2–30, P 4–7; achievement catalog/points and leaderboard IDs in the docs and data files.
- **UI/localization:** icons/numbers plus short clarifying strings; localized en/de/es/pt through `data/i18n/ui_strings.json`, `src/app/ui_text.gd` and `src/app/i18n.gd`; About separates Godot License (verbatim MIT) and Other Licenses; all external links go through `ExternalLinks`.

## Repo map

```text
README.md                     project summary + docs index
AGENT.md / AGENTS.md          developer reference (AGENTS.md pointer)
docs/                         rules, format, architecture, achievements, leaderboards, Soundtracker, assets, measurements
data/vehicle_types.json       frozen capacity table
data/levels/                  source all/ + indexed free/ and paid/
data/packs/                   free.json / paid.json manifests with levelsDir
data/achievement_sets/        generated free-level contentHash marker
data/i18n/                    UI strings, Frank quips, licenses
src/core/                     pure deterministic rules/boarding model/solver/validator/geometry/feed
src/app/                      save, scoring, progression, audio, music sync, catalog, Play Games, i18n
src/presentation/             app shell, explorer/Vault/demo, level screen, board/overlays, Soundtracker
src/themes/                   palette, font scale, tier colors, fonts, icons
src/paid/                     paid-only modules (excluded from free exports)
tests/                        headless core + UI flow runners and fixtures
tools/                        generator/bridge, indexer, validator/solver/proof/replay/report/build/scan scripts
```

## Commands (Godot 4.8)

Set `GODOT=/path/to/godot` and run from the repository root. `tools/generate_levels.php` also auto-detects `--godot`, `$GODOT`, PATH or a cached Godot 4.8 download.

```sh
# Core test suite
"$GODOT" --headless --path . --script res://tests/run_tests.gd

# Presentation/UI flow tests
"$GODOT" --headless --path . --script res://tests/run_ui_tests.gd

# Desktop app windowed
"$GODOT" --path .

# Validate all levels/packs or one level
"$GODOT" --headless --path . --script res://tools/validate_levels.gd
"$GODOT" --headless --path . --script res://tools/validate_levels.gd -- data/levels/paid/level-0001.json

# Solve / replay / update proof
"$GODOT" --headless --path . --script res://tools/solve_level.gd -- data/levels/paid/level-0001.json
"$GODOT" --headless --path . --script res://tools/replay_witness.gd -- data/levels/paid/level-0001.json
"$GODOT" --headless --path . --script res://tools/update_level_proof.gd -- data/levels/paid/level-0001.json

# Generate new levels into the source pool, then index editions/manifests
php tools/generate_levels.php --count=10 --attempts=100
php tools/index_levels.php --dry-run
php tools/index_levels.php

# Layout calibration / difficulty report
"$GODOT" --headless --path . --script res://tools/layout_calibration.gd
"$GODOT" --headless --path . --script res://tools/difficulty_report.gd

# Generate ignored export presets / remote music config
python3 tools/generate_export_presets.py
python3 tools/generate_music_config.py

# Build flavors and run isolation scans
GODOT="$GODOT" tools/build_release.sh android-free debug build/operator-free-debug.apk
GODOT="$GODOT" tools/build_release.sh android-paid debug build/operator-paid-debug.apk
GODOT="$GODOT" tools/build_release.sh android-free aab build/operator-free-release.aab
GODOT="$GODOT" tools/build_release.sh android-paid aab build/operator-paid-release.aab
GODOT="$GODOT" tools/build_release.sh android-free release build/operator-free-release.apk
python3 tools/scan_artifact.py build/operator-free-debug.apk --edition free
python3 tools/scan_artifact.py build/operator-paid-debug.apk --edition paid

# Full local/CI gate
GODOT="$GODOT" tools/ci_checks.sh
```

Core API: `src/core/core.gd` is the facade (`apply_action`, `auto_finish`, `blocked_feedback`, `clear_corridor`, `rejection_reason`, `evaluate_outcome`, `can_auto_finish`, `legal_actions`). `solver.gd` exposes (`is_winnable`, `solve`, `witness`, `next_winning_action`, `count_solutions`, `collect_metrics`, `enumerate_winning_sequences`, `enumerate_losing_conditions`) with optional shared `Solver.new_cache()`. `Core.apply_action` supports `{auto_finish:false, early_doom:false}` for witness replay.

## Android emulator (Play Games testing)

Use the **API 36 Google Play** system image for emulator development and Play Games testing.

- SDK package: `system-images;android-36;google_apis_playstore;x86_64`
- AVD: `medium_phone_36_play` (`~/.android/avd/medium_phone_36_play.avd/`)
- Expected config: Google Play image (`tag.id=google_apis_playstore`, `PlayStore.enabled=yes`), 1080×2400 portrait display.

Avoid the `google_apis` image / `medium_phone_36` AVD for Play Games testing: it lacks a real Play Store and Play Games sign-in fails.

```sh
SDKM=$HOME/Android/Sdk/cmdline-tools/latest/bin/sdkmanager
AVDM=$HOME/Android/Sdk/cmdline-tools/latest/bin/avdmanager
EMULATOR=$HOME/Android/Sdk/emulator/emulator
ADB=$HOME/Android/Sdk/platform-tools/adb

# Create image/AVD if needed
yes | "$SDKM" "system-images;android-36;google_apis_playstore;x86_64"
echo no | "$AVDM" create avd -n medium_phone_36_play \
  -k "system-images;android-36;google_apis_playstore;x86_64" -d medium_phone
# Set PlayStore.enabled=yes in the AVD config.ini if avdmanager writes no.

# Launch / install / launch app
"$EMULATOR" -avd medium_phone_36_play -port 5554
"$ADB" install -r build/operator-free-debug.apk
"$ADB" shell monkey -p eu.logophilia.operator -c android.intent.category.LAUNCHER 1
```

Verify the Play Store image with `"$ADB" shell pm path com.android.vending` (should resolve to `Phonesky.apk`). For Play Games tests, sign in on the emulator with an allowlisted tester account for project `501933055057`; the free debug APK is signed with the matching **Logophilia Operator Debug** OAuth credential. Galore uses its own package/OAuth link.
