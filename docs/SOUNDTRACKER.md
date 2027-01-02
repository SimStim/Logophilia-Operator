# Soundtracker

The **Ultimate Soundtracker** is Operator's full-screen retro music player: a Winamp-on-C=64 inspired stack of player, equalizer and playlist decks. It uses the shared app header/top menu and the existing remote OST cache.

## Entry and navigation

- Opened from the Home HUD icon row: **Achievements — Music — Leaderboards** sit above the **Press > on Tape** button; the Help question mark is centered below Press.
- Full-screen overlay with the persistent top menu **Vault / Levels / Flag / About / Settings**; app title acts as Home. Android Back/app title closes the overlay and resumes the underlying screen.
- Opening Soundtracker pauses underlying idle/demo timers but does not pause music. Manual transport/playlist actions never change the least-played rotation counters and never trigger the Next Song achievement.
- Switching language updates visible strings immediately through `I18n`/`UiText`.

## Stacked decks

### Player deck

- Left: mini live spectrum analyzer.
- Right: scrolling/marquee track title (filename basename), elapsed/total time, approximate bitrate, sample rate and MONO/STEREO readout.
- Transport: **Previous**, **Play/Pause**, **Restart current track**, **Next**. No shuffle, repeat, seek bar or eject.
- Track selection starts at 0:00. The shared now-playing CRT ticker on level screens continues to follow the same track.

### Equalizer deck

- Real 10-band `AudioEffectEQ10` on the dedicated `Music` bus; SFX remain unaffected on `Master`.
- Faders are display-only; the ten bands map to 31, 62, 125, 250, 500, 1k, 2k, 4k, 8k and 16k Hz.
- **EQ On/Off** and four presets: **Rock**, **Pop**, **Jazz**, **Techno**. Off is flat/bypass; selecting a preset while Off turns EQ On; turning Off keeps the selected preset. Default is Off/flat.
- Preset gains are cut-only (no positive boost) to avoid clipping already-processed tracks:

| Preset | 31 Hz | 62 Hz | 125 Hz | 250 Hz | 500 Hz | 1k | 2k | 4k | 8k | 16k |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Rock | −2.0 | −4.0 | −10.4 | −11.9 | −9.3 | −4.4 | −1.2 | 0 | 0 | 0 |
| Pop | −6.3 | −2.0 | −0.4 | 0 | −1.6 | −5.9 | −6.6 | −6.6 | −6.3 | −6.3 |
| Jazz | −6.9 | −3.6 | −1.2 | −0.4 | 0 | 0 | −1.2 | −2.0 | −2.0 | −2.4 |
| Techno | −1.2 | −2.4 | −6.0 | −9.6 | −9.3 | −6.0 | −1.2 | 0 | 0 | −0.4 |

- Persisted settings: `musicEqEnabled` (default false) and `musicEqPreset` (default `rock`).

### Playlist deck

- Flexible-height scrollable list of cached tracks from the remote OST cache (`user://music`), with track number, title/author filename and duration.
- Current/playing track is highlighted with a playing indicator; rows are tap-to-play.
- Inertial drag/wheel scrolling with no visible scrollbar; drags outside the playlist viewport do not scroll it.
- Empty/loading state shows cleanly and refreshes live when Soundtracker sync adds cached tracks.
- No footer controls, add/remove buttons or resize grip.

## Audio, metadata and playback

- Dedicated `Music` bus sends to `Master` and hosts `AudioEffectEQ10` and `AudioEffectSpectrumAnalyzer`. Music volume uses `AudioSettings.percent_to_db`; mute/zero-volume/pause/inter-track gap behavior is preserved.
- Audio files come exclusively from `MusicSync`'s runtime cache (Ogg/MP3/WAV); no music files are bundled in the repo or exports.
- Metadata is cached per track: duration from the loaded stream, sample rate/channels from the Ogg identification header where available, average bitrate from file size and duration, with safe fallbacks for test fixtures.
- Explicit playback APIs support pause, restart, previous/next selection and direct playlist track selection without recording play counts. Manual Soundtracker actions do not alter least-played rotation or the Next Song achievement.

## Mini spectrum

- Queries `AudioEffectSpectrumAnalyzerInstance.get_magnitude_for_frequency_range()` on the `Music` bus for 18 log-spaced bands from 40 Hz to 16 kHz, with attack smoothing and decaying peak caps.
- Bars flatten/decay when music is stopped, paused, muted or between tracks.
- The analyzer sees already-mixed audio before the device output pipeline plays it. To keep visuals behind audio across devices, the display is delayed by a fixed **250 ms** (`VISUALIZER_DELAY_SECONDS`) via a preallocated timestamped ring buffer; fresh frames stay hidden until that age is reached. There is no user setting. The delay is deliberately a little longer than typical device/emulator output latency, giving a retro slightly-lagging visualization that never precedes the sound.
- Battery cost is tiny: the history is ~128 × 18 floats plus timestamps; per frame it copies 18 floats and scans at most 128 timestamps, with no extra FFT, timers or audio processing.
