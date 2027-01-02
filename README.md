# Logophilia Operator

**Logophilia Operator** (short name **Operator**; paid edition **Logophilia Operator Galore**, short name **Operator Galore**) is a portrait-orientation Android puzzle game that combines a Rush Hour-style exit-only garage with colour-matching, bus loading and forward planning. It is built with Godot 4.8 / GDScript.

Tourists queue at the top. A limited waiting row sits in the middle. Parked vehicles fill from the waiting row and depart when full. The player's only action is choosing which unblocked vehicle to send from the cramped garage to the parking bays.

The game is:

- **Offline-first**, with no ads, consumable purchases, boosters, energy or cheats.
- **Two editions from one source:** a fully playable free edition and a one-time paid edition with twice as many levels (1:2 free:paid) plus all new levels, which go to the paid edition first/only. Paid-only code is physically excluded from the free build, not hidden behind a flag.
- **Deterministic:** all rules are integer-based and time-independent.
- **Data-driven:** every level is pre-built offline and proven solvable before it ships.
- **Icon-driven with short text:** clean icon/number layout, tutorial-through-play and an idle-triggered solver auto-play/attract mode (after 15 seconds without input on any view when no run timer is active; no demo icon; interrupting auto-play converts the demo into a normal playable level; “Auto Play on Idle” defaults on). Short text is allowed for clarity/warnings; the UI is localized in English, German, Spanish and Brazilian Portuguese (the centered top-bar flag on Home/explorer/Vault—USA = English, Germany = German, Bolivia = Spanish, Brazil = Brazilian Portuguese—opens a modal to pick from the four options; saved in settings), alongside the localized “Better Call Frank” queue billboard and Frank's quips. About separates “Godot License” and “Other Licenses” (music/fonts/icons, translated; official Godot MIT text stays verbatim English).
- **Player-respecting:** losses leave the final board visible to study and never auto-reset; an obviously won position auto-finishes itself; the **Vault** lets players skip any level without penalty and revisit it later.
- **Help when wanted:** *Call Frank* is advertised by the interactive “Better Call Frank” billboard in the queue area; tapping it gives one solver-chosen next move (highlighting the bus to tap, not auto-playing) for a score penalty; hinted runs rank below clean runs.
- **Themed & branded:** Light (Pearled Ivory), Dark (Bright Cobalt), exact-palette C=64 and ZX Spectrum themes with a System/Light/Dark/C=64/ZX Spectrum selector (System follows the phone setting), an accessibility Font size slider (Tiny/Small/Normal/Large/Huge), JetBrains Mono (Latin-1 subset) brand font, Font Awesome Free 7.3.1 Solid UI icons, and theme-independent logical colours with ink masks.
- **Remote soundtrack sync:** on launch over a validated unmetered network the game greets the Logophilia API, adopts any `usha` renewal, fetches `/operator/manifest` and downloads soundtrack tracks smallest-first via `/operator/download`. Files are size/SHA-256 verified and atomically cached in `user://music` with sidecars; cached music keeps playing offline. **No music files are bundled in the repo or packaged builds**: all app music comes from the remote cache in `user://music` (the playlist starts empty until sync populates it). On startup the app first shows a plain-color page with a centered animated spinner (same style as the level-selector loading spinner) before Home appears. In the free edition, after a successful greeting the app checks `/operator/announcement`; when rows are returned the spinner is removed before the full-size scrollable announcement modal appears with a centered “Announcement” title, text/image rows in order (oversized images scale to content width, smaller images stay native size and centered; http/https links are underlined/accent-coloured and open via the system handler), and a bottom Close button; after Close the app shows Home. When no announcement is returned the spinner is simply replaced by Home. The paid edition skips the announcement check.

## Gameplay and presentation

