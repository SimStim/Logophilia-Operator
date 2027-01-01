# Operator — Implementation Plan

**Status:** Milestone 5 complete (2026-12-29); current work is fine-tuning, level generation/content expansion, physical-device QA and human playtests. `schemaVersion = 2`, `rulesVersion = 2` (provisional for the event-driven boarding and FIFO approach-lane revision), `scoreVersion = 2`. Release signing is configured outside the repo (Nextcloud keystore + git-ignored `keystore.properties`); signed free/paid AABs build via `tools/build_release.sh <flavor> aab`.

## 1. Product summary

Logophilia Operator (free; short **Operator**) and Logophilia Operator Galore (paid; short **Operator Galore**) are portrait Android puzzle games: an exit-only Rush Hour-style garage, colour-matching vehicles and automatic boarding cascades. The player dispatches unblocked garage vehicles to limited parking bays; waiting tourists board matching buses and full buses depart. PC/Steam is a later target from the same Godot source.

Design pillars: offline-first, deterministic, data-driven and solver-verified; no ads/consumables/boosters/undo; unlimited restart; losses leave the board intact for study; Vault skips any level without score penalty; Call Frank gives one solver-chosen next move for a score penalty; clean scores rank above hinted.

## 2. Scope

**In scope for release:** 200-level launch campaign (`level-0001`…`level-0200`, 40 per ARPG tier Common/Uncommon/Rare/Epic/Legendary) with the initial-launch free/paid split of 1:2 (100 free / 200 paid); any new levels generated after launch are paid-first/only. Also per-tier unlock/progression, Vault, Call Frank, scoring v2, local save/settings, Light/Dark/System/C=64/ZX themes, font-size accessibility, procedural audio, global 15s idle demo/attract mode, Idle auto-play and Weather effects settings, level-board-only in-universe CRT now-playing ticker (curvature-warped behind CRT overlay), remote OST sync, free/paid editions and signed Android release builds.

**Later/out of scope for v1:** online paid leaderboards (custom server-validated backend; Play Games plugin not used), clearing/wildcard courier (rule-changing, deferred), colour-blind/ASCII/Hack themes, cosmetic tourist expressions, Steam/PC release, 20–30-vehicle fallback packaging, further art polish.

## 3. Technology choices

- **Godot 4.8 / GDScript**, 2D Compatibility renderer, portrait Android first.
- Pure deterministic core in `src/core/` (no nodes, time, floats or randomness).
- Data-driven level JSON (`schemaVersion = 2`) with oriented garage poses and exact offline solver proofs.
- Headless GDScript test/tool runners; CI `.github/workflows/ci.yml` calls `tools/ci_checks.sh`.
- PHP 8 CLI orchestrates random-range level generation and tier indexing; persistent Godot bridge (`tools/rules_bridge.gd`) reuses the core solver/pipeline.
- Python build helpers generate `export_presets.cfg` and remote music config; Android signing keys stay outside the repo.

## 4. Architecture

### 4.1 Layers

```text
src/core/          pure rules/boarding model/solver/validator/geometry/feed/levels
src/app/           SaveStore, scoring, run timer, audio, Frank quips, music sync, catalog/pack, progression
src/presentation/  app_root, explorer/Vault/demo, level_screen, boarding_director, board/vehicle/overlay/CRT views
src/themes/        palettes, font scale, tier colours, fonts
src/paid/          paid-only placeholders (compile-time excluded from free exports)
data/              vehicle types, levels, pack manifests, Frank quips
tools/             generator/bridge/indexer/validator/solver/proof/replay/report/build/scan scripts
```

### 4.2 Core data and event model

