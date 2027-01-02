# Operator — Architecture and Design

## 1. Product summary

**Logophilia Operator** (free; short **Operator**) and **Logophilia Operator Galore** (paid; short **Operator Galore**) are portrait Android puzzle games built in Godot 4.8 / GDScript. The player dispatches unblocked vehicles from an exit-only oriented garage to a limited terminal; waiting tourists board matching buses, full buses depart, and the level is won when the board is empty.

Design pillars: offline-first, deterministic, data-driven and solver-verified; no ads/consumables/boosters/undo; unlimited restart; losses keep the board visible for study; Vault skips levels; Call Frank gives one solver-proven next move for a score cost; clean scores rank above hinted scores.

## 2. Technology choices

- **Godot 4.8 / GDScript**, 2D Compatibility renderer, portrait Android.
- Pure deterministic core in `src/core/` (no scene nodes, time, floats or randomness).
- Level JSON format (`schemaVersion = 2`, `rulesVersion = 2`) with oriented garage poses and exact offline solver proofs.
- Headless GDScript test/tool runners; CI workflow calls `tools/ci_checks.sh`.
- PHP CLI orchestrates random-range generation and tier indexing through a persistent headless Godot bridge (`tools/rules_bridge.gd`).
- Python helpers generate export presets, remote music config and import source artwork; signing keys and secrets stay outside the repo.

## 3. Architecture

### 3.1 Layers

```text
src/core/          pure rules/boarding model/solver/validator/geometry/feed/level definitions
src/app/           SaveStore, scoring, timer, audio/music sync, catalog/packs, progression, Play Games, i18n
src/presentation/  app shell, explorer/Vault/demo, level screen, board/overlays/CRT, Soundtracker, boarding director
src/themes/        palettes, font scale, tier colours, fonts, icons
src/paid/          paid-only modules (excluded from free exports at build time)
data/              vehicle types, level source/edition sets, pack manifests, achievement marker, i18n
tools/             generator/bridge, indexer, validator/solver/proof/replay/report/build/scan scripts
```

### 3.2 Core data and event model

- `LevelDef` parses immutable level JSON: colours, garage bounds, feed queues/pattern → deterministic feed stream/sources, waiting slots, parking bays, oriented vehicle poses, flat `exitPaths`, solver metadata and `contentHash`.
- `GameState` stores waiting slots, feed cursor, garage bitmask, parked buses (oldest first with onboard/bay data), approach FIFO (vehicles waiting for a bay with no onboard/seat state), outcome and action count. Canonical keys include garage/waiting/feed/parked/approach and exclude bay/outcome/action count.
- `BoardingModel` is pure state + atomic transitions: dispatch removes from garage and appends to approach FIFO; if a bay is free it promotes to parked and emits `approach_promoted` (quiescent rules announce seats), otherwise it waits unassigned. Bus arrival announces vacant SQ seats (flat FIFO `{colour, bus id, claimed flag}`) and matches occupied WA slots left-to-right, clearing the slot and requesting the next feed tourist. Feed landing fills the WA slot and immediately claims the first unclaimed matching SQ seat. Tourist arrival at a bus removes any claimed seat for it, increments onboard and requests departure when full, freeing the bay and promoting the next approach vehicle.
- `Rules._dispatch_core` reconstructs a quiescent `BoardingModel` from `GameState`, dispatches and settles effects deterministically, returning the next state plus events (`vehicle_dispatched`, `bus_arrived`, `tourist_claimed`, `tourist_boarded`, `feed_requested`, `slot_refilled`, `vehicle_departed`). Solver, validator, generator and runtime share this transition.
- `Core` facade orders outcomes: win → auto-finish trigger → immediate deadlock → early-doom (`Solver` or stored solutions).
- `Solver` explores structurally legal dispatches; `next_winning_action` powers Call Frank; `count_solutions`/`collect_metrics` feed scoring and indexing. Stored proofs keep one complete cut in `solver.solutions`: the smaller complete winning full-sequence set (`vehicle_indices_v1`) or complete minimal losing-prefix antichain (`losing_indices_v1`, empty for all-winnable levels). Runtime/validator support both; all-winnable hints pick any legal move deterministically from state key.

