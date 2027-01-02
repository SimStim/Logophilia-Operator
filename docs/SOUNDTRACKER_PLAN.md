# Soundtracker — retro music player plan

Status: **implemented (v1)**. This document captures the agreed design for a Winamp-inspired in-game soundtrack player ("Soundtracker") and splits the work into milestones. Implemented presets: Rock, Pop, Jazz, and Techno (Jazz replaces the originally discussed Full Bass & Treble because the tracks already receive bass/treble boosting in post-processing).

## 1. Vision

Add an optional, full-screen **Soundtracker** page styled as a stack of retro desktop audio components — think **Winamp on a C=64** — using the game's existing palette, CRT/retro chrome, and typography. It should be recognisable to anyone who used desktop players around 2000 without copying Winamp branding, skin artwork, or logos.

The page is an extra from Home, alongside Achievements and Leaderboards. Music already plays throughout the app via `AudioService`; the Soundtracker page gives players direct control over the current track and a real equalizer while keeping the existing in-game music rotation intact.

## 2. Goals and non-goals

### Goals

- Provide a retro three-deck portrait page: player deck, usable EQ deck, and scrollable playlist deck.
- List every cached soundtrack file by its existing title/author filename and let the player tap to play it.
- Show live track metadata: title, elapsed/total time, bitrate, sample rate, mono/stereo.
- Show a live spectrum visualizer in the player deck.
- Make the equalizer genuinely affect the music output, with easy touch-friendly presets.
- Keep the existing CRT now-playing ticker, music volume settings, and least-played rotation working independently.
- Match all themes/languages and fit the 720-wide logical portrait layout (and 1080×2400 emulator).

### Non-goals

- No shuffle, repeat, eject, seek bar, or track editing.
- No playlist add/remove/select/misc row, duplicate bottom transport buttons, or resize handle.
- No fake tracker/note scroller; skip that idea unless DAW note-event exports exist later.
- No changes to Play Games achievements/leaderboards or to the "played" rotation counts from this page.
- No legal/trademark copying of Winamp artwork, logos, or the Winamp name.
- No bundled music files; tracks still come only from the existing remote OST cache.

## 3. Agreed UX and layout

### 3.1 Home entry point

Replace the current Home row arrangement:

- Current Home: Achievements on the left, Help (`?`) in the centre, Leaderboards on the right.
- New Home:
  - One row of three extra buttons: **Achievements — Music note — Leaderboards**.
  - **Help (`?`)** moves to a centred second row below.
- Reuse the existing circle-button style and `IconArt` music glyph (`music`).
- The note button opens the new Soundtracker overlay; Help keeps its existing instructions modal.
- Top app header remains free of extra audio/achievement/leaderboard icons.

### 3.2 Page chrome

- Full-screen overlay like Achievements/Leaderboards, with the persistent top menu:
  **Vault / Levels / Flag / About / Settings**, app title/Home target, and no separate back arrow.
- Android Back and app title/Home close the overlay and resume the underlying view.
- Opening the page pauses underlying demo/idle timers but does **not** pause music.
- Switching language redraws labels immediately, using the existing `I18n`/`UiText` system.

### 3.3 Stacked decks

#### Top deck — player

Fixed-height compact panel:

- Left: small live spectrum analyzer display.
- Right:
  - Scrolling/marquee track title (filename basename, e.g. `A Pail of Air by Fritz Leiber`).
  - Elapsed time / total time.
  - Bitrate (`kbps`), sample rate (`kHz`), and `MONO`/`STEREO` readout.
- Transport controls: **Previous**, **Play/Pause**, **Start/Restart current track**, **Next**. No shuffle/repeat/eject.
- A thin visual-only progress line may be shown if it helps the classic look; there is no seek interaction in v1.
- Ensure the selected track starts at 0:00 when tapped from the playlist.

#### Middle deck — real equalizer with presets

- Height roughly half of the visual reference: compact 10 vertical faders.
- Faders are **display-only** in v1 (they show the real EQ gain positions). Presets are the touch controls; this avoids unreliable finger dragging on small vertical sliders.
- Top-left EQ **On/Off** switch:
  - **Off** = bypass EQ, equivalent to flat (all gains 0 dB / effect bypassed).
  - **On** = apply the selected preset.
  - Selecting a preset while Off automatically turns EQ On.
  - Off retains the selected preset/fader positions; turning On re-applies them.
- Preset buttons below the faders (4 presets; see section 5).
- Fader labels follow the actual `AudioEffectEQ10` bands:
  `31`, `62`, `125`, `250`, `500`, `1k`, `2k`, `4k`, `8k`, `16k` Hz.
- No ON/AUTO/PRESETS Winamp-clone controls beyond the agreed On/Off switch and preset row.
- Persist EQ enabled state and selected preset in `SaveStore` settings; default is **Off** so a fresh update does not change the existing audio sound.