- `LevelDef` parses immutable level JSON (colors, garage bounds, feed queues/pattern → deterministic feed stream + sources, waiting slots, parking bays, oriented vehicle poses, flat `exitPaths`, solver metadata, contentHash).
- `GameState`: waiting slots, feed cursor, garage bitmask, parked list (oldest first; onboard + bay metadata), approach FIFO (vehicle indices waiting for a bay, no onboard/seat state), outcome, action count. Canonical key includes garage mask, waiting/feed, parked order/onboard and approach FIFO order; excludes bay/outcome/action_count.
- `BoardingModel` (pure): waiting area, flat FIFO SQ entries `{seat_id, colour, bus_id, claimed}`, feed cursor, approach FIFO, bus states. Atomic transitions:
  - `dispatch(vehicle_id)` removes from garage and appends to the approach FIFO; if a bay is free it is promoted to parked (bay assigned) and emits `approach_promoted` so the quiescent rule transition announces seats; otherwise it waits with no bay/occupancy/seats. Dispatch requires no free bay; unblocked garage buses are always legal.
  - `bus_arrived(vehicle_id)` announces `capacity` vacant SQ entries and matches occupied WA slots left-to-right: claim seat, clear slot, effect `wa_to_bus`, immediately request next feed tourist.
  - `tourist_reached_wa(slot,color,index)` fills slot and immediately matches first unclaimed matching SQ seat, claiming/sending/requesting next feed tourist.
  - `tourist_reached_bus(vehicle_id)` removes any claimed SQ entry for that bus, increments onboard; when no SQ entries remain (full) returns `departure_requested` and removes from parked, then promotes the next approach FIFO vehicle into the freed bay.
  - `from_quiescent_state(level,state)` reconstructs a model from a settled GameState including approach FIFO (unclaimed SQ seats are `capacity - onboard` per parked bus in parked order); `build_state()` snapshots back to GameState.
- `Rules._dispatch_core` reconstructs a quiescent model, dispatches into approach/parking, settles returned effects (including `approach_promoted` → `bus_arrived`) in deterministic FIFO order, and returns `GameState` plus events: `vehicle_dispatched`, `bus_arrived`, `tourist_claimed`, `tourist_boarded`, `feed_requested`, `slot_refilled`, `vehicle_departed`. Solver, validator, generator and runtime share this rule transition.
- `Core` facade adds outcome order: win → auto-finish trigger → immediate deadlock → early-doom (`Solver` or `StoredSolutions`).
- Exact solver (`Solver`) explores structurally legal dispatches; `Solver.next_winning_action` powers Call Frank; `count_solutions`/`collect_metrics` feed scoring/tiering; stored proof metadata stores one complete cut in `solutions`: either complete winning sequences (`vehicle_indices_v1`) or complete minimal losing-prefix conditions (`losing_indices_v1`, empty for all-winnable levels), whichever is smaller (offline proof builder enumerates both; witness/metrics/allWinnable/solutionCount retained). Runtime/validator handle both cuts; all-winnable levels (`losingStates == 0`) use the empty losing cut and hints pick any legal move deterministically from state key.

### 4.3 Editions, themes, Vault and Frank

- **Editions:** one source, export presets with compile-time excludes. Free `eu.logophilia.operator` / **Operator**; paid `eu.logophilia.operator.galore` / **Operator Galore**. At initial launch paid has twice as many levels as free (1:2 free:paid); any new levels generated in the future go to paid first/only and are not added to free. Free artifacts include only `data/packs/free.json` + `data/levels/free/**` and omit `src/paid/**`, paid manifest/levels and paid-only sync/port fields; paid artifacts include only `data/packs/paid.json` + `data/levels/paid/**` (full set) and paid code. `tools/scan_artifact.py` enforces. No leaderboard plugin/online code is wired into gameplay (no-op shared port, paid sentinel only).
- **Themes:** `default_palette.gd` defines Light (Pearled Ivory), Dark (Bright Cobalt), System (follows phone dark mode, live polling/resume refresh), C=64 (exact Pepto palette), ZX Spectrum (exact palette); retro themes never shade/lighten/alpha-blend. `FontScale`/`Fonts.FONT_SCALE` applies five TeX-like font sizes; JetBrains Mono Latin-1 subset with OFL license/About attribution, plus Font Awesome Free 7.3.1 Solid UI icons via `IconArt` (CC BY 4.0 icons / OFL font, shared `BUTTON_GLYPH_RATIO` across views, bundled license). Logical colours map through ink masks; neutral art never tinted by logical colour.
- **Vault:** top-left vault button in every view opens Vault screen with persistent count badge. Confirmation only while run active. On-board vault door triggers suction, marks `vaulted`, auto-loads next non-vaulted level; winning from Vault clears vaulted/marks solved; solved levels hide board vault door and cannot be vaulted.
- **Call Frank:** interactive billboard in queue area; `next_winning_action` highlights garage bus with temporary pulsing ring/vibration and angry bunny quip from `data/i18n/frank_quips.json`; never dispatches/pauses timer. Each successful call applies 10% clean-score penalty; clean/hinted bests separate; no winning move = no charge/highlight.

