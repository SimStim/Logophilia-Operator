# Logophilia Operator

**Logophilia Operator** (short name **Operator**; paid edition **Logophilia Operator Galore**, short name **Operator Galore**) is a portrait-orientation Android puzzle game that combines a Rush Hour-style exit-only garage with colour-matching, bus loading and forward planning. A PC/Steam release is a planned later target from the same Godot source.

Tourists queue at the top. A limited waiting row sits in the middle. Parked vehicles fill from the waiting row and depart when full. The player's only action is choosing which unblocked vehicle to send from the cramped garage to the parking bays.

The game is:

- **Offline-first**, with no ads, consumable purchases, boosters, energy or cheats.
- **Two editions from one source:** a fully playable free edition and a one-time paid edition with twice as many levels at launch (1:2 free:paid) plus all new levels generated after launch, which go to the paid edition first/only, and later per-level leaderboards. Paid-only code is physically excluded from the free build, not hidden behind a flag.
- **Deterministic:** all rules are integer-based and time-independent.
- **Data-driven:** every level is pre-built offline and proven solvable before it ships.
- **Icon-driven with short text:** clean icon/number layout, tutorial-through-play and an idle-triggered solver auto-play/attract mode (after 15 seconds without input on any view when no run timer is active; no demo icon; interrupting auto-play converts the demo into a normal playable level; “Auto Play on Idle” defaults on). Short text is allowed for clarity/warnings; the UI is localized in English, German, Spanish and Brazilian Portuguese (the centered top-bar flag on Home/explorer/Vault—USA = English, Germany = German, Bolivia = Spanish, Brazil = Brazilian Portuguese—opens a modal to pick from the four options; saved in settings), alongside the localized “Better Call Frank” queue billboard and Frank's quips. About separates “Godot License” and “Other Licenses” (music/fonts/icons, translated; official Godot MIT text stays verbatim English).
- **Player-respecting:** losses leave the final board visible to study and never auto-reset; an obviously won position auto-finishes itself; the **Vault** lets players skip any level without penalty and revisit it later.
- **Help when wanted:** *Call Frank* is advertised by the interactive “Better Call Frank” billboard in the queue area; tapping it gives one solver-chosen next move (highlighting the bus to tap, not auto-playing) for a score penalty; hinted runs rank below clean runs.
- **Themed & branded:** Light (Pearled Ivory), Dark (Bright Cobalt), exact-palette C=64 and ZX Spectrum themes with a System/Light/Dark/C=64/ZX Spectrum selector (System follows the phone setting), an accessibility Font size slider (Tiny/Small/Normal/Large/Huge), JetBrains Mono (Latin-1 subset) brand font, Font Awesome Free 7.3.1 Solid UI icons, and theme-independent logical colours with ink masks.
- **Remote soundtrack sync:** on launch over a validated unmetered network the game greets the Logophilia API, adopts any `usha` renewal, fetches `/operator/manifest` and downloads soundtrack tracks smallest-first via `/operator/download`. Files are size/SHA-256 verified and atomically cached in `user://music` with sidecars; cached music keeps playing offline. **No music files are bundled in the repo or packaged builds**: all app music comes from the remote cache in `user://music` (the playlist starts empty until sync populates it). On startup the app first shows a plain-color page with a centered animated spinner (same style as the level-selector loading spinner) before Home appears. In the free edition, after a successful greeting the app checks `/operator/announcement`; when rows are returned the spinner is removed before the full-size scrollable announcement modal appears with a centered “Announcement” title, text/image rows in order (oversized images scale to content width, smaller images stay native size and centered; http/https links are underlined/accent-coloured and open via the system handler), and a bottom Close button; after Close the app shows Home. When no announcement is returned the spinner is simply replaced by Home. The paid edition skips the announcement check.

## Status