### 3.3 Editions, themes, Vault, Frank, achievements and leaderboards

- **Editions:** one source, compile-time export excludes. Free `eu.logophilia.operator` / **Operator**; paid `eu.logophilia.operator.galore` / **Operator Galore**. `data/levels/all/` is the source pool; `tools/index_levels.php` derives `data/levels/free/` and `data/levels/paid/` plus pack manifests using paths and split ratio in `tools/level_config.json`. Free artifacts ship only the free manifest/levels; paid artifacts ship the complete paid manifest/levels; both exclude `data/levels/all/**`; free additionally omits `src/paid/**` and paid-only modules. `tools/scan_artifact.py` enforces isolation.
- **Themes:** `default_palette.gd` provides System (follows phone setting), Light (Pearled Ivory), Dark (Bright Cobalt), C=64 (exact Pepto palette) and ZX Spectrum (exact palette). Retro themes never shade/lighten/blend palette colours. Logical `color-1`…`color-6` map through ink masks and `Palette.COLOR_VISUALS`; raster art resolves the assigned hue asset.
- **Typography/icons:** JetBrains Mono Regular Latin-1 subset (OFL) for UI text, Font Awesome Free 7.3.1 Solid via `IconArt` for UI icons (CC BY 4.0 icons / OFL font), bundled licenses listed in About → Licenses. Five-level `Fonts.FONT_SCALE` accessibility slider.
- **Vault:** top-left Vault button in every view opens the Vault screen with persistent count badge. Confirmation only while a run is active. On-board vault door triggers suction, marks `vaulted`, auto-loads the next non-vaulted level; winning from Vault clears vaulted and marks solved; solved levels hide the board vault door.
- **Call Frank:** interactive queue billboard; `next_winning_action` highlights the garage bus with pulsing ring/vibration and a Frank quip from `data/i18n/frank_quips.json`; never dispatches or pauses the timer. Successful calls apply 10% clean-score penalty per call; clean/hinted bests are separate; unwinnable states give no charge/highlight.
- **Achievements/leaderboards:** `AchievementService`/`LeaderboardService` evaluate local save/catalog state and sync through `PlayGamesBackend` (Play Games plugin calls queued until sign-in). Frozen catalogs, conditions and scoring are in `docs/ACHIEVEMENTS.md` and `docs/LEADERBOARDS.md`; the free-level marker coordinates free/Galore completionists and cumulative boards.

## 4. Rules implementation overview

- Feed construction consumes every tourist once with deterministic pattern/queue fallback; initial waiting row is the first W feed tourists.
- Boarding tests cover SQ/WA matching atomicity, feed request/landing, bus allocation order, full departure, feed exhaustion, duplicate arrival idempotency and state reconstruction.
- Rules tests cover event order, rejection reasons, auto-finish/win/deadlock/early-doom, determinism/witness replay and auto-finish equivalence.
- Geometry validates rotated footprints inside garage bounds, no overlap/touch, exact forward swept corridors/blockers and peeling acyclicity; validator rejects geometry/corridor mismatches, bad hashes, bad witness/solution replay and content-budget violations.
- **Level pipeline:** generator samples/solves candidates into `data/levels/all/`; indexer requires winnable proofs, puts zero-losing levels in Common, sorts remaining levels by game `baseScore` and assigns them to Uncommon (0–1999), Rare (2000–2999), Epic (3000–3999) or Legendary (4000+), renumbers sequentially, writes all Common levels plus every `freeStride`-th non-Common level to the free set, and regenerates packs/marker. Saves and leaderboard records follow `contentHash`.

## 5. Presentation and UX

### 5.1 Screen flow

`app_root.tscn`/`app_root.gd` owns shared `SaveStore`, `LevelCatalog`, `Progression`, audio/services and overlays. Startup first shows a plain-color `StartupSpinner`; free edition checks `/operator/announcement` after API greeting and may show the scrollable **Announcement** modal (text/image rows, tappable links, fixed Close) before Home; paid edition skips the announcement check. Startup empty/failed checks go straight to Home.