## 5. Rules implementation checklist (current)

- Feed construction consumes every tourist once, deterministic queue fallback/pattern; initial waiting row = first W feed tourists.
- Boarding model tests cover SQ/WA matching atomicity, feed request/landing, old-vs-new bus allocation FIFO, departure on full, feed exhaustion, duplicate arrival idempotency, state snapshot reconstruction.
- Rules tests cover new event order, dispatch rejection reasons, auto-finish/win/deadlock, early doom, determinism/witness replay, `auto_finish` equivalence.
- Geometry: rotated footprints inside garage, no overlaps/touching, exact forward swept corridors/blockers, peeling invariant; validator rejects geometry/corridor mismatches, bad contentHash, bad witness/solution replay, tier budgets.
- **Temporary levels:** all current `data/levels/` files are temporary development content (to be replaced when the generator is locked down); stored proofs are not re-solved or CI-gated. The current dev split is 200 paid / 100 free (initial-launch 1:2, every 2nd indexed level in free); future generated levels are paid-first/only. The validator remains available for final generated levels; CI runs core/UI tests and free/paid PCK build-isolation scans without validating temporary levels.

## 6. Presentation and UX

### 6.1 Screen flow

`app_root.tscn`/`app_root.gd` owns shared `SaveStore`, `LevelCatalog`, `Progression`; switches explorer/Vault/Home ↔ selected-card spinner → level screen. Persistent app header: title line (Logophilia logo + short edition name, Home target) above top menu row Vault / Levels / Restart (level only) / About / Settings. Home has an encircled “?” under Press opening a 3-page swipeable/paged instructions modal (Specialists, Genres, untitled Frank/slogans page). No on-screen Back button; Android Back/Escape/Levels handle leave/confirm rules. Backdrop tap closes modals; About shows Godot icon + scrollable licenses. Settings labels support embedded `\n` line breaks for two-line toggles where needed.

### 6.2 Board and visual language

- Board is portrait 720×1600 logical layout from pure `BoardLayout` math: full-height feed queues behind billboard on window-view background with 22px tokens; compact borderless waiting row (~7.2% height, two rows above 14) with terminal platform padding reclaimed into the feed queues; single-row 45° terminal above drive lane (lane 137.5px, no painted parking boxes); CRT monitor overlay masks clipped garage camera viewport; garage vehicles use 2D top-down directional art (windshield/mirrors/headlights front, louvred engine/exhaust/tail lights rear), no chevrons/block markers. One shared terminal vehicle scale preserves true relative footprints.
- Level explorer: five star-only ARPG tier tabs, vertically scrollable JetBrains Mono card grid with next-playable auto-focus, tourist/bus counts, solved/score, lock/vault emblems; vaulted cards visible non-selectable; per-tier first level always playable, sequential unlock within tier.
- Window-pane weather overlay (`WindowOverlay`): `clear`/`hot`/`plasma` randomly selected per opened level (avoiding immediate repeats; `OPERATOR_WEATHER` / `--operator-weather=` override), disabled globally by persisted `weatherEffects` Settings toggle (default on); presentation-only.
- Themes/typography and accessibility as §4.3.

