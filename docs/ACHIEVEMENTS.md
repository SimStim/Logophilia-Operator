# Achievements — draft plan (Operator / Galore)

Status: **draft for review** — not yet created in Play Console.
Target Play Games project: **Logophilia Operator** (`501933055057`) under Cloud project `logophilia-operator-games`.

This file is intended to be the source of truth for the achievement catalog. Edit names/descriptions/points/conditions/hooks here and ask to "update the achievements" later.

## Shared-edition policy and locked decisions

- Both **Logophilia Operator** (`eu.logophilia.operator`) and **Logophilia Operator Galore** (`eu.logophilia.operator.galore`) use the same Play Games project and the same achievement catalog.
- **Completionist** (free level set) and **Galore Completionist** are separate achievements.
  - Galore includes the free level set, so finishing all of Galore also satisfies the free set. Locked decision: Galore players can earn both; free players can only earn Completionist.
  - Future updates adding levels do **not** revoke an already unlocked Play Games achievement. Early adopters keep it; players who have not unlocked it must satisfy the current set.
- **No hardcoded level counts.** Every "all levels" condition checks the current level set dynamically via the level catalog and its solved records (the same solved state that drives the level-select checkmark). This applies to per-tier All Clear and both Completionists. Release level counts will grow beyond the current testing sets. (Squeaky Clean is a separate fixed 10-clean-level milestone and can be changed in the catalog below if desired.)
- **Clean-solve rule:** per-tier First Steps/All Clear, both Completionists, Smartass, Polymath and Squeaky Clean require a clean win with **no successful Frank hints in that run** (`solvedClean == true`; the player still has to tap the moves). A hinted win does not count; a later clean win on that level does. Born Again is any solve of a previously vaulted level. Demo/auto-play never counts as a player solve.
- **Per-tier "All Clear"** means every level of that tier in the **current edition** has been cleanly solved (`solvedClean == true`). Vaulted levels do not count as solved.
- All achievements are **Standard** (non-incremental) in this draft.
- All start **Revealed**; change any row to `Hidden` in Play Console if desired.
- Suggested points are multiples of 5 (Play Console requires 5–200 per achievement). Total suggested points: **1280** (32 achievements). Play Games caps a game at **2,000 total points**, so this leaves plenty of room for future achievements. Each point is worth 100 XP (a 5-point achievement shows as 500 XP in the Play Games app).
- **Completionist and edition-specific points:** both `Completionist` (free level set) and `Galore Completionist` award 100 points, matching `Legendary: All Clear`. The free-only `Seven Lives Remaining` awards 10 points. Two meta **Platinum** achievements are added: Operator Platinum 120 points (free) and Galore Platinum 140 points (paid). Other shared achievements are scaled to 10–100 points.
- **Demo/auto-play never triggers achievements.** Any hook inside `LevelScreen` must check `not demo_mode`.
- Play Console generates the real achievement IDs after creation; fill the `Play Games ID` column when the catalog is created. Do not hardcode IDs from this draft before creation.
- Internal testing icons will reuse existing repo assets where possible (map below); final polished achievement icons will be produced before release together with the Play Store listing images.

## Play Games Services languages and localization

Findings from Play Console (January 2027):

- The Play Games project currently has only the default **English (United States) – en-US**. Under **Grow users → Play Games services → Setup and management → Configuration → Edit properties → Manage translations → Select languages**, **0 languages** are selected.
- Adding Play Games languages is **optional**; Google does not require it to publish the achievements or the game. Until languages are added, Play Games achievement popups/toasts and the Play Games app continue to show the `en-US` catalog text.
- Play Games Services localization is separate from the Google Play Store listing translations and from the app's own in-game language support.

### Adding languages to Play Games Services

1. In Play Console, open **Grow users → Play Games services → Setup and management → Configuration → Edit properties → Manage translations → Select languages**.
2. Select the target locales and apply. Match the app's four languages with Play Console locales such as `de-DE` (German), `es-ES` or `es-419` (Spanish), and `pt-BR` (Brazilian Portuguese). Play Console language selection is separate from the app's `en`/`de`/`es`/`pt` settings and is not derived automatically from the app bundles.
3. On the **Properties** page, each added locale appears in the language selector. Provide translated game details (display name, game description, and graphic assets) for that locale and save. The `en-US` values remain the default fallback.
4. Each achievement edit page then shows the added languages. For every selected locale and every achievement, provide:
   - **Localized name** — required, max 100 characters, unique within that locale.
   - **Localized description** — optional per Google's bulk-import documentation, max 500 characters.