**Milestone 5 is complete (2026-12-29)** — release signing and signed free/paid AABs are configured; remaining work is fine-tuning, level generation/content expansion, physical-device QA and human playtests (beyond M5). Supplied graphics are integrated under `assets/` (Frank art, vault door, Godot icon, CRT monitor, terminal/level backgrounds, raster vehicles, manuscript tourist tokens, editor portraits, genre illustrations, language flags, star icon and wordmark), with the JetBrains Mono Latin-1 font and Font Awesome Free 7.3.1 Solid icon font. The next art pass is planned for higher-fidelity car sprites, final level backgrounds and the CRT/window shader; remaining code-drawn chrome is limited to CRT scanline/vignette effects, the vehicle hint ring and the CRT monitor wrapper (see [docs/ASSET_HANDOFF.md](docs/ASSET_HANDOFF.md)).

Current gameplay and presentation:

- **Boarding** is event-driven and concurrent (`src/core/boarding_model.gd` + `src/presentation/boarding_director.gd`): a bus announces seats to a flat FIFO seat queue (colour, stable bus id, claimed flag) on arrival; SQ seats match occupied waiting-area slots left-to-right, claim, empty the slot and immediately request the next feed tourist; landed feed tourists fill the WA slot and immediately claim an unclaimed matching SQ seat; bus arrivals consume any claimed seat for that bus and full buses enter the departure queue. Tourist token flights run concurrently; vertical feed queues have no slide animation — a feed request removes the queue front and shifts that queue down one step immediately. Core `Rules`, solver, validator and generator use the same event-driven transition (`BoardingModel.from_quiescent_state` + deterministic FIFO settle).
- **FIFO approach lane:** unblocked garage buses can always be dispatched, even when parking is full. The bus leaves the garage immediately (unblocking other buses) and, if no bay is free, waits in a FIFO approach lane without occupying a bay, announcing seats or changing boarding/feed state. When a bay frees, the first approach bus is promoted, parks, announces seats and boards normally.
- **Now-playing ticker:** only while the level board is shown, when a new music track starts a single-line translucent (50%) dimmed strip inside the bottom of the CRT monitor screen scrolls right-to-left once with `Playing now: Idoru Toei's musical version of <track title>` (extension omitted), warped downward in the middle by a curvature shader and rendered behind CRT scanlines/glass; it disappears after the last glyph leaves the screen edge. Not shown on Home/explorer/Vault. On a new level while the ticker is still running, it resumes from its previous horizontal position; once finished it does not restart for that song.
- **Temporary inspection pacing:** tourist token flights are slowed to 2× duration via `BoardingDirector.TOURIST_ANIMATION_SLOWDOWN = 2.0` (boarding 1.44s, refill 0.64s), with 25% faster tourist flights and bus motion animations (`*_ANIMATION_SPEEDUP = 1.25`) and an 80 ms WA-slot empty pause; auto-resolution and manual-completion speedup are 2×. Set constants to restore.
- **Modals:** opening Settings, About, leave-confirm or Vault-confirm does not freeze animations/timer; cascades continue and the timer keeps running until the board is steady idle under the modal, then pauses until the modal closes.
- **Presentation:** 2D top-down directional vehicle art (no chevrons/markers), CRT monitor overlay, single-row 45° terminal on the unified window-view/lane art (no painted parking boxes; lane 137.5 logical px), full-height feed queues behind the billboard with 22px tourist tokens, compact borderless waiting row (two-row above 14; W 2–30), score card rows Target/Timer/Frank with real Frank portrait, Call Frank billboard/quips/highlight, procedural audio, 15s global idle demo, animated selected-card loading spinner (threaded LevelScreen load + frame-chunked build with texture prefetch), persistent Vault/Levels/Restart/About/Settings level top bar (Restart centered; no language flag on the level board) and Vault/Levels/Flag/About/Settings Home/explorer/Vault top bar (flag centered between Levels and About), app title/logo Home target, home “?” three-page swipeable/paged instructions (Specialists with editor cars/capacities, Genres, untitled slogans), plain monochrome startup splash background only (no Frank boot image, logo or text), procedural window-pane weather overlay (`clear`/`hot`/`plasma` randomized per opened level, persisted Settings “Weather effects” toggle default on), scrollable tiered level explorer with next-playable auto-focus, per-tier unlock and visible non-selectable vaulted cards, vault-door suction auto-next flow, exact `scoreVersion = 2` scoring, and save records keyed by canonical gameplay `contentHash` (`saveVersion = 3`).
- **Rules/format:** `rulesVersion = 2` / `schemaVersion = 2` (provisional). Current levels are temporary dev content: `data/levels/paid/` has 200 indexed files (`level-0001`…`level-0200`, 40 per tier) and `data/levels/free/` has every 2nd indexed level for the initial-launch 1:2 free:paid split (`level-0001`, `level-0003`, … `level-0199`; 100 files, 20 per tier); `free.json`/`paid.json` carry ordered IDs and edition `levelsDir`. Any new levels generated in the future go to the paid edition first/only. Their stored proofs are not re-solved or CI-gated; final campaign levels will be generated and proven after the generator is locked down.