The persistent header has a title line (Logophilia logo + short edition name, Home target) above the top menu row: Vault / Levels / Restart (level only) / About / Settings; Home/explorer/Vault use Vault / Levels / Flag / About / Settings (flag centered between Levels and About, opens en/de/es/pt picker). Home shows Frank, title/tagline, a HUD icon row **Achievements — Music — Leaderboards**, the **Press > on Tape** button, then the centered Help “?” button; Help opens the three-page swipeable/paged instructions modal (Specialists, Genres, untitled Frank/slogans page). No on-screen Back button; Android Back/Escape/Levels follow active-run leave rules. Backdrop taps close modals; About shows the app version from project settings, a dedication line (“For Marcus, and Pitambara.”), the Godot icon and scrollable licenses. Settings labels support embedded `\n` line breaks.

### 5.2 Board and visual language

- Portrait layout from pure `BoardLayout` math: full-height feed queues behind the billboard on unified window-view art with 22px tokens and deterministic ±10px jitter; compact borderless waiting row (~7.2% height, two rows above 14 slots); single-row 45° terminal above single-occupancy drive lane (lane 137.5 logical px, no painted bay boxes); compact terminal platform zone reclaims height into queues; CRT monitor overlay masks the clipped garage viewport; directional top-down vehicle art has no chevrons/persistent block markers. One shared terminal scale preserves relative footprints.
- Explorer: five stars-only tier tabs, scrollable card grid with next-playable auto-focus, tourist/bus counts, solved check/score, lock/vault emblems; vaulted cards visible non-selectable; per-tier first level always playable, sequential unlock within tier.
- `WindowOverlay`: `clear`/`hot`/`plasma` weather-glass modes selected per opened level (avoiding immediate repeats; `OPERATOR_WEATHER` / `--operator-weather=` override), disabled by persisted Settings `weatherEffects` toggle (default on); presentation-only.

### 5.3 Boarding animation, input and ticker

- `BoardingDirector` owns a FIFO event queue and concurrent `TouristToken` Tween flights; model transitions never await. Animation callbacks post feed/tourist events; vertical feed queues shift immediately on request with no slide. Only same-bus motion chains; single-occupancy lane prioritizes approach over departure; vehicles without a free bay wait unassigned before the lane (FIFO handoff).
- Taps during READY/RESOLVING apply against the latest model state; duplicate/already-dispatched/blocked taps get non-blocking feedback (bumper-car contact + blocker shake + back-off). Full parking accepts unblocked dispatch into the approach FIFO.
- `TOURIST_ANIMATION_SLOWDOWN = 2.0` doubles tourist flight durations (boarding 1.44s, refill 0.64s); tourist flights and bus motion use `*_ANIMATION_SPEEDUP = 1.25`; WA-slot empty pause is 80 ms; auto-resolution and manual-completion speedup are 2×.
- Settings/About/leave/Vault modals do not freeze cascades; the timer pauses only once steady idle under a modal and resumes on close. Restart aborts tweens/rebuilds initial state; Vault confirm aborts/vaults.
- `CrtTicker` is owned by `LevelScreen` only (not Home/explorer/Vault), renders a 50%-alpha dim strip with scrolling `Playing now: ...` into a transparent SubViewport behind CRT scanlines/glass with curvature shader; scrolls once per song, resumes horizontal position across new levels while running, and does not restart after finishing.

### 5.4 Outcomes, audio, demo