### 6.3 Boarding animation and input

- **Event-driven runtime boarding:** `BoardingDirector` owns a FIFO event queue and transient `TouristToken` Tween flights; model transitions never await. Animation completion callbacks post `feed_landed`/`tourist_reached_bus` events; effects start token flights/queue updates/departures. Multiple tourist flights run concurrently; vertical feed queues have no animation — a feed request removes the front token and immediately shifts that queue down one step, with display cursor aligned to the request so the front matches the flying token. Only same-bus motion chains; single-occupancy terminal lane prioritizes approaches over departures; bus without vacant bay waits unassigned before lane (FIFO dynamic bay handoff).
- Taps during READY/RESOLVING apply immediately against latest model state; duplicate/already-dispatched or blocked taps are rejected with non-blocking feedback (blocked bump moves to contact then blocker shakes while bus backs off). Full parking accepts unblocked dispatch into the FIFO approach lane instead of rejecting it.
- **Temporary slowdown:** `TOURIST_ANIMATION_SLOWDOWN = 2.0` in `BoardingDirector` doubles tourist token flight durations (boarding 1.44s, refill 0.64s; buses keep existing timing), while tourist flights and all bus motion animations run 25% faster (`TOURIST_ANIMATION_SPEEDUP` / `BUS_ANIMATION_SPEEDUP = 1.25`); a WA-slot empty pacing pause of 80 ms is active. Set constants to restore. Auto-resolution and manual-completion speedup use 2×.
- **Modals/timer:** Settings/About/leave-confirm/Vault-confirm no longer pause animations; cascades continue and timer runs while animating, then timer pauses once steady idle under modal and resumes on close. **CRT now-playing ticker:** `LevelScreen` owns `CrtTicker` inside its clipped garage screen layer; a transparent SubViewport renders the 50%-alpha dim strip + scrolling line, displayed through a curvature shader that bows downward in the middle and layered beneath CRT scanlines/glass. It only exists on the level board (not Home/explorer/Vault), scrolls right-to-left at 140 px/s once per song, then removes itself. When a new level opens while the ticker is still running it resumes from its previous horizontal offset; once finished it does not restart for that same song (shared per-track state). Restart aborts all tweens/jobs and rebuilds initial state; Vault confirm aborts/vaults. Terminal overlays wait for active visual jobs; win stops timer at trigger; deadlock/early-doom evaluated at steady idle (approach bay-waiting jobs excluded from active visual jobs), with early-doom gated on full terminal parking and latched using the stored action tracker as soon as parking fills so remaining garage buses stay put; auto-resolution starts as soon as `can_auto_finish` holds (dispatch/departure, steady-idle fallback; modals/demo/feedback defer; requires empty approach and free bays >= garage count), and manual garage-empty completion uses the 2× animation speedup.
- Animation pacing: boarding base 0.72s, refill base 0.32s (currently ×2 above), tourist and bus motion ×1.25 speedup, WA-slot empty pause 80 ms, auto-resolution/manual speedup ×2.

### 6.4 Outcomes, audio, demo

- Win result card: Target/Timer/Frank word rows, total in star header, Frank portrait assisted badge when hinted, Next Level button; clean/hinted save ranking. Loss fail modal “Out of valid moves” + large in-modal Restart over upper screen, board preserved/frozen, never auto-reset.
- `AudioService` synthesizes all SFX in memory; settings sliders in 10% steps (defaults Sound 10%/Music 20%; 100% = 0 dB, normalized streams); music comes exclusively from the runtime cached Ogg/MP3/WAV playlist in `user://music` (empty until remote sync; no bundled tracks); SFX cue variants (dispatch/boarding blips/refill/blocked/parking-full/departure/win/fail/vault/Frank/settings).
- Demo/attract mode: 15s global idle on any view unless run timer active; no demo icon; plays level-0001 witness one bus at a time with Frank ring highlight, no score/save/progress writes, loops; any tap stops playback while still performing icon action; board/Restart tap converts to normal playable level reset to initial; Android Back/Escape exits to level select.