### Release builds and signing

Release builds use the same git-ignored `keystore.properties` pattern as Embers. The actual keystore and password live outside the repo in the Nextcloud:

- `../Documents/keystores/operator-release.keystore` (alias `operator`, `CN=Operator Release, OU=Mobile, O=Logophilia, C=DE`)
- `../Documents/keystores/operator-release-KEYSTORE-PASSWORD.txt`

The git-ignored `keystore.properties` in the repo root points at those files with an absolute path. Back up the keystore and password together; never commit them. CI/other machines can inject `OPERATOR_KEYSTORE_RELEASE`, `OPERATOR_KEYSTORE_RELEASE_USER` and `OPERATOR_KEYSTORE_RELEASE_PASSWORD` instead; optional `OPERATOR_VERSION_CODE` (default `3`) and `OPERATOR_VERSION_NAME` (default `0.0.2`) set the Android version.

```sh
GODOT=/path/to/godot tools/build_release.sh android-free aab      # build/operator-free-release.aab
GODOT=/path/to/godot tools/build_release.sh android-paid aab      # build/operator-paid-release.aab
GODOT=/path/to/godot tools/build_release.sh android-free release  # build/operator-free-release.apk
```

AAB exports use Godot's Gradle Android build (`Android Free AAB` / `Android Paid AAB` presets, `android_source.zip` from the Godot export templates; generated `android/` and `export_presets.cfg` are git-ignored) with R8 minification enabled (`gradle_build/minification=true`). The R8 mapping is embedded in the AAB and copied beside each artifact as `build/operator-<flavor>-release-mapping.txt`. Every release APK/AAB build also puts the matching official Godot Android native debug symbols zip beside the artifact as `build/operator-<flavor>-release-debug-symbols.zip` (downloaded once from the matching `godot-builds` release and cached under `build/debug-symbols/`; override with `OPERATOR_DEBUG_SYMBOLS_PATH`). Upload that zip under Native debug symbols in Play Console to resolve the missing-debug-symbols warning. Every build runs `tools/scan_artifact.py` to enforce free/paid isolation and `tools/build_release.sh` runs `godot --headless --path . --import` first so tracked `.import` sidecar changes (lossy WebP 90% texture compression) are always reimported. Unused legacy board/raindrop assets have been removed from `assets/`.

### Release cut checklist / staging note

For every future release:

1. Bump the version consistently:
   - `tools/generate_export_presets.py` defaults: `OPERATOR_VERSION_CODE` (+1) and `OPERATOR_VERSION_NAME`
   - `project.godot` `application/config/version`
   - `src/app/music_config.gd` `CLIENT_VERSION` and the matching assertion in `tests/test_music_sync.gd`
   - version/test-count mentions in `README.md`, `AGENT.md`, `docs/IMPLEMENTATION_PLAN.md`, `docs/M5_MEASUREMENTS.md`
2. Run `GODOT=/tmp/opencode/godot/Godot_v4.8-stable_linux.x86_64 tools/ci_checks.sh` and confirm core/UI tests and free/paid PCK scans pass.
3. Build all four signed release artifacts sequentially (never run Godot exports in parallel; they share temp/build files):
   - `tools/build_release.sh android-free release build/operator-free-release.apk`
   - `tools/build_release.sh android-paid release build/operator-paid-release.apk`
   - `tools/build_release.sh android-free aab build/operator-free-release.aab`
   - `tools/build_release.sh android-paid aab build/operator-paid-release.aab`