5. Play Games Services displays the game-supported language closest to the user's device language and falls back to `en-US` when no closer match exists.

For the current 32 achievements and three target locales, adding Play Console languages would require 96 localized achievement entries (plus translated game details). Achievement IDs and unlock behavior do not change.

### In-game achievements localization

The in-game `AchievementsView` is independent of the Play Games catalog. `src/app/achievement_defs.gd` stores German (`de`), Spanish (`es`), and Brazilian Portuguese (`pt`) names and descriptions in `TRANSLATIONS`, with English remaining the canonical `CATALOG` fallback. The view resolves achievement text using the app's current `I18n` language, including live language switches and alphabetical sorting of locked achievements by their localized display name. Play Games popups/toasts remain English until the Play Console languages are added separately; keep both sources in sync if Play Console translations are added later.

### Emulator for Play Games testing

Use the API 36 **Google Play** image and AVD `medium_phone_36_play` (`system-images;android-36;google_apis_playstore;x86_64`) for Play Games sign-in, achievements, and leaderboard testing. The older `google_apis` image / `medium_phone_36` AVD has no real Play Store or Play Games module, so PGS authentication returns signed-out even with a Google account added. Exact download, launch, verification, and install commands are documented in `AGENT.md` under **Android emulator (Play Games testing)**.

Tester `indologie@gmail.com` is allowlisted in the Play Games Services **Testers** tab for project `501933055057`. The free debug APK's signing certificate matches the registered **Logophilia Operator Debug** OAuth credential SHA-1, so direct `adb install` builds can authenticate on the Google Play image after signing in and creating a Play Games profile. Only the free app is linked to the PGS project; Galore is not linked yet.

## How Galore knows which levels are "free" (for Completionist)

There is currently no per-level "free" flag in the level format, and Galore does not ship `data/levels/free` or `data/packs/free.json`. Add a generated canonical marker file that both editions include, for example:

`data/achievement_sets/free_levels.json`

- Populate it from the free pack when levels are indexed (extend `tools/index_levels.php` alongside writing `free.json` and `data/levels/free`). Store the free levels' canonical **content hashes** (optionally also IDs for readability), not a hardcoded count.
- Do not exclude this path in the paid export presets: it contains only identity hashes for the free subset, not the free level data, and does not violate the paid-isolation scan.
- In Free: Completionist checks that every level in the active catalog (the catalog itself is the free set) has `solvedClean == true`.
- In Galore: Completionist checks that every hash in `free_levels.json` has a clean-solved record (`solvedClean == true`) in `SaveStore`; Galore Completionist checks that all levels in the active Galore catalog have `solvedClean == true`.
- Because records are keyed by `contentHash`, renumbering/re-tiering preserves this check.
- **Testing this in Galore:** add automated tests with a synthetic/record-only catalog (or a test save) covering both completionists; in internal testing you can either solve the free-subset levels in Galore or use a debug-build-only QA hook/test save (never shipped in release) to trigger the condition. Do not add a release cheat path.
- Important: update `free_levels.json` whenever the free set changes (including when future paid-only levels are added: the free set marker stays the free-edition set; Galore Completionist uses the full active catalog).

## Suggested local progress flags

These are the only persistent flags beyond existing save records (`solved`, `solvedClean`, `vaulted`); store them in `SaveStore` (e.g. a backward-compatible `achievementFlags`/`achievementProgress` dictionary added in `_clean_data()` and preserved by `_migrate()`):

- `instruction_pages_seen`: subset of `[0, 1, 2]`
- `licenses_read_to_end`: subset of `["godot", "other"]` (label for `other` is "Credits" in English UI)
- `languages_seen`: subset of the current `I18n.LANGUAGES` values; no hardcoded language count; initial/current language counts as seen on first run
- `retro_themes_seen`: subset of `["c64", "zx"]`
- `announcement_link_seen`: boolean; true after any external announcement link is tapped
- `unlocked_achievement_keys`: service-level cache of unlocked achievement keys (optional but useful for offline/idempotent Platinum evaluation; can be seeded from Play Games state where available)

No extra local flag is needed for one-shot unlocks because Play Games retains unlocked achievements.

## Catalog