- Win card shows Target/Timer/Frank rows, total in star header, Frank assisted badge when hinted and Next Level; clean/hinted save ranking. Loss modal “Out of valid moves” with large Restart icon, upper placement, frozen board; losses never auto-reset.
- `AudioService` synthesizes SFX in memory; volume sliders in 10% steps (fresh defaults Sound 10% / Music 30%; 100% = 0 dB; streams peak-normalized). Music comes exclusively from the remote-cached playlist in `user://music` (empty until sync; no bundled tracks) on a dedicated `Music` bus with `AudioEffectEQ10` + `AudioEffectSpectrumAnalyzer`. Soundtracker (`docs/SOUNDTRACKER.md`) provides player/EQ/playlist decks without affecting least-played counters; its mini spectrum uses a timestamped ring buffer delayed 250 ms so visuals lag behind output audio.
- Demo/attract mode: 15s global idle on any view when no run timer is active; plays a level witness one bus at a time with Frank ring highlight, no score/save/progress writes, loops. Any input stops demo while still allowing icon actions; board/Restart tap converts demo into normal playable level reset; Android Back/Escape exits to level select.

## 6. Persistence, lifecycle and timers

- **Save:** versioned JSON at `user://save.json` (`saveVersion = 3`) with atomic `.tmp`+`.bak`, fallback/migration. Level records keyed by canonical gameplay `contentHash` (excludes id/title/tier): separate clean/hinted bests, solved/vaulted flags, rules/score versions; removed levels remain inert orphan records; legacy ID records preserved during migration. Settings: sound/music volume percentages in 10% steps, `autoPlay`, `weatherEffects`, `autoResolve`, `fontScale`, `theme`, `language`, `musicEqEnabled`, `musicEqPreset`. No mid-level save.
- **Timer:** hidden during play; starts on first legal dispatch; pauses in background and at steady idle under modals; stops on win/loss/auto-finish trigger. Confirmations only while a run is active.
- **Music sync:** background fetch (`/` greeting + `usha` key renewal, `/operator/manifest`, `/operator/download` smallest-first) with size/SHA-256 verification, atomic `user://music` cache + sidecars, sync-state journal, unmetered-network gate, cooldown and offline-tolerant cached playback. No music files are bundled in repo/exports.

## 7. Offline generator, solver and tooling

- **Generator (`tools/generate_levels.php`)** samples parameters from `tools/generator_ranges.json` and talks to persistent `tools/rules_bridge.gd` over framed base64 JSON. Bridge uses `LevelPipeline`/`LayoutGenerator`/`Rules`/`Solver`/`tools/proof_builder.gd`: builds oriented template, generates poses with `min_clearance`, validates structure/geometry/peeling/content bounds, pre-filters W=1 reachability, tests waiting-slot candidates, enforces reachable budget and optional `--min-losing-ratio`, enumerates both complete cuts within `--max-solutions`, stores the smaller complete cut and handles all-winnable levels. Writes new levels to `allDir` from `tools/level_config.json` by default; checks duplicate `contentHash` and next ID across configured dirs.
- **Indexer (`tools/index_levels.php`)**: reads immutable `allDir`, requires `solver.winnable`; computes the bounded composite `baseScore` (scoreVersion 3, `100..10000`, same integer formula as `src/app/scoring.gd`); Common = all zero-losing levels, remaining sorted by baseScore/reachable/losing/id and tiered by baseScore: Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999, Legendary 4000+; writes renumbered copies to `paidDir`, all Common + every `freeStride`-th non-Common to `freeDir`, updates configured pack manifests and free-level achievement marker. Saves keyed by contentHash preserve progress.
- **Validation/report tools:** `tools/validate_levels.gd` validates structure/geometry/peeling/content bounds/hash/witness/solution replay/solver metadata; `tools/update_level_proof.gd` rewrites hash + proof block; `tools/solve_level.gd` prints proof/metrics/hint; `tools/replay_witness.gd` replays runtime action sequence; `tools/difficulty_report.gd` and `tools/layout_calibration.gd` report difficulty and portrait layout behavior.

## 8. Content, difficulty and scoring