4. Verify versions/signatures (`aapt2 dump badging`, `apksigner verify`, `jarsigner -verify`) and stage to `/home/Ed/Nextcloud-Logophilia/Logophilia.eu/Apps/Logophilia-Operator/`:
   - `LogophiliaOperator-<version>.apk`
   - `LogophiliaOperator-<version>.aab`
   - `LogophiliaOperator-paid-<version>.apk`
   - `LogophiliaOperator-paid-<version>.aab`
   - `LogophiliaOperator-<version>-debug-symbols.zip`
   - `LogophiliaOperator-paid-<version>-debug-symbols.zip`
5. In Play Console upload each edition's `.aab` and the matching native debug symbols zip under **Native debug symbols**. The debug symbols are the shared official Godot Android release symbols (~759 MB each; same contents for free/paid). Keep `build/operator-<flavor>-release-mapping.txt` beside each AAB for R8 deobfuscation.

| Document | Purpose |
| --- | --- |
| [docs/GAME_RULES.md](docs/GAME_RULES.md) | Gameplay rules, event-driven boarding, outcomes, scoring and invariants |
| [docs/LEVEL_FORMAT.md](docs/LEVEL_FORMAT.md) | v2 level data format, oriented pose geometry, validation rules and solver output |
| [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) | Architecture, solver, UX, Vault/Frank, editions, themes, testing and next milestones |
| [docs/ASSET_HANDOFF.md](docs/ASSET_HANDOFF.md) | Graphics asset status and placement contract |
| [docs/VECTOR_ART_PIPELINE.md](docs/VECTOR_ART_PIPELINE.md) | Inkable vector/palette-mode raster art design and exported `art-src/vector/` bases |
| [docs/M5_MEASUREMENTS.md](docs/M5_MEASUREMENTS.md) | Current presentation/scoring/audio/content measurements |
| [AGENT.md](AGENT.md) | Quick orientation for future sessions, including Android emulator instructions |

## Key decisions