| # | Key | Name | Description (en-US default) | Pts | State | Editions |
|---:|---|---|---|---:|---|---|
| 1 | `ach_meet_frank` | Meet Frank | Visit the Home screen. | 10 | Revealed | Both |
| 2 | `ach_tier_common_first` | First Common Steps | Solve your first Common level without asking for help. | 10 | Revealed | Both |
| 3 | `ach_tier_uncommon_first` | First Uncommon Steps | Solve your first Uncommon level without asking for help. | 20 | Revealed | Both |
| 4 | `ach_tier_rare_first` | First Rare Steps | Solve your first Rare level without asking for help. | 30 | Revealed | Both |
| 5 | `ach_tier_epic_first` | First Epic Steps | Solve your first Epic level without asking for help. | 40 | Revealed | Both |
| 6 | `ach_tier_legendary_first` | First Legendary Steps | Solve your first Legendary level without asking for help. | 50 | Revealed | Both |
| 7 | `ach_tier_common_all` | Common: All Clear | Solve every Common level in the current edition without help. | 50 | Revealed | Both |
| 8 | `ach_tier_uncommon_all` | Uncommon: All Clear | Solve every Uncommon level in the current edition without help. | 60 | Revealed | Both |
| 9 | `ach_tier_rare_all` | Rare: All Clear | Solve every Rare level in the current edition without help. | 70 | Revealed | Both |
| 10 | `ach_tier_epic_all` | Epic: All Clear | Solve every Epic level in the current edition without help. | 90 | Revealed | Both |
| 11 | `ach_tier_legendary_all` | Legendary: All Clear | Solve every Legendary level in the current edition without help. | 100 | Revealed | Both |
| 12 | `ach_completionist_free` | Completionist | Solve every level in the free edition level set without help. | 100 | Revealed | Both |
| 13 | `ach_completionist_galore` | Galore Completionist | Solve every level in Logophilia Operator Galore without help. | 100 | Revealed | Galore |
| 14 | `ach_first_vault` | Into the Vault | Vault your first level. | 10 | Revealed | Both |
| 15 | `ach_vaulted_solved` | Born Again | Solve a vaulted level. | 20 | Revealed | Both |
| 16 | `ach_smartass` | Smartass | Solve a level that has losing states without asking Frank. | 30 | Revealed | Both |
| 17 | `ach_all_six_genres` | Polymath | Solve a level that uses all six genres without asking Frank. | 40 | Revealed | Both |
| 18 | `ach_squeaky_clean` | Squeaky Clean | Solve 10 different levels without asking Frank. | 30 | Revealed | Both |
| 19 | `ach_better_call_frank` | Better Call Frank | Ask Frank for help for the first time. | 10 | Revealed | Both |
| 20 | `ach_first_song_skip` | Musical Preference | Skip to the next song with the Next Song button. | 10 | Revealed | Both |
| 21 | `ach_cosmopolitan` | Cosmopolitan | Change the language. | 10 | Revealed | Both |
| 22 | `ach_introvert` | Introvert | Mute the sound effects in Settings. | 10 | Revealed | Both |
| 23 | `ach_researcher` | Researcher | Read both the Credits and License pages. | 20 | Revealed | Both |
| 24 | `ach_old_school` | Old School | Try one of the retro themes. | 10 | Revealed | Both |
| 25 | `ach_curiosity_killed_the_cat` | Curiosity Killed the Cat | Open any external link. | 10 | Revealed | Both |
| 26 | `ach_good_student` | Good Student | Read the instructions. | 20 | Revealed | Both |
| 27 | `ach_polyglot` | Polyglot | Try every available language. | 20 | Revealed | Both |
| 28 | `ach_both_eras` | Older School | Try all retro themes. | 20 | Revealed | Both |
| 29 | `ach_soundtrack_downloaded` | The Ultimate Soundtracker | Download your first musical track. | 10 | Revealed | Both |
| 30 | `ach_seven_lives_remaining` | Seven Lives Remaining | Open any link from an announcement. | 10 | Revealed | Free only |
| 31 | `ach_platinum_free` | Operator Platinum | Unlock every achievement in Operator. | 120 | Revealed | Free |
| 32 | `ach_platinum_galore` | Galore Platinum | Unlock every achievement in Operator Galore. | 140 | Revealed | Galore |

Names/descriptions above deliberately avoid commas so the list is ready for Play Console CSV-style import later without escaping changes.

## Hooks and behavior

### 1. `ach_meet_frank` — Meet Frank

- Condition: Home screen shown at least once.
- Hook: `AppRoot._show_home()` after the `HomeView` is created/bound. Emit `achievement_event("home_shown")`. Do not trigger from `_warm_up_level_visuals()` or `_show_demo()`.
- Notes: This is the first screen after the startup spinner/announcement, so most players unlock it immediately by design.