- **Boarding** is event-driven and concurrent (`src/core/boarding_model.gd` + `src/presentation/boarding_director.gd`): a bus announces seats to a flat FIFO seat queue (colour, stable bus id, claimed flag) on arrival; SQ seats match occupied waiting-area slots left-to-right, claim, empty the slot and immediately request the next feed tourist; landed feed tourists fill the WA slot and immediately claim an unclaimed matching SQ seat; bus arrivals consume any claimed seat for that bus and full buses enter the departure queue. Tourist token flights run concurrently; vertical feed queues have no slide animation — a feed request removes the queue front and shifts that queue down one step immediately. Core `Rules`, solver, validator and generator use the same event-driven transition (`BoardingModel.from_quiescent_state` + deterministic FIFO settle).
- **FIFO approach lane:** unblocked garage buses can always be dispatched, even when parking is full. The bus leaves the garage immediately (unblocking other buses) and, if no bay is free, waits in a FIFO approach lane without occupying a bay, announcing seats or changing boarding/feed state. When a bay frees, the first approach bus is promoted, parks, announces seats and boards normally.
- **Now-playing ticker:** only while the level board is shown, when a new music track starts a single-line translucent (50%) dimmed strip inside the bottom of the CRT monitor screen scrolls right-to-left once with `Playing now: Idoru Toei's musical version of <track title>` (extension omitted), warped downward in the middle by a curvature shader and rendered behind CRT scanlines/glass; it disappears after the last glyph leaves the screen edge. Not shown on Home/explorer/Vault. On a new level while the ticker is still running, it resumes from its previous horizontal position; once finished it does not restart for that song.
- **Boarding animation pacing:** tourist token flights run at 2× duration via `BoardingDirector.TOURIST_ANIMATION_SLOWDOWN = 2.0` (boarding 1.44 s, refill 0.64 s), with 25% faster tourist flights and bus motion animations (`*_ANIMATION_SPEEDUP = 1.25`) and an 80 ms WA-slot empty pause; auto-resolution and manual-completion speedup are 2×.
- **Modals:** opening Settings, About, leave-confirm or Vault-confirm does not freeze animations/timer; cascades continue and the timer keeps running until the board is steady idle under the modal, then pauses until the modal closes.
- **Presentation:** 2D top-down directional vehicle art (no chevrons/markers), CRT monitor overlay, single-row 45° terminal on the unified window-view/lane art (no painted parking boxes; lane 137.5 logical px), full-height feed queues behind the billboard with 22px tourist tokens, compact borderless waiting row (two-row above 14; W 2–30), score card rows Target/Timer/Frank with real Frank portrait, Call Frank billboard/quips/highlight, procedural audio, 15s global idle demo, animated selected-card loading spinner (threaded LevelScreen load + frame-chunked build with texture prefetch), persistent Vault/Levels/Restart/About/Settings level top bar (Restart centered; no language flag on the level board) and Vault/Levels/Flag/About/Settings Home/explorer/Vault top bar (flag centered between Levels and About), app title/logo Home target, home “?” three-page swipeable/paged instructions (Specialists with editor cars/capacities, Genres, untitled slogans), plain monochrome startup splash background only (no Frank boot image, logo or text), startup spinner page, free-edition announcement modal, procedural window-pane weather overlay (`clear`/`hot`/`plasma` randomized per opened level, persisted Settings “Weather effects” toggle default on), scrollable tiered level explorer with next-playable auto-focus, per-tier unlock and visible non-selectable vaulted cards, vault-door suction auto-next flow, exact `scoreVersion = 2` scoring, and save records keyed by canonical gameplay `contentHash` (`saveVersion = 3`).
- **Rules/format:** `rulesVersion = 2` / `schemaVersion = 2`. The source pool is `data/levels/all/` (currently 88 levels: 50 zero-losing common tutorials and 38 scored levels). `tools/index_levels.php` derives `data/levels/paid/` (88 indexed files `level-0001`…`level-0088`; 50 common + 38 split across uncommon/rare/epic/legendary by baseScore) and `data/levels/free/` (every 2nd indexed slot for the 1:2 free:paid split, 44 files) from the configured paths in `tools/level_config.json`; `free.json`/`paid.json` carry ordered IDs and edition `levelsDir`. Levels carry stored solver proofs and content hashes; CI runs tests and free/paid build-isolation scans.