## 7. Persistence, lifecycle and timers

- **Save:** versioned JSON at `user://save.json` (`saveVersion = 3`) with atomic `.tmp`+`.bak`, backup/clean fallback, migration. Level records keyed by canonical gameplay `contentHash` (excludes id/title/tier): clean/hinted bests separate, solved/vaulted flags, rules/score versions; removed levels remain inert orphan records; legacy ID records/migrations preserved. Settings: `soundVolume`/`musicVolume` 10% steps, `autoPlay`, `weatherEffects`, `fontScale`, `theme`, `language` (`en`/`de`/`es`/`pt`). No mid-level save; process death loses unfinished run.
- **Timer:** hidden during play; starts first legal dispatch; pauses in background and when idle under modal; stops on win/loss/auto-finish trigger; elapsed whole seconds, capped 10% deduction in scoring. Confirm dialogs only while run timer active/resolving; otherwise Vault/Levels/Back/title Home direct.
- **Music sync:** background Hermes-style fetch (`/` greeting + persisted `usha` renewal, `/operator/manifest`, `/operator/download` smallest-first with size/SHA-256 validation, atomic `user://music` cache + `.hash` sidecars and sync state journal, unmetered-network gate, cooldowns, offline-tolerant cached playback, play-count reset on track list change). No music files are bundled in the repo or exports. Startup first shows a plain-color page with the centered animated level-selector-style spinner before Home. Free edition only: after successful greeting, fetch `/operator/announcement`; if rows exist remove/stop the spinner, then show the full-size scrollable modal with centered “Announcement” title, ordered text/image rows (downscale oversized images to width, center smaller images at native size; http/https links tappable like license pages) and bottom Close button, wait for Close, then show Home; empty/failed checks remove the spinner and proceed directly. Paid edition skips the announcement check.

## 8. Offline generator, solver and tooling

- **Generator (`tools/generate_levels.php`)** samples candidate parameters from `tools/generator_ranges.json` (vehicle count/type mix, colours, parking bays, garage bounds, feed strategy/queue config, waiting-slot range) and calls persistent `tools/rules_bridge.gd` over length-framed base64 JSON lines. Bridge uses `LevelPipeline`/`LayoutGenerator`/`Rules`/`Solver`/`tools/proof_builder.gd` current implementation: builds oriented template, generates independent poses with `min_clearance`, validates structural/geometry/peeling/content bounds, prefilter W=1 reachability, tests shuffled waiting-slot candidates, enforces reachable budget, enumerates both winning and minimal losing-prefix cuts up to the solution cap, stores the smaller complete cut, handles allWinnable, and returns complete level JSON with solver proof. Default output is `data/levels/paid`.
- **Indexer (`tools/index_levels.php`)**: reads `data/levels/paid/*.json` (full indexed pool), requires `solver.winnable`, computes `baseScore = 1000 + floor((2000*losing + winning)/(2*winning))`, sorts by baseScore/reachable/losing/id, splits into five quantile tiers (common/uncommon/rare/epic/legendary), renumbers the paid set `level-0001...`, writes the initial-launch free set (every 2nd indexed level starting at `level-0001`) to `data/levels/free/` for the 1:2 free:paid launch split, and updates both pack manifests (`levels` + `levelsDir`); future generated levels go to paid first/only. Saves follow contentHash so surviving progress preserved.
- **Validation/tools:** `tools/validate_levels.gd` validates levels/packs (structure, geometry, peeling, content bounds, hash, witness/solution replay including losing-condition antichain checks, solver metadata/sample exact check); `tools/update_level_proof.gd` rewrites hash + adaptive winning/losing solver block via `tools/proof_builder.gd`; `tools/solve_level.gd` prints proof/metrics/hint; `tools/replay_witness.gd` replays runtime action sequence; `tools/difficulty_report.gd` writes Markdown difficulty metrics; `tools/layout_calibration.gd` checks phone aspect layout/readability. Temporary current levels are not validator/CI-gated.
- Current dev levels: 200 paid files in `data/levels/paid/` (40 per tier) and 100 free files in `data/levels/free/` (every 2nd, 20 per tier, initial-launch 1:2 split); final campaign levels will be generated and proven once the generator is locked down; future new levels remain paid-first/only. Solver/search budgets: common 500, uncommon 3,000, rare 12,000, epic 40,000, legendary 60,000 reachable states. 20–30-vehicle dense content still requires fallback packaging/latency work.