### 2–11. Tier first/all achievements

- Condition (clean-solve rule applies):
  - `*_first`: any level in that tier has `solvedClean == true` (`progression.solved_clean(level_id)`), meaning at least one clean win with no successful Frank hints; a hinted win alone does not qualify.
  - `*_all`: every level in that tier in the active edition catalog has `solvedClean == true`. Do not hardcode per-tier counts; derive the set from the active catalog.
- Central hook: `LevelScreen._finish_run(OUTCOME_WIN)` after `save_store.record_win(...)` and `_refresh_level_record()`, only when `not demo_mode`. Emit one shared `level_won` event with `level_id`, `content_hash`, `tier`, `colors`, `assisted`/`hint_calls`, `was_vaulted`. Evaluation reads `savedClean`/`solvedClean` from the save records, so a later clean win on a previously hinted level can satisfy it.
- On `level_won`: evaluate `progression.solved_clean()` across the active catalog for that tier. Vaulted or hinted-only records do not satisfy All Clear.
- Optional backfill: evaluate once at startup after `SaveStore` and `LevelCatalog` load so existing saves earn already-satisfied progression achievements.

### 12–13. Completionists

- Condition (clean-solve rule applies — zero Frank hints):
  - `ach_completionist_free`: every level in the **free edition level set** has a clean solve (`solvedClean == true`). In the free build that is simply every level in the active catalog (no hardcoded count). In Galore, read the canonical free-set content hashes from `data/achievement_sets/free_levels.json` (see marker section above) and require a clean-solved record for every hash in that file.
  - `ach_completionist_galore`: `AppIdentity.is_paid()` and every level in the active Galore catalog has `solvedClean == true`. Free edition cannot satisfy this. No hardcoded level count; future added levels extend the required set for players who have not yet unlocked it. **Does not require Seven Lives Remaining or any other behavioral achievement** — only clean-solving all Galore levels; paid players must not be blocked from this completionist by announcement-only achievements.
- Hook: same `level_won` event after `save_store.record_win(...)`, reading `solvedClean` records; non-demo only. Optional startup backfill from save.
- Notes: A hinted solve does not satisfy a level; a later clean win on that level does. Completionists are hard to game only via the hinted-then-clean / replay workaround noted by design; no extra local flag.
- Permanence: Play Games unlock is permanent. Check the condition only to unlock; never relock/attempt to reset when future updates add levels. Already-unlocked early adopters keep the achievement; a fresh save after a content update must clean-solve the then-current set.
- Testing Completionist in Galore: unit tests with synthetic/mock progress plus an optional debug-only QA hook/test save for internal testing; production builds keep no cheat path.

### 14. `ach_first_vault` — Into the Vault

- Condition: a level is vaulted for the first time (`set_vaulted(hash, true)` succeeded on an unsolved level).
- Hook: `LevelScreen._finish_vault()` after `save_store.set_vaulted(..., true)` when `did_vault` is true; emit `level_vaulted_confirmed`. Opening the top-left Vault screen or cancelling confirmation must **not** trigger it. Demo cannot vault.

### 15. `ach_vaulted_solved` — Born Again

- Condition: a run finishes with a win on a level whose pre-win save record was `vaulted == true` and `solved == false`.
- Hook: in `LevelScreen._finish_run(OUTCOME_WIN)` capture `was_vaulted = progression.is_vaulted(level_id)` **before** `save_store.record_win(...)` clears `vaulted`; include `was_vaulted` in the `level_won` event and unlock when true. Non-demo only.

### 16. `ach_smartass` — Smartass

- Condition: solve a level with a clean run (`hint_calls == 0`, `savedSolvedClean == true`), where the level's stored solver metrics have `losingStates > 0`.
- Hook: `level_won` event; check `int(level.solver_metadata.get("metrics", {}).get("losingStates", 0)) > 0` and `hint_calls == 0` (`not assisted`), non-demo. Restart resets `hint_calls`, so a fresh clean completion after a restart qualifies. Current data: 18 free levels and 37 Galore levels have `losingStates > 0`.

### 17. `ach_all_six_genres` — Polymath

- Condition: solve a level whose `level.colors` includes all six color IDs `color-1` through `color-6` with no successful Frank hints on that run.
- Hook: `level_won` event; check the six IDs against `level.colors`, `hint_calls == 0`/`not assisted`, non-demo. Hinted solves do not count; a later clean win on the same level does. Current content has 12 qualifying free levels and 16 qualifying Galore levels.