#### Bottom deck — playlist

- Flexible-height scrollable region stretching from below the EQ deck to the bottom safe area.
- Rows show track number, title/author filename, and duration; current/playing track is highlighted with a small playing indicator.
- Inertial touch scrolling consistent with the existing scrollable views (drag, wheel if applicable, no visible scrollbar).
- Tap a row to load and play that track immediately.
- Empty/loading state when the OST cache has no tracks yet; the page still opens cleanly and refreshs when tracks arrive.
- No bottom control row, no add/remove/select/misc buttons, and no resize grip.

## 4. Audio, metadata, and playback integration

### 4.1 Dedicated music bus

- Route the music player to a dedicated `Music` bus that sends to `Master`:
  - Add `AudioEffectEQ10` for the real 10-band equalizer.
  - Add `AudioEffectSpectrumAnalyzer` for the mini visualizer.
  - Keep synthesized SFX on `Master` (unaffected by music EQ).
- Continue using the existing `_music_player` volume (`AudioSettings.percent_to_db`) and mute/zero-volume behavior.
- Create the bus/effects safely in `AudioService._ready()` (or lazy init) with guards for headless tests/platforms where audio buses are unavailable.

### 4.2 Ogg metadata

Tracks are Audacity Ogg Vorbis exports (quality 5, 44.1 kHz; likely VBR):

- **Title:** existing filename basename (already `Title by Author`).
- **Duration:** `AudioStream.get_length()` from the loaded stream; cache per track path.
- **Sample rate / channels:** read from the Ogg Vorbis identification header once per file and cache. Display `44.1 kHz`/`44 kHz` and `MONO`/`STEREO`.
- **Bitrate:** use computed average `round(file_size * 8 / duration / 1000)` kbps (reliable for VBR/Audacity quality 5); display as approximate, e.g. `~160 kbps`. If files are CBR and nominal header value is sane, it can be used instead, but average is acceptable and consistent.
- Build/cache metadata once per file/path; do not load/decode all tracks into memory repeatedly. If initial scan of dozens of files is noticeable, fill playlist rows progressively after opening.

### 4.3 Playback state and transport

Extend `AudioService` with explicit page-friendly control while preserving existing gameplay behavior:

- Add a paused state flag so `_process()` does not interpret a paused player as "track ended" and start the 3-second gap/next track.
- Add APIs for:
  - `play_music_track_index(index, record_play := false)`
  - `toggle_music_pause()` / `is_music_paused()`
  - `restart_current_music_track()` (Start/Restart from 0:00)
  - `previous_music_track()` / page `next` in playlist order
  - `current_music_playback_position()` and duration/total for readout.
- **Played-count rule:** manual track taps and transport actions from the Soundtracker page must **not** call `_record_music_play()` or alter least-played rotation counters. Existing automatic in-game track selection and `next_music_track()` behavior for the LevelScreen Next Song button stay as they are.
- Do not trigger the `ach_first_song_skip` ("Musical Preference") achievement from Soundtracker controls; that achievement remains tied to the LevelScreen Next Song button.
- Keep CRT ticker updated: `music_started` and current-track title/playback state must still drive the ticker in level screens; leaving Soundtracker open/closed continues the same track.

### 4.4 Spectrum analyzer

- Use `AudioEffectSpectrumAnalyzer` on the `Music` bus (`fft_size` ~512/1024, `buffer_length` ~0.1–0.3 s).
- Query `AudioEffectSpectrumAnalyzerInstance.get_magnitude_for_frequency_range()` for 16–24 log-spaced bands each frame.
- Draw classic vertical bars with smoothing/fall-off and peak caps in the top-left mini display.
- Flatten/decay bars when music is stopped, paused, muted, or in inter-track gap.
- Keep drawing cheap: fixed-size arrays/reused buffers, simple rects in `_draw()`, no per-frame allocations.

## 5. Equalizer presets

### 5.1 Research summary

Original Winamp presets are preserved in the community `Winamp.q1` archive and parsed JSON in `schollz/Winamp-Original-Presets` (originating from the `winamp-eqf` parser project). The original `Winamp.q1` library contains 18 presets including Classical, Club, Dance, Flat, Laptop speakers/headphones, Large hall, Party, Pop, Reggae, Rock, Soft, Ska, Full Bass, Soft Rock, Full Treble, Full Bass & Treble, Live, and Techno. Winamp documentation/demo lists and fan/player pages (e.g. eqe.fm mirrored Winamp presets, Winamp 2024 equalizer feature demos, WinampHeritage mentions of Full Bass & Treble) confirm these were the widespread nostalgic defaults.

References:

- https://github.com/schollz/Winamp-Original-Presets
- https://github.com/eladkarako/Winamp-Original-Presets
- https://eqe.fm/presets
- https://www.facebook.com/Winamp/videos/1070520364492884/
- https://winampheritage.com/plugin/enhancer-017/81361