## 9. Content, difficulty and scoring

- Content bands W 2–30, P 4–7, capacities car 4/minibus 8/coaster 12/long_bus 16/double_decker 24. Tiers Common/Uncommon/Rare/Epic/Legendary with star tabs and colour coding; quantile-balanced on baseScore.
- Scoring `scoreVersion = 2` (`src/app/scoring.gd`): `baseScore = 1000 + round_half_up(1000*losing/max(1,winning))`; `elapsedSeconds = floor(elapsed_ms/1000)`; `timeLoss = min(elapsedSeconds, floor(baseScore*10/100))`; `cleanScore = max(0, baseScore-timeLoss)`; `hintPenalty = floor(cleanScore*10/100)`; `finalScore = max(0, cleanScore - hintCalls*hintPenalty)`; clean/hinted bests separated.
- Further work: content expansion toward 50–100+ curated levels, human playtest curation/readability, physical-device QA.

## 10. Testing and quality

- `tests/run_tests.gd`: 13,394 checks currently pass (feed, corridors, rules, boarding model, solver, validator, stored solutions, properties, timer, layout generator, save, scoring, calibration, progression, pipeline, music sync).
- `tests/run_ui_tests.gd`: 9,059 checks currently pass (state machine/input, feedback, approach lane/auto-finish, losses, timer/lifecycle, save/settings including weather toggle, explorer/progression/Vault, Frank/scoring, top bar, audio, ticker continuation, icon font/glyph assets, Portuguese localization, concurrent boarding/animation, modal idle timer, demo, randomized taps).
- `tools/ci_checks.sh` + `.github/workflows/ci.yml`: core/UI tests and free/paid PCK dry-run exports + artifact scans; temporary shipped levels are intentionally not validated/proof-gated in CI.
- Manual QA checklist: fresh install/onboarding, Vault/Call Frank discoverability, demo usefulness, terminal/CRT/audio feel, themes/font scale, lifecycle/background/process death, small/large phones, physical device, signed release AAB Play Console upload.

## 11. Milestones and next actions

**Milestone 5 — complete (2026-12-26):** full presentation redesign (themes/typography/font scale, level explorer/Vault/demo/settings, top bar/Home nav, selected-card spinner), Call Frank/scoring v2, procedural audio, 15s global demo, idle auto-play, release signing + R8 AABs, save versioning/contentHash keys, themes and accessibility. Current post-M5 work includes event-driven concurrent boarding model/director, modal/timer behavior, generator/core alignment, and temporary 2x tourist flight slowdown.

**Milestone 6 — fine-tuning, content, launch (next):**

1. Lock down the generator and regenerate/generate the final campaign level sets (initial-launch 1:2 free:paid split, free every 2nd launch level / paid all; any levels generated after launch go paid-first/only) with fresh proofs; temporary dev levels will be replaced rather than re-solved.
2. Expand/curate level campaign (50–100+ levels) with generator/playtests; balance tiers/packs.
3. Next art pass (higher-fidelity car sprites, final level backgrounds, CRT/window shader), physical-device QA/playtests, fix defects, finalize remaining chrome polish and store/legal assets.
4. Play Console internal/closed testing of signed AABs; finalize release.