### 18. `ach_squeaky_clean` — Squeaky Clean

- Condition: at least 10 **different** levels in the active catalog have `solvedClean == true` (at least one clean win without Frank). The 10 threshold is independent of the all-level set; change it in the catalog if desired.
- Hook: `level_won` event after `record_win`; count `progression.solved_clean(level_id)` over catalog entries; non-demo. Repeated clean wins on the same level count once. Optional startup backfill from save.

### 19. `ach_better_call_frank` — Better Call Frank

- Condition: first successful Frank hint on a real (non-demo) run.
- Hook: `LevelScreen.request_hint()` when it returns a proven winning action and increments `hint_calls` (highlight shown); emit `hint_granted`. Calls where no winning move exists are not charged and must not unlock.

### 20. `ach_first_song_skip` — Musical Preference

- Condition: player deliberately presses the next-song control and a track actually advances.
- Hook: `LevelScreen._request_next_song()`; trigger only when `not demo_mode` and `audio_service.next_music_track()` returns `true` (requires non-empty playlist and music volume > 0; muted/no-track tasks return false). All pointer paths currently route through `_request_next_song()`.

### 21. `ach_cosmopolitan` — Cosmopolitan

- Condition: language setting changed from the current/previously saved language.
- Hook: `LevelSelectView._set_language(language_id)` (HomeView inherits this; the level board has no language flag) after the setting is accepted. Compare against the previous language/cached setting before applying; do not trigger on startup restoration or selecting the already-active language.

### 22. `ach_introvert` — Introvert

- Condition: sound-effects volume changed to `0` in Settings.
- Hook: `_set_volume_setting(key, percent)` in both `LevelSelectView` and `LevelScreen`; trigger when the mapped key is `soundVolume` and the accepted new value is `0`. Changing `musicVolume` to 0 does not qualify. These methods are only called from the Settings sliders; non-demo.

### 23. `ach_researcher` — Researcher

- Condition: the player has scrolled to the end of both the **Godot License** page and the **Credits** page (`about.other_licenses`).
- Hook: `OverlayView.open_about_license(kind)` resets scroll to 0; mark a page as read-to-end when its scroll reaches `_about_license_max_scroll()` (or immediately when `_about_license_max_scroll() <= 0`, because the whole page is visible without scrolling). Trigger from `OverlayView.scroll_about_license(delta_px)` after clamping, and from the open path for zero-scroll content. Track `licenses_read_to_end` with `"godot"` / `"other"` and unlock when both are present. Scrolling is driven from both `LevelSelectView._handle_about_license_input` and `LevelScreen._handle_about_license_input` (mouse wheel, drag, and touch drag all call `scroll_about_license`). About itself opens directly from the header or via Settings. Non-demo.

### 24. `ach_old_school` — Old School

- Condition: the saved theme is `c64` or `zx` (selecting either retro theme in Settings).
- Hook: `_set_theme_setting(theme_id)` in both `LevelSelectView` and `LevelScreen`; trigger when `theme_id` is `c64` or `zx` and the setting is accepted. Optional backfill if the loaded save already has a retro theme.

### 25. `ach_curiosity_killed_the_cat` — Curiosity Killed the Cat

- Condition: any valid `http://` or `https://` external link is tapped.
- Hook: centralize link opening in a small helper (for example `ExternalLinks.open(url, source)`); it should emit an achievement event before calling `OS.shell_open(url)`. Route all three current `OS.shell_open` call sites through it:
  - `src/presentation/level_screen.gd::_open_about_license_link_at`
  - `src/presentation/level_select_view.gd::_open_about_license_link_at`
  - `src/presentation/announcement_modal.gd::_open_link_at` (also honor `link_open_handler` if set)
- This intercepts the handler rather than hard-coding individual URLs, so future links automatically count. Locked scope: all external links, including announcement links. Ignore invalid/empty URLs. One announcement link tap unlocks Curiosity Killed the Cat and also unlocks Seven Lives Remaining (9 lives − 2 lives = 7 remaining).

### 30. `ach_seven_lives_remaining` — Seven Lives Remaining