### 5.2 Chosen four presets

Selected as the four nostalgic/everyday presets for this game (no Flat because EQ Off is flat; Dance/Club/Full Bass are possible future swaps):

| UI label | Original preset | Why chosen |
|---|---|---|
| **Rock** | Rock | Classic V-shaped scooped-mid curve; one of the most-used defaults |
| **Pop** | Pop | Warm low-mids/mids with gentle rolled-off highs; very common everyday preset |
| **Jazz** | Custom (Winamp Live–inspired) | Mid-focused warm curve for melodic Jazz tracks without boosting bass/treble; original `Winamp.q1` has no Jazz entry, so this uses the Live curve as a base |
| **Techno** | Techno | Classic late-90s/2000 electronic/rave preset |

Original `Winamp.q1` raw values (0–63 scale with 33 = flat/0 dB; band order 60/170/310/600/1k/3k/6k/12k/14k/16k):

| Preset | Raw values |
|---|---|
| Rock | 45, 40, 23, 19, 26, 39, 47, 50, 50, 50 |
| Pop | 29, 40, 44, 45, 41, 30, 28, 28, 29, 29 |
| Jazz (custom Winamp-style) | 24, 33, 39, 41, 42, 42, 39, 37, 37, 36 |
| Techno | 45, 42, 33, 23, 24, 33, 45, 48, 48, 47 |

Conversion baseline for Godot `AudioEffectEQ10`: piecewise linear mapping of the original curve into roughly **−12 dB … +12 dB** around 33 → 0 dB, then normalized to **cut-only** by subtracting each preset's maximum positive band gain so every band is ≤ 0 dB (prevents clipping/distortion on already processed tracks while preserving relative band differences). Implemented gains:

| Preset | 31 Hz | 62 Hz | 125 Hz | 250 Hz | 500 Hz | 1k | 2k | 4k | 8k | 16k |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Rock | −2.0 | −4.0 | −10.4 | −11.9 | −9.3 | −4.4 | −1.2 | 0 | 0 | 0 |
| Pop | −6.3 | −2.0 | −0.4 | 0 | −1.6 | −5.9 | −6.6 | −6.6 | −6.3 | −6.3 |
| Jazz | −6.9 | −3.6 | −1.2 | −0.4 | 0 | 0 | −1.2 | −2.0 | −2.0 | −2.4 |
| Techno | −1.2 | −2.4 | −6.0 | −9.6 | −9.3 | −6.0 | −1.2 | 0 | 0 | −0.4 |

Notes:

- Godot's `AudioEffectEQ10` has fixed bands 31/62/125/250/500/1k/2k/4k/8k/16k Hz; map the original 10-band curve left-to-right 1:1 and label the faders with Godot's actual bands.
- Verify audibly with representative tracks; if needed apply a global calibration factor while preserving the relative shapes. Preamp is unused because all original preamps are 0 dB in `Winamp.q1`.

### 5.3 Preset behavior

- Four preset buttons below the faders; selected preset visually highlighted.
- Pressing a preset updates all 10 faders (smooth transition or immediate) and applies the real cut-only EQ gains to the `Music` bus.
- If EQ is Off, pressing a preset turns EQ On and applies it.
- Turning EQ Off sets all band gains to 0 dB (flat/bypass) without losing selected preset; turning On restores it.
- Localize visible labels via `data/i18n/ui_strings.json`/`UiText` in en/de/es/pt (Rock/Pop/Techno/Jazz are short genre words; translations can keep natural equivalents).

## 6. Implementation architecture and file plan

Likely files:

- `src/app/audio_service.gd`
  - Dedicated `Music` bus/effects, EQ control and preset application, spectrum sampling API, paused state, direct track selection/transport, metadata cache hooks, no-play-count manual controls.
- `src/app/music_eq_presets.gd` (or equivalent small helper)
  - Played-count-free preset gain tables, key/label/curve constants, conversion helpers.
- `src/app/music_metadata.gd` (or helper inside AudioService)
  - Ogg identification-header parsing (sample rate/channels), duration/average-bitrate caching, safe fallback for non-Ogg test fixtures.
- `src/presentation/soundtrack_view.gd` (new)
  - Full-screen overlay extending the standard view pattern; stacked decks; spectrum drawing; EQ faders/presets; playlist scrolling/tap handling; Android Back/close.
- `src/presentation/home_view.gd`
  - Music note circle in Help's old slot, Help one row lower; emit soundtrack request; hit-testing/drawing updates.
- `src/presentation/app_root.gd`
  - `soundtrack_view` lifecycle, `_show_soundtrack`/`_close_soundtrack`, overlay pause/input/announcement handling, Home signal wiring.