- **Engine:** Godot 4.x with GDScript, 2D Compatibility renderer; Android portrait first, PC/Steam later via desktop exports and GodotSteam.
- **Core design:** pure deterministic `src/core/` shared by runtime, solver, validator, generator and tests. Runtime boarding is the event-driven SQ/WA/feed `BoardingModel`; `Rules` settles it deterministically for solver/generator/validator.
- **Garage & terminal:** exit-only CRT camera viewport with no grid; vehicles are oriented rectangles at arbitrary 0–359° angles moving forward; forward corridor sweeps to garage boundary; no chevrons or persistent block markers. Terminal is one row of 45° platforms above a drive lane: buses approach from the right, turn nose-in, and full buses reverse out to the left. Shared drive lane is single-occupancy with approaching-bus priority.
- **No undo, recall, cheats or auto-playing hints.** Unlimited restarts. Loss on deadlock or exact-solver-proven no-win continuation; auto-finish triggers as soon as all remaining garage vehicles are unblocked, the approach lane is empty and they fit in free bays (checked on dispatch and bay-freeing departure), with a 2× animation speedup also when the player manually empties the garage.
- **Vault (skip):** top-left vault-door button in every view opens the Vault screen; count badge is persistent. Confirmation only while a run is active; the on-board vault door triggers suction vaulting and auto-loads the next non-vaulted level. Solved levels hide the board vault door and cannot be vaulted.
- **Call Frank (hint):** interactive billboard in the queue area; solver highlights the next winning garage bus with pulsing ring/vibration, angry bunny Frank quips; successful calls subtract 10% of clean score per call (floor 0); clean bests rank above hinted; no charge/no highlight if not winnable.
- **Scoring (`scoreVersion = 2`):** base 1000 + half-up round(1000 × losingStates/winningStates); elapsed whole seconds, max 10% time deduction; linear 10%-of-clean hint penalty; clean/hinted bests stored separately.
- **Edition content policy:** initial-launch free/paid level split is 1:2 (free gets every 2nd indexed launch level; paid has twice as many levels); any levels generated after launch are added to the paid edition first/only.
- **Save/settings:** local versioned `user://save.json` with atomic write/backup; records keyed by canonical gameplay `contentHash` (`saveVersion = 3`); no mid-level save. Settings persist Sound/Music volume in 10% steps (defaults 10%/20%), `autoPlay` (default on), `weatherEffects` (default on), `fontScale`, `theme` (`system`/`light`/`dark`/`c64`/`zx`), `language` (`en`/`de`/`es`/`pt`).
- **Themes & typography:** Pearled Ivory Light, Bright Cobalt Dark, exact Pepto C=64 and ZX Spectrum palettes (retro themes never shade/blend); JetBrains Mono Regular Latin-1 subset (OFL) and Font Awesome Free 7.3.1 Solid UI icons (CC BY 4.0 icons / OFL font), attributed in About → Licenses.
- **Top bar:** Vault / Levels / Restart (level only) / About / Settings, always active; title line acts as Home; no on-screen Back button; modals close on backdrop tap; confirmations only while a run is active.
- **Content/tooling:** offline generator `tools/generate_levels.php` (default output `data/levels/paid`) + persistent `tools/rules_bridge.gd` + `tools/generator_ranges.json` + `tools/level_pipeline.gd`/`layout_generator.gd`; `tools/index_levels.php` redistributes tiers, writes paid/free level sets (initial-launch 1:2 split; future generated levels are paid-first/only) and updates pack manifests; `tools/validate_levels.gd`, `tools/update_level_proof.gd`, `tools/solve_level.gd`, `tools/replay_witness.gd`, `tools/difficulty_report.gd`, `tools/layout_calibration.gd` are the current Godot tooling. Packs live under `data/packs/` (`free.json`, `paid.json`) with edition `levelsDir`; free/paid debug/release/AAB builds via `tools/build_release.sh` package only the matching level set and scan isolation; CI skips validation of temporary shipped levels.
- **Deferred/later:** paid-only online leaderboards (custom server-validated backend), clearing/wildcard courier (rule-changing, not planned), next art pass (higher-fidelity cars, level backgrounds, CRT/window shader), remaining chrome polish, physical-phone QA/playtests, broader content beyond 50–100+ curated levels and 20–30-vehicle fallback packaging, remaining alternate themes.

## Repository layout

```text
.
├── README.md
├── AGENT.md               # quick orientation for future sessions + headless commands
├── AGENTS.md              # pointer to AGENT.md for tool auto-discovery
├── project.godot          # Godot 4.8 project skeleton / portrait main scene
├── docs/                  # current rules, format, plan, assets, art pipeline, measurements
├── art-src/               # untouched source art and vector bases (excluded from exports)
├── assets/                # imported final graphics and bundled fonts
├── data/
│   ├── vehicle_types.json # frozen vehicle type capacity table (4/8/12/16/24)
│   ├── levels/            # edition dev sets: free/ (initial-launch 1:2, 100 files) and paid/ (200 files)
│   ├── packs/             # free/paid pack manifests (ordered levels + levelsDir)
│   └── i18n/              # frank_quips.json, ui_strings.json (en/de/es/pt + flags), licenses.json
├── src/
│   ├── core/              # pure rules, boarding model, solver, validator, geometry (no nodes/time/floats/RNG)
│   ├── presentation/      # app shell, explorer/Vault/demo, level screen, board/vehicle/overlay/CRT views, boarding director
│   ├── app/               # SaveStore, scoring (v2), Frank quips, i18n/ui_text, audio, music sync, catalog/pack loader, progression, timer
│   └── paid/              # paid-only modules/placeholders; physically excluded from free exports
├── tests/                 # headless core + UI flow tests and fixtures
├── tools/                 # validator, solver, generator/bridge, proof updater, build/release/scan scripts
└── build/                 # local exports, ignored
```

## Remote

GitHub: <https://github.com/SimStim/Operator> (`main`).