- Condition: one external link has been tapped from an announcement modal. Cats have 9 lives and an announcement link costs 2 lives: 9 − 2 = 7 lives remaining. Free edition only: Galore has `announcements_enabled = false`, so Galore cannot earn it.
- Hook: same central `ExternalLinks.open(url, source)` helper with `source == "announcement"` (from `AnnouncementModal._open_link_at`). Set `SaveStore.achievementFlags["announcement_link_seen"] = true` and unlock on the first valid announcement link tap. Ignore invalid/empty URLs.
- Completionist interaction: **Galore Completionist does not require this achievement** (it is level-set completion only), so paid players are not blocked from the paid completionist. Note that Play Games shows the shared catalog in both apps, so Galore players will still see this achievement locked in their Play Games profile unless a separate policy (such as auto-granting it in Galore or a separate catalog) is chosen later.

### 31–32. Meta Platinum achievements

- Play Games has no native Platinum concept; implement as ordinary achievements unlocked by `AchievementService` when every required achievement key is already unlocked. Persist/evaluate against `unlocked_achievement_keys` (or Play Games state) and call unlock idempotently.
- `ach_platinum_free` — **Operator Platinum** (120 points, Free):
  - Requires all shared achievements (rows 1–11 and 14–29) plus `ach_completionist_free` (row 12) and `ach_seven_lives_remaining` (row 30): 29 prerequisite keys.
  - Excludes `ach_completionist_galore` and `ach_platinum_galore` (not earnable in Free).
- `ach_platinum_galore` — **Galore Platinum** (140 points, Galore):
  - Requires all shared achievements (rows 1–11 and 14–29) plus `ach_completionist_free` and `ach_completionist_galore` (rows 12–13): 29 prerequisite keys.
  - Excludes `ach_seven_lives_remaining` and `ach_platinum_free` (requires the free-only announcement achievement). This ensures missing announcement achievements never prevent the paid completionist or paid Platinum.
- Hook: after any achievement unlock/evaluation completes, call `AchievementService._evaluate_platinum()`; if every prerequisite key for the active edition is unlocked, unlock the corresponding Platinum. Also evaluate once at startup after state restore/backfill. Unlock completionists before Platinum so both can unlock in the same event. Do not unlock during demo/auto-play.
- Permanence: like all Play Games achievements, an unlocked Platinum stays unlocked if future updates add new achievements/levels; fresh players must satisfy the then-current prerequisite set.
- Play Games profile note: the catalog is shared across both linked apps, so each edition sees the other edition's exclusive achievements/Platinum locked in its Play Games profile. Each edition has its own reachable completionist and Platinum.

### 26. `ach_good_student` — Good Student

- Condition: all three instruction pages (`0`, `1`, `2`) viewed at least once.
- Hook: `HomeView._open_instructions()` records page `0` as seen; `HomeView._set_instructions_page(page)` records every page reached by swipe, next/prev, or dots. Persist `instruction_pages_seen`; unlock when it contains `0,1,2`. Non-demo (instructions live on Home only).

### 27. `ach_polyglot` — Polyglot

- Condition: every language currently in `I18n.LANGUAGES` has been used at least once. **No hardcoded language list/count** — a future Turkish (or other) language automatically joins the requirement.
- Hook: same `_set_language` hook as Cosmopolitan; persist `languages_seen`. Locked decision: the initial/current language counts as seen (seed with current language once), so selecting every other available language completes it. Cosmopolitan still unlocks only on an actual change to a different language. Once Play Games unlocks Polyglot it remains unlocked even if more languages are added later; players who have not unlocked it need all languages available at that time.

### 28. `ach_both_eras` — Older School

- Condition: both `c64` and `zx` themes have been selected at least once.
- Hook: same `_set_theme_setting` hook as Old School; persist `retro_themes_seen` and unlock when it contains both. Optional startup backfill.

### 29. `ach_soundtrack_downloaded` — The Ultimate Soundtracker

- Condition: at least one soundtrack file has been successfully downloaded from the API and committed (verified by size and SHA-256).
- Hook: `MusicSync._synchronize()` after `_commit_file(...)` succeeds for the first new file (`first_fetched`); add a signal/event (e.g. `track_downloaded(file_name)`) from `_on_first_file_committed(...)` or immediately after the commit. Do not trigger from cached-only initialization (`_prepare_playlist_from_cache`, `list_cached_track_paths`), skipped attempts, or failed/checksum-mismatched downloads. Both editions. Optional one-time backfill if a valid verified cached track exists from before the achievement shipped.

## Suggested event/architecture shape