**Milestone 7 — post-launch (optional):** paid online leaderboards (custom server-validated backend), additional themes/content, PC/Steam build via GodotSteam.

## 12. Current binding decisions

| Area | Decision |
| --- | --- |
| Engine | Godot 4.8 + GDScript, 2D Compatibility; Android portrait first; PC/Steam later via desktop exports + GodotSteam. |
| Rules core | Pure deterministic `src/core/` shared by runtime/solver/validator/generator/tests. Event-driven `BoardingModel` (SQ FIFO, WA left-to-right, immediate feed request/landing match) + FIFO approach lane for full-parking dispatch; old fewest-seats/oldest priority retired. `rulesVersion = 2` provisional. |
| Garage/terminal | Exit-only CRT camera viewport; oriented arbitrary 0–359° footprints, forward-only corridors, peeling invariant; single-row 45° terminal above single-occupancy lane, approach priority, dynamic bay handoff/FIFO approach lane, no chevrons/markers. |
| Outcomes | Win all vehicles departed (garage/parked/approach empty); auto-finish when remaining garage vehicles unblocked + approach empty + free bays >= count, triggered immediately on dispatch/bay-freeing departure with steady-idle fallback; manual garage-empty completion gets 2× speedup; immediate deadlock; exact early-doom only when terminal parking is full (stored-solution levels latch as soon as parking fills, overlay waits for active visuals); losses freeze board/no auto-reset. |
| Timer | Hidden during play; starts first legal dispatch; pauses background/at idle under modal; stops win/loss/auto-finish trigger; whole-second capped 10% scoring deduction. |
| Vault | Included: top-left Vault screen/count badge; board vault door suction auto-next; forfeit confirm only during active run; solved cannot vault. |
| Call Frank | Included: billboard hint with solver-proven action, highlight/quips, 10% clean-score penalty per successful call, no charge/no highlight if unwinnable, no dispatch/timer pause. |
| Scoring | `scoreVersion = 2` formula in §9; clean/hinted bests separate, clean ranks above hinted; failed/Vaulted score 0. |
| Save/settings | `saveVersion = 3` contentHash-keyed records, atomic writes/backups/migrations; volumes 10% steps (defaults 10/20), autoPlay, weatherEffects, fontScale, theme, language (en/de/es/pt); no mid-level save. |
| Themes/fonts | Light/Dark/System/C=64/ZX exact palettes (retro no shading), logical ink masks, 5-level font slider, JetBrains Mono Latin-1 + OFL attribution, Font Awesome Free 7.3.1 Solid UI icons (CC BY 4.0 / OFL, bundled license). |
| Editions/builds | Free/paid same source with compile-time excludes/scans; IDs `eu.logophilia.operator`/`.galore`; signed AAB/APK via `tools/build_release.sh` + Nextcloud keys; R8 minification; matching official Godot Android native debug symbols copied beside each release APK/AAB for Play Console (cached under `build/debug-symbols/`); version 0.0.2/code 3. |
| Content/tooling | Temporary dev sets: 200 paid / 100 free (every 2nd, initial-launch 1:2) indexed levels in `data/levels/paid` & `free`, 40/tier paid, 20/tier free, W 2–30/P 4–7, frozen capacities; future generated levels paid-first/only; random-range generator `generate_levels.php` (default out `data/levels/paid`) + persistent `rules_bridge.gd` + `generator_ranges.json`/`level_pipeline.gd`/`layout_generator.gd`; `index_levels.php` produces both edition sets/manifests; final levels not yet generated/locked. |
| Music | Remote API sync into `user://music` (verified/atomic/background), no bundled tracks anywhere; runtime cached playlist starts empty until sync. |
| Deferred | Online paid leaderboards (custom backend), clearing/wildcard courier (rule change), alternate accessibility/ASCII themes, cosmetic expressions, 20–30-vehicle fallback packaging, Steam/PC. |