### Release builds and signing

Release builds use the same git-ignored `keystore.properties` pattern as Embers. The actual keystore and password live outside the repo in the Nextcloud:

- `../Documents/keystores/operator-release.keystore` (alias `operator`, `CN=Operator Release, OU=Mobile, O=Logophilia, C=DE`)
- `../Documents/keystores/operator-release-KEYSTORE-PASSWORD.txt`

The git-ignored `keystore.properties` in the repo root points at those files with an absolute path. Back up the keystore and password together; never commit them. CI/other machines can inject `OPERATOR_KEYSTORE_RELEASE`, `OPERATOR_KEYSTORE_RELEASE_USER` and `OPERATOR_KEYSTORE_RELEASE_PASSWORD` instead; optional `OPERATOR_VERSION_CODE` (default `4`) and `OPERATOR_VERSION_NAME` (default `0.0.3`) set the Android version.

```sh
GODOT=/path/to/godot tools/build_release.sh android-free aab      # build/operator-free-release.aab
GODOT=/path/to/godot tools/build_release.sh android-paid aab      # build/operator-paid-release.aab
GODOT=/path/to/godot tools/build_release.sh android-free release  # build/operator-free-release.apk
```

AAB exports use Godot's Gradle Android build (`Android Free AAB` / `Android Paid AAB` presets, `android_source.zip` from the Godot export templates; generated `android/` and `export_presets.cfg` are git-ignored) with R8 minification enabled (`gradle_build/minification=true`). The R8 mapping is embedded in the AAB and copied beside each artifact as `build/operator-<flavor>-release-mapping.txt`. Every release APK/AAB build also puts the matching official Godot Android native debug symbols zip beside the artifact as `build/operator-<flavor>-release-debug-symbols.zip` (downloaded once from the matching `godot-builds` release and cached under `build/debug-symbols/`; override with `OPERATOR_DEBUG_SYMBOLS_PATH`). The debug-symbols zip only changes when the Godot engine version changes; `tools/build_release.sh` skips rewriting an identical copy, and `tools/stage_release.sh <version>` stages release APK/AABs into `../Apps/Logophilia-Operator/` while skipping new debug-symbols copies if the destination already contains identical symbols. Every build runs `tools/scan_artifact.py` to enforce free/paid isolation and `tools/build_release.sh` runs `godot --headless --path . --import` first so tracked `.import` sidecar changes (lossy WebP 90% texture compression) are always reimported.

| Document | Purpose |
| --- | --- |
| [docs/GAME_RULES.md](docs/GAME_RULES.md) | Gameplay rules, event-driven boarding, outcomes, scoring and invariants |
| [docs/LEVEL_FORMAT.md](docs/LEVEL_FORMAT.md) | v2 level data format, oriented pose geometry, validation rules and solver output |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Architecture, solver, UX, Vault/Frank, editions, themes, testing and design decisions |
| [docs/ASSET_HANDOFF.md](docs/ASSET_HANDOFF.md) | Graphics asset reference and placement contract |
| [docs/MEASUREMENTS.md](docs/MEASUREMENTS.md) | Presentation, scoring, audio and content measurements |
| [AGENT.md](AGENT.md) | Developer reference and commands |

## Key decisions