- Add a small `AchievementService` owned by `AppRoot` (or an autoload) that receives high-level events (`home_shown`, `level_won`, `level_vaulted_confirmed`, `hint_granted`, `language_changed`, `sfx_muted`, `license_opened`, `theme_selected`, `external_link_opened`, `instructions_page_seen`, `track_downloaded`) and calls the Play Games plugin.
- Keep game logic/presentation decoupled: hooks emit events; the service evaluates conditions from `LevelCatalog`/`Progression`/`SaveStore` and unlocks idempotently.
- Maintain `unlocked_achievement_keys` (local cache + Play Games query where available) so Platinum meta checks are reliable offline and across sessions.
- After every successful unlock, run `_evaluate_platinum()` for the active edition; also run once on startup/backfill. Unlock completionists before Platinum so both can unlock in the same event.
- Play Games unlock calls should be fire-and-forget/offline tolerant; if the player is offline the Play Games plugin queues/syncs or the service can retry on next sign-in. Local saves remain the source for progression-derived conditions.
- On startup (after catalog + save load), optionally evaluate progression-derived achievements once to backfill existing saves: tier first/all, both completionists, vaulted solved, squeaky clean, researcher/good student/polyglot/both eras/soundtrack cached if flags/cache already exist, then Platinum.

## Artwork / icons

For internal testing, reuse existing repo assets (with small generated overlays/badges where helpful) instead of generic placeholders. Final polished achievement icons will be produced before release together with the Play Store listing images.

- Accepted formats: PNG or JPEG/JPG; final icon size is **512 × 512 px**; one icon per achievement (unlocked state only).
- Google Play Games automatically generates the grayscale "locked/revealed" icon from the unlocked icon; do **not** supply separate locked art.
- The same icon is used in Android achievement toasts with a circular crop; keep the key motif centered and avoid text/localized content.
- Play Console's bulk zip import technically lists icon files as optional, but icons are expected for a polished catalog; the placeholder/generic look is not recommended.
- Icons do not need unique commissioned artwork. Reusing or deriving from existing assets is fine; a consistent badge style across the 32 icons would be ideal.

### Internal-testing icon map (existing assets)

| Key(s) | Existing asset(s) / suggested composition |
|---|---|
| `ach_meet_frank` | `assets/frank-headshot.webp` |
| `ach_tier_*_first` | Matching editor portrait from `assets/editors/`: common→`intern.webp`, uncommon→`junior.webp`, rare→`editor.webp`, epic→`senior.webp`, legendary→`chief.webp` |
| `ach_tier_*_all` | Same tier editor portrait plus a star/check badge from `assets/star.webp` |
| `ach_completionist_free` | `assets/star.webp` on `assets/logophilia-logo.svg` or `assets/app-icon.png` |
| `ach_completionist_galore` | `assets/app-icon.png` with `assets/star.webp` badge |
| `ach_first_vault` | `assets/vault-door.webp` |
| `ach_vaulted_solved` | `assets/vault-door.webp` plus check/star badge |
| `ach_smartass` | `assets/frank-headshot.webp` or `assets/frank-portrait.webp` |
| `ach_all_six_genres` | Composite of the six `assets/genres/manuscript_{red,blue,green,yellow,teal,purple}.webp` sprites |
| `ach_squeaky_clean` | `assets/star.webp` over a clean/minimal background (or reuse `assets/app-icon.png`) |
| `ach_better_call_frank` | `assets/better-call-frank.webp` |
| `ach_first_song_skip` | `assets/crt-monitor.webp` |
| `ach_cosmopolitan` | Composite/half flag or `assets/flags/{usa,germany,bolivia,brazil}.webp` |
| `ach_introvert` | `assets/crt-monitor.webp` or `assets/app-icon.png` (badge with mute/slash overlay for internal testing) |
| `ach_researcher` | `assets/godot-icon.png` plus `assets/star.webp` badge |
| `ach_old_school` | `assets/crt-monitor.webp` or `assets/window-view.webp` |
| `ach_curiosity_killed_the_cat` | `assets/frank-headshot.webp` |
| `ach_seven_lives_remaining` | `assets/frank-headshot.webp` with a 7-lives badge for internal testing |
| `ach_platinum_free` | `assets/star.webp` on `assets/app-icon.png` with a distinct free/platinum badge |
| `ach_platinum_galore` | `assets/star.webp` on `assets/app-icon.png` with a distinct Galore/platinum badge |
| `ach_good_student` | `assets/editors/intern.webp` or `assets/app-icon.png` |
| `ach_polyglot` | Composite of `assets/flags/{usa,germany,bolivia,brazil}.webp` |
| `ach_both_eras` | Split/composite of `assets/crt-monitor.webp` or `assets/window-view.webp` / `assets/window-plasma.webp` |
| `ach_soundtrack_downloaded` | `assets/crt-monitor.webp` with download/star badge |

