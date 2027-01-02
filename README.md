# Logophilia Operator

**Logophilia Operator** (short name **Operator**) and the one-time paid edition **Logophilia Operator Galore** (short name **Operator Galore**) are portrait Android puzzle games built with **Godot 4.8 / GDScript**. They combine a Rush Hour-style exit-only garage with colour-matching vehicles and automatic boarding cascades.

Tourists queue at the top; a limited waiting row sits in the middle; arrived buses occupy parking bays and depart when full. The player dispatches unblocked garage vehicles to the terminal or FIFO approach lane and clears the garage.

## At a glance

- **Offline-first and ad-free:** no ads, consumables, boosters, energy or cheats. Local saves live in private app storage.
- **Two editions from one source:** Operator is fully playable; Galore contains the complete level pool. Paid-only code is physically excluded from free builds, not hidden behind a flag.
- **Deterministic and solver-verified:** `src/core/` is pure integer-based rules shared by runtime, solver, validator, generator and tests. Every shipped level has an offline proof, witness and `contentHash`.
- **Data-driven level pool:** `data/levels/all/` is the source pool. The generator writes new levels there; the indexer derives the operator/free and paid edition directories plus pack manifests from `tools/level_config.json`. Free includes all Common (zero-losing tutorial) levels and a configured share of the non-Common tiers.
- **Exact scoring and hints:** deterministic `scoreVersion = 3` bounded composite difficulty score; *Call Frank* billboard gives one solver-proven next move for a score penalty; clean bests rank above hinted bests.
- **Vault and Auto-Resolve:** Vault skips a level without score and keeps it revisitable; Auto-Resolve finishes a proven winning position; Auto Play on Idle demonstrates a level after inactivity.
- **Themes, fonts and languages:** System / Light / Dark / exact-palette C=64 and ZX Spectrum themes, five-level font scale, JetBrains Mono Latin-1 font, Font Awesome Free 7.3.1 Solid icons, and English / German / Spanish / Brazilian Portuguese localization including Frank's quips.
- **Soundtracker:** cached remote OST playback on a dedicated `Music` bus with real 10-band EQ presets, metadata deck, scrollable playlist and a retro mini spectrum delayed so visuals never lead audio.
- **Play Games:** 32 catalog achievements (including edition-specific Completionists and Platinum achievements) and ten cumulative tier leaderboards under project `501933055057`. See [docs/ACHIEVEMENTS.md](docs/ACHIEVEMENTS.md) and [docs/LEADERBOARDS.md](docs/LEADERBOARDS.md).
- **Remote music and announcements:** music is fetched from the Logophilia API over a validated unmetered connection, size/SHA-256 verified and cached under `user://music`; no music files are bundled. Free builds may show an announcement modal after the startup spinner; Galore skips announcement checks.

## Gameplay and presentation

- **Rules versions:** `rulesVersion = 2`, `schemaVersion = 2`, `scoreVersion = 3`, `saveVersion = 3`.
- **Boarding:** event-driven SQ/WA/feed model with a FIFO approach lane. Dispatched buses may leave the garage even when parking is full and wait in the approach lane until a bay frees.
- **Garage and terminal:** oriented rectangles at arbitrary integer angles move forward only; forward corridors are swept to the garage boundary; blocked taps show bumper-car contact and blocker shake; no persistent markers or chevrons. Terminal platforms are one row of 45° bays above a single-occupancy drive lane.
- **Presentation:** CRT overlays, directional raster vehicle/tourist art, procedural audio and weather effects, idle demo/attract mode, Vault flow and versioned local save/settings.
- **Tooling:** PHP generator + persistent headless Godot bridge, shared level indexer, validator/solver/proof/replay/report scripts, Android export/build/scan scripts.

## Release builds and signing

Release signing credentials are read from git-ignored `keystore.properties` or environment variables (`OPERATOR_KEYSTORE_RELEASE`, `OPERATOR_KEYSTORE_RELEASE_USER`, `OPERATOR_KEYSTORE_RELEASE_PASSWORD`). Android version code/name are set with `OPERATOR_VERSION_CODE` / `OPERATOR_VERSION_NAME` when generating export presets.

```sh
GODOT=/path/to/godot tools/build_release.sh android-free debug build/operator-free-debug.apk
GODOT=/path/to/godot tools/build_release.sh android-paid debug build/operator-paid-debug.apk
GODOT=/path/to/godot tools/build_release.sh android-free aab build/operator-free-release.aab
GODOT=/path/to/godot tools/build_release.sh android-paid aab build/operator-paid-release.aab
```

Builds run `--import` first, enforce free/paid isolation with `tools/scan_artifact.py`, and copy R8 mapping and official Godot Android native debug symbols beside release artifacts. `tools/stage_release.sh <version>` stages release artifacts under `../Apps/Logophilia-Operator/`. See [tools/README.md](tools/README.md) for tooling details.

## Documentation

| Document | Purpose |
| --- | --- |
| [docs/GAME_RULES.md](docs/GAME_RULES.md) | Gameplay rules, boarding, outcomes, scoring and invariants |
| [docs/LEVEL_FORMAT.md](docs/LEVEL_FORMAT.md) | v2 level JSON, geometry, validation and solver metadata |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Architecture, systems, persistence and design decisions |
| [docs/ACHIEVEMENTS.md](docs/ACHIEVEMENTS.md) | Frozen achievement catalog, conditions and unlock policies |
| [docs/LEADERBOARDS.md](docs/LEADERBOARDS.md) | Frozen leaderboard catalog, scoring and in-app view behavior |
| [docs/SOUNDTRACKER.md](docs/SOUNDTRACKER.md) | Remote OST, player/EQ/playlist and spectrum behavior |
| [docs/ASSET_HANDOFF.md](docs/ASSET_HANDOFF.md) | Imported graphics, fonts and placement contract |
| [docs/MEASUREMENTS.md](docs/MEASUREMENTS.md) | Stable layout, pacing, scoring and audio details |
| [AGENT.md](AGENT.md) | Developer reference, commands and emulator setup |
| [tools/README.md](tools/README.md) | Generator, indexer, validator and build tooling |

## Repository layout

```text
.
├── README.md / AGENT.md / AGENTS.md
├── project.godot
├── docs/                  # rules, format, architecture, achievements, leaderboards, Soundtracker, assets
├── art-src/               # source sprites + editable XCF masters (excluded from exports)
├── assets/                # imported graphics, fonts, achievement icons
├── data/
│   ├── vehicle_types.json # frozen vehicle capacities
│   ├── levels/            # source all/ + indexed free/ and paid/ sets
│   ├── packs/             # free/paid pack manifests with ordered levels + levelsDir
│   ├── achievement_sets/  # generated free-level contentHash marker
│   └── i18n/              # UI strings, Frank quips, licenses
├── src/
│   ├── core/              # pure rules, boarding model, solver, validator, geometry, feed
│   ├── presentation/      # app shell, explorer/Vault/demo, level screen, board/overlays, Soundtracker
│   ├── app/               # save, scoring, progression, audio, music sync, catalog, Play Games, i18n
│   ├── themes/            # palette, fonts, icons, tier colors
│   └── paid/              # paid-only modules; excluded from free exports
├── tests/                 # headless core + UI flow tests and fixtures
├── tools/                 # generator/bridge, indexer, validator/solver/proof tools, build/scan scripts
└── build/                 # local exports (ignored)
```

GitHub: <https://github.com/SimStim/Operator> (`main`).