- Content bounds: waiting slots W 2–30, parking bays P 4–7; frozen capacities car 4 / minibus 8 / coaster 12 / long_bus 16 / double_decker 24. Tiers Common/Uncommon/Rare/Epic/Legendary with star tabs and colour coding; Common holds all zero-losing tutorial levels, remaining tiers are based on game baseScore (Uncommon 0–1999, Rare 2000–2999, Epic 3000–3999, Legendary 4000+). Tier reachable-state budgets are enforced by `ContentBounds` (500 / 3,000 / 12,000 / 40,000 / 60,000).
- Scoring `scoreVersion = 3` (`src/app/scoring.gd`): `baseScore = clamp(bounded integer composite of trap/critical density, early traps, auto-finish triviality, search/decision size and layout pressure, 100..10000)`; `elapsedSeconds = floor(elapsed_ms/1000)`; `timeLoss = min(elapsedSeconds, floor(baseScore*10/100))`; `cleanScore = max(0, baseScore-timeLoss)`; `hintPenalty = floor(cleanScore*10/100)`; `finalScore = max(0, cleanScore - hintCalls*hintPenalty)`; clean/hinted bests stored separately.

## 9. Testing and quality

- `tests/run_tests.gd`: core suites covering feed, corridors/geometry, rules, boarding model, solver, validator, stored solutions, properties, timer, layout generator, save, scoring, calibration, progression, pipeline, music sync, soundtrack audio/EQ/metadata/transport, achievements and leaderboards.
- `tests/run_ui_tests.gd`: presentation/UI flow coverage for input/feedback, approach lane/auto-finish, outcomes, timer/lifecycle, save/settings, explorer/Vault, Frank/scoring, top bar, audio/ticker, localization, icons, concurrent boarding, modals, demo, startup/announcements, achievements/leaderboards views and Soundtracker.
- `tools/ci_checks.sh` + `.github/workflows/ci.yml`: core/UI tests, level/pack verification tooling and free/paid PCK dry-run exports with isolation scans.

## 10. Design decisions

| Area | Decision |
| --- | --- |
| Engine | Godot 4.8 + GDScript, 2D Compatibility; portrait Android. |
| Rules core | Pure deterministic `src/core/` shared by runtime/solver/validator/generator/tests; event-driven `BoardingModel` + FIFO approach lane; `rulesVersion = 2`. |
| Garage/terminal | Exit-only CRT viewport; oriented arbitrary 0–359° footprints, forward-only corridors, peeling invariant; single-row 45° terminal above single-occupancy lane with approach priority/dynamic FIFO handoff; no chevrons/markers. |
| Outcomes | Win all vehicles departed; auto-finish when remaining garage vehicles unblocked + approach empty + free bays enough (dispatch/departure trigger with steady-idle fallback); manual garage-empty 2× speedup; immediate deadlock; exact early-doom only with full terminal parking (stored-solution latch, release if bay frees before overlay, overlay after visuals); losses freeze board/no auto-reset. |
| Timer | Hidden during play; starts first legal dispatch; pauses background/steady-idle under modal; stops on win/loss/auto-finish trigger; whole-second capped 10% scoring deduction. |
| Vault | Top-left Vault screen/count badge; board vault suction auto-next; forfeit confirm only during active run; solved cannot vault. |
| Call Frank | Billboard hint with solver-proven action, highlight/quips, 10% clean-score penalty per successful call, no charge/highlight if unwinnable, no dispatch/timer pause. |
| Scoring | `scoreVersion = 3`; bounded composite base score (100..10000); clean/hinted bests separate, clean ranks above hinted; failed/Vaulted score 0. |
| Save/settings | `saveVersion = 3` contentHash-keyed records, atomic writes/backups/migrations; persisted volumes, toggles, theme, language, font scale, EQ state; no mid-level save. |
| Themes/fonts | System/Light/Dark/C=64/ZX palettes (retro no shading), logical ink masks, 5-level font slider, JetBrains Mono Latin-1 + OFL, Font Awesome Free 7.3.1 Solid icons. |
| Editions/builds | Free/paid same source with compile-time excludes/scans; IDs `eu.logophilia.operator` / `.galore`; signed AAB/APK via `tools/build_release.sh`; R8 minification; official Godot Android debug symbols copied beside release artifacts; version configured via export env. |
| Content/tooling | Source pool `data/levels/all`; shared `tools/level_config.json` paths/split; random-range generator + persistent bridge; indexer tier distribution and pack/marker generation; frozen capacities and validation bounds. |