- **Engine:** Godot 4.8 with GDScript, 2D Compatibility renderer, portrait Android.
- **Core design:** pure deterministic `src/core/` shared by runtime, solver, validator, generator and tests. Runtime boarding is the event-driven SQ/WA/feed `BoardingModel`; `Rules` settles it deterministically for solver/generator/validator.
- **Garage & terminal:** exit-only CRT camera viewport with no grid; vehicles are oriented rectangles at arbitrary 0–359° angles moving forward; forward corridor sweeps to garage boundary; no chevrons or persistent block markers. Terminal is one row of 45° platforms above a drive lane: buses approach from the right, turn nose-in, and full buses reverse out to the left. Shared drive lane is single-occupancy with approaching-bus priority.
- **No undo, recall, cheats or auto-playing hints.** Unlimited restarts. Loss on deadlock or exact-solver-proven no-win continuation; auto-finish triggers as soon as all remaining garage vehicles are unblocked, the approach lane is empty and they fit in free bays (checked on dispatch and bay-freeing departure), with a 2× animation speedup also when the player manually empties the garage.
- **Vault (skip):** top-left vault-door button in every view opens the Vault screen; count badge is persistent. Confirmation only while a run is active; the on-board vault door triggers suction vaulting and auto-loads the next non-vaulted level. Solved levels hide the board vault door and cannot be vaulted.
- **Call Frank (hint):** interactive billboard in the queue area; solver highlights the next winning garage bus with pulsing ring/vibration, angry bunny Frank quips; successful calls subtract 10% of clean score per call (floor 0); clean bests rank above hinted; no charge/no highlight if not winnable.
- **Scoring (`scoreVersion = 2`):** base 1000 + half-up round(1000 × losingStates/winningStates); elapsed whole seconds, max 10% time deduction; linear 10%-of-clean hint penalty; clean/hinted bests stored separately.
- **Edition content policy:** free/paid level split is 1:2 (free gets every 2nd indexed launch level; paid has twice as many levels); any levels generated after launch are added to the paid edition first/only.
- **Save/settings:** local versioned `user://save.json` with atomic write/backup; records keyed by canonical gameplay `contentHash` (`saveVersion = 3`); no mid-level save. Settings persist Sound/Music volume in 10% steps (defaults 10%/30%), `autoPlay` (default on), `weatherEffects` (default on), `autoResolve` (default on), `fontScale`, `theme` (`system`/`light`/`dark`/`c64`/`zx`), `language` (`en`/`de`/`es`/`pt`).
- **Themes & typography:** Pearled Ivory Light, Bright Cobalt Dark, exact Pepto C=64 and ZX Spectrum palettes (retro themes never shade/blend); JetBrains Mono Regular Latin-1 subset (OFL) and Font Awesome Free 7.3.1 Solid UI icons (CC BY 4.0 icons / OFL font), attributed in About → Licenses.
- **Top bar:** Vault / Levels / Restart (level only) / About / Settings, always active; title line acts as Home; no on-screen Back button; dialogs close on backdrop tap where applicable (the announcement modal uses its Close button); confirmations only while a run is active.
- **Content/tooling:** offline generator `tools/generate_levels.php` (writes source pool `data/levels/all` by default) + persistent `tools/rules_bridge.gd` + `tools/generator_ranges.json` + `tools/level_pipeline.gd`/`layout_generator.gd`; shared `tools/level_config.json` defines `allDir`, `freeDir`, `paidDir`, `freeStride` and pack paths; `tools/index_levels.php` reads `all`, redistributes tiers, and regenerates paid/free level sets (all Common levels free; configured 1:2 split applied only to non-Common tiers) plus pack manifests; `tools/validate_levels.gd`, `tools/update_level_proof.gd`, `tools/solve_level.gd`, `tools/replay_witness.gd`, `tools/difficulty_report.gd`, `tools/layout_calibration.gd` are the Godot tooling. Packs live under `data/packs/` (`free.json`, `paid.json`) with edition `levelsDir`; free/paid debug/release/AAB builds via `tools/build_release.sh` package only the matching level set and scan isolation.

## Repository layout

```text
.
├── README.md
├── AGENT.md               # developer reference and commands
├── AGENTS.md              # pointer to AGENT.md for tool auto-discovery
├── project.godot          # Godot 4.8 project skeleton / portrait main scene
├── docs/                  # rules, format, architecture, assets, measurements
├── art-src/               # source sprites + editable XCF masters (excluded from exports)
├── assets/                # imported final graphics and bundled fonts
├── data/
│   ├── vehicle_types.json # frozen vehicle type capacity table (4/8/12/16/24)
│   ├── levels/            # source all/ (88) plus indexed sets: free/ (44, 1:2 split) and paid/ (88)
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