Final art can replace these later without changing achievement IDs or unlock logic.

## Locked decisions / remaining implementation notes

1. All-level checks read the current catalog/set dynamically (no hardcoded 100/200/tier counts). Testing sets are expected to grow before release. No-hint/clean requirement: tier First Steps/All Clear, both Completionists, Smartass, Polymath and Squeaky Clean require `solvedClean`; Born Again remains any solve of a previously vaulted level.
2. Completionist in Galore uses generated canonical free-level hash list (marker file); Galore players can earn both completionists. Both completionists require clean solves of every level in their set.
3. Polyglot counts the initial/current language as seen and dynamically uses `I18n.LANGUAGES` (no hardcoded language count; future Turkish will join automatically). Cosmopolitan unlocks only on an actual switch to a different language.
4. Researcher requires scrolling each of the Godot License and Credits pages to the end.
5. Curiosity Killed the Cat includes announcement links; Seven Lives Remaining is a second free-only achievement for tapping one announcement link (9 lives − 2 = 7 remaining). Galore Completionist does not require it; note Galore still sees it locked in the shared Play Games profile unless a separate policy is chosen later.
6. Achievement text refresh: tier First Steps achievements are renamed `First <Tier> Steps`; Second Chance is renamed `Born Again`; Next Track is renamed `Musical Preference`; the free-set Completionist is named `Completionist`; solver descriptions use `without asking Frank` / `without help`; Smartass name stays `Smartass`.
7. Achievement IDs: all 32 achievements were created in Play Console (Draft, ready to publish) and mapped key→ID in `data/achievement_ids.json`; `data/achievement_sets/free_levels.json` is generated by the indexing tooling and included in both editions. SDK integration uses `addons/GodotPlayGameServices` v3.4.0 with game ID `501933055057` in every Android export preset; `PlayGamesBackend` signs in on startup, forwards local unlocks/scores, and replays calls queued before authentication completes.
8. Internal-testing icons: reuse existing assets per the map above; final art deferred until pre-release/Store listing. Play Console requires a unique icon per achievement; duplicate placeholder compositions were given distinct backgrounds/rings/badges and uploaded, and the Achievements publication section is now Ready to publish. The Play Games project publication is still pending its four Properties fields (description, game category, icon, feature graphic), deferred until listing assets are ready.
9. Points: **1280 total** (32 achievements) is within Play Games' 2,000-point per-game cap; each point is worth 100 XP (a 10-point achievement shows 1000 XP). Both `Completionist` and `Galore Completionist` are 100 points, matching `Legendary: All Clear`; Seven Lives Remaining is 10 points; other shared achievements are scaled to 10–100 values; Operator Platinum is 120 and Galore Platinum is 140.
10. Platinum meta-achievements: Operator Platinum (free 120 pts) and Galore Platinum (paid 140 pts); each requires all edition-earnable achievements (29 keys each). Galore Platinum explicitly excludes Seven Lives Remaining so paid players can complete it; each edition sees the other's exclusive achievements locked in the shared Play Games profile.
11. In-app achievements view: opened from the Home HUD icon row circle button left of the centre Music note above the Press button (vertically aligned under the Levels top-menu icon; same circle style as the help button). The top app header stays free of achievement/leaderboard icons. `AchievementsView` uses the standard persistent top-menu layout (Vault / Levels / Flag / About / Settings; app name = Home; no back button). It shows only achievements available in the active edition, with **unlocked achievements first ordered latest-to-oldest** (reversed persisted `unlocked_keys` sequence) and **locked achievements after, alphabetically by localized display name** (no section headings; scrolling is drag/wheel with no drawn scrollbar, like the license pages). Rows use the 32 internal-testing achievement graphics bundled under `assets/achievements/<key>.png` (copied from the icons uploaded to Play Console); locked rows render the same icons in greyscale with no lock overlay. Final art replacements should update both Play Console icons and these bundled assets without changing achievement IDs or unlock state.
12. In-game achievement localization: `achievement_defs.gd` carries `de`/`es`/`pt` translations alongside the canonical English catalog; `AchievementsView` renders names/descriptions in the current app language and refreshes on language changes. Play Console Play Games Services remains `en-US` only for now, so Play Games popups/toasts stay English until Play Console languages are added (see the Play Games Services languages section above).