- `src/app/save_store.gd`
  - Persist/validate `musicEqEnabled` (bool, default false) and `musicEqPreset` (valid preset key, default e.g. `rock`).
- `src/app/ui_text.gd`, `data/i18n/ui_strings.json`
  - New page/deck/preset/empty-state strings and all four language translations.
- Tests and docs
  - Unit tests for EQ presets/audio state/no-play-count rule/metadata; UI tests for Home layout and Soundtracker view; doc updates.

Existing architecture reuse:

- Follow `AchievementsView`/`LeaderboardView` bind/refresh/overlay pattern for the new view.
- Use existing `IconArt` (`music` glyph already exists), `Palette`, `Fonts`, `I18n`, `UiText`, `KineticScroll`/drag scroll patterns, and SaveStore settings.
- Use existing `AudioService.music_started` plus a small playback-state signal or polling for UI updates.

## 7. Milestones

### Milestone 1 — Audio/EQ/spectrum foundation

- Add `Music` bus + `AudioEffectEQ10` + `AudioEffectSpectrumAnalyzer`.
- Implement EQ presets data (4 chosen presets), On/Off, band gain application, persistence settings.
- Add explicit pause/restart/select-track/previous/next APIs with no play-count mutations.
- Add metadata parsing/caching (duration, sample rate, channels, average kbps).
- Add spectrum magnitude sampling helper.
- Core tests: preset curves apply correctly, Off = flat, pause doesn't trigger gap/next, manual play doesn't change play counts, metadata parser works with test fixtures, existing music-sync/next-track tests still pass.

### Milestone 2 — Home entry and view shell

- Move Help one row lower; add music note button to the extras row with Achievements/Leaderboards.
- Wire Home → AppRoot → new `SoundtrackView` overlay with standard top menu, back/close, input pause, announcement blocking.
- Update Home UI tests and existing docs describing Home circle buttons.
- UI tests: new button hit/alignment, help moved, open/close/resume, Android Back.

### Milestone 3 — Player deck and mini spectrum

- Build top deck drawing/layout: marquee title, time/technical readout, transport controls, mini analyzer.
- Connect transport to AudioService; update state on track/pause/stop/next/previous.
- Implement metadata display with safe fallbacks while scanning.
- Tests for transport actions/readout and headless draw smoke; manual emulator/desktop visual check.

### Milestone 4 — Real EQ deck

- Build middle deck with On/Off, 10 display faders, 4 localized preset buttons.
- Apply gains to music bus and animate fader positions on preset/on-off changes; palette/retro styling.
- Persist/restore EQ state; ensure SFX unaffected and muting/volume still works.
- Tests for preset selection auto-enabling, Off flat/bypass, save/reload persistence, and UI hit handling.

### Milestone 5 — Playlist deck

- Build flexible-height scrollable playlist with title/duration/rows, current highlight/playing indicator, tap-to-play, empty state, live updates as MusicSync adds/caches tracks.
- No footer buttons/resize grip. Inertia scrolling and touch handling.
- Tests for scrolling/clamping, tap selection, current highlight, empty/loading states.

### Milestone 6 — Localization, themes, docs, polish, verification

- Add all new strings to `ui_strings.json`/`UiText` in en/de/es/pt; verify no orphan keys.
- Check light/dark/system/C=64/ZX themes, font sizes, long titles, portrait safe areas, Android emulator.
- Update docs (`AGENT.md`, relevant achievement/leaderboard/home docs, `play-store/README.md`/reviewer notes and screenshots if needed) for the Soundtracker page and new Home layout.
- Run full core + UI tests, isolation scans, build/install free debug on the API 36 Google Play emulator, and manually verify real EQ/spectrum/playlist/ticker/no-play-count behavior with actual OST tracks.

## 8. Acceptance checklist

- [ ] Home shows Achievements — Music — Leaderboards in one row, Help centered below.
- [ ] Soundtracker opens from Home, closes via app title/Android Back, music continues playing.
- [ ] Top deck displays live title, elapsed/total time, bitrate, sample rate, mono/stereo, and a working live mini spectrum.
- [ ] Previous / Play-Pause / Start-Restart / Next work; no shuffle, repeat, eject, or bottom duplicate controls.
- [ ] Playlist fills remaining height, scrolls smoothly, lists cached tracks with duration, and tap loads/plays the track.
- [ ] EQ On/Off works; Off is flat; selecting any of the 4 presets audibly filters the music and moves the faders.
- [ ] EQ state and preset persist across launches; default is Off/flat.
- [ ] SFX volume/sounds are unaffected by the music EQ; music mute/volume still behaves correctly.
- [ ] Soundtracker interactions do not alter played counters / least-played rotation or trigger the Next Song achievement.
- [ ] All new UI text is localized en/de/es/pt; themes and font scaling render cleanly.
- [ ] Core tests, UI tests, and free debug build on API 36 Google Play emulator pass.
