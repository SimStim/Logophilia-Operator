extends SceneTree
## Headless presentation flow tests.
## Usage: godot --headless --path . --script res://tests/run_ui_tests.gd
## Verifies UI state machine, input lock, feedback, auto-finish, loss overlay,
## timer pause/resume, Back confirm, restart and visual/core consistency over
## randomized taps.

const TestContext = preload("res://tests/test_ctx.gd")
const LevelDef = preload("res://src/core/level_def.gd")
const VehicleTypes = preload("res://src/core/vehicle_types.gd")
const GameState = preload("res://src/core/game_state.gd")
const ParkedVehicle = preload("res://src/core/parked_vehicle.gd")
const Rules = preload("res://src/core/rules.gd")
const Core = preload("res://src/core/core.gd")
const Solver = preload("res://src/core/solver.gd")
const StoredSolutions = preload("res://src/core/stored_solutions.gd")
const UI = preload("res://src/presentation/ui_state.gd")
const TouristToken = preload("res://src/presentation/tourist_token.gd")
const AssetArt = preload("res://src/presentation/asset_art.gd")
const VehicleArt = preload("res://src/presentation/vehicle_art.gd")
const EditorArt = preload("res://src/presentation/editor_art.gd")
const GenreArt = preload("res://src/presentation/genre_art.gd")
const FlagArt = preload("res://src/presentation/flag_art.gd")
const TokenArt = preload("res://src/presentation/token_art.gd")
const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const IconArt = preload("res://src/themes/icons.gd")
const FontScale = preload("res://src/app/font_scale.gd")
const HomeView = preload("res://src/presentation/home_view.gd")
const OverlayView = preload("res://src/presentation/overlay_view.gd")
const AppHeader = preload("res://src/presentation/app_header.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")
const I18n = preload("res://src/app/i18n.gd")
const UiText = preload("res://src/app/ui_text.gd")
const FrankQuips = preload("res://src/app/frank_quips.gd")
const CrtTicker = preload("res://src/presentation/crt_ticker.gd")
const BoardLayout = preload("res://src/presentation/board_layout.gd")
const AnnouncementModal = preload("res://src/presentation/announcement_modal.gd")
const LeaderboardView = preload("res://src/presentation/leaderboard_view.gd")
const SoundtrackView = preload("res://src/presentation/soundtrack_view.gd")
const TestWav = preload("res://tests/test_wav.gd")

const SCENE_PATH: String = "res://src/presentation/level_screen.tscn"
const APP_SCENE_PATH: String = "res://src/presentation/app_root.tscn"


class FakeLeaderboardViewService extends RefCounted:
	signal scores_changed(board_set: String, tier: String)

	var shown: Array[String] = []
	var requested: Array[String] = []
	var local_score: int = 12345
	var state_status: String = "ready"
	var state_entries: Array = [
		{"rank": 1, "display_rank": "1", "name": "Tester", "score": 5000, "display_score": "5,000", "is_self": true},
		{"rank": 2, "display_rank": "2", "name": "Rival", "score": 4000, "display_score": "4,000", "is_self": false},
	]
	var state_self: Dictionary = {}

	func available_board_sets() -> Array:
		return ["free", "paid"]

	func cumulative_score(_board_set: String, _tier: String) -> int:
		return local_score

	func request_scores(board_set: String, tier: String, _force_reload: bool = false) -> bool:
		requested.append(board_set + "_" + tier)
		scores_changed.emit(board_set, tier)
		return true

	func scores_state(_board_set: String, _tier: String) -> Dictionary:
		return {
			"status": state_status,
			"entries": state_entries,
			"self": state_self,
		}

	func show_leaderboard(board_set: String, tier: String) -> bool:
		shown.append(board_set + "_" + tier)
		return true


class FakeAnnouncementClient extends RefCounted:
	var announcement_result: Dictionary = {"ok": true, "entries": []}
	var greeting_result: String = "success"
	var greeting_calls: int = 0
	var announcement_calls: int = 0
	var manifest_calls: int = 0

	func probe_greeting() -> String:
		greeting_calls += 1
		return greeting_result

	func fetch_announcement() -> Dictionary:
		announcement_calls += 1
		return announcement_result.duplicate(true)

	func fetch_manifest() -> Dictionary:
		manifest_calls += 1
		return {"ok": true, "entries": [], "error_kind": "", "message": "", "http_code": 200}


var t = null
var _save_counter: int = 0


func _cleanup_save_file(path: String) -> void:
	if path == "":
		return
	var abs_path: String = ProjectSettings.globalize_path(path)
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = abs_path + str(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _spawn_screen(clock: Callable = Callable(), instant: bool = true, save_path_override: String = "", level_path_override: String = "") -> Control:
	var scene: Control = load(SCENE_PATH).instantiate()
	scene.level_path = level_path_override if level_path_override != "" else "res://tests/fixtures/ui-flow-level.json"
	scene.instant_animations = instant
	scene.animation_speed_scale = 1.0 if instant else 120.0
	_save_counter += 1
	if save_path_override != "":
		scene.save_path = save_path_override
	else:
		scene.save_path = "user://operator_ui_test_%d_%d.json" % [OS.get_process_id(), _save_counter]
	if clock.is_valid():
		scene.timer_clock = clock
	root.add_child(scene)
	await process_frame
	return scene


func _play_witness(screen: Control) -> void:
	var witness: Array = screen.level.solver_metadata.get("witness", [])
	for raw_vid in witness:
		if screen.mode != UI.READY:
			break
		await screen.request_dispatch(str(raw_vid))


func _spawn_app(save_path_override: String = "", pack_id: String = "", start_at_home: bool = false, client_override: Object = null) -> Control:
	var scene: Control = load(APP_SCENE_PATH).instantiate()
	_save_counter += 1
	if save_path_override != "":
		scene.save_path = save_path_override
	else:
		scene.save_path = "user://operator_ui_app_%d_%d.json" % [OS.get_process_id(), _save_counter]
	if pack_id != "":
		scene.pack_id_override = pack_id
	scene.music_cache_dir = str(scene.save_path) + ".music"
	scene.music_sync_state_path = str(scene.save_path) + ".music_sync.json"
	scene.music_key_path = str(scene.save_path) + ".music_api.json"
	if client_override != null:
		scene.music_sync_client_override = client_override
		scene.music_network_gate_override = func() -> bool: return true
	else:
		scene.music_network_gate_override = func() -> bool: return false
	root.add_child(scene)
	await process_frame
	var waited: int = 0
	while waited < 240:
		if scene.current_view != null or (scene.announcement_modal != null and scene.announcement_modal.visible):
			break
		await process_frame
		waited += 1
	if not start_at_home and scene.catalog != null and scene.catalog.ok and scene.current_view != null:
		scene._show_level_select()
		await process_frame
	return scene


func _wait_level_screen(app: Control, max_ms: int = 3000) -> Control:
	var started_ms: int = Time.get_ticks_msec()
	while app.level_screen == null and Time.get_ticks_msec() - started_ms < max_ms:
		await process_frame
	await process_frame
	return app.level_screen


func _free_screen(screen: Control, cleanup_save: bool = true) -> void:
	var save_path_to_clean: String = str(screen.save_path)
	screen.queue_free()
	await process_frame
	if cleanup_save:
		_cleanup_save_file(save_path_to_clean)


func _wait_ui_idle(screen: Control, max_frames: int = 400) -> int:
	var frames: int = 0
	while frames < max_frames:
		if screen.mode != UI.RESOLVING and screen.mode != UI.AUTO_FINISHING \
				and not screen._feedback_busy and not screen._dispatch_processing \
				and screen._departing_vehicles.is_empty() and screen._arrivals_in_flight == 0:
			return frames
		await process_frame
		frames += 1
	return frames


func _settings_slider_point(overlay: Control, key: String, ratio: float) -> Vector2:
	var track: Rect2 = overlay._settings_slider_track_rect(key)
	return Vector2(track.position.x + track.size.x * ratio, track.get_center().y)


func _audio_stream_peak(stream: AudioStreamWAV) -> float:
	if stream == null:
		return 0.0
	var data: PackedByteArray = stream.data
	var peak: float = 0.0
	for i in range(0, data.size() - 1, 2):
		peak = maxf(peak, absf(float(data.decode_s16(i)) / 32768.0))
	return peak


func _find_doomed_catalog_action(app: Control) -> Dictionary:
	## Pick a shipped non-all-winnable level and a losing dispatch sequence
	## that fills terminal parking at an idle state (for the fail-overlay vault
	## flow) without hardcoding an old campaign level id.
	if app == null or app.catalog == null:
		return {}
	var count: int = app.catalog.count()
	for i in range(count - 1):
		var entry: Dictionary = app.catalog.level_entry_at(i)
		var lid: String = str(entry.get("id", ""))
		if app.progression != null and (app.progression.is_vaulted(lid) or app.progression.is_solved(lid)):
			continue
		var parsed: Dictionary = LevelDef.from_file(str(entry.get("path", "")), {})
		if not bool(parsed.get("ok", false)):
			continue
		var lv = parsed["level"]
		if bool(lv.solver_metadata.get("allWinnable", false)):
			continue
		var actions: Array = _find_full_parking_doom_actions(lv)
		if not actions.is_empty():
			var next_entry: Dictionary = app.catalog.level_entry_at(i + 1)
			return {
				"id": lid,
				"actions": actions,
				"next_id": str(next_entry.get("id", "")),
			}
	return {}


func _find_full_parking_doom_actions(level: RefCounted) -> Array:
	var tracker0: Dictionary = StoredSolutions.new_tracker(level)
	var queue: Array = [{
		"state": Core.initial_state(level),
		"actions": [],
		"tracker": tracker0,
	}]
	var seen: Dictionary = {}
	var expanded: int = 0
	while not queue.is_empty() and expanded < 3000:
		var cur: Dictionary = queue.pop_front()
		expanded += 1
		var st = cur["state"]
		if Core.is_parking_full(level, st) \
				and not StoredSolutions.tracker_is_winnable(cur["tracker"]) \
				and not Core.can_auto_finish(level, st):
			return cur["actions"]
		for idx in Rules.legal_vehicle_indices_structural(level, st):
			var vid: String = level.vehicles[idx].id
			var nt: Dictionary = (cur["tracker"] as Dictionary).duplicate()
			StoredSolutions.advance_tracker(nt, idx)
			if StoredSolutions.tracker_is_winnable(nt):
				continue
			var res = Core.apply_action(level, st, vid, {
				"auto_finish": false,
				"early_doom": false,
			})
			if not res.ok or res.outcome == GameState.OUTCOME_DEADLOCK_LOSS:
				continue
			var key: String = Rules.canonical_key(level, res.state_after)
			if seen.has(key):
				continue
			seen[key] = true
			var next_actions: Array = (cur["actions"] as Array).duplicate()
			next_actions.append(vid)
			queue.append({
				"state": res.state_after,
				"actions": next_actions,
				"tracker": nt,
			})
	return []


func _expected_after(level: RefCounted, state: RefCounted, vid: String, cache: Dictionary) -> Dictionary:
	var result = Core.apply_action(level, state, vid, {"solver_cache": cache})
	if not result.ok:
		return {"ok": false, "state": state, "outcome": state.outcome, "mode": UI.READY}
	var final_state = result.state_after
	var outcome: int = result.outcome
	if outcome == GameState.OUTCOME_DOOMED_LOSS and not Core.is_parking_full(level, final_state):
		outcome = GameState.OUTCOME_ONGOING
		final_state.outcome = outcome
	if outcome == GameState.OUTCOME_AUTO_FINISH:
		var auto_res = Core.auto_finish(level, final_state)
		if auto_res.ok:
			final_state = auto_res.state_after
			outcome = GameState.OUTCOME_WIN
	var next_mode: String = UI.READY
	if outcome == GameState.OUTCOME_WIN:
		next_mode = UI.WON
	elif outcome == GameState.OUTCOME_DEADLOCK_LOSS:
		next_mode = UI.DEADLOCK_LOSS
	elif outcome == GameState.OUTCOME_DOOMED_LOSS:
		next_mode = UI.DOOMED_LOSS
	return {"ok": true, "state": final_state, "outcome": outcome, "mode": next_mode}


func _assert_visual_sync(screen: Control, label: String) -> void:
	var level = screen.level
	var state = screen.state
	t.eq(screen._visual_waiting, state.waiting_slots, "%s: waiting visual matches state" % label)
	t.eq(screen.board_view.waiting_visual, state.waiting_slots, "%s: board waiting matches state" % label)
	var expected_cols: Array = []
	for q in range(level.queues.size()):
		expected_cols.append([])
	for i in range(state.feed_cursor, level.feed_stream.size()):
		var src: int = int(level.feed_sources[i])
		(expected_cols[src] as Array).append(level.feed_stream[i])
	t.eq(screen._visual_queues_remaining, expected_cols, "%s: queue visual matches feed cursor" % label)
	t.eq(screen.board_view.queues_remaining, expected_cols, "%s: board queues match feed cursor" % label)
	for q in range(level.queues.size()):
		t.check(absf(screen.board_view.queue_visual_offset(q)) < 0.01, "%s: queue %d visual shift settled" % [label, q])
	var parked_by_idx: Dictionary = {}
	for p in state.parked:
		parked_by_idx[p.vehicle_index] = p
	var approach_set: Dictionary = {}
	for raw_ai in state.approach:
		approach_set[int(raw_ai)] = true
	for i in range(level.vehicles.size()):
		var v = level.vehicles[i]
		var vv: Control = screen._vehicle_views[v.id]
		var vs: Dictionary = screen._visual_vehicle_state.get(v.id, {})
		if (state.garage_mask & (1 << i)) != 0:
			t.eq(str(vs.get("location", "")), "garage", "%s: %s visual garage" % [label, v.id])
			t.check(vv.visible, "%s: %s visible in garage" % [label, v.id])
			var data: Dictionary = screen.board_view.garage_vehicle_visual_rect(i)
			t.check(vv.get_parent() == screen._garage_layer, "%s: %s clipped in garage layer" % [label, v.id])
			var dims: Vector2 = data["size"]
			var center_board: Vector2 = data["center"]
			var center_actual: Vector2 = screen._garage_layer.position + vv.position + vv.pivot_offset
			t.check(vv.size.distance_to(dims) < 0.05, "%s: %s garage size" % [label, v.id])
			t.check(vv.pivot_offset.distance_to(dims * 0.5) < 0.05, "%s: %s pivot center" % [label, v.id])
			t.check(center_actual.distance_to(center_board) < 0.05, "%s: %s garage center" % [label, v.id])
			t.check(abs(vv.rotation - deg_to_rad(float(data["angle"]))) < 0.001, "%s: %s rotation matches pose angle" % [label, v.id])
			# No persistent blocked/unblocked state marker or chevron in the UI.
			t.eq(vv.get("unblocked"), null, "%s: %s has no unblocked marker property" % [label, v.id])
			t.check(not vv.has_method("_draw_chevron"), "%s: %s has no chevron drawing" % [label, v.id])
			t.check(not vv.has_method("_draw_type_body"), "%s: %s has no vector body drawing" % [label, v.id])
		elif parked_by_idx.has(i):
			var p = parked_by_idx[i]
			t.eq(str(vs.get("location", "")), "parking", "%s: %s visual parking" % [label, v.id])
			t.eq(int(vs.get("bay", -1)), p.bay, "%s: %s bay matches" % [label, v.id])
			t.check(vv.visible, "%s: %s parked visible" % [label, v.id])
			t.check(vv.get_parent() == screen._parking_layer, "%s: %s parked in parking layer" % [label, v.id])
			var p_vis: Dictionary = screen.board_view.parking_vehicle_visual(p.bay, Vector2i(v.length, v.width))
			var p_center: Vector2 = screen._parking_layer.position + vv.position + vv.pivot_offset
			t.check(p_center.distance_to(p_vis["center"]) < 0.05, "%s: %s bay center" % [label, v.id])
			t.check(vv.size.distance_to(p_vis["size"]) < 0.05, "%s: %s bay size" % [label, v.id])
			t.check(abs(vv.rotation - deg_to_rad(float(p_vis["angle"]))) < 0.001, "%s: %s parked on 45-degree platform" % [label, v.id])
			t.check(not vv.hint_active, "%s: %s parked no hint highlight" % [label, v.id])
		elif approach_set.has(i):
			t.eq(str(vs.get("location", "")), "transit", "%s: %s visual approach transit" % [label, v.id])
			t.eq(int(vs.get("bay", -1)), -1, "%s: %s approach has no locked bay" % [label, v.id])
		else:
			t.eq(str(vs.get("location", "")), "departed", "%s: %s visual departed" % [label, v.id])
			t.check(not vv.visible, "%s: %s departed hidden" % [label, v.id])


func _initialize() -> void:
	t = TestContext.new()
	t.begin("ui")
	print("Running Operator UI flow tests (Godot %s)" % Engine.get_version_info()["string"])
	await _test_initial_and_hud()
	await _test_graphics_assets()
	await _test_fonts_and_assets()
	await _test_i18n_and_language_flag()
	await _test_home_screen_and_back()
	await _test_home_title_navigation()
	await _test_leaderboard_ui()
	await _test_achievements_view()
	await _test_soundtrack_view()
	await _test_instructions()
	await _test_announcement_modal()
	await _test_rejected_feedback()
	await _test_legal_dispatch_timer_and_visuals()
	await _test_input_locks()
	await _test_auto_finish_and_restart()
	await _test_early_doom_fail_overlay()
	await _test_deadlock_fail_overlay()
	await _test_back_confirm_and_lifecycle()
	await _test_save_and_settings()
	await _test_level_select_and_progression()
	await _test_level_select_scrolling()
	await _test_vault_flow()
	await _test_all_vaulted_select()
	await _test_call_frank_and_scoring()
	await _test_top_bar_always_active()
	await _test_audio_and_coverage()
	await _test_parallel_triggers()
	await _test_continuous_boarding_and_road_clear()
	await _test_auto_resolution_steady_state()
	await _test_demo_mode()
	await _test_randomized_taps()
	if t.failures.is_empty():
		print("All UI tests passed: %d checks, 0 failures" % t.checks)
		quit(0)
	else:
		print("UI TESTS FAILED: %d checks, %d failure(s)" % [t.checks, t.failures.size()])
		for failure in t.failures:
			print("  - " + failure)
		quit(1)


func _test_initial_and_hud() -> void:
	var screen = await _spawn_screen()
	var level = screen.level
	var initial = Core.initial_state(level)
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, initial), "initial UI state matches core initial state")
	t.eq(screen.mode, UI.READY, "initial UI mode READY")
	t.eq(screen.overlay_view.mode, UI.READY, "initial overlay READY")
	t.check(not screen.run_timer.is_started(), "timer not started on level load")
	t.check(not screen.run_timer.is_running(), "timer not running on level load")
	t.eq(screen.run_timer.elapsed_ms(), 0, "timer elapsed zero on level load")
	t.eq(screen._vehicle_views.size(), level.vehicles.size(), "vehicle views created for every vehicle")
	var ov = screen.overlay_view
	t.check(not ov.has_method("_hud_back_center"), "no on-screen back button in level HUD")
	t.eq(ov.button_at(ov._hud_vault_center()), "vault", "HUD Vault top-left hit area")
	t.eq(ov.button_at(ov._hud_levels_center()), "levels", "HUD Levels hit area")
	t.eq(ov.button_at(ov._hud_restart_center()), "restart", "HUD Restart top-centre hit area")
	t.eq(ov.button_at(ov._hud_about_center()), "about", "HUD About hit area")
	t.eq(ov.button_at(ov._hud_settings_center()), "settings", "HUD Settings top-right hit area")
	t.check(ov._hud_vault_center().x < ov._hud_levels_center().x and ov._hud_levels_center().x < ov._hud_restart_center().x and ov._hud_restart_center().x < ov._hud_about_center().x and ov._hud_about_center().x < ov._hud_settings_center().x, "top bar order Vault / Levels / Restart / About / Settings")
	t.check(absf(ov._hud_restart_center().x - ov.size.x * 0.5) < 0.01, "Restart is centred in top bar")
	t.check(ov._hud_vault_center().x < ov.size.x * 0.25, "Vault sits in top-left corner")
	t.check(ov._hud_settings_center().x > ov.size.x * 0.75, "Settings sits in top-right corner")
	t.check(ov._hud_restart_center().y > float(ov._metrics()["title_h"]), "top menu sits below title line")
	t.check(not ov.has_method("_hud_flag_center"), "level board top bar has no language flag")
	_assert_visual_sync(screen, "initial")
	await _free_screen(screen)


func _test_graphics_assets() -> void:
	t.check(AssetArt.FRANK_BILLBOARD != null, "imported billboard texture loads")
	t.eq(AssetArt.FRANK_BILLBOARD.get_size(), Vector2(1152, 384), "imported billboard keeps 3:1 aspect")
	t.check(AssetArt.VAULT_DOOR != null, "imported vault door texture loads")
	t.eq(AssetArt.VAULT_DOOR.get_size(), Vector2(512, 512), "imported vault door is square")
	t.check(AssetArt.FRANK_PORTRAIT != null, "imported Frank portrait texture loads")
	t.eq(AssetArt.FRANK_PORTRAIT.get_size(), Vector2(648, 864), "imported portrait keeps 3:4 aspect")
	t.check(AssetArt.LOGOPHILIA_LOGO != null, "wordmark texture loads")
	t.check(AssetArt.STAR != null and AssetArt.STAR.get_size() == Vector2(512, 512), "high-resolution anti-aliased star texture loads")
	for editor_key in EditorArt.EDITORS:
		var editor_tex: Texture2D = EditorArt.texture_for(editor_key)
		t.check(editor_tex != null and editor_tex.get_size() == Vector2(512, 512), "%s editor artwork loads" % editor_key)
	t.eq(EditorArt.EDITORS, ["chief", "senior", "editor", "junior", "intern"], "editor order chief..intern")
	t.eq(EditorArt.EDITOR_TITLE_KEYS, [
		UiText.EDITOR_CHIEF, UiText.EDITOR_SENIOR, UiText.EDITOR_EDITOR,
		UiText.EDITOR_JUNIOR, UiText.EDITOR_INTERN,
	], "editor title key order")
	t.eq(GenreArt.GENRES, ["romance", "adventure", "thriller", "children", "sf", "literary"], "genre order")
	t.eq(GenreArt.GENRE_TITLE_KEYS, [
		UiText.GENRE_ROMANCE, UiText.GENRE_ADVENTURE, UiText.GENRE_THRILLER,
		UiText.GENRE_CHILDREN, UiText.GENRE_SCIENCE_FICTION, UiText.GENRE_LITERARY,
	], "genre title key order")
	for genre_key in GenreArt.GENRES:
		var genre_tex: Texture2D = GenreArt.genre_texture_for(genre_key)
		t.check(genre_tex != null and genre_tex.get_size() == Vector2(512, 512), "%s genre artwork loads" % genre_key)
		var manuscript_tex: Texture2D = GenreArt.manuscript_texture_for(genre_key)
		t.check(manuscript_tex != null and manuscript_tex.get_width() > 0 and manuscript_tex.get_height() > 0, "%s manuscript sprite loads" % genre_key)
	var expected_colors: Dictionary = {
		"romance": "color-1",
		"adventure": "color-2",
		"thriller": "color-4",
		"children": "color-3",
		"sf": "color-6",
		"literary": "color-5",
	}
	for genre_key in GenreArt.GENRES:
		t.eq(GenreArt.color_id_for_genre(genre_key), expected_colors[genre_key], "%s genre color wiring" % genre_key)
	t.eq(Palette.visual_name(GenreArt.color_id_for_genre("romance")), "red", "romance maps to red")
	t.eq(Palette.visual_name(GenreArt.color_id_for_genre("adventure")), "blue", "adventure maps to blue")
	t.eq(Palette.visual_name(GenreArt.color_id_for_genre("thriller")), "yellow", "thriller maps to yellow")
	t.eq(Palette.visual_name(GenreArt.color_id_for_genre("children")), "green", "children maps to green")
	t.eq(Palette.visual_name(GenreArt.color_id_for_genre("sf")), "purple", "science fiction maps to purple")
	t.eq(Palette.visual_name(GenreArt.color_id_for_genre("literary")), "teal", "literary maps to teal")
	t.check(AssetArt.GODOT_ICON != null, "official Godot icon texture loads")
	t.eq(AssetArt.GODOT_ICON.get_size(), Vector2(1024, 1024), "official Godot icon keeps square aspect")
	t.eq(bool(ProjectSettings.get_setting("application/boot_splash/show_image", true)), false, "Godot boot splash shows plain color only")
	t.eq(str(ProjectSettings.get_setting("application/boot_splash/image", "")), "", "boot splash has no Frank image")
	# Real raster language flags from public-domain Wikimedia Commons sources.
	for flag_kind in ["usa", "germany", "bolivia", "brazil"]:
		var flag_tex: Texture2D = FlagArt.texture_for(flag_kind)
		t.check(flag_tex != null and flag_tex.get_width() > 0 and flag_tex.get_height() > 0, "%s flag texture loads" % flag_kind)
	t.check(absf(float(FlagArt.texture_for("usa").get_width()) / float(FlagArt.texture_for("usa").get_height()) - 1.9) < 0.02, "USA flag has official 1.9:1 aspect")
	t.check(absf(float(FlagArt.texture_for("germany").get_width()) / float(FlagArt.texture_for("germany").get_height()) - 5.0 / 3.0) < 0.02, "Germany flag has official 5:3 aspect")
	t.check(absf(float(FlagArt.texture_for("bolivia").get_width()) / float(FlagArt.texture_for("bolivia").get_height()) - 22.0 / 15.0) < 0.02, "Bolivia flag has official 22:15 aspect")
	t.check(absf(float(FlagArt.texture_for("brazil").get_width()) / float(FlagArt.texture_for("brazil").get_height()) - 10.0 / 7.0) < 0.02, "Brazil flag has official 10:7 aspect")
	# Raster vehicle sprites: five designs in ascending capacity order.
	var expected_designs: Dictionary = {
		"car": "2cv",
		"minibus": "suv",
		"coaster": "cybertruck",
		"long_bus": "ford_tourneo",
		"double_decker": "truck",
	}
	var expected_design_sizes: Dictionary = {
		"2cv": Vector2(560, 1422),
		"suv": Vector2(448, 924),
		"cybertruck": Vector2(465, 1074),
		"ford_tourneo": Vector2(580, 1158),
		"truck": Vector2(361, 976),
	}
	for vehicle_type in expected_designs.keys():
		var design: String = str(expected_designs[vehicle_type])
		t.eq(VehicleArt.design_for_vehicle_type(vehicle_type), design, "%s maps to %s raster design" % [vehicle_type, design])
		for color_id in Palette.COLOR_IDS:
			var car_tex: Texture2D = VehicleArt.texture_for(vehicle_type, color_id)
			t.check(car_tex != null and car_tex.get_width() > 0 and car_tex.get_height() > 0, "%s %s car sprite loads" % [vehicle_type, color_id])
			t.eq(car_tex.get_size(), expected_design_sizes[design], "%s %s cropped source size preserved" % [vehicle_type, color_id])
	var car_box := Rect2(Vector2.ZERO, Vector2(170, 75))
	var car_tex_size: Vector2 = VehicleArt.texture_for("car", "color-1").get_size()
	var car_fit: Vector2 = VehicleArt.fit_size(car_tex_size, car_box.size)
	t.check(car_fit.x <= car_box.size.x + 0.001 and car_fit.y <= car_box.size.y + 0.001, "raster car fits inside footprint box")
	t.check(is_equal_approx(car_fit.x / car_fit.y, car_tex_size.y / car_tex_size.x), "raster car preserves image ratio after rotation")
	var car_fit_rect: Rect2 = VehicleArt.fit_rect(car_tex_size, car_box)
	t.check(car_box.encloses(car_fit_rect), "raster fit rect centered and enclosed")
	t.check(absf(car_fit_rect.get_center().x - car_box.get_center().x) < 0.001 and absf(car_fit_rect.get_center().y - car_box.get_center().y) < 0.001, "raster car centered in footprint")
	var suv_fit: Vector2 = VehicleArt.fit_size(VehicleArt.texture_for("minibus", "color-1").get_size(), Vector2(210, 85))
	var suv_tex_size: Vector2 = VehicleArt.texture_for("minibus", "color-1").get_size()
	t.check(is_equal_approx(suv_fit.x / suv_fit.y, suv_tex_size.y / suv_tex_size.x), "SUV fit preserves ratio")
	for color_id2 in Palette.COLOR_IDS:
		var token_tex: Texture2D = TokenArt.texture_for(color_id2)
		var token_visual: String = Palette.visual_name(color_id2)
		t.check(token_tex != null and token_tex.get_width() > 0 and token_tex.get_height() > 0,
			"manuscript tourist token %s loads" % color_id2)
		t.eq(token_tex.resource_path, "res://assets/genres/manuscript_%s.webp" % token_visual,
			"%s uses its manuscript sprite" % color_id2)
	t.eq(Palette.COLOR_IDS.size(), 6, "exactly six logical colours")
	t.eq(Palette.visual_name("color-1"), "red", "color-1 assigned red")
	t.eq(Palette.visual_name("color-2"), "blue", "color-2 assigned blue")
	t.eq(Palette.visual_name("color-3"), "green", "color-3 assigned green")
	t.eq(Palette.visual_name("color-4"), "yellow", "color-4 assigned yellow")
	t.eq(Palette.visual_name("color-5"), "teal", "color-5 assigned teal")
	t.eq(Palette.visual_name("color-6"), "purple", "color-6 assigned purple")
	var screen = await _spawn_screen()
	var m: Dictionary = screen.board_view.layout_metrics()
	var queue_rect: Rect2 = m["queue_rect"]
	var bb: Rect2 = screen.board_view.frank_billboard_rect()
	var door: Rect2 = screen.board_view.vault_door_rect()
	t.check(queue_rect.encloses(bb), "billboard rect stays inside queue panel")
	t.check(queue_rect.encloses(door), "vault door rect stays inside queue panel")
	t.check(absf(bb.size.x / bb.size.y - 3.0) < 0.01, "billboard rect matches 3:1 image aspect")
	t.check(absf(door.size.x - door.size.y) < 0.01, "vault door rect is square")
	t.check(not bb.intersects(door), "billboard and vault door rects do not overlap")
	var gfx_level = screen.level
	for i in range(gfx_level.vehicles.size()):
		var lv = gfx_level.vehicles[i]
		var vv: Control = screen._vehicle_views[lv.id]
		t.check(VehicleArt.texture_for(vv.vehicle_type, vv.logical_color) != null, "%s vehicle view has raster sprite" % lv.id)
		t.eq(int(vv.texture_filter), int(CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS), "%s vehicle view uses mipmapped texture filter" % lv.id)
	await _free_screen(screen)


func _test_instructions() -> void:
	var save_path: String = "user://operator_ui_instructions_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path, "", true)
	var home_view = app.current_view
	var play_rect: Rect2 = home_view._home_play_rect()
	var help_center: Vector2 = home_view._home_help_center()
	var help_radius: float = home_view._home_help_radius()
	t.check(absf(help_center.x - home_view.size.x * 0.5) < 0.01, "help button centered under Press button")
	t.check(help_center.y - help_radius > play_rect.end.y, "help button sits below Press button")
	t.eq(home_view.button_at(help_center), "home_help", "home help button hit")
	home_view._handle_pointer(help_center)
	t.check(home_view.instructions_open, "help opens instructions view")
	t.eq(home_view.instructions_page, 0, "instructions start on Specialists page")
	t.eq(home_view.INSTRUCTIONS_PAGE_COUNT, 3, "instructions have three pages")
	var footer: Dictionary = home_view._instructions_footer_rects()
	var next_rect: Rect2 = footer["next"]
	var prev_rect: Rect2 = footer["prev"]
	var close_rect: Rect2 = footer["close"]
	var panel_rect: Rect2 = home_view._instructions_panel_rect()
	t.check(panel_rect.end.y - close_rect.end.y >= 10.0, "Close button has bottom padding inside panel frame")
	t.eq(home_view.button_at(prev_rect.get_center()), "", "previous disabled on first page")
	t.eq(home_view.button_at(next_rect.get_center()), "instructions_next", "next active on first page")
	home_view._handle_pointer(next_rect.get_center())
	t.eq(home_view.instructions_page, 1, "standard next paging reaches Genres")
	var dots: Array = footer["dots"]
	t.eq(home_view.button_at((dots[2]["rect"] as Rect2).get_center()), "instructions_page_2", "page dot hit maps to page 2")
	home_view._handle_pointer((dots[2]["rect"] as Rect2).get_center())
	t.eq(home_view.instructions_page, 2, "page dot selects final slogans page")
	t.eq(home_view.button_at(next_rect.get_center()), "", "next disabled on last page")
	t.eq(home_view.button_at(prev_rect.get_center()), "instructions_prev", "previous active on last page")
	# Swipe left-to-right moves back; right-to-left moves forward.
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = Vector2(home_view.size.x * 0.20, home_view.size.y * 0.55)
	home_view._input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(home_view.size.x * 0.80, home_view.size.y * 0.55)
	home_view._input(drag)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = drag.position
	home_view._input(release)
	t.eq(home_view.instructions_page, 1, "right swipe moves from final page back to Genres")
	press = InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = Vector2(home_view.size.x * 0.78, home_view.size.y * 0.55)
	home_view._input(press)
	drag = InputEventScreenDrag.new()
	drag.index = 0
	drag.position = Vector2(home_view.size.x * 0.18, home_view.size.y * 0.55)
	home_view._input(drag)
	release = InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = drag.position
	home_view._input(release)
	t.eq(home_view.instructions_page, 2, "left swipe moves from Genres to final page")
	t.eq(home_view.button_at(close_rect.get_center()), "instructions_close", "instructions Close hit")
	home_view._handle_pointer(close_rect.get_center())
	t.check(not home_view.instructions_open, "Close dismisses instructions")
	# Back closes instructions without opening the exit-game confirm.
	home_view._handle_pointer(help_center)
	t.check(home_view.instructions_open, "instructions reopen from help button")
	home_view._on_back_action()
	t.check(not home_view.instructions_open, "Back closes instructions")
	t.check(not home_view.exit_confirm_open, "Back from instructions does not open exit confirm")
	# Backdrop click outside panel closes the instructions modal.
	home_view._handle_pointer(help_center)
	home_view._handle_pointer(Vector2(4.0, home_view.size.y * 0.5))
	t.check(not home_view.instructions_open, "backdrop dismisses instructions")
	# Specialists rows include each editor's vehicle at 1/3 size with capacity.
	var specialist_content: Rect2 = home_view._instructions_content_rect()
	var expected_vehicle_types: Array[String] = ["double_decker", "long_bus", "coaster", "minibus", "car"]
	var expected_capacities: Array[int] = [24, 16, 12, 8, 4]
	var expected_length_ratios: Array[float] = [1.0, 290.0 / 330.0, 250.0 / 330.0, 210.0 / 330.0, 170.0 / 330.0]
	var shared_car_box: Rect2 = Rect2()
	for i in range(EditorArt.EDITORS.size()):
		var editor_key: String = EditorArt.EDITORS[i]
		t.eq(EditorArt.vehicle_type_for(editor_key), expected_vehicle_types[i],
			"%s editor vehicle follows seniority size order" % editor_key)
		t.eq(EditorArt.vehicle_capacity_for(editor_key), expected_capacities[i],
			"%s editor vehicle capacity comes from vehicle_types.json" % editor_key)
		t.check(EditorArt.vehicle_texture_for(editor_key) != null, "%s editor vehicle sprite loads" % editor_key)
		var row: Dictionary = home_view._instructions_specialist_layout(specialist_content, i)
		var genre_row: Dictionary = home_view._instructions_row_layout(specialist_content, EditorArt.EDITORS.size(), i, true)
		var image_rect: Rect2 = row["image"]
		var genre_image_rect: Rect2 = genre_row["image"]
		var car_box: Rect2 = row["car_box"]
		var genre_small_rect: Rect2 = genre_row["small"]
		var text_rect: Rect2 = row["text"]
		var genre_text_rect: Rect2 = genre_row["text"]
		t.eq(image_rect, genre_image_rect, "%s editor image uses genre row image placement" % editor_key)
		t.check(is_equal_approx(car_box.position.x, genre_small_rect.position.x),
			"%s editor vehicle column starts at genre sprite x" % editor_key)
		t.check(is_equal_approx(car_box.position.x - image_rect.end.x, genre_small_rect.position.x - genre_image_rect.end.x),
			"%s editor image-to-vehicle spacing matches genres" % editor_key)
		t.check(is_equal_approx(text_rect.position.x - car_box.end.x, genre_text_rect.position.x - genre_small_rect.end.x),
			"%s vehicle-to-title spacing matches genres" % editor_key)
		if i == 0:
			shared_car_box = car_box
		else:
			t.check(is_equal_approx(car_box.size.x, shared_car_box.size.x) and is_equal_approx(car_box.size.y, shared_car_box.size.y),
				"%s editor vehicle shares the same column bounding box" % editor_key)
		var car_rect: Rect2 = row["car"]
		var capacity_rect: Rect2 = row["capacity"]
		t.check(is_equal_approx(car_rect.size.y / car_box.size.y, expected_length_ratios[i]),
			"%s editor vehicle retains relative size ratio" % editor_key)
		t.check(car_rect.position.x >= car_box.position.x - 0.01 and car_rect.end.x <= car_box.end.x + 0.01
			and car_rect.position.y >= car_box.position.y - 0.01 and car_rect.end.y <= car_box.end.y + 0.01,
			"%s editor vehicle fits inside the shared bounding box" % editor_key)
		t.check(is_equal_approx(car_box.size.y, image_rect.size.y / 3.0),
			"%s biggest editor vehicle fills 1/3 editor height" % editor_key)
		t.check(capacity_rect.position.y >= car_box.end.y, "%s capacity sits on the second line" % editor_key)
		t.eq(str(row["capacity_text"]), str(expected_capacities[i]), "%s capacity shown as number" % editor_key)
	# Translated instruction strings are present.
	I18n.apply_language("de")
	t.eq(I18n.t(UiText.INSTRUCTIONS_SPECIALISTS), "Fachkräfte", "German Specialists title")
	t.eq(I18n.t(UiText.EDITOR_CHIEF), "Chefredakteur", "German Editor-in-chief title")
	t.eq(I18n.t(UiText.GENRE_SCIENCE_FICTION), "Science-Fiction", "German genre title")
	t.eq(I18n.t(UiText.GENRE_THRILLER), "Thriller", "German Thriller title")
	t.eq(I18n.t(UiText.FRANK_BOSS_LINE),
		"Frank, der Boss: etwas seltsam, aber man sieht es ihm nicht an.", "German Frank boss line")
	t.check(not I18n.has_key("instructions.policies"), "final page has no Policies title key")
	t.eq(HomeView.INSTRUCTIONS_POLICY_KEYS.size(), 4, "final page has four policy paragraphs")
	t.eq(HomeView.INSTRUCTIONS_POLICY_KEYS[2], UiText.POLICY_VAULT_BAD_DAYS, "vault bad days is penultimate policy paragraph")
	t.eq(HomeView.INSTRUCTIONS_POLICY_KEYS[-1], UiText.POLICY_PUBLISH_ALL, "publish everything remains last policy paragraph")
	t.eq(I18n.t(UiText.POLICY_VAULT_BAD_DAYS), "Bei Logophilia überspringen wir schlechte Tage.", "German vault bad days quote")
	I18n.apply_language("en")
	t.eq(I18n.t(UiText.POLICY_VAULT_BAD_DAYS), "At Logophilia, we vault bad days.", "English vault bad days quote")
	await _free_screen(app)
	_cleanup_save_file(save_path)


func _png_data_uri(width: int, height: int, color: Color) -> String:
	var img: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return "data:image/png;base64," + Marshalls.raw_to_base64(img.save_png_to_buffer())


func _test_announcement_modal() -> void:
	var big_image_uri: String = _png_data_uri(1000, 200, Color(0.8, 0.2, 0.2, 1.0))
	var small_image_uri: String = _png_data_uri(200, 100, Color(0.2, 0.4, 0.8, 1.0))
	var long_text: String = "Long announcement body text that wraps across multiple lines. ".repeat(24)
	var modal = AnnouncementModal.new()
	root.add_child(modal)
	modal.size = Vector2(720.0, 1280.0)
	await process_frame
	t.eq(modal.row_count(), 0, "announcement modal starts empty")
	modal.set_announcement([
		{"kind": "text", "text": "Welcome to Operator"},
		{"kind": "image", "image": big_image_uri},
		{"kind": "text", "text": "Second row https://example.com/announcement."},
		{"kind": "image", "image": small_image_uri},
		{"kind": "text", "text": long_text},
	])
	await process_frame
	t.eq(modal.row_count(), 5, "announcement keeps every text/image row")
	t.eq(modal.row_kind(0), "text", "announcement row 0 text")
	t.eq(modal.row_kind(1), "image", "announcement row 1 image")
	t.eq(modal.row_kind(2), "text", "announcement row 2 text")
	t.eq(modal.row_kind(3), "image", "announcement row 3 image")
	t.eq(modal.row_kind(4), "text", "announcement row 4 text")
	t.check(modal.row_text(0).contains("Welcome to Operator"), "announcement text row rendered")
	var sr: Rect2 = modal.scroll_rect()
	var content_w: float = sr.size.x
	var big_rect: Rect2 = modal.item_rect(1)
	t.check(is_equal_approx(big_rect.size.x, content_w), "oversized image scaled down to fit content width")
	t.check(absf(big_rect.size.x / big_rect.size.y - 5.0) < 0.01, "scaled image keeps aspect ratio")
	t.check(absf(big_rect.position.x) < 0.01, "scaled-to-width image fills content width")
	var small_rect: Rect2 = modal.item_rect(3)
	t.check(small_rect.size.is_equal_approx(Vector2(200.0, 100.0)), "small image keeps native size")
	t.check(absf(small_rect.position.x - (content_w - 200.0) * 0.5) < 0.01, "small image centered horizontally")
	for i in range(1, modal.row_count()):
		t.check(modal.item_rect(i).position.y > modal.item_rect(i - 1).end.y, "announcement rows kept in vertical order %d" % i)
	var link_rects: Array = modal.link_rects()
	t.check(not link_rects.is_empty(), "announcement text links detected")
	if not link_rects.is_empty():
		var link_entry: Dictionary = link_rects[0]
		t.eq(str(link_entry["url"]), "https://example.com/announcement", "announcement link trims trailing punctuation")
		var link_center: Vector2 = (link_entry["rect"] as Rect2).get_center()
		t.eq(modal.link_at(link_center), "https://example.com/announcement", "announcement link hit area")
		var opened_links: Array = []
		modal.link_open_handler = func(url: String) -> void: opened_links.append(url)
		modal._handle_pointer(link_center)
		t.eq(opened_links, ["https://example.com/announcement"], "tapping announcement link opens it")
		t.check(modal.visible, "opening a link keeps announcement modal open")
	t.check(modal.max_scroll() > 0.0, "long announcement is scrollable")
	modal.set_scroll_offset(99999.0)
	t.check(is_equal_approx(modal.scroll_offset, modal.max_scroll()), "announcement scroll clamps to bottom")
	modal.set_scroll_offset(0.0)
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = Vector2(sr.get_center().x, sr.position.y + sr.size.y * 0.75)
	modal._input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = press.position + Vector2(0.0, -140.0)
	modal._input(drag)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = drag.position
	modal._input(release)
	t.check(modal.scroll_offset > 50.0, "dragging scrolls announcement content")
	modal.set_scroll_offset(0.0)
	modal._begin_press(press.position, 1.0)
	modal._update_drag(press.position + Vector2(0.0, -120.0), 1.02)
	modal._update_drag(press.position + Vector2(0.0, -240.0), 1.04)
	modal._end_press(press.position + Vector2(0.0, -240.0), 1.06)
	var announcement_fling_start: float = modal.scroll_offset
	t.check(modal._scroll_kinetics.active, "announcement drag release starts inertia")
	modal._process(0.05)
	t.check(modal.scroll_offset > announcement_fling_start, "announcement inertia continues after release")
	modal.set_scroll_offset(0.0)
	var close_rect: Rect2 = modal.close_button_rect()
	t.check(close_rect.position.y > sr.end.y, "Close button sits below scrollable content")
	t.check(modal.size.y - close_rect.end.y >= 16.0, "Close button has bottom spacing inside panel")
	t.eq(modal.button_at(close_rect.get_center()), "announcement_close", "announcement Close hit area")
	var closed_count: Array = [0]
	modal.closed.connect(func() -> void: closed_count[0] += 1)
	modal._handle_pointer(close_rect.get_center())
	t.eq(closed_count[0], 1, "Close button emits closed")
	t.check(not modal.visible, "Close hides announcement modal")
	modal.queue_free()
	await process_frame

	# Startup shows the plain page with centered spinner before home appears.
	var save_path_spin: String = "user://operator_ui_startup_spin_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path_spin)
	var spin_client := FakeAnnouncementClient.new()
	var spin_scene: Control = load(APP_SCENE_PATH).instantiate()
	spin_scene.save_path = save_path_spin
	spin_scene.music_cache_dir = save_path_spin + ".music"
	spin_scene.music_sync_state_path = save_path_spin + ".music_sync.json"
	spin_scene.music_key_path = save_path_spin + ".music_api.json"
	spin_scene.music_sync_client_override = spin_client
	spin_scene.music_network_gate_override = func() -> bool: return true
	root.add_child(spin_scene)
	await process_frame
	t.check(spin_scene.startup_spinner != null and spin_scene.startup_spinner.visible,
		"startup spinner is the first visible page")
	t.check(spin_scene.current_view == null and spin_scene.announcement_modal == null,
		"home waits while startup announcement check runs")
	var spin_phase_before: float = float(spin_scene.startup_spinner._phase)
	spin_scene.startup_spinner._process(0.1)
	t.check(not is_equal_approx(float(spin_scene.startup_spinner._phase), spin_phase_before),
		"startup spinner animates")
	var home_waited: int = 0
	while spin_scene.current_view == null and home_waited < 120:
		await process_frame
		home_waited += 1
	t.check(spin_scene.current_view != null and spin_scene.current_view.has_method("_home_play_rect"),
		"home shows after empty announcement check")
	t.check(spin_scene.startup_spinner == null, "startup spinner removed before home")
	await _free_screen(spin_scene, true)
	_cleanup_save_file(save_path_spin)

	# App-level flow: announcement arrives after greeting and opens modal over
	# the startup spinner; home waits until Close.
	var save_path: String = "user://operator_ui_announcement_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var fake_client := FakeAnnouncementClient.new()
	fake_client.announcement_result = {
		"ok": true,
		"entries": [
			{"kind": "text", "text": "Welcome"},
			{"kind": "image", "image": small_image_uri},
		],
	}
	var app = await _spawn_app(save_path, "", false, fake_client)
	var appeared: bool = app.announcement_modal != null and app.announcement_modal.visible
	t.check(appeared, "announcement opens modal after greeting")
	t.eq(fake_client.greeting_calls, 1, "app greeting ran before announcement")
	t.eq(fake_client.announcement_calls, 1, "app checked announcement endpoint")
	t.check(app.get_child(app.get_child_count() - 1) == app.announcement_modal, "announcement modal stays topmost")
	t.check(app.current_view == null, "home hidden while announcement modal shown")
	t.check(app.startup_spinner == null, "startup spinner removed before announcement modal shows")
	app._show_demo("levels")
	await process_frame
	t.check(app.current_view == null, "idle demo deferred while announcement modal open")
	var app_modal = app.announcement_modal
	var app_close_center: Vector2 = app_modal.close_button_rect().get_center()
	t.eq(app_modal.button_at(app_close_center), "announcement_close", "app announcement Close hit")
	app_modal._handle_pointer(app_close_center)
	await process_frame
	t.check(app.announcement_modal == null, "Close dismisses app announcement modal")
	t.check(app.startup_spinner == null, "startup spinner stays removed after Close")
	t.check(app.current_view != null and app.current_view.has_method("_home_play_rect"),
		"home shows after announcement Close")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)

	# Empty announcement list opens no modal and proceeds to home.
	var save_path2: String = "user://operator_ui_announcement_empty_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path2)
	var fake_empty := FakeAnnouncementClient.new()
	var app_empty = await _spawn_app(save_path2, "", true, fake_empty)
	t.check(app_empty.announcement_modal == null, "empty announcement opens no modal")
	t.eq(fake_empty.announcement_calls, 1, "empty announcement endpoint still checked")
	t.check(app_empty.startup_spinner == null, "startup spinner removed for empty announcement")
	t.check(app_empty.current_view != null and app_empty.current_view.has_method("_home_play_rect"),
		"home shows when no announcement exists")
	await _free_screen(app_empty, true)
	_cleanup_save_file(save_path2)


func _test_rejected_feedback() -> void:
	# Blocked tap (instant path and animated tween path) is a pure no-op.
	var screen = await _spawn_screen()
	var level = screen.level
	var key_before: String = Core.canonical_key(level, screen.state)
	await screen.request_dispatch("v3")
	t.eq(Core.canonical_key(level, screen.state), key_before, "blocked tap leaves state unchanged")
	t.eq(screen.state.action_count, 0, "blocked tap does not increment action count")
	t.check(not screen.run_timer.is_started(), "blocked tap does not start timer")
	t.eq(screen.mode, UI.READY, "blocked tap returns to READY")
	t.eq(screen.last_feedback_kind, "blocked", "blocked tap uses blocked feedback path")
	_assert_visual_sync(screen, "after blocked")
	await _free_screen(screen)

	screen = await _spawn_screen(Callable(), false)
	level = screen.level
	key_before = Core.canonical_key(level, screen.state)
	await screen.request_dispatch("v3")
	t.eq(Core.canonical_key(level, screen.state), key_before, "animated blocked bump leaves state unchanged")
	t.eq(screen.last_feedback_kind, "blocked", "animated blocked bump kind")
	t.eq(screen.mode, UI.READY, "animated blocked bump stays READY")
	t.check(screen._feedback_busy, "animated blocked bump starts non-blocking feedback")
	await _wait_ui_idle(screen, 1200)
	t.check(not screen._feedback_busy, "animated blocked bump releases feedback flag")
	t.check(not screen.run_timer.is_started(), "animated blocked bump does not start timer")
	await _free_screen(screen)

	# Tap during blocked-bump feedback applies immediately (no serialized wait).
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 2.0
	level = screen.level
	screen.request_dispatch("v3")
	t.check(screen._feedback_busy, "blocked feedback animation is active")
	screen.request_dispatch("v0")
	t.eq(screen.state.action_count, 1, "tap during feedback applies immediately without waiting")
	var fb_frames: int = await _wait_ui_idle(screen, 1200)
	t.check(fb_frames < 1200, "feedback + concurrent dispatch completes")
	t.eq(screen.state.action_count, 1, "concurrent dispatch remains applied after feedback")
	var expected_after_fb: Dictionary = Solver.new_cache()
	var fb_expected = Core.apply_action(level, Core.initial_state(level), "v0", {"solver_cache": expected_after_fb})
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, fb_expected.state_after), "during-feedback dispatch state matches core")
	await _free_screen(screen)

	# Bump timing: the blocker stays still while the tapped bus approaches and
	# only starts shaking at contact when the bumping bus begins backing off.
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 0.5
	level = screen.level
	var bump_vv: Control = screen._vehicle_views["v3"]
	var blocker_vv: Control = screen._vehicle_views["v0"]
	var bump_base: Vector2 = bump_vv.position
	var blocker_base: Vector2 = blocker_vv.position
	screen.request_dispatch("v3")
	await process_frame
	await create_timer(0.06).timeout
	t.check(bump_vv.position.distance_to(bump_base) > 0.1, "bumping bus is moving forward before contact")
	t.check(blocker_vv.position.distance_to(blocker_base) < 0.01, "blocker does not shake before being bumped")
	var bump_frames: int = await _wait_ui_idle(screen, 1200)
	t.check(bump_frames < 1200, "slow blocked bump completes")
	t.check(bump_vv.position.distance_to(bump_base) < 0.01, "bumping bus returns to original spot")
	t.check(blocker_vv.position.distance_to(blocker_base) < 0.01, "blocker returns to original spot after shake")
	await _free_screen(screen)

	# Unknown/not-in-garage taps are ignored no-ops.
	screen = await _spawn_screen()
	level = screen.level
	key_before = Core.canonical_key(level, screen.state)
	await screen.request_dispatch("does-not-exist")
	t.eq(Core.canonical_key(level, screen.state), key_before, "unknown vehicle no-op")
	t.check(not screen.run_timer.is_started(), "unknown vehicle does not start timer")
	await screen.request_dispatch("v0")
	var after_v0 = screen.state
	await screen.request_dispatch("v0")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, after_v0), "tapping parked vehicle no-op")
	await _free_screen(screen)

	# Full parking queues a tapped unblocked bus in the FIFO approach lane
	# without parking_full feedback; the bus leaves the garage immediately and
	# does not occupy a bay until one frees.
	screen = await _spawn_screen(Callable(), false, "", "res://tests/fixtures/ui-approach-level.json")
	level = screen.level
	screen.animation_speed_scale = 4.0
	for di in range(4):
		screen.request_dispatch("v%d" % di)
	t.eq(screen.state.parked.size(), 4, "four dispatches fill logical parking")
	t.eq(screen.state.approach.size(), 0, "no approach queue while parking has room")
	screen.request_dispatch("v4")
	t.eq(screen.last_feedback_kind, "", "full-parking tap accepted without rejection feedback")
	t.eq(screen.state.garage_mask, 0, "queued bus leaves garage immediately")
	t.arr_eq(screen.state.approach, [4], "queued bus enters FIFO approach lane")
	t.eq(screen.state.parked.size(), 4, "approach bus does not occupy parking yet")
	t.check(screen.run_timer.is_started(), "queued dispatch starts run timer")
	t.eq(screen.board_view.parking_warning, 0.0, "no parking-full warning on queued dispatch")
	t.check(screen._approach_wait_queue.has("v4"), "visual approach queue tracks queued bus")
	t.eq(str((screen._visual_vehicle_state.get("v4", {}) as Dictionary).get("location", "transit")), "transit", "queued bus starts in visual transit")
	var approach_frames: int = 0
	while approach_frames < 1600 and screen.mode != UI.WON:
		await process_frame
		approach_frames += 1
	t.eq(screen.mode, UI.WON, "approach queue drains FIFO to a manual win")
	t.eq(screen.state.action_count, 5, "all five dispatches recorded")
	t.eq(screen.state.approach.size(), 0, "approach FIFO empty at win")
	t.eq(screen._approach_wait_queue.size(), 0, "visual approach queue empty at win")
	t.check(screen.state.is_won(), "approach lane final state won")
	_assert_visual_sync(screen, "after approach lane win")
	await _free_screen(screen)


func _test_legal_dispatch_timer_and_visuals() -> void:
	var now: Array = [1000]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock)
	var level = screen.level
	var expected = Core.initial_state(level)
	var expected_cache: Dictionary = Solver.new_cache()

	t.check(not screen._vehicle_views["v0"].shadow_enabled, "garage vehicle has no drop shadow")
	var expected_v0 = _expected_after(level, expected, "v0", expected_cache)
	await screen.request_dispatch("v0")
	t.check(screen._vehicle_views["v0"].shadow_enabled, "dispatched/parked vehicle gets drop shadow")
	expected = expected_v0["state"]
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, expected), "v0 state matches core replay")
	t.eq(screen.mode, UI.READY, "v0 ongoing returns READY")
	t.check(screen.run_timer.is_started(), "first legal dispatch starts timer")
	t.check(screen.run_timer.is_running(), "timer running during play")
	now[0] += 250
	t.eq(screen.run_timer.elapsed_ms(), 250, "timer advances with clock")
	t.check(Core.is_unblocked(level, screen.state, "v3"), "core still tracks v3 unblocked after v0 (not shown as marker)")
	t.check(not screen._vehicle_views["v3"].hint_active, "unblocked bus has no persistent highlight marker")
	_assert_visual_sync(screen, "after v0")

	now[0] += 100
	var expected_v1 = _expected_after(level, expected, "v1", expected_cache)
	await screen.request_dispatch("v1")
	expected = expected_v1["state"]
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, expected), "v1 state matches core replay")
	t.eq(screen.run_timer.elapsed_ms(), 350, "timer keeps elapsed across dispatches")
	_assert_visual_sync(screen, "after v1")

	var key_before: String = Core.canonical_key(level, screen.state)
	await screen.request_dispatch("v5")
	t.eq(Core.canonical_key(level, screen.state), key_before, "blocked v5 rejected after v0/v1")
	t.eq(screen.run_timer.elapsed_ms(), 350, "rejected tap does not alter timer")
	t.eq(screen.last_feedback_kind, "blocked", "v5 blocked feedback")
	_assert_visual_sync(screen, "after rejected v5")
	await _free_screen(screen)


func _test_input_locks() -> void:
	# Real async animation path: taps during RESOLVING are queued and dispatched
	# one by one after the current cascade finishes (never ignored/lost).
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock, false)
	var level = screen.level
	screen.request_dispatch("v0")
	t.eq(screen.mode, UI.RESOLVING, "legal dispatch enters RESOLVING")
	screen.request_dispatch("v1")
	t.eq(screen.mode, UI.RESOLVING, "animation remains RESOLVING while next tap queues")
	var frames: int = await _wait_ui_idle(screen)
	t.check(frames < 400, "resolving animation + queued dispatch completes")
	t.eq(screen.mode, UI.READY, "UI returns READY after queued dispatches resolve")
	t.eq(screen.state.action_count, 2, "tap during resolving queues and dispatches v1 one by one")
	var expected_cache: Dictionary = Solver.new_cache()
	var step0 = Core.apply_action(level, Core.initial_state(level), "v0", {"solver_cache": expected_cache})
	var expected_res = Core.apply_action(level, step0.state_after, "v1", {"solver_cache": expected_cache})
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, expected_res.state_after), "queued second tap applies after first cascade")
	_assert_visual_sync(screen, "after queued tap during resolving")
	# Duplicate queued tap for the same bus is ignored.
	screen._restart_level()
	await process_frame
	screen.request_dispatch("v0")
	screen.request_dispatch("v1")
	screen.request_dispatch("v1")
	await _wait_ui_idle(screen)
	t.eq(screen.state.action_count, 2, "duplicate queued tap is ignored")
	# Back ignored during RESOLVING.
	screen._restart_level()
	await process_frame
	var legal_now: Array[String] = Core.legal_actions(level, screen.state)
	screen.request_dispatch(legal_now[0])
	t.eq(screen.mode, UI.RESOLVING, "dispatch enters RESOLVING")
	screen._on_back_pressed()
	t.eq(screen.mode, UI.CONFIRM_FORFEIT, "Back button active during RESOLVING opens confirm")
	t.check(not screen._animations_paused, "confirm does not freeze cascade animations")
	t.check(screen.run_timer.is_running(), "timer continues during cascade with confirm open")
	screen._cancel_confirm()
	t.eq(screen.mode, UI.RESOLVING, "cancel returns to RESOLVING cascade")
	t.check(not screen._animations_paused, "animations stay live after cancel")
	await _wait_ui_idle(screen)
	screen.mode = UI.AUTO_FINISHING
	screen.overlay_view.set_mode(UI.AUTO_FINISHING)
	var key_lock: String = Core.canonical_key(level, screen.state)
	screen.request_dispatch("v2")
	await process_frame
	t.eq(Core.canonical_key(level, screen.state), key_lock, "dispatch ignored while AUTO_FINISHING")
	screen._on_back_pressed()
	t.eq(screen.mode, UI.CONFIRM_FORFEIT, "Back button active during AUTO_FINISHING opens confirm")
	screen._cancel_confirm()
	t.eq(screen.mode, UI.AUTO_FINISHING, "cancel returns AUTO_FINISHING")
	await _free_screen(screen)

	# Non-blocking taps during an active cascade: second legal tap applies
	# logically immediately and starts its garage exit concurrently.
	screen = await _spawn_screen(clock, false)
	screen.animation_speed_scale = 1.0
	level = screen.level
	var second_vv: Control = screen._vehicle_views["v1"]
	var second_base: Vector2 = second_vv.position
	screen.request_dispatch("v0")
	await process_frame
	screen.request_dispatch("v1")
	t.eq(screen.state.action_count, 2, "tap during ongoing cascade applies immediately without queue wait")
	t.eq(str((screen._visual_vehicle_state.get("v1", {}) as Dictionary).get("location", "")), "transit", "second dispatched bus enters transit toward its platform")
	await create_timer(0.05).timeout
	t.eq(screen.mode, UI.RESOLVING, "previous cascade still animating while second bus exits garage")
	t.check(second_vv.position.distance_to(second_base) > 0.1, "second bus visibly moves out of garage concurrently")
	var immediate_frames: int = await _wait_ui_idle(screen, 1200)
	t.check(immediate_frames < 1200, "concurrent dispatch animation completes")
	t.eq(screen.mode, UI.READY, "concurrent dispatches return READY")
	var exp_cache2: Dictionary = Solver.new_cache()
	var e0 = Core.apply_action(level, Core.initial_state(level), "v0", {"solver_cache": exp_cache2})
	var e1 = Core.apply_action(level, e0.state_after, "v1", {"solver_cache": exp_cache2})
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, e1.state_after), "concurrent dispatch actions match core sequence")
	_assert_visual_sync(screen, "after concurrent dispatch")
	await _free_screen(screen)


func _test_auto_finish_and_restart() -> void:
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock)
	var level = screen.level
	var path: Array[String] = ["v0", "v1", "v2", "v4", "v5"]
	for vid in path:
		now[0] += 100
		await screen.request_dispatch(vid)
	t.eq(screen.mode, UI.WON, "auto-finish resolves UI to WON")
	t.eq(screen.run_outcome, GameState.OUTCOME_WIN, "auto-finish run outcome WIN")
	t.check(screen.state.is_won(), "auto-finish final core state is won")
	t.check(screen.state.garage_mask == 0 and screen.state.parked.is_empty(), "auto-finish board empty")
	t.check(not screen.run_timer.is_running(), "timer stopped at auto-finish")
	# Timer starts on the first legal dispatch at t=100; the fifth dispatch triggers auto-finish at t=500.
	t.eq(screen.final_elapsed_ms, 400, "auto-finish elapsed time is trigger-time value")
	now[0] += 9999
	t.eq(screen.final_elapsed_ms, 400, "auto-finish animation time excluded from result time")
	t.eq(screen.run_timer.elapsed_ms(), 400, "stopped timer ignores animation time")
	t.eq(screen.overlay_view.mode, UI.WON, "win panel overlay shown")
	t.check(screen.placeholder_score > 0, "placeholder score shown on win panel")
	_assert_visual_sync(screen, "auto finish won")
	var win_panel: Rect2 = screen.overlay_view._win_panel_rect()
	var layout: Dictionary = screen.overlay_view._panel_button_layout(win_panel)
	t.eq(screen.overlay_view.button_at(layout["left_center"]), "", "win panel has no duplicate Restart button")
	t.eq(screen.overlay_view.button_at(layout["right_center"]), "", "win panel has no on-screen Back button")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_vault_center()), "vault", "win top-bar Vault active")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_restart_center()), "restart", "win top-bar Restart active")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_settings_center()), "settings", "win top-bar Settings active")
	screen._handle_pointer(screen.overlay_view._hud_restart_center())
	await process_frame
	var initial = Core.initial_state(level)
	t.eq(screen.mode, UI.READY, "win Restart returns READY")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, initial), "win Restart rebuilds initial state")
	t.check(not screen.run_timer.is_started(), "Restart resets timer")
	t.eq(screen.final_elapsed_ms, 0, "Restart clears elapsed placeholder")
	t.eq(screen.placeholder_score, 0, "Restart clears score placeholder")
	_assert_visual_sync(screen, "after restart from win")
	await _free_screen(screen)

	# Animated (non-instant) auto-finish path executes overlapped tweens + events.
	screen = await _spawn_screen(clock, false)
	screen.animation_speed_scale = 150.0
	for vid2 in path:
		screen.request_dispatch(vid2)
		await _wait_ui_idle(screen)
	t.eq(screen.mode, UI.WON, "animated auto-finish reaches WON")
	t.check(screen.state.is_won(), "animated auto-finish board empty")
	t.check(not screen.run_timer.is_running(), "animated auto-finish timer stopped")
	_assert_visual_sync(screen, "animated auto finish")
	await _free_screen(screen)


func _test_early_doom_fail_overlay() -> void:
	var now: Array = [500]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock)
	var level = screen.level
	await screen.request_dispatch("v0")
	now[0] += 200
	await screen.request_dispatch("v3")
	t.eq(screen.mode, UI.READY, "doomed branch with free parking is not ended early")
	t.eq(screen.state.outcome, GameState.OUTCOME_ONGOING, "core state stays ongoing while parking is free")
	await screen.request_dispatch("v1")
	t.eq(screen.mode, UI.READY, "doomed branch still playable with one free bay")
	await screen.request_dispatch("v2")
	t.eq(screen.mode, UI.DOOMED_LOSS, "full parking at idle triggers early doom fail mode")
	t.eq(screen.run_outcome, GameState.OUTCOME_DOOMED_LOSS, "early doom run outcome")
	t.check(not screen.run_timer.is_running(), "timer stopped at early doom")
	t.eq(screen.final_elapsed_ms, 200, "elapsed stops at logical early-doom outcome")
	t.eq(screen.placeholder_score, 0, "failed run score zero")
	t.eq(screen.overlay_view.mode, UI.DOOMED_LOSS, "doom fail overlay visible")
	t.check(screen.state.action_count == 4, "doomed board frozen with all four actions")
	_assert_visual_sync(screen, "early doom board")
	# Fail panel is anchored in the upper queue region and leaves lower board free.
	var fail_panel: Rect2 = screen.overlay_view._fail_panel_rect()
	var metrics: Dictionary = screen.board_view.layout_metrics()
	var waiting_rect: Rect2 = metrics["waiting_rect"]
	t.check(fail_panel.end.y <= waiting_rect.position.y + 1.0, "fail panel stays over upper/queue region")
	t.check(fail_panel.size.y < screen.size.y * 0.30, "fail overlay is compact not full-screen")
	# Board taps are ignored while frozen.
	var key_before: String = Core.canonical_key(level, screen.state)
	screen.request_dispatch("v1")
	await process_frame
	t.eq(Core.canonical_key(level, screen.state), key_before, "frozen loss board ignores dispatch")
	var layout: Dictionary = screen.overlay_view._panel_button_layout(fail_panel)
	t.eq(screen.overlay_view.button_at(layout["left_center"]), "", "fail panel has no left-side button")
	t.eq(screen.overlay_view.button_at(layout["right_center"]), "", "fail panel has no on-screen Back button")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._fail_restart_center()), "restart", "fail modal Restart active")
	t.check(screen.overlay_view._fail_restart_radius() > float(screen.overlay_view._metrics()["hud_radius"]), "fail modal Restart icon larger than top-bar icon")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_restart_center()), "restart", "fail top-bar Restart active")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_vault_center()), "vault", "fail top-bar Vault active")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_settings_center()), "settings", "fail top-bar Settings active")
	# Restart from fail top bar resets to initial state and timer.
	screen._handle_pointer(screen.overlay_view._hud_restart_center())
	await process_frame
	t.eq(screen.mode, UI.READY, "fail Restart returns READY")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, Core.initial_state(level)), "fail Restart resets core state")
	t.check(not screen.run_timer.is_started(), "fail Restart resets timer")
	_assert_visual_sync(screen, "after restart from fail")
	# Android Back from a resolved fail state exits directly (no active timer).
	await screen.request_dispatch("v0")
	now[0] += 200
	await screen.request_dispatch("v3")
	await screen.request_dispatch("v1")
	await screen.request_dispatch("v2")
	t.eq(screen.mode, UI.DOOMED_LOSS, "replayed doomed branch reaches fail at full parking")
	screen._notification(screen.NOTIFICATION_WM_GO_BACK_REQUEST)
	t.eq(screen.mode, UI.MENU, "Android Back from resolved fail exits directly")
	await _free_screen(screen)

	# Full parking only ends the run after the cascade settles to idle.
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 4.0
	for vid in ["v0", "v3", "v1", "v2"]:
		screen.request_dispatch(vid)
	var saw_full_busy: bool = false
	var full_frames: int = 0
	while full_frames < 2000 and screen.mode != UI.DOOMED_LOSS:
		if Core.is_parking_full(screen.level, screen.state) and not screen._is_steady_idle():
			saw_full_busy = true
			t.check(screen.mode != UI.DOOMED_LOSS, "no early doom while cascade is active")
		await process_frame
		full_frames += 1
	t.check(saw_full_busy, "full parking observed during active cascade")
	t.eq(screen.mode, UI.DOOMED_LOSS, "full parking triggers doom once idle")
	await _free_screen(screen)

	# Stored-solution level: full parking latches doom immediately so remaining
	# garage buses cannot be drained into the approach lane meanwhile. Pick a
	# shipped level dynamically so re-indexing content does not break the test.
	var catalog_for_doom = load("res://src/app/level_catalog.gd").new()
	var stored_path: String = ""
	var stored_actions: Array = []
	var stored_garage_mask: int = 0
	for ci_doom in range(catalog_for_doom.count()):
		var doom_entry: Dictionary = catalog_for_doom.level_entry_at(ci_doom)
		var parsed_doom: Dictionary = LevelDef.from_file(str(doom_entry.get("path", "")), {})
		if not bool(parsed_doom.get("ok", false)):
			continue
		var doom_level = parsed_doom["level"]
		if bool(doom_level.solver_metadata.get("allWinnable", false)):
			continue
		var doom_actions: Array = _find_full_parking_doom_actions(doom_level)
		if doom_actions.is_empty():
			continue
		var doom_state = Core.initial_state(doom_level)
		var valid_doom_actions: bool = true
		for raw_a in doom_actions:
			var res_a = Core.apply_action(doom_level, doom_state, str(raw_a), {
				"auto_finish": false,
				"early_doom": false,
			})
			if not res_a.ok:
				valid_doom_actions = false
				break
			doom_state = res_a.state_after
		if valid_doom_actions and doom_state.garage_mask != 0:
			stored_path = str(doom_entry.get("path", ""))
			stored_actions = doom_actions
			stored_garage_mask = doom_state.garage_mask
			break
	t.check(stored_path != "" and not stored_actions.is_empty(),
		"found a stored-solution level with a full-parking doom branch")
	if stored_path != "":
		screen = await _spawn_screen(Callable(), false, "", stored_path)
		screen.animation_speed_scale = 120.0
		for ai_doom in range(stored_actions.size()):
			screen.request_dispatch(str(stored_actions[ai_doom]))
			if ai_doom < stored_actions.size() - 1:
				var pre_frames: int = 0
				while pre_frames < 2000 and not screen._is_steady_idle():
					await process_frame
					pre_frames += 1
		t.check(Core.is_parking_full(screen.level, screen.state), "final dispatch fills terminal parking")
		t.check(screen.state.garage_mask == stored_garage_mask, "garage still has buses when parking fills")
		var remaining_vid: String = ""
		for vi_doom in range(screen.level.vehicles.size()):
			if (screen.state.garage_mask & (1 << vi_doom)) != 0:
				remaining_vid = screen.level.vehicles[vi_doom].id
				break
		if remaining_vid != "":
			screen.request_dispatch(remaining_vid)
		t.eq(screen.state.action_count, stored_actions.size(), "dispatch during full-parking doom is locked")
		t.eq(screen.state.garage_mask, stored_garage_mask, "remaining garage buses stay in garage")
		var doom_frames: int = 0
		while doom_frames < 4000 and screen.mode != UI.DOOMED_LOSS:
			await process_frame
			doom_frames += 1
		t.eq(screen.mode, UI.DOOMED_LOSS, "stored full-parking doom reaches fail once idle")
		t.eq(screen.state.garage_mask, stored_garage_mask, "fail board preserves remaining garage buses")
		await _free_screen(screen)

	# Transient full parking: rapid dispatches fill terminal parking in the
	# model before earlier buses finish boarding; the stored tracker marks
	# that dispatch prefix unwinnable and early-doom latches. A departure
	# then frees a bay during the cascade, so the latch must release and no
	# fail modal may appear while terminal parking is not full.
	screen = await _spawn_screen(Callable(), false, "", "res://tests/fixtures/ui-transient-parking-level.json")
	screen.animation_speed_scale = 4.0
	for transient_vid in ["v7", "v6", "v5", "v4", "v0"]:
		screen.request_dispatch(transient_vid)
	t.check(Core.is_parking_full(screen.level, screen.state),
		"rapid dispatch transiently fills terminal parking")
	var saw_free_after_full: bool = false
	var transient_frames: int = 0
	while transient_frames < 4000:
		if not Core.is_parking_full(screen.level, screen.state):
			saw_free_after_full = true
		if screen.mode == UI.DEADLOCK_LOSS or screen.mode == UI.DOOMED_LOSS:
			t.check(Core.is_parking_full(screen.level, screen.state),
				"fail modal never appears with free terminal parking")
			break
		if screen.mode == UI.READY and screen._is_steady_idle() and saw_free_after_full:
			break
		await process_frame
		transient_frames += 1
	t.check(saw_free_after_full, "cascade frees a bay after transient full parking")
	t.eq(screen.mode, UI.READY, "transient early-doom latch releases back to READY")
	t.eq(screen.state.outcome, GameState.OUTCOME_ONGOING, "free-parking state stays ongoing")
	t.eq(screen._pending_terminal_outcome, -1, "pending doom cleared when a bay frees")
	t.check(screen.run_timer.is_running(), "run timer resumes after transient early-doom latch releases")
	_assert_visual_sync(screen, "transient early-doom release")
	await _free_screen(screen)


func _test_deadlock_fail_overlay() -> void:
	# Dispatch all five buses quickly during the initial cascade: the last red
	# bus queues in the approach lane behind four unmatched blue parked buses,
	# leaving no legal move at idle -> immediate deadlock loss.
	var screen = await _spawn_screen(Callable(), false, "", "res://tests/fixtures/ui-deadlock-level.json")
	var level = screen.level
	screen.animation_speed_scale = 4.0
	for vid in ["v0", "v1", "v2", "v3", "v4"]:
		screen.request_dispatch(vid)
	var deadlock_frames: int = 0
	while deadlock_frames < 800 and screen.mode != UI.DEADLOCK_LOSS and screen.mode != UI.DOOMED_LOSS:
		await process_frame
		deadlock_frames += 1
	t.eq(screen.mode, UI.DEADLOCK_LOSS, "parking jam reaches immediate deadlock fail mode")
	t.eq(screen.run_outcome, GameState.OUTCOME_DEADLOCK_LOSS, "deadlock run outcome")
	t.eq(screen.overlay_view.mode, UI.DEADLOCK_LOSS, "deadlock overlay mode")
	t.check(not screen.run_timer.is_running(), "timer stopped at deadlock")
	_assert_visual_sync(screen, "deadlock board")
	var panel: Rect2 = screen.overlay_view._fail_panel_rect()
	t.check(panel.end.y <= (screen.board_view.layout_metrics()["waiting_rect"] as Rect2).position.y + 1.0, "deadlock fail panel upper-only")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._fail_restart_center()), "restart", "deadlock modal Restart active")
	screen._handle_pointer(screen.overlay_view._fail_restart_center())
	await process_frame
	t.eq(screen.mode, UI.READY, "deadlock modal Restart returns READY")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, Core.initial_state(level)), "deadlock modal Restart resets core state")
	_assert_visual_sync(screen, "after modal restart from deadlock")
	await _free_screen(screen)


func _test_back_confirm_and_lifecycle() -> void:
	var now: Array = [200]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock)
	var level = screen.level
	await screen.request_dispatch("v0")
	now[0] += 300
	t.eq(screen.run_timer.elapsed_ms(), 300, "timer before back confirm")
	screen._notification(screen.NOTIFICATION_WM_GO_BACK_REQUEST)
	t.eq(screen.mode, UI.CONFIRM_FORFEIT, "Android Back opens forfeit confirm")
	t.eq(screen.overlay_view.mode, UI.CONFIRM_FORFEIT, "confirm overlay mode")
	t.check(screen.run_timer.is_paused(), "back confirm pauses timer")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._panel_button_layout(screen.overlay_view._confirm_panel_rect())["left_center"]), "cancel", "confirm cancel hit")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._panel_button_layout(screen.overlay_view._confirm_panel_rect())["right_center"]), "forfeit", "confirm forfeit hit")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_vault_center()), "vault", "top-bar Vault active in leave confirm")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_restart_center()), "restart", "top-bar Restart active in leave confirm")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_settings_center()), "settings", "top-bar Settings active in leave confirm")
	now[0] += 1000
	t.eq(screen.run_timer.elapsed_ms(), 300, "timer paused while confirm open")
	screen._notification(screen.NOTIFICATION_WM_GO_BACK_REQUEST)
	t.eq(screen.mode, UI.READY, "Android Back cancels forfeit confirm to READY")
	t.check(screen.run_timer.is_running(), "cancel resumes timer")
	now[0] += 200
	t.eq(screen.run_timer.elapsed_ms(), 500, "timer continues after cancel")
	# New top-bar Levels button uses the same leave-level confirm.
	screen._handle_pointer(screen.overlay_view._hud_levels_center())
	t.eq(screen.mode, UI.CONFIRM_FORFEIT, "Levels button opens leave-level confirm")
	screen._cancel_confirm()
	t.eq(screen.mode, UI.READY, "cancel returns READY after Levels confirm")

	# Application background pause/resume.
	screen._notification(screen.NOTIFICATION_APPLICATION_PAUSED)
	t.check(screen.run_timer.is_paused(), "background pauses timer")
	now[0] += 400
	t.eq(screen.run_timer.elapsed_ms(), 500, "background pause freezes elapsed")
	screen._notification(screen.NOTIFICATION_APPLICATION_RESUMED)
	t.check(screen.run_timer.is_running(), "foreground resumes timer")
	now[0] += 100
	t.eq(screen.run_timer.elapsed_ms(), 600, "timer continues after foreground resume")

	# Confirm forfeit discards run, stops timer, goes to menu placeholder, no score.
	screen._on_back_pressed()
	screen._confirm_forfeit()
	t.eq(screen.mode, UI.MENU, "forfeit enters menu placeholder")
	t.eq(screen.overlay_view.mode, UI.MENU, "menu overlay shown")
	t.check(not screen.run_timer.is_running(), "forfeit stops timer")
	t.eq(screen.placeholder_score, 0, "forfeit yields no score")
	now[0] += 500
	t.eq(screen.run_timer.elapsed_ms(), 600, "forfeit frozen elapsed")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._menu_play_center()), "play", "menu play hit")
	screen._on_overlay_button("play")
	await process_frame
	t.eq(screen.mode, UI.READY, "play from menu returns READY")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, Core.initial_state(level)), "play restarts level")
	t.check(not screen.run_timer.is_started(), "play resets timer")
	t.eq(screen.run_timer.elapsed_ms(), 0, "play clears elapsed")
	_assert_visual_sync(screen, "after play from menu")
	await _free_screen(screen)


func _test_save_and_settings() -> void:
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	var save_path: String = "user://operator_ui_test_save_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var screen = await _spawn_screen(clock, true, save_path)
	var level = screen.level
	var settings_center: Vector2 = screen.overlay_view._hud_settings_center()
	t.eq(screen.overlay_view.button_at(settings_center), "settings", "READY HUD settings hit area")
	# Complete a level cleanly and verify local save status/best.
	for vid in ["v0", "v1", "v2", "v4", "v5"]:
		now[0] += 100
		await screen.request_dispatch(vid)
	t.eq(screen.mode, UI.WON, "save test reaches win")
	t.eq(screen.best_score, screen.placeholder_score, "win updates best score")
	t.eq(bool(screen.level_record.get("solved", false)), true, "win records solved status")
	t.eq(bool(screen.level_record.get("solvedClean", false)), true, "clean win records solvedClean")
	t.eq(int(screen.level_record.get("bestCleanScore", -1)), screen.placeholder_score, "clean win records clean best")
	t.check(FileAccess.file_exists(save_path), "win writes local save file")
	t.check(screen.save_store.has_level_record(level.content_hash()), "win stored under level contentHash")
	t.check(not screen.save_store.has_level_record(level.id), "win not stored under level id/file name")
	var win_score: int = screen.placeholder_score
	# Restart and win slower -> lower placeholder score does not overwrite best.
	screen._restart_level()
	await process_frame
	now[0] = 0
	for vid2 in ["v0", "v1", "v2", "v4", "v5"]:
		now[0] += 1000
		await screen.request_dispatch(vid2)
	t.eq(screen.mode, UI.WON, "slower save test reaches win")
	t.check(screen.placeholder_score < win_score, "slower run scores lower than prior best")
	t.eq(screen.best_score, win_score, "lower score does not overwrite saved best")
	t.eq(int(screen.level_record.get("bestCleanScore", -1)), win_score, "lower score keeps clean best")
	await _free_screen(screen, false)

	# New screen with same save path loads saved record and settings.
	var screen2 = await _spawn_screen(clock, true, save_path)
	t.eq(screen2.best_score, win_score, "reload restores saved best score")
	t.eq(bool(screen2.level_record.get("solved", false)), true, "reload restores solved status")
	t.eq(screen2.overlay_view.settings_sound_volume, 10, "default sound volume shown")
	t.eq(screen2.overlay_view.settings_music_volume, 30, "default music volume shown")
	t.eq(screen2.overlay_view.settings_font_scale_index, 2, "default font scale Normal shown")
	t.eq(screen2.overlay_view.settings_auto_play, true, "default auto play on idle setting shown")
	t.eq(screen2.overlay_view.settings_weather_effects, true, "default weather effects setting shown")
	t.eq(screen2.overlay_view.settings_auto_resolve, true, "default auto resolve setting shown")
	t.eq(screen2.overlay_view.settings_theme, "system", "default theme setting shown")

	# Open settings from READY after a dispatch: timer pauses and resumes on close.
	await screen2.request_dispatch("v0")
	now[0] += 50
	t.eq(screen2.run_timer.elapsed_ms(), 50, "timer running before settings")
	screen2._handle_pointer(screen2.overlay_view._hud_settings_center())
	t.eq(screen2.mode, UI.SETTINGS, "settings button opens settings mode")
	t.eq(screen2.overlay_view.mode, UI.SETTINGS, "settings overlay mode")
	t.check(screen2.run_timer.is_paused(), "settings pauses hidden timer")
	now[0] += 500
	t.eq(screen2.run_timer.elapsed_ms(), 50, "timer frozen while settings open")
	# Theme selector: System / Light / Dark buttons switch the live palette.
	for i in range(Palette.THEME_MODES.size()):
		var theme_id: String = Palette.THEME_MODES[i]
		t.eq(screen2.overlay_view.button_at(screen2.overlay_view._settings_theme_button_center(i)), "settings_theme_" + theme_id, "theme button %s hit" % theme_id)
	screen2._handle_pointer(screen2.overlay_view._settings_theme_button_center(1))
	t.eq(str(screen2.save_store.get_settings()["theme"]), "light", "light theme saved")
	t.eq(screen2.overlay_view.settings_theme, "light", "light theme selected")
	t.check(not Palette.is_dark(), "light palette applied")
	screen2._handle_pointer(screen2.overlay_view._settings_theme_button_center(2))
	t.eq(str(screen2.save_store.get_settings()["theme"]), "dark", "dark theme saved")
	t.eq(screen2.overlay_view.settings_theme, "dark", "dark theme selected")
	t.check(Palette.is_dark(), "dark palette applied")
	screen2._handle_pointer(screen2.overlay_view._settings_theme_button_center(3))
	t.eq(str(screen2.save_store.get_settings()["theme"]), "c64", "C=64 theme saved")
	t.eq(screen2.overlay_view.settings_theme, "c64", "C=64 theme selected")
	t.check(Palette.is_retro(), "C=64 palette applied")
	screen2._handle_pointer(screen2.overlay_view._settings_theme_button_center(4))
	t.eq(str(screen2.save_store.get_settings()["theme"]), "zx", "ZX Spectrum theme saved")
	t.eq(screen2.overlay_view.settings_theme, "zx", "ZX Spectrum theme selected")
	t.eq(Palette.BACKGROUND, Color("#FFFFFF"), "ZX Spectrum active")
	screen2._handle_pointer(screen2.overlay_view._settings_theme_button_center(2))
	t.eq(str(screen2.save_store.get_settings()["theme"]), "dark", "dark theme restored for persistence test")
	# Volume sliders: discrete 0..100% in 10% steps, tap + drag.
	var sound_mid: Vector2 = _settings_slider_point(screen2.overlay_view, "sound", 0.5)
	t.eq(screen2.overlay_view.button_at(sound_mid), "settings_sound", "sound slider hit area")
	screen2._handle_pointer(sound_mid)
	t.eq(screen2.overlay_view.settings_sound_volume, 50, "sound slider sets 50%")
	t.eq(int(screen2.save_store.get_settings()["soundVolume"]), 50, "sound volume saved")
	t.eq(screen2.audio_service.sound_volume, 50, "audio service sound volume updated")
	var music_three_tenths: Vector2 = _settings_slider_point(screen2.overlay_view, "music", 0.3)
	t.eq(screen2.overlay_view.button_at(music_three_tenths), "settings_music", "music slider hit area")
	screen2._handle_pointer(music_three_tenths)
	t.eq(screen2.overlay_view.settings_music_volume, 30, "music slider sets 30%")
	t.eq(int(screen2.save_store.get_settings()["musicVolume"]), 30, "music volume saved")
	t.eq(screen2.audio_service.music_volume, 30, "audio service music volume updated")
	# Accessibility font size slider: 5 discrete TeX-like levels.
	var font_large: Vector2 = _settings_slider_point(screen2.overlay_view, "font", 0.75)
	t.eq(screen2.overlay_view.button_at(font_large), "settings_font_size", "font size slider hit area")
	screen2._handle_pointer(font_large)
	t.eq(screen2.overlay_view.settings_font_scale_index, 3, "font slider selects Large (1.2x)")
	t.check(is_equal_approx(Fonts.FONT_SCALE, 1.2), "font scale knob updated to 1.2")
	t.check(is_equal_approx(float(screen2.save_store.get_settings()["fontScale"]), 1.2), "font scale saved")
	screen2._handle_pointer(_settings_slider_point(screen2.overlay_view, "font", 0.0))
	t.eq(screen2.overlay_view.settings_font_scale_index, 0, "font slider selects Tiny (0.694x)")
	t.check(is_equal_approx(Fonts.FONT_SCALE, 0.694), "font scale knob updated to 0.694")
	screen2._handle_pointer(font_large)
	var about_center: Vector2 = screen2.overlay_view._hud_about_center()
	t.eq(screen2.overlay_view.button_at(about_center), "about", "level top-bar About hit")
	screen2._handle_pointer(about_center)
	t.eq(screen2.mode, UI.ABOUT, "level top-bar About page opens")
	t.eq(AppIdentity.version(), str(ProjectSettings.get_setting("application/config/version", "")), "app version comes from project version setting")
	t.eq(screen2.overlay_view._about_version_text(), "Version " + AppIdentity.version(), "About shows version under game name")
	t.eq(I18n.t(UiText.ABOUT_DEDICATION), "For Marcus,\nand Pitambara.", "About shows dedication text")
	var godot_license_rect: Rect2 = screen2.overlay_view._about_godot_license_rect()
	var other_licenses_rect: Rect2 = screen2.overlay_view._about_other_licenses_rect()
	var about_close_rect: Rect2 = screen2.overlay_view._about_close_rect()
	t.check(not godot_license_rect.intersects(other_licenses_rect), "About Godot/Credits buttons do not overlap")
	t.check(not other_licenses_rect.intersects(about_close_rect), "About Credits/Close buttons do not overlap")
	t.check(not godot_license_rect.intersects(about_close_rect), "About Godot/Close buttons do not overlap")
	t.check(other_licenses_rect.end.y < godot_license_rect.position.y, "About Credits sits above Godot License")
	t.check(godot_license_rect.end.y < about_close_rect.position.y, "About Godot License sits above Close")
	t.eq(screen2.overlay_view.button_at(godot_license_rect.get_center()), "about_godot_license", "About Godot License hit")
	t.eq(screen2.overlay_view.button_at(other_licenses_rect.get_center()), "about_other_licenses", "About Other Licenses hit")
	t.eq(screen2.overlay_view.button_at(about_close_rect.get_center()), "about_close", "level About Close hit")
	screen2._handle_pointer(about_close_rect.get_center())
	t.eq(screen2.mode, UI.SETTINGS, "level About closes back to Settings")
	# License popovers split Godot from other licenses; backdrop closes first.
	screen2._handle_pointer(about_center)
	t.eq(screen2.mode, UI.ABOUT, "About reopens from Settings")
	screen2._handle_pointer(godot_license_rect.get_center())
	t.check(screen2.overlay_view.about_license_open and screen2.overlay_view.about_license_kind == "godot", "Godot license popover opens")
	t.check(screen2.overlay_view._license_text().contains("Godot Engine") and screen2.overlay_view._license_text().contains("Permission is hereby granted"), "Godot license shows Godot MIT text only")
	screen2.overlay_view.scroll_about_license(-99999.0)
	if screen2.overlay_view._about_license_max_scroll() > 160.0:
		screen2.overlay_view.begin_about_license_drag(500.0, 1.0)
		screen2.overlay_view.update_about_license_drag(120.0, 380.0, 1.02)
		screen2.overlay_view.update_about_license_drag(120.0, 260.0, 1.04)
		screen2.overlay_view.end_about_license_drag(1.06)
		var license_fling_start: float = screen2.overlay_view._about_license_scroll
		t.check(screen2.overlay_view._license_scroll_kinetics.active, "license drag release starts inertia")
		screen2.overlay_view._process(0.05)
		t.check(screen2.overlay_view._about_license_scroll > license_fling_start, "license inertia continues after release")
		screen2.overlay_view.scroll_about_license(-99999.0)
	screen2._handle_pointer(Vector2(4.0, screen2.size.y - 4.0))
	t.check(not screen2.overlay_view.about_license_open, "backdrop tap closes Godot license popover")
	t.eq(screen2.mode, UI.ABOUT, "Godot license close returns to About")
	screen2._handle_pointer(other_licenses_rect.get_center())
	t.check(screen2.overlay_view.about_license_open and screen2.overlay_view.about_license_kind == "other", "Other Licenses popover opens")
	t.check(screen2.overlay_view._license_text().contains("Idoru Toei") and screen2.overlay_view._license_text().contains("JetBrainsMono"), "Other Licenses shows music and font text only")
	t.check(not screen2.overlay_view._license_text().contains("Godot Engine"), "Other Licenses excludes Godot license")
	var license_links: Array = screen2.overlay_view.license_link_rects()
	var license_link_urls: Dictionary = {}
	for entry in license_links:
		var link_url: String = str(entry["url"])
		license_link_urls[link_url] = true
		var link_rect: Rect2 = entry["rect"]
		t.eq(screen2.overlay_view.license_link_at(link_rect.get_center()), link_url, "license link hit rect maps to %s" % link_url)
	t.check(license_link_urls.has("https://lphi.top/ytpl"), "YouTube playlist license link detected")
	t.check(license_link_urls.has("https://www.jetbrains.com/lp/mono/"), "JetBrains license link detected")
	t.check(license_link_urls.has("https://openfontlicense.org/"), "OFL license link detected")
	t.check(license_link_urls.has("https://fontawesome.com/"), "Font Awesome license link detected")
	t.check(not license_link_urls.has("https://creativecommons.org/licenses/by/4.0/"), "CC BY 4.0 link removed from credits")
	t.check(screen2.overlay_view._license_text().contains("These fonts are licensed under the Open Font License"), "credits share one OFL paragraph for both fonts")
	t.check(not screen2.overlay_view._license_text().contains("creativecommons.org"), "credits omit the CC BY 4.0 URL")
	t.eq(screen2.overlay_view.license_link_at(Vector2(4.0, 4.0)), "", "license link lookup ignores non-link area")
	t.eq(screen2.overlay_view.button_at(screen2.overlay_view._about_license_close_rect().get_center()), "about_license_close", "license popover Close hit")
	screen2._handle_pointer(screen2.overlay_view._about_license_close_rect().get_center())
	t.check(not screen2.overlay_view.about_license_open, "license popover Close returns to About")
	t.eq(screen2.mode, UI.ABOUT, "license popover close stays in About")
	screen2._handle_pointer(about_close_rect.get_center())
	t.eq(screen2.mode, UI.SETTINGS, "About closes back to Settings")
	screen2._handle_pointer(screen2.overlay_view._settings_auto_play_center())
	t.eq(screen2.overlay_view.settings_auto_play, false, "auto play on idle toggle off")
	t.eq(bool(screen2.save_store.get_settings()["autoPlay"]), false, "auto play on idle setting saved")
	screen2.weather_mode = "hot"
	screen2._window_overlay.set_weather_mode("hot")
	screen2._handle_pointer(screen2.overlay_view._settings_weather_effects_center())
	t.eq(screen2.overlay_view.settings_weather_effects, false, "weather effects toggle off")
	t.eq(bool(screen2.save_store.get_settings()["weatherEffects"]), false, "weather effects setting saved")
	t.check(not screen2._window_overlay.visible, "weather effects toggle off hides window overlay")
	screen2._handle_pointer(screen2.overlay_view._settings_weather_effects_center())
	t.eq(screen2.overlay_view.settings_weather_effects, true, "weather effects toggle back on")
	t.check(screen2._window_overlay.visible, "weather effects toggle on restores window overlay")
	t.eq(bool(screen2.save_store.get_settings()["weatherEffects"]), true, "weather effects setting restored")
	screen2._handle_pointer(screen2.overlay_view._settings_weather_effects_center())
	t.eq(bool(screen2.save_store.get_settings()["weatherEffects"]), false, "weather effects disabled for persistence test")
	var auto_c: Vector2 = screen2.overlay_view._settings_auto_play_center()
	var weather_c: Vector2 = screen2.overlay_view._settings_weather_effects_center()
	var resolve_c: Vector2 = screen2.overlay_view._settings_auto_resolve_center()
	t.check(auto_c.x < weather_c.x and weather_c.x < resolve_c.x, "three settings toggles run left to right")
	t.check(absf(weather_c.x - screen2.overlay_view._settings_panel_rect().get_center().x) < 0.01, "Weather Effects is the middle toggle")
	t.check(absf(auto_c.y - resolve_c.y) < 0.01 and absf(weather_c.y - resolve_c.y) < 0.01, "three settings toggles share one row")
	t.eq(screen2.overlay_view.button_at(resolve_c), "settings_auto_resolve", "auto resolve toggle hit area")
	screen2._handle_pointer(resolve_c)
	t.eq(screen2.overlay_view.settings_auto_resolve, false, "auto resolve toggle off")
	t.eq(bool(screen2.save_store.get_settings()["autoResolve"]), false, "auto resolve setting saved")
	screen2._handle_pointer(resolve_c)
	t.eq(screen2.overlay_view.settings_auto_resolve, true, "auto resolve toggle back on")
	t.eq(bool(screen2.save_store.get_settings()["autoResolve"]), true, "auto resolve setting restored")
	screen2._handle_pointer(resolve_c)
	t.eq(bool(screen2.save_store.get_settings()["autoResolve"]), false, "auto resolve disabled for persistence test")
	# Back/Escape closes settings and resumes the paused timer.
	screen2._on_back_pressed()
	t.eq(screen2.mode, UI.READY, "backs closes settings to READY")
	t.check(screen2.run_timer.is_running(), "closing settings resumes timer")
	now[0] += 25
	t.eq(screen2.run_timer.elapsed_ms(), 75, "timer continues after settings close")
	# Settings accessible from MENU and returns to MENU.
	screen2._on_back_pressed()
	screen2._confirm_forfeit()
	t.eq(screen2.mode, UI.MENU, "forfeit reaches menu for settings test")
	var menu_settings: Vector2 = screen2.overlay_view._menu_settings_center()
	t.eq(screen2.overlay_view.button_at(menu_settings), "settings", "MENU settings hit area")
	screen2._handle_pointer(menu_settings)
	t.eq(screen2.mode, UI.SETTINGS, "menu opens settings")
	t.eq(screen2.overlay_view.settings_sound_volume, 50, "reloaded settings sound volume 50%")
	t.eq(screen2.overlay_view.settings_music_volume, 30, "reloaded settings music volume 30%")
	t.eq(screen2.overlay_view.settings_font_scale_index, 3, "reloaded settings font scale Large")
	t.eq(screen2.overlay_view.settings_auto_play, false, "reloaded settings auto play off")
	t.eq(screen2.overlay_view.settings_weather_effects, false, "reloaded settings weather effects off")
	t.eq(screen2.overlay_view.settings_auto_resolve, false, "reloaded settings auto resolve off")
	screen2._handle_pointer(screen2.overlay_view._settings_close_center())
	t.eq(screen2.mode, UI.MENU, "settings close returns MENU")
	await _free_screen(screen2, false)

	# Toggled settings persist across fresh reload.
	var screen3 = await _spawn_screen(clock, true, save_path)
	t.eq(screen3.overlay_view.settings_sound_volume, 50, "persisted sound volume reloaded")
	t.eq(screen3.overlay_view.settings_music_volume, 30, "persisted music volume reloaded")
	t.eq(screen3.overlay_view.settings_font_scale_index, 3, "persisted font scale reloaded")
	t.check(is_equal_approx(Fonts.FONT_SCALE, 1.2), "persisted font scale applied on reload")
	t.eq(screen3.overlay_view.settings_auto_play, false, "persisted auto play setting reloaded")
	t.eq(screen3.overlay_view.settings_weather_effects, false, "persisted weather effects setting reloaded")
	t.eq(screen3.overlay_view.settings_auto_resolve, false, "persisted auto resolve setting reloaded")
	t.eq(screen3.overlay_view.settings_theme, "dark", "persisted theme setting reloaded")
	await _free_screen(screen3, false)
	_cleanup_save_file(save_path)
	Fonts.FONT_SCALE = 1.0
	Palette.apply_theme("system")


func _test_fonts_and_assets() -> void:
	var app_font = load("res://assets/fonts/jetbrains_mono_nerd_font_mono_regular_latin1.ttf")
	t.check(app_font != null, "JetBrains Mono Latin-1 font loads")
	var icon_font: Font = load("res://assets/fonts/fontawesome_free_solid_900.otf")
	t.check(icon_font != null, "Font Awesome Free 7.3.1 Solid icon font loads")
	t.eq(IconArt.ICON_FONT, icon_font, "IconArt uses bundled Font Awesome icon font")
	t.check(FileAccess.file_exists("res://assets/fonts/FontAwesome-Free-7.3.1-LICENSE.txt"), "Font Awesome full license bundled")
	for icon_key in IconArt.GLYPHS:
		var glyph: String = str(IconArt.GLYPHS[icon_key])
		t.check(glyph.length() == 1 and icon_font.has_char(glyph.unicode_at(0)), "icon %s has Font Awesome glyph" % str(icon_key))
	t.eq(IconArt.glyph_for("missing_icon_key"), "", "unknown icon key yields no glyph")
	t.eq(Fonts.heading(), app_font, "JetBrains Mono heading font loads")
	t.eq(Fonts.body(), app_font, "JetBrains Mono body font loads")
	t.eq(Fonts.body_italic(), app_font, "body_italic maps to regular upright JetBrains Mono")
	var expected_baseline: float = 100.0 + (app_font.get_ascent(58) - app_font.get_descent(58)) * 0.5
	t.check(is_equal_approx(Fonts.centered_baseline(app_font, 58, 100.0), expected_baseline), "centered_baseline centers font box vertically")
	t.check(AssetArt.CRT_MONITOR != null and AssetArt.CRT_MONITOR.get_width() == 780 and AssetArt.CRT_MONITOR.get_height() == 690, "CRT monitor full-top cropped-bottom asset loads")
	t.check(AssetArt.WINDOW_VIEW != null and AssetArt.WINDOW_VIEW.get_width() == 888 and AssetArt.WINDOW_VIEW.get_height() == 1152, "window view background asset loads")
	t.check(AssetArt.WINDOW_PLASMA != null and AssetArt.WINDOW_PLASMA.get_width() == 2000 and AssetArt.WINDOW_PLASMA.get_height() == 2000, "plasma glass irregularity asset loads")
	t.check(not ResourceLoader.exists("res://assets/window-pane-raindrops.webp"), "unused raindrop overlay asset removed")
	t.check(not ResourceLoader.exists("res://assets/bus-platforms.webp"), "unused bus platforms asset removed")
	t.check(not ResourceLoader.exists("res://assets/terminal-indoors.webp"), "unused terminal indoors asset removed")
	t.check(AssetArt.LOGOPHILIA_LOGO != null and AssetArt.LOGOPHILIA_LOGO.get_width() == 480, "Logophilia logo SVG loads")
	t.eq(str(ProjectSettings.get_setting("application/config/icon", "")), "res://assets/app-icon.png", "project app icon path")
	var app_icon = load("res://assets/app-icon.png")
	t.check(app_icon != null and app_icon.get_width() == 512 and app_icon.get_height() == 512, "512x512 Frank headshot app icon loads")
	t.eq(Fonts.scaled(22), 22, "default font scale leaves base size unchanged")
	t.eq(Fonts.body_size(), 22, "Fonts.body_size uses universal scale")
	Fonts.FONT_SCALE = 1.5
	t.eq(Fonts.scaled(22), 33, "Fonts.scaled applies universal FONT_SCALE")
	t.eq(Fonts.body_size(), 33, "Fonts.body_size scales with FONT_SCALE")
	t.eq(Fonts.heading_size(), 33, "Fonts.heading_size scales with FONT_SCALE")
	Fonts.FONT_SCALE = 1.0
	t.eq(Palette.resolve_is_dark("system", true), true, "system follows dark phone setting")
	t.eq(Palette.resolve_is_dark("system", false), false, "system follows light phone setting")
	t.eq(Palette.resolve_is_dark("light", true), false, "explicit light overrides dark system")
	t.eq(Palette.resolve_is_dark("dark", false), true, "explicit dark overrides light system")
	t.check(Palette.THEME_MODES.has("c64") and Palette.THEME_MODES.has("zx"), "retro themes registered")
	Palette.apply_theme("c64")
	t.eq(Palette.BACKGROUND, Color("#352879"), "C=64 BASIC blue background exact hex")
	t.eq(Palette.BORDER, Color("#6C5EB5"), "C=64 BASIC light blue border exact hex")
	t.eq(Palette.WHITE, Color("#FFFFFF"), "C=64 primary ink exact palette hex")
	t.eq(Palette.tier_color("rare"), Color("#6C5EB5"), "C=64 tier color from exact palette")
	t.check(Palette.is_retro(), "C=64 uses exact retro palette")
	Palette.apply_theme("zx")
	t.eq(Palette.BACKGROUND, Color("#FFFFFF"), "ZX Spectrum white background exact hex")
	t.eq(Palette.WHITE, Color("#000000"), "ZX Spectrum black ink exact hex")
	t.eq(Palette.BORDER, Color("#000000"), "ZX Spectrum black border exact hex")
	t.eq(Palette.tier_color("rare"), Color("#0000D7"), "ZX Spectrum tier color from exact palette")
	t.check(Palette.is_retro(), "ZX Spectrum uses exact retro palette")
	Palette.apply_theme("system")


func _test_i18n_and_language_flag() -> void:
	# Every UiText constant points to a table entry with all four language values,
	# and the table has no orphan keys.
	var ui_text_script: Script = load("res://src/app/ui_text.gd")
	var constant_map: Dictionary = ui_text_script.get_script_constant_map()
	var ui_keys: Dictionary = {}
	for const_name in constant_map:
		var key: String = str(constant_map[const_name])
		ui_keys[key] = true
		t.check(I18n.has_key(key), "UiText.%s key exists in table" % const_name)
		for lang in I18n.LANGUAGES:
			t.check(I18n.has_translation(key, lang), "%s has %s translation" % [key, lang])
	t.eq(I18n.all_keys().size(), constant_map.size(), "no orphan keys in ui_strings.json")
	for key2 in I18n.all_keys():
		t.check(ui_keys.has(key2), "ui_strings key %s has UiText constant" % key2)

	I18n.apply_language("en")
	t.eq(I18n.flag_name("en"), "usa", "English flag is USA")
	t.eq(I18n.flag_name("de"), "germany", "German flag is Germany")
	t.eq(I18n.flag_name("es"), "bolivia", "Spanish flag is Bolivia")
	t.eq(I18n.t(UiText.SETTINGS_THEME), "Theme", "English is the default translation")
	t.eq(I18n.t(UiText.THEME_C64), "C=64", "English C=64 theme label")
	t.eq(I18n.t(UiText.THEME_ZX), "ZX Spectrum", "English ZX Spectrum theme label")
	t.check(I18n.has_translation(UiText.FONT_SIZE, "en"), "English font size translation present")
	t.check(I18n.t(UiText.WEATHER_EFFECTS).contains("\n"), "English weather effects label supports two lines")
	I18n.apply_language("de")
	t.eq(I18n.t(UiText.SETTINGS_THEME), "Thema", "German Theme translation")
	t.eq(I18n.t(UiText.NEXT_LEVEL), "Nächstes Level", "German Next level translation")
	t.eq(I18n.t(UiText.HOME_PLAY_LABEL), "Press > on Tape", "German home play label translation")
	t.eq(I18n.t(UiText.LANGUAGE_TITLE), "Sprache", "German Language modal title translation")
	t.eq(I18n.t(UiText.GODOT_LICENSE), "Godot-Lizenz", "German Godot License button translation")
	t.eq(I18n.t(UiText.OTHER_LICENSES), "Mitwirkende", "German Credits button translation")
	t.eq(FontScale.label_for_index(3), "Groß", "German font scale label translation")
	t.check(I18n.has_translation(UiText.FONT_SIZE, "de"), "German font size translation present")
	t.check(I18n.license_text("other").contains("Idoru Toeis Musik wird mit Genehmigung verwendet."), "German music license translated")
	t.check(I18n.license_text("other").contains("Schriftart JetBrainsMono"), "German font license translated")
	t.check(I18n.license_text("other").contains("Font Awesome Free 7.3.1"), "German Font Awesome license included")
	t.check(I18n.license_text("other").contains("Diese Schriftarten stehen unter der Open Font License"), "German compacted OFL credits use plural fonts")
	t.check(not I18n.license_text("other").contains("creativecommons.org"), "German credits omit the CC BY 4.0 URL")
	t.check(I18n.license_text("godot").contains("Permission is hereby granted"), "German Godot license keeps official MIT text")
	I18n.apply_language("es")
	t.eq(I18n.t(UiText.SETTINGS_THEME), "Tema", "Spanish Theme translation")
	t.eq(I18n.t(UiText.OUT_OF_MOVES), "Sin movimientos válidos", "Spanish fail message translation")
	t.eq(I18n.t(UiText.VAULT_ENTER), "Abrir bóveda", "Spanish Enter Vault translation")
	t.eq(I18n.t(UiText.LANGUAGE_TITLE), "Idioma", "Spanish Language modal title translation")
	t.eq(I18n.t(UiText.GODOT_LICENSE), "Licencia de Godot", "Spanish Godot License button translation")
	t.eq(I18n.t(UiText.OTHER_LICENSES), "Créditos", "Spanish Credits button translation")
	t.eq(I18n.t(UiText.ABOUT_VERSION) % "1.2.3", "Versión 1.2.3", "Spanish About version format")
	t.eq(FontScale.label_for_index(4), "Enorme", "Spanish font scale label translation")
	t.check(I18n.license_text("other").contains("La música de Idoru Toei se usa con permiso."), "Spanish music license translated")
	t.check(I18n.license_text("other").contains("La fuente JetBrainsMono"), "Spanish font license translated")
	t.check(I18n.license_text("other").contains("Font Awesome Free 7.3.1"), "Spanish Font Awesome license included")
	t.check(I18n.license_text("other").contains("Estas fuentes están licenciadas bajo la Open Font License"), "Spanish compacted OFL credits use plural fonts")
	t.check(not I18n.license_text("other").contains("creativecommons.org"), "Spanish credits omit the CC BY 4.0 URL")
	t.check(I18n.license_text("godot").contains("Permission is hereby granted"), "Spanish Godot license keeps official MIT text")
	t.eq(FrankQuips.new(FrankQuips.DEFAULT_PATH, "de").quip_at(0), "Ich bin gerade etwas beschäftigt.", "German Frank quip loaded")
	t.eq(FrankQuips.new(FrankQuips.DEFAULT_PATH, "es").quip_at(0), "Estoy algo ocupado.", "Spanish Frank quip loaded")
	I18n.apply_language("pt")
	t.eq(I18n.t(UiText.SETTINGS_THEME), "Tema", "Portuguese Theme translation")
	t.eq(I18n.t(UiText.COMMON_CLOSE), "Fechar", "Portuguese Close translation")
	t.eq(I18n.t(UiText.NEXT_LEVEL), "Próximo nível", "Portuguese Next level translation")
	t.eq(I18n.t(UiText.ABOUT_VERSION) % "1.2.3", "Versão 1.2.3", "Portuguese About version format")
	t.eq(I18n.flag_name("pt"), "brazil", "Portuguese flag is Brazil")
	t.eq(I18n.language_label("pt"), "Português (Brasil)", "Portuguese language label")
	t.check(I18n.license_text("other").contains("A música de Idoru Toei é usada com permissão."), "Portuguese music license translated")
	t.check(I18n.license_text("other").contains("Font Awesome Free 7.3.1"), "Portuguese Font Awesome license included")
	t.check(I18n.license_text("other").contains("Estas fontes estão licenciadas sob a Open Font License"), "Portuguese compacted OFL credits use plural fonts")
	t.check(not I18n.license_text("other").contains("creativecommons.org"), "Portuguese credits omit the CC BY 4.0 URL")
	t.check(I18n.license_text("godot").contains("Permission is hereby granted"), "Portuguese Godot license keeps official MIT text")
	t.eq(FrankQuips.new(FrankQuips.DEFAULT_PATH, "pt").quip_at(0), "Estou meio ocupado.", "Portuguese Frank quip loaded")
	I18n.apply_language("en")

	var save_path: String = "user://operator_ui_i18n_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path, "", true)
	var home_view = app.current_view
	t.eq(home_view.button_at(home_view._header_flag_center()), "language", "home language flag hit")
	t.check(absf(home_view._header_flag_center().x - home_view.size.x * 0.5) < 0.01, "home language flag centered")
	t.check(home_view._header_levels_center().x < home_view._header_flag_center().x and home_view._header_flag_center().x < home_view._header_about_center().x, "language flag sits between Levels and About")
	home_view._handle_pointer(home_view._header_flag_center())
	t.check(home_view.settings_open and home_view.settings_overlay.mode == UI.LANGUAGE, "home flag opens language modal")
	var de_option_center: Vector2 = home_view.settings_overlay._language_option_center(1)
	t.eq(home_view.settings_overlay.button_at(de_option_center), "language_de", "German option hit in language modal")
	t.check(home_view.settings_overlay.settings_slider_key_at(de_option_center) != "", "language option overlaps a hidden Settings slider hit area")
	# Simulate the full touch press/release that previously leaked into the
	# hidden Settings sliders and opened the Settings page.
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = de_option_center
	home_view._input(press)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = de_option_center
	home_view._input(release)
	t.eq(I18n.current_language(), "de", "language modal selects German")
	t.eq(str(app.save_store.get_settings()["language"]), "de", "German language setting saved")
	t.eq(int(app.save_store.get_settings()["musicVolume"]), 30, "language option tap does not change hidden music volume")
	t.eq(str(app.save_store.get_settings()["theme"]), "system", "language option tap does not change hidden theme")
	t.check(not home_view.settings_open, "language modal closes after selection without opening Settings")
	t.eq(I18n.t(UiText.HOME_TAGLINE), "Ein Verlagsalbtraum", "home tagline renders German")
	home_view._handle_pointer(home_view._header_flag_center())
	home_view._handle_pointer(home_view.settings_overlay._language_option_center(2))
	t.eq(I18n.current_language(), "es", "language modal selects Spanish")
	t.eq(str(app.save_store.get_settings()["language"]), "es", "Spanish language setting saved")
	home_view._handle_pointer(home_view._header_flag_center())
	home_view._handle_pointer(home_view.settings_overlay._language_close_rect().get_center())
	t.check(not home_view.settings_open and I18n.current_language() == "es", "language modal closes without changing language")
	home_view._handle_pointer(home_view._header_flag_center())
	home_view._handle_pointer(home_view.settings_overlay._language_option_center(0))
	t.eq(I18n.current_language(), "en", "language modal selects English")
	await _free_screen(app)
	_cleanup_save_file(save_path)

	var screen = await _spawn_screen(Callable(), true)
	t.check(not screen.overlay_view.has_method("_hud_flag_center"), "level board top bar has no language flag")
	t.check(absf(screen.overlay_view._hud_restart_center().x - screen.overlay_view.size.x * 0.5) < 0.01, "level board Restart is centered without flag")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_restart_center()), "restart", "level board Restart hit is centered")
	await _free_screen(screen)
	I18n.apply_language("en")


func _test_home_screen_and_back() -> void:
	var save_path: String = "user://operator_ui_home_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var catalog = load("res://src/app/level_catalog.gd").new()
	var store = load("res://src/app/save_store.gd").new(save_path)
	store.load_save()
	var audio = load("res://src/app/audio_service.gd").new()
	root.add_child(audio)
	audio.configure(100, 100, store)
	var home = HomeView.new()
	root.add_child(home)
	home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	home.bind(catalog, load("res://src/app/progression.gd").new(catalog, store), false, store, audio)
	t.eq(HomeView.home_title(), "Operator", "home title uses free short name")
	t.eq(AppIdentity.full_name_for(false), "Logophilia Operator", "free full app name")
	t.eq(AppIdentity.full_name_for(true), "Logophilia Operator Galore", "paid full app name")
	t.eq(AppIdentity.short_name_for(false), "Operator", "free short app name")
	t.eq(AppIdentity.short_name_for(true), "Operator Galore", "paid short app name")
	t.eq(AppHeader.title_text(), "Operator", "header title uses free short name")
	I18n.apply_language("en")
	t.eq(UiText.HOME_TAGLINE, "home.tagline", "home tagline uses stable key")
	t.eq(I18n.t(UiText.HOME_TAGLINE), "A publisher's nightmare", "home tagline text")
	t.eq(I18n.t(UiText.HOME_PLAY_LABEL), "Press > on Tape", "home play button label")
	t.eq(home.button_at(home._home_play_rect().get_center()), "home_play", "home Play button hit")
	t.eq(home.button_at(home._header_settings_center()), "settings", "home Settings top-right hit")
	t.eq(home.button_at(home._header_about_center()), "about", "home About hit")
	t.eq(home.button_at(home._header_vault_center()), "vault", "home Vault top-left hit")
	t.eq(home.button_at(home._header_levels_center()), "levels", "home Levels hit")
	t.eq(home.button_at(home._header_flag_center()), "language", "home language flag hit")
	t.check(not home.has_method("_header_home_center"), "home screen has no centered home icon")
	t.check(home.button_at(AppHeader.title_rect(home.size).get_center()) != "home", "home screen app name is not a Home target")
	# Back opens exit confirm; another Back closes it.
	home._notification(home.NOTIFICATION_WM_GO_BACK_REQUEST)
	t.check(home.exit_confirm_open, "Android Back on home opens exit confirmation")
	var exit_buttons: Dictionary = home._exit_button_rects()
	t.eq(home.button_at((exit_buttons["close"] as Rect2).get_center()), "home_close", "exit modal Close hit")
	t.eq(home.button_at((exit_buttons["exit"] as Rect2).get_center()), "home_exit", "exit modal Exit game hit")
	home._notification(home.NOTIFICATION_WM_GO_BACK_REQUEST)
	t.check(not home.exit_confirm_open, "Android Back closes exit confirmation")
	home._notification(home.NOTIFICATION_WM_GO_BACK_REQUEST)
	home._handle_pointer((exit_buttons["close"] as Rect2).get_center())
	t.check(not home.exit_confirm_open, "Close button closes exit confirmation")
	var exit_emitted: Array = [false]
	home.exit_requested.connect(func() -> void: exit_emitted[0] = true)
	home._notification(home.NOTIFICATION_WM_GO_BACK_REQUEST)
	home._handle_pointer((exit_buttons["exit"] as Rect2).get_center())
	t.check(exit_emitted[0], "Exit game button emits exit request")
	t.check(not home.exit_confirm_open, "exit modal closes on Exit game")
	# Home settings/about modals close on Back before exit confirm.
	home._handle_pointer(home._header_settings_center())
	t.check(home.settings_open, "home opens settings modal")
	home._notification(home.NOTIFICATION_WM_GO_BACK_REQUEST)
	t.check(not home.settings_open and not home.exit_confirm_open, "Back closes home settings before exit modal")
	home.queue_free()
	audio.queue_free()
	await process_frame

	var app = await _spawn_app(save_path, "", true)
	t.check(app.current_view.has_method("_home_play_rect"), "app starts on home screen")
	var home_view = app.current_view
	home_view._handle_pointer(home_view._home_play_rect().get_center())
	await process_frame
	t.eq(app.current_view.card_count(), app.catalog.count(), "home Play opens level select")
	t.check(not app.current_view.has_method("_header_home_center"), "level select has no centered Home icon")
	var select_title_center: Vector2 = AppHeader.title_rect(app.current_view.size).get_center()
	t.eq(app.current_view.button_at(select_title_center), "home", "level select app name acts as Home hit")
	app.current_view._handle_pointer(select_title_center)
	await process_frame
	t.check(app.current_view.has_method("_home_play_rect"), "app name opens home screen")
	home_view = app.current_view
	home_view._handle_pointer(home_view._home_play_rect().get_center())
	await process_frame
	app.current_view._notification(app.current_view.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	t.check(app.current_view.has_method("_home_play_rect"), "Android Back from level select returns home")
	home_view = app.current_view
	home_view._handle_pointer(home_view._header_vault_center())
	await process_frame
	t.check(app.current_view.vault_mode, "home Vault opens Vault screen")
	var vault_title_center: Vector2 = AppHeader.title_rect(app.current_view.size).get_center()
	t.eq(app.current_view.button_at(vault_title_center), "home", "Vault app name acts as Home hit")
	app.current_view._handle_pointer(vault_title_center)
	await process_frame
	t.check(app.current_view.has_method("_home_play_rect"), "app name from Vault opens home")
	home_view = app.current_view
	home_view._handle_pointer(home_view._header_vault_center())
	await process_frame
	t.check(app.current_view.vault_mode, "Vault reopens from home")
	app.current_view._notification(app.current_view.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	t.check(app.current_view.has_method("_home_play_rect"), "Android Back from Vault opened at home returns home")
	home_view = app.current_view
	home_view._handle_pointer(home_view._header_levels_center())
	await process_frame
	t.check(not app.current_view.has_method("_home_play_rect") and not app.current_view.vault_mode, "home Levels opens level select")
	app.current_view._notification(app.current_view.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	t.check(app.current_view.has_method("_home_play_rect"), "Android Back again returns home")
	home_view = app.current_view
	home_view._handle_pointer(home_view._header_vault_center())
	await process_frame
	t.check(app.current_view.vault_mode, "Vault reopens from home for Levels navigation")
	app.current_view._handle_pointer(app.current_view._header_levels_center())
	await process_frame
	t.check(not app.current_view.has_method("_home_play_rect") and not app.current_view.vault_mode, "Levels from Vault opened at home opens level select, not home")
	t.eq(app.current_view.card_count(), app.catalog.count(), "Levels from Vault opened at home shows explorer")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)


func _test_home_title_navigation() -> void:
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	# Fresh/READY level: app name is a direct Home action (no timer running).
	var screen = await _spawn_screen(clock)
	var home_events: Array = [0]
	var select_events: Array = [0]
	screen.home_requested.connect(func() -> void: home_events[0] += 1)
	screen.level_select_requested.connect(func() -> void: select_events[0] += 1)
	var title_center: Vector2 = AppHeader.title_rect(screen.size).get_center()
	t.eq(screen.overlay_view.button_at(title_center), "home", "level screen app name Home hit")
	screen._handle_pointer(title_center)
	t.eq(home_events[0], 1, "app name leaves READY level directly to Home")
	t.eq(select_events[0], 0, "direct Home from level does not route to level select")
	t.eq(screen.mode, UI.MENU, "direct Home from level enters menu state")
	await _free_screen(screen)

	# Active run: app name opens leave confirm and pauses timer; Cancel resumes,
	# Forfeit clears the run and routes Home (not level select).
	screen = await _spawn_screen(clock)
	home_events = [0]
	select_events = [0]
	screen.home_requested.connect(func() -> void: home_events[0] += 1)
	screen.level_select_requested.connect(func() -> void: select_events[0] += 1)
	await screen.request_dispatch("v0")
	now[0] += 250
	t.check(screen.run_timer.is_running(), "timer running before app-name Home")
	title_center = AppHeader.title_rect(screen.size).get_center()
	screen._handle_pointer(title_center)
	t.eq(screen.mode, UI.CONFIRM_FORFEIT, "app name while timer running opens leave confirm")
	t.eq(screen.overlay_view.mode, UI.CONFIRM_FORFEIT, "app name confirm overlay mode")
	t.check(screen.run_timer.is_paused(), "app name leave confirm pauses timer")
	t.eq(home_events[0], 0, "no Home signal before confirm")
	screen._cancel_confirm()
	t.eq(screen.mode, UI.READY, "cancel app-name leave confirm returns READY")
	t.check(screen.run_timer.is_running(), "cancel app-name leave confirm resumes timer")
	now[0] += 100
	t.eq(screen.run_timer.elapsed_ms(), 350, "timer continues after app-name confirm cancel")
	screen._handle_pointer(title_center)
	t.eq(screen.mode, UI.CONFIRM_FORFEIT, "app name reopens leave confirm with active timer")
	screen._confirm_forfeit()
	t.eq(home_events[0], 1, "confirming leave from app name routes Home")
	t.eq(select_events[0], 0, "confirming app-name leave does not route to level select")
	t.check(not screen.run_timer.is_running(), "confirming app-name leave stops timer")
	t.eq(screen.mode, UI.MENU, "confirming app-name leave enters menu state")
	await _free_screen(screen)


func _test_leaderboard_ui() -> void:
	var fake := FakeLeaderboardViewService.new()
	var view = LeaderboardView.new()
	root.add_child(view)
	view.size = Vector2(720, 1280)
	view.bind_leaderboard(fake, null, null, null, null, null)
	await process_frame
	t.check(view.board_sets == ["free", "paid"], "leaderboard view always offers Operator and Galore sets")
	t.eq(I18n.t(UiText.LEADERBOARDS_FREE), "Operator", "leaderboard free set toggle label is Operator")
	t.eq(I18n.t(UiText.LEADERBOARDS_PAID), "Galore", "leaderboard paid set toggle label is Galore")
	t.eq(view.button_at(view._header_vault_center()), "vault", "leaderboard top menu has Vault")
	t.eq(view.button_at(view._header_levels_center()), "levels", "leaderboard top menu has Levels")
	t.eq(view.button_at(view._header_flag_center()), "language", "leaderboard top menu has language flag")
	t.eq(view.button_at(view._header_about_center()), "about", "leaderboard top menu has About")
	t.eq(view.button_at(view._header_settings_center()), "settings", "leaderboard top menu has Settings")
	var levels_emitted: Array = [false]
	view.levels_requested.connect(func() -> void: levels_emitted[0] = true)
	view._handle_pointer(view._header_levels_center())
	t.check(bool(levels_emitted[0]), "leaderboard Levels menu button emits navigation")
	var tiers: Array[String] = ["common", "uncommon", "rare", "epic", "legendary"]
	for i in range(5):
		t.eq(view.button_at(view.tier_tab_rect(i).get_center()), "tier:" + tiers[i], "leaderboard tab %d hit" % i)
	t.check(fake.requested.has("free_common"), "opening leaderboard requests Free Common ranking")
	var entries: Array = view._ranking_entries()
	t.eq(entries.size(), 2, "ranking entries displayed from service state")
	t.check(bool((entries[0] as Dictionary).get("is_self", false)), "top ranking row marks current player")
	t.eq(str((entries[0] as Dictionary).get("name", "")), "Tester", "ranking row shows player name")
	view._handle_pointer(view.tier_tab_rect(4).get_center())
	t.eq(view.selected_tier, "legendary", "Legendary tab selects legendary ranking")
	t.check(fake.requested.has("free_legendary"), "tier tab click requests that ranking")
	var toggles: Dictionary = view._set_toggle_rects()
	view._handle_pointer((toggles["paid"] as Rect2).get_center())
	t.eq(view.selected_set, "paid", "Paid toggle selects Paid board set")
	t.check(fake.requested.has("paid_legendary"), "Paid toggle requests selected Paid ranking")
	view.queue_free()
	await process_frame

	# Play Games rows are authoritative: do not prepend a local fallback row
	# when Play Games entries exist without a matched self entry.
	var rival_fake := FakeLeaderboardViewService.new()
	rival_fake.state_entries = [
		{"rank": 1, "display_rank": "1", "name": "Rival", "score": 5000, "display_score": "5,000", "is_self": false},
	]
	var rival_view = LeaderboardView.new()
	root.add_child(rival_view)
	rival_view.size = Vector2(720, 1280)
	rival_view.bind_leaderboard(rival_fake, null, null, null, null, null)
	await process_frame
	var rival_entries: Array = rival_view._ranking_entries()
	t.eq(rival_entries.size(), 1, "Play Games ranking without self does not mix local fallback row")
	t.eq(str((rival_entries[0] as Dictionary).get("name", "")), "Rival", "Play Games row remains shown without local duplicate")
	rival_view.queue_free()
	await process_frame

	# Local fallback still appears when Play Games is unavailable / errored.
	var fallback_fake := FakeLeaderboardViewService.new()
	fallback_fake.state_status = "error"
	fallback_fake.state_entries = []
	var fallback_view = LeaderboardView.new()
	root.add_child(fallback_view)
	fallback_view.size = Vector2(720, 1280)
	fallback_view.bind_leaderboard(fallback_fake, null, null, null, null, null)
	await process_frame
	var fallback_entries: Array = fallback_view._ranking_entries()
	t.eq(fallback_entries.size(), 1, "unavailable Play Games falls back to local row")
	t.check(bool((fallback_entries[0] as Dictionary).get("fallback_local", false)), "fallback row is flagged local")
	t.check(bool((fallback_entries[0] as Dictionary).get("is_self", false)), "fallback local row is marked self")
	fallback_view.queue_free()
	await process_frame

	var save_path: String = "user://operator_ui_lb_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path, "free", true)
	var home_view = app.current_view
	t.check(not home_view.has_method("_header_leaderboard_center") and not home_view.has_method("_header_achievements_center"), "home title row has no achievements/leaderboard icons")
	t.eq(home_view.button_at(home_view._home_leaderboards_center()), "home_leaderboards", "home leaderboard circle button hit")
	t.check(absf(home_view._home_leaderboards_center().x - home_view._header_about_center().x) < 0.01, "home leaderboard icon aligns under About top icon")
	t.check(home_view._home_leaderboards_center().x > home_view._home_soundtrack_center().x, "home leaderboard icon sits right of music button")
	t.check(absf(home_view._home_leaderboards_center().y - home_view._home_soundtrack_center().y) < 0.01, "home leaderboard icon shares extras row height")
	home_view._handle_pointer(home_view._home_leaderboards_center())
	await process_frame
	t.check(app.leaderboard_view != null, "home leaderboard button opens overlay screen")
	t.check(app.leaderboard_view.board_sets == ["free", "paid"], "free edition sees both Free and Paid boards")
	t.check(not home_view.is_processing(), "home processing paused under leaderboard overlay")
	app._close_leaderboards()
	await process_frame
	t.check(app.leaderboard_view == null and home_view.is_processing(), "closing leaderboard restores home")
	home_view._handle_pointer(home_view._home_leaderboards_center())
	await process_frame
	app.leaderboard_view._handle_pointer(app.leaderboard_view._header_levels_center())
	await process_frame
	t.check(app.leaderboard_view == null and not app.current_view.has_method("_home_play_rect"), "leaderboard top menu Levels navigates to explorer")
	var select_view = app.current_view
	t.check(not select_view.has_method("_header_leaderboard_center") and not select_view.has_method("_header_achievements_center"), "explorer title row has no achievements/leaderboard icons")
	app._open_level("level-0001")
	await _wait_level_screen(app)
	var screen = app.level_screen
	await process_frame
	t.check(not screen.overlay_view.has_method("_leaderboard_center") and not screen.overlay_view.has_method("_achievements_center"), "level screen top bar has no achievements/leaderboard icons")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)


func _test_achievements_view() -> void:
	var save_path: String = "user://operator_ui_achview_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path, "free", true)
	var home_view = app.current_view
	t.eq(home_view.button_at(home_view._home_achievements_center()), "home_achievements", "home achievements circle button hit")
	t.check(absf(home_view._home_achievements_center().x - home_view._header_levels_center().x) < 0.01, "home achievements icon aligns under Levels top icon")
	t.check(home_view._home_achievements_center().x < home_view._home_soundtrack_center().x, "home achievements icon sits left of music button")
	t.check(absf(home_view._home_achievements_center().y - home_view._home_soundtrack_center().y) < 0.01, "home achievements icon shares extras row height")
	app.achievement_service.unlock("ach_smartass")
	app.achievement_service.unlock("ach_cosmopolitan")
	home_view._handle_pointer(home_view._home_achievements_center())
	await process_frame
	var view = app.achievements_view
	t.check(view != null, "home achievements button opens achievements view")
	t.check(not home_view.is_processing(), "home processing paused under achievements overlay")
	t.eq(view.button_at(view._header_vault_center()), "vault", "achievements view top menu has Vault")
	t.eq(view.button_at(view._header_levels_center()), "levels", "achievements view top menu has Levels")
	t.eq(view.button_at(view._header_flag_center()), "language", "achievements view top menu has flag")
	t.eq(view.button_at(view._header_about_center()), "about", "achievements view top menu has About")
	t.eq(view.button_at(view._header_settings_center()), "settings", "achievements view top menu has Settings")
	t.check(view.max_scroll() > 0.0, "achievements list is scrollable")
	var entries: Array = view.achievement_entries()
	t.eq(entries.size(), 30, "free edition lists its 30 available achievements")
	var keys: Array[String] = []
	for raw in entries:
		keys.append(str((raw as Dictionary).get("key", "")))
	t.check(not keys.has("ach_completionist_galore") and not keys.has("ach_platinum_galore"), "Galore-only achievements hidden in free view")
	t.eq(keys[0], "ach_cosmopolitan", "latest unlocked achievement first")
	t.eq(keys[1], "ach_smartass", "second latest unlocked achievement next")
	t.eq(keys[2], "ach_meet_frank", "earliest unlocked achievement after newer unlocks")
	t.check(bool((entries[0] as Dictionary).get("unlocked", false)) and bool((entries[2] as Dictionary).get("unlocked", false)), "achieved rows marked unlocked")
	var unachieved_sorted: bool = true
	var seen_unachieved: bool = false
	var previous_name: String = ""
	for raw2 in entries:
		var row: Dictionary = raw2
		if bool(row.get("unlocked", false)):
			t.check(not seen_unachieved, "achieved achievements precede unachieved ones")
			continue
		seen_unachieved = true
		var name_lower: String = str(row.get("name", "")).to_lower()
		if previous_name != "" and name_lower < previous_name:
			unachieved_sorted = false
		previous_name = name_lower
	t.check(unachieved_sorted, "unachieved achievements sorted alphabetically by name")
	# In-game achievements view follows the selected app language independently
	# of the Play Games catalog (which currently only has en-US).
	view._set_language("de")
	var de_names: Dictionary = {}
	var de_descs: Dictionary = {}
	for raw_de in view._cached_items():
		var row_de: Dictionary = raw_de
		de_names[str(row_de.get("key", ""))] = str(row_de.get("name", ""))
		de_descs[str(row_de.get("key", ""))] = str(row_de.get("description", ""))
	t.eq(str(de_names.get("ach_cosmopolitan", "")), "Kosmopolit", "achievements view uses German name")
	t.eq(str(de_descs.get("ach_cosmopolitan", "")), "Ändere die Sprache.", "achievements view uses German description")
	view._set_language("en")
	var en_names: Dictionary = {}
	for raw_en in view._cached_items():
		var row_en: Dictionary = raw_en
		en_names[str(row_en.get("key", ""))] = str(row_en.get("name", ""))
	t.eq(str(en_names.get("ach_cosmopolitan", "")), "Cosmopolitan", "achievements view restores English name")
	view.scroll_by(120.0)
	t.check(view.scroll_offset > 0.0, "achievements list scrolls")
	view.scroll_by(-100000.0)
	t.eq(view.scroll_offset, 0.0, "achievements scroll clamps at top")
	view._begin_scroll_press(Vector2(300.0, 500.0), 1.0)
	view._update_scroll_drag(Vector2(300.0, 400.0), 1.02)
	view._update_scroll_drag(Vector2(300.0, 300.0), 1.04)
	view._end_scroll_press(Vector2(300.0, 300.0), 1.06)
	var achievements_fling_start: float = view.scroll_offset
	t.check(view._scroll_kinetics.active, "achievements drag release starts inertia")
	view._process(0.05)
	t.check(view.scroll_offset > achievements_fling_start, "achievements inertia continues after release")
	view.set_scroll_offset(0.0)
	t.check(not view.has_method("_header_leaderboard_center") and not view.has_method("_header_achievements_center"), "achievements title row has no top-bar view icons")
	var locked_tex: Texture2D = view._locked_icon_for(str((entries[3] as Dictionary).get("key", "")))
	t.check(locked_tex != null, "locked achievement icon texture loads")
	if locked_tex != null:
		var locked_img: Image = locked_tex.get_image()
		var px: Color = locked_img.get_pixel(locked_img.get_width() / 2, locked_img.get_height() / 2)
		t.check(absf(px.r - px.g) < 0.06 and absf(px.g - px.b) < 0.06, "locked achievement icon is greyscale")
	# New unlocks refresh the open achievements list immediately (e.g. toggling
	# sound off in Settings unlocks Introvert without leaving the view).
	view._handle_pointer(view._header_settings_center())
	await process_frame
	t.check(view.settings_open, "achievements view opens Settings")
	view._handle_pointer(_settings_slider_point(view.settings_overlay, "sound", 0.0))
	await process_frame
	t.check(app.achievement_service.is_unlocked("ach_introvert"), "muting sound unlocks Introvert")
	view._handle_pointer(view.settings_overlay._settings_close_center())
	await process_frame
	var live_entries: Array = view._cached_items()
	t.eq(str((live_entries[0] as Dictionary).get("key", "")), "ach_introvert", "newly unlocked achievement appears immediately in open achievements view")
	t.check(bool((live_entries[0] as Dictionary).get("unlocked", false)), "live-refreshed achievement row is unlocked")
	app._close_achievements()
	await process_frame
	t.check(app.achievements_view == null and home_view.is_processing(), "closing achievements restores home")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)


func _test_soundtrack_view() -> void:
	var base: String = "user://operator_ui_soundtrack_%d" % OS.get_process_id()
	var save_path: String = base + ".json"
	_cleanup_save_file(save_path)
	var track_paths: Array = []
	for i in range(10):
		var p: String = "%s_%d.wav" % [base, i]
		_cleanup_save_file(p)
		var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(p), FileAccess.WRITE)
		f.store_buffer(TestWav.tone_bytes(0.35, 300.0 + float(i) * 35.0))
		f.close()
		track_paths.append(p)
	var store = load("res://src/app/save_store.gd").new(save_path)
	store.load_save()
	var audio = load("res://src/app/audio_service.gd").new()
	root.add_child(audio)
	await process_frame
	audio.configure(100, 100, store)
	audio.set_music_tracks(track_paths)
	await process_frame
	await process_frame
	var view = SoundtrackView.new()
	root.add_child(view)
	view.size = Vector2(720, 1280)
	view.bind_soundtrack(audio, null, null, store, null)
	await process_frame
	await process_frame
	t.eq(view.track_count(), 10, "Soundtracker lists all cached tracks")
	t.eq(I18n.t(UiText.SOUNDTRACK_TITLE), "The Ultimate Soundtracker", "Soundtracker page title")
	t.eq(view.button_at(view._header_vault_center()), "vault", "soundtrack top menu has Vault")
	t.eq(view.button_at(view._header_levels_center()), "levels", "soundtrack top menu has Levels")
	t.eq(view.button_at(view._header_flag_center()), "language", "soundtrack top menu has flag")
	t.eq(view.button_at(view._header_about_center()), "about", "soundtrack top menu has About")
	t.eq(view.button_at(view._header_settings_center()), "settings", "soundtrack top menu has Settings")
	var levels_emitted: Array = [false]
	view.levels_requested.connect(func() -> void: levels_emitted[0] = true)
	view._handle_pointer(view._header_levels_center())
	t.check(bool(levels_emitted[0]), "soundtrack Levels menu emits navigation")
	var m: Dictionary = view._metrics()
	var player: Dictionary = m["player_layout"]
	var controls: Dictionary = player["controls"]
	for key in ["prev", "play_pause", "restart", "next"]:
		t.eq(view.button_at((controls[key] as Rect2).get_center()), "soundtrack_" + str(key), "transport button %s hit" % key)
	var eq: Dictionary = m["eq_layout"]
	t.eq(view.button_at((eq["toggle_rect"] as Rect2).get_center()), "eq_toggle", "EQ on/off button hit")
	var presets: Dictionary = eq["presets"]
	t.eq(view.button_at((presets["jazz"] as Rect2).get_center()), "preset:jazz", "Jazz preset button hit")
	var counts_before: Dictionary = store.get_music_play_counts()
	view._handle_pointer((presets["jazz"] as Rect2).get_center())
	t.check(audio.eq_enabled() and audio.eq_preset() == "jazz", "tapping Jazz enables and selects preset")
	view._handle_pointer((eq["toggle_rect"] as Rect2).get_center())
	t.check(not audio.eq_enabled(), "EQ toggle turns off")
	view._handle_pointer((eq["toggle_rect"] as Rect2).get_center())
	t.check(audio.eq_enabled(), "EQ toggle turns back on")
	view._handle_pointer((controls["play_pause"] as Rect2).get_center())
	t.check(audio.is_music_paused(), "play/pause button pauses music")
	view._handle_pointer((controls["play_pause"] as Rect2).get_center())
	t.check(not audio.is_music_paused(), "play/pause button resumes music")
	view._handle_pointer((controls["next"] as Rect2).get_center())
	var after_next: int = audio.current_music_track_index()
	view._handle_pointer((controls["prev"] as Rect2).get_center())
	t.check(audio.current_music_track_index() != after_next, "previous steps back to a different track")
	view._handle_pointer((controls["restart"] as Rect2).get_center())
	t.check(audio.music_playback_position() < 0.5, "restart starts current track near beginning")
	t.eq(store.get_music_play_counts(), counts_before, "Soundtracker transport does not change played counts")
	t.check(view.max_scroll() > 0.0, "playlist is scrollable with many tracks")
	var list_rect: Rect2 = m["list_rect"]
	var pl: Dictionary = m["playlist_layout"]
	var first_point: Vector2 = list_rect.position + Vector2(list_rect.size.x * 0.5, float(pl["row_h"]) * 0.5)
	t.eq(view.button_at(first_point), "track:0", "playlist row tap hit")
	view._handle_pointer(first_point)
	t.eq(audio.current_music_track_index(), 0, "tapping playlist row plays that track")
	t.eq(store.get_music_play_counts(), counts_before, "playlist tap does not change played counts")
	view.scroll_by(120.0)
	t.check(view.scroll_offset > 0.0, "playlist scrolls")
	view.scroll_by(-100000.0)
	t.eq(view.scroll_offset, 0.0, "playlist scroll clamps at top")
	var upper_point := Vector2(m["eq_rect"].get_center().x, m["eq_rect"].get_center().y)
	view._begin_scroll_press(upper_point, 1.0)
	view._update_scroll_drag(upper_point + Vector2(0.0, -90.0), 1.02)
	view._update_scroll_drag(upper_point + Vector2(0.0, -180.0), 1.04)
	view._end_scroll_press(upper_point + Vector2(0.0, -180.0), 1.06)
	t.eq(view.scroll_offset, 0.0, "drag starting on upper decks does not scroll playlist")
	t.check(not view._scroll_kinetics.active, "upper-deck drag does not start playlist inertia")
	var playlist_rect: Rect2 = m["playlist_rect"]
	var playlist_header_point := Vector2(
		playlist_rect.get_center().x,
		playlist_rect.position.y + float(pl["header_h"]) * 0.5
	)
	view._begin_scroll_press(playlist_header_point, 1.1)
	view._update_scroll_drag(playlist_header_point + Vector2(0.0, -90.0), 1.12)
	view._end_scroll_press(playlist_header_point + Vector2(0.0, -90.0), 1.13)
	t.eq(view.scroll_offset, 0.0, "drag starting on playlist header does not scroll playlist")
	var drag_start := Vector2(list_rect.get_center().x, list_rect.position.y + list_rect.size.y * 0.65)
	view._begin_scroll_press(drag_start, 2.0)
	view._update_scroll_drag(drag_start + Vector2(0.0, -90.0), 2.02)
	view._update_scroll_drag(drag_start + Vector2(0.0, -180.0), 2.04)
	view._end_scroll_press(drag_start + Vector2(0.0, -180.0), 2.06)
	t.check(view.scroll_offset > 0.0, "drag inside playlist viewport scrolls")
	t.check(view._scroll_kinetics.active, "playlist drag release starts inertia")
	view.set_scroll_offset(0.0)
	# Empty state and live track-list changes.
	audio.set_music_tracks([])
	await process_frame
	t.eq(view.track_count(), 0, "empty track list clears playlist")
	t.eq(view.max_scroll(), 0.0, "empty playlist has no scroll")
	# Visualizer delay: fresh frames stay hidden until the retro delay elapses.
	view._ensure_spectrum_history()
	view._spectrum_history_count = 0
	view._spectrum_history_write = 0
	view._spectrum_clock = 0.0
	var spectrum_frame := PackedFloat32Array()
	spectrum_frame.resize(view.SPECTRUM_BANDS)
	spectrum_frame.fill(0.0)
	spectrum_frame[0] = 1.0
	view._record_spectrum_frame(spectrum_frame, 0.10)
	t.eq(view._delayed_spectrum_slot(), -1, "visualizer holds fresh spectrum until delay elapses")
	view._record_spectrum_frame(spectrum_frame, 0.10)
	view._record_spectrum_frame(spectrum_frame, 0.10)
	t.eq(view._delayed_spectrum_slot(), -1, "visualizer still empty before configured output delay")
	view._record_spectrum_frame(spectrum_frame, 0.10)
	t.check(view._delayed_spectrum_slot() >= 0, "visualizer exposes delayed spectrum once output delay elapsed")
	view.queue_free()
	audio.queue_free()
	await process_frame
	for p_cleanup in track_paths:
		_cleanup_save_file(str(p_cleanup))
	_cleanup_save_file(save_path)

	# Home placement and overlay lifecycle in the app shell.
	var app_save: String = "user://operator_ui_soundtrack_app_%d.json" % OS.get_process_id()
	_cleanup_save_file(app_save)
	var app = await _spawn_app(app_save, "free", true)
	var home_view = app.current_view
	t.eq(home_view.button_at(home_view._home_soundtrack_center()), "home_soundtrack", "home music circle button hit")
	t.check(absf(home_view._home_soundtrack_center().x - home_view.size.x * 0.5) < 0.01, "home music button centered")
	t.check(absf(home_view._home_soundtrack_center().y - home_view._home_achievements_center().y) < 0.01, "home music shares HUD icon row height")
	var home_play_rect: Rect2 = home_view._home_play_rect()
	t.check(home_view._home_soundtrack_center().y + home_view._home_help_radius() < home_play_rect.position.y, "home HUD icon row sits above Press button")
	t.check(absf(home_view._home_help_center().x - home_view.size.x * 0.5) < 0.01, "home help remains centered below Press")
	t.check(home_view._home_help_center().y - home_view._home_help_radius() > home_play_rect.end.y, "home help sits below Press button")
	home_view._handle_pointer(home_view._home_soundtrack_center())
	await process_frame
	t.check(app.soundtrack_view != null, "home music button opens soundtrack overlay")
	t.check(not home_view.is_processing(), "home processing paused under soundtrack overlay")
	app._close_soundtrack()
	await process_frame
	t.check(app.soundtrack_view == null and home_view.is_processing(), "closing soundtrack restores home")
	I18n.apply_language("en")
	await _free_screen(app, true)
	_cleanup_save_file(app_save)


func _test_level_select_and_progression() -> void:
	var save_path: String = "user://operator_ui_m4_select_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path)
	var select_view = app.current_view
	t.check(select_view != null, "app starts on level select screen")
	t.check(app.catalog != null and app.current_view != null, "app starts with catalog and explorer view")
	t.eq(select_view.vault_mode, false, "level select main mode")
	t.eq(select_view.card_count(), app.catalog.count(), "level select shows all campaign cards")
	t.eq(str(select_view.display_entry(0)["id"]), "level-0001", "first card is level-0001")
	t.eq(str(select_view.display_entry(1)["id"]), "level-0002", "second card is level-0002")
	t.check(app.progression.is_unlocked("level-0001"), "first level unlocked on select")
	t.check(not app.progression.is_unlocked("level-0002"), "second level locked initially")
	var common_count: int = 0
	for ci in range(app.catalog.count()):
		if str(app.catalog.level_entry_at(ci).get("tier", "")) == "common":
			common_count += 1
	t.check(select_view.tier_entry_count() == common_count, "Common category holds all common levels")
	t.check(select_view._header_vault_center().y > float(select_view._metrics()["title_h"]), "level select menu sits below title line")
	# Persistent top bar: Vault top-left, Levels, About, Settings; no demo icon.
	t.eq(select_view.button_at(select_view._header_vault_center()), "vault", "level select Vault top-left hit")
	t.eq(select_view.button_at(select_view._header_levels_center()), "levels", "level select Levels hit")
	t.eq(select_view.button_at(select_view._header_about_center()), "about", "level select About hit")
	t.eq(select_view.button_at(select_view._header_settings_center()), "settings", "level select Settings top-right hit")
	t.eq(select_view.button_at(select_view._header_flag_center()), "language", "level select language flag hit")
	t.check(not select_view.has_method("_header_demo_center"), "no demo play icon in level select top bar")
	t.check(select_view._header_vault_center().x < select_view._header_levels_center().x and select_view._header_levels_center().x < select_view._header_flag_center().x and select_view._header_flag_center().x < select_view._header_about_center().x and select_view._header_about_center().x < select_view._header_settings_center().x, "level select top bar order Vault / Levels / Flag / About / Settings")
	t.check(absf(select_view._header_flag_center().x - select_view.size.x * 0.5) < 0.01, "level select language flag centered")
	# Settings is available from level select too.
	select_view._handle_pointer(select_view._header_settings_center())
	t.check(select_view.settings_open, "level select opens settings")
	t.check(select_view.settings_overlay != null and select_view.settings_overlay.visible, "level select settings overlay visible")
	var select_sound_three_tenths: Vector2 = _settings_slider_point(select_view.settings_overlay, "sound", 0.3)
	t.eq(select_view.button_at(select_sound_three_tenths), "settings_sound", "level select settings sound slider hit")
	select_view._handle_pointer(select_sound_three_tenths)
	t.eq(int(app.save_store.get_settings().get("soundVolume", -1)), 30, "level select sound volume saved")
	select_view._handle_pointer(_settings_slider_point(select_view.settings_overlay, "sound", 1.0))
	t.eq(int(app.save_store.get_settings().get("soundVolume", -1)), 100, "level select sound volume restored")
	var select_font_tiny: Vector2 = _settings_slider_point(select_view.settings_overlay, "font", 0.0)
	t.eq(select_view.button_at(select_font_tiny), "settings_font_size", "level select font size slider hit")
	select_view._handle_pointer(select_font_tiny)
	t.check(is_equal_approx(Fonts.FONT_SCALE, 0.694), "level select font slider applies Tiny")
	t.check(is_equal_approx(float(app.save_store.get_settings().get("fontScale", -1.0)), 0.694), "level select font scale saved")
	select_view._handle_pointer(_settings_slider_point(select_view.settings_overlay, "font", 0.5))
	t.check(is_equal_approx(Fonts.FONT_SCALE, 1.0), "level select font slider restores Normal")
	select_view._handle_pointer(select_view.settings_overlay._settings_close_center())
	t.check(not select_view.settings_open, "level select settings closes")
	# About now has its own top-bar button and closes as a modal.
	select_view._handle_pointer(select_view._header_about_center())
	t.check(select_view.settings_open and select_view.settings_overlay.mode == UI.ABOUT, "level select About page opens")
	t.eq(select_view.button_at(select_view.settings_overlay._about_close_rect().get_center()), "about_close", "About page Close hit")
	var select_godot_license: Vector2 = select_view.settings_overlay._about_godot_license_rect().get_center()
	var select_other_licenses: Vector2 = select_view.settings_overlay._about_other_licenses_rect().get_center()
	select_view._handle_pointer(select_godot_license)
	t.check(select_view.settings_overlay.about_license_open and select_view.settings_overlay.about_license_kind == "godot", "level select Godot License opens")
	select_view._handle_pointer(select_view.settings_overlay._about_license_close_rect().get_center())
	t.check(not select_view.settings_overlay.about_license_open and select_view.settings_open, "level select Godot License closes back to About")
	select_view._handle_pointer(select_other_licenses)
	t.check(select_view.settings_overlay.about_license_open and select_view.settings_overlay.about_license_kind == "other", "level select Other Licenses opens")
	select_view._handle_pointer(select_view.settings_overlay._about_license_close_rect().get_center())
	t.check(not select_view.settings_overlay.about_license_open, "level select Other Licenses closes back to About")
	select_view._handle_pointer(select_view.settings_overlay._about_close_rect().get_center())
	t.check(not select_view.settings_open, "About Close returns to explorer")
	# Locked card tap does nothing.
	select_view._handle_pointer(select_view.card_rect_for_index(1).get_center())
	await process_frame
	t.check(app.current_view == select_view, "locked card tap does not open level")
	# Tap first card shows an animated spinner over that card while loading,
	# then opens the level screen (no separate loading transition screen).
	t.check(not ResourceLoader.exists("res://src/presentation/loading_view.gd"), "loading transition screen removed")
	var selected_card_center: Vector2 = select_view.card_rect_for_index(0).get_center()
	select_view._handle_pointer(selected_card_center)
	t.eq(select_view.loading_level_id, "level-0001", "selected level card spinner active while loading")
	t.eq(select_view.button_at(selected_card_center), "", "loading spinner blocks further card selection")
	var spin_before: float = select_view._loading_spinner_phase
	select_view._process(0.1)
	t.check(select_view._loading_spinner_phase != spin_before, "selected level spinner animates")
	var spin_across_frames: float = select_view._loading_spinner_phase
	await process_frame
	await process_frame
	t.check(app.level_screen == null and select_view.loading_level_id == "level-0001",
		"level build yields frames while loading spinner stays visible")
	t.check(select_view._loading_spinner_phase != spin_across_frames,
		"selected level spinner animates across level build frames")
	await _wait_level_screen(app)
	t.check(app.current_view is Control and app.level_screen != null, "unlocked card opens level screen")
	t.eq(app.active_level_id, "level-0001", "active level id set")
	t.check(app.level_screen.level_path.ends_with("level-0001.json"), "active level path opened")
	t.eq(app.level_screen.mode, UI.READY, "opened level READY")
	t.check(app.level_screen.vault_available, "unsolved level vault button available")
	var level_screen = app.level_screen
	level_screen.instant_animations = true
	await _play_witness(level_screen)
	t.eq(level_screen.mode, UI.WON, "level-0001 wins")
	t.eq(level_screen.next_level_id, "level-0002", "Next Level set after clean win")
	t.check(level_screen.overlay_view.next_available, "win panel Next button available")
	t.check(not level_screen.vault_available, "solved level vault button disabled")
	var win_panel: Rect2 = level_screen.overlay_view._win_panel_rect()
	var next_center: Vector2 = level_screen.overlay_view._win_next_center(win_panel)
	t.eq(level_screen.overlay_view.button_at(next_center), "next", "win Next hit area")
	level_screen._handle_pointer(next_center)
	await _wait_level_screen(app)
	t.eq(app.active_level_id, "level-0002", "Next Level opens level-0002")
	t.check(app.level_screen != null and app.level_screen.mode == UI.READY, "next level READY")
	# Forfeit from READY returns to level select with no score.
	var screen2 = app.level_screen
	screen2.instant_animations = true
	var legal2: Array[String] = Core.legal_actions(screen2.level, screen2.state)
	await screen2.request_dispatch(legal2[0])
	t.check(screen2.run_timer.is_started(), "dispatch starts timer before forfeit")
	screen2._on_back_pressed()
	t.eq(screen2.mode, UI.CONFIRM_FORFEIT, "back opens confirm on level screen")
	screen2._confirm_forfeit()
	await process_frame
	t.check(app.current_view != null and not (app.current_view is Control and app.current_view == screen2), "forfeit returns to level select")
	t.eq(app.active_level_id, "", "active level cleared on select")
	var select2 = app.current_view
	t.eq(select2.card_count(), app.catalog.count(), "explorer still shows all levels")
	t.check(app.progression.is_solved("level-0001"), "level-0001 remains solved after forfeit")
	t.check(app.save_store.has_level_record(app.catalog.level_hash("level-0001")), "win saved under contentHash")
	t.check(not app.save_store.has_level_record("level-0001"), "win not saved under level id/file name")
	t.check(app.progression.is_unlocked("level-0002"), "level-0002 unlocked after win")
	t.check(not app.progression.is_solved("level-0002"), "forfeited level-0002 not solved")
	t.check(app.progression.best_score("level-0001") > 0, "best score recorded for solved level")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)


func _test_level_select_scrolling() -> void:
	var save_path: String = "user://operator_ui_scroll_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path)
	var select_view = app.current_view
	t.check(not select_view.has_method("page_count"), "level explorer pagination removed")
	t.check(not select_view.has_method("change_page"), "level explorer has no page turner")
	t.eq(select_view.selected_tier, "common", "fresh explorer opens Common tier")
	var next_initial: Dictionary = select_view._next_playable_entry_in_tier("common")
	t.eq(str(next_initial.get("id", "")), "level-0001", "fresh tier next playable is level-0001")
	t.eq(float(select_view.scroll_offset), 0.0, "fresh explorer top aligned")

	# Auto-focus deep next-playable card in a scrollable tier.
	var synthetic: Array = []
	for i in range(30):
		var lid: String = "locked-synth-%d" % i
		if i == 22:
			lid = "level-0001"
		synthetic.append({
			"id": lid, "tier": "common", "index": i,
			"touristCount": 1, "vehicleCount": 1,
		})
	select_view._entries = synthetic
	select_view.selected_tier = "common"
	select_view.set_scroll_offset(0.0)
	t.check(select_view.max_scroll() > 0.0, "multi-row tier scrolls when taller than viewport")
	select_view._focus_next_playable_in_tier(true)
	t.check(select_view.scroll_offset > 0.0, "next playable deep in tier scrolls into view")
	var focus_rect: Rect2 = select_view.card_rect_for_index(22)
	var sm: Dictionary = select_view._metrics()
	var grid_top: float = float(sm["grid_y"])
	var grid_bottom: float = grid_top + float(sm["grid_h"])
	t.check(focus_rect.position.y >= grid_top - 0.01 and focus_rect.end.y <= grid_bottom + 0.01,
		"focused next-playable card fully inside scroll viewport")
	# Scroll range, drag scrolling, and category reselection refocus.
	select_view.set_scroll_offset(99999.0)
	t.check(is_equal_approx(select_view.scroll_offset, select_view.max_scroll()), "scroll clamps to content bottom")
	select_view.set_scroll_offset(0.0)
	select_view._begin_scroll_press(Vector2(300.0, 500.0))
	select_view._update_scroll_drag(Vector2(300.0, 350.0))
	select_view._end_scroll_press(Vector2(300.0, 350.0))
	t.check(select_view.scroll_offset > 100.0, "vertical drag scrolls the grid")
	select_view.set_scroll_offset(0.0)
	select_view._begin_scroll_press(Vector2(300.0, 500.0), 1.0)
	select_view._update_scroll_drag(Vector2(300.0, 400.0), 1.02)
	select_view._update_scroll_drag(Vector2(300.0, 300.0), 1.04)
	select_view._end_scroll_press(Vector2(300.0, 300.0), 1.06)
	var explorer_fling_start: float = select_view.scroll_offset
	t.check(select_view._scroll_kinetics.active, "explorer drag release starts inertia")
	select_view._process(0.05)
	t.check(select_view.scroll_offset > explorer_fling_start, "explorer inertia continues after release")
	for i in range(80):
		select_view._process(0.05)
	t.check(not select_view._scroll_kinetics.active, "explorer inertia decays to a stop")
	t.check(select_view.scroll_offset <= select_view.max_scroll() + 0.01, "explorer inertia stays within content bounds")
	select_view.select_tier("common")
	t.check(select_view.scroll_offset > 0.0, "reselecting tier scrolls next playable into view")
	t.check(not select_view.has_method("_draw_scrollbar"), "level explorer has no drawn scrollbar")
	select_view._entries = []  # avoid touching synthetic entries during free
	await _free_screen(app, true)
	_cleanup_save_file(save_path)

	# Tapping the level selector from a level keeps the played level's tier
	# instead of jumping to the lowest category, and focuses next playable.
	var save_path_tier: String = "user://operator_ui_scroll_played_tier_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path_tier)
	var app_tier = await _spawn_app(save_path_tier)
	var select_tier_view = app_tier.current_view
	var first_uncommon_id_for_open: String = ""
	for ci_t in range(app_tier.catalog.count()):
		var ce_t: Dictionary = app_tier.catalog.level_entry_at(ci_t)
		if str(ce_t.get("tier", "")) == "uncommon":
			first_uncommon_id_for_open = str(ce_t["id"])
			break
	t.check(first_uncommon_id_for_open != "", "free catalog has an uncommon level")
	select_tier_view.select_tier("uncommon")
	var uncommon_index: int = -1
	for ci_u in range(app_tier.catalog.count()):
		if str(app_tier.catalog.level_entry_at(ci_u).get("id", "")) == first_uncommon_id_for_open:
			uncommon_index = ci_u
			break
	t.check(uncommon_index >= 0, "uncommon level found in catalog")
	select_tier_view._handle_pointer(select_tier_view.card_rect_for_index(0).get_center())
	await _wait_level_screen(app_tier)
	t.eq(app_tier.active_level_id, first_uncommon_id_for_open, "opened uncommon level for tier return test")
	app_tier.level_screen._handle_levels_button()
	await process_frame
	var select_after_tier = app_tier.current_view
	t.check(select_after_tier != null and select_after_tier != app_tier.level_screen, "levels button returns to explorer")
	t.eq(select_after_tier.selected_tier, "uncommon", "explorer keeps played level's tier")
	var focused_entry: Dictionary = select_after_tier._next_playable_entry_in_tier("uncommon")
	t.eq(str(focused_entry.get("id", "")), first_uncommon_id_for_open, "next playable in played tier selected")
	var focused_rect: Rect2 = select_after_tier.card_rect_for_index(0)
	t.check(focused_rect.position.y >= float(select_after_tier._metrics()["grid_y"]) - 0.01,
		"next playable in played tier is in view")
	await _free_screen(app_tier, true)
	_cleanup_save_file(save_path_tier)

	# Opening the explorer after finishing Common selects the tier containing
	# the next playable level (first Uncommon level).
	var save_path2: String = "user://operator_ui_scroll_next_tier_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path2)
	var catalog = load("res://src/app/level_catalog.gd").new("free")
	var store = load("res://src/app/save_store.gd").new(save_path2)
	store.load_save()
	for ci2 in range(catalog.count()):
		var ce: Dictionary = catalog.level_entry_at(ci2)
		if str(ce.get("tier", "")) == "common":
			store.record_win(catalog.level_hash(str(ce["id"])), 1000, 2, 2, false)
	var app2 = await _spawn_app(save_path2, "free")
	var select_next = app2.current_view
	t.eq(select_next.selected_tier, "uncommon", "explorer auto-selects tier containing next playable level")
	var next_entry: Dictionary = select_next._next_playable_entry_in_tier("uncommon")
	var first_uncommon_id: String = ""
	for ci3 in range(catalog.count()):
		var ce3: Dictionary = catalog.level_entry_at(ci3)
		if str(ce3.get("tier", "")) == "uncommon":
			first_uncommon_id = str(ce3["id"])
			break
	t.eq(str(next_entry.get("id", "")), first_uncommon_id, "next playable after finished tier is first uncommon level")
	var next_rect: Rect2 = select_next.card_rect_for_index(0)
	t.check(next_rect.position.y >= float(select_next._metrics()["grid_y"]) - 0.01,
		"auto-selected next level is in view")
	await _free_screen(app2, true)
	_cleanup_save_file(save_path2)
	_cleanup_save_file(save_path)


func _test_vault_flow() -> void:
	var save_path: String = "user://operator_ui_m4_vault_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path)
	var select_view = app.current_view
	# Open level-0001 and Vault from READY.
	select_view._handle_pointer(select_view.card_rect_for_index(0).get_center())
	await _wait_level_screen(app)
	var screen = app.level_screen
	screen.instant_animations = true
	t.eq(app.active_level_id, "level-0001", "vault test opens level-0001")
	var vault_center: Vector2 = screen.overlay_view._hud_vault_center()
	t.eq(screen.overlay_view.button_at(vault_center), "vault", "READY HUD vault hit area")
	var legal_v: Array[String] = Core.legal_actions(screen.level, screen.state)
	await screen.request_dispatch(legal_v[0])
	t.check(screen.run_timer.is_started(), "timer running before vault")
	var mode_before_vault: String = screen.mode
	screen._handle_pointer(vault_center)
	t.eq(screen.mode, UI.CONFIRM_VAULT, "Vault tap opens forfeit warning")
	t.eq(screen.overlay_view.mode, UI.CONFIRM_VAULT, "Vault warning overlay shown")
	t.check(I18n.t(UiText.VAULT_WARNING).contains("forfeit"), "Vault warning explains forfeiture")
	t.check(screen.run_timer.is_paused(), "Vault warning pauses timer")
	var cv_layout: Dictionary = screen.overlay_view._panel_button_layout(screen.overlay_view._confirm_vault_panel_rect())
	t.eq(screen.overlay_view.button_at(cv_layout["left_center"]), "cancel_vault", "Vault warning Cancel hit")
	t.eq(screen.overlay_view.button_at(cv_layout["right_center"]), "confirm_vault", "Vault warning Enter Vault hit")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_vault_center()), "vault", "top-bar Vault active in vault warning")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_restart_center()), "restart", "top-bar Restart active in vault warning")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_settings_center()), "settings", "top-bar Settings active in vault warning")
	screen._handle_pointer(cv_layout["left_center"])
	t.eq(screen.mode, mode_before_vault, "Cancel Vault warning returns to prior mode")
	t.check(screen.run_timer.is_running(), "Cancel Vault warning resumes timer")
	# Top-left Vault opens the Vault screen (forfeits run, no vaulting).
	screen._handle_pointer(vault_center)
	screen._handle_pointer(screen.overlay_view._panel_button_layout(screen.overlay_view._confirm_vault_panel_rect())["right_center"])
	await process_frame
	t.check(app.current_view != null and app.active_level_id == "", "Vault icon exits active level")
	t.check(app.current_view.vault_mode, "top-left Vault opens vaulted levels screen")
	t.check(not app.progression.is_vaulted("level-0001"), "top-left Vault does not vault current level")
	t.check(not app.progression.is_solved("level-0001"), "top-left Vault does not solve level")
	t.eq(app.progression.vault_count(), 0, "Vault count stays 0 when browsing Vault")
	t.eq(app.current_view.card_count(), 0, "Vault screen empty before vaulting")
	app.current_view._handle_pointer(app.current_view._header_levels_center())
	await process_frame
	var select_back = app.current_view
	t.eq(select_back.vault_mode, false, "Levels returns to main select")
	t.eq(select_back.card_count(), app.catalog.count(), "explorer shows all levels")
	# Vault-door image on the level page sends the current level into Vault.
	app._open_level("level-0001")
	await _wait_level_screen(app)
	var door_screen = app.level_screen
	door_screen.instant_animations = true
	var queue_rect: Rect2 = door_screen.board_view.layout_metrics()["queue_rect"]
	var door_rect: Rect2 = door_screen.board_view.vault_door_rect()
	var door_center: Vector2 = door_rect.get_center()
	t.check(queue_rect.encloses(door_rect), "vault door sits in upper queue area")
	t.check(door_screen._vault_door_at(door_center), "vault door is an interactive hit target")
	t.check(not door_screen.board_view.frank_billboard_rect().intersects(door_rect), "vault door does not overlap Frank billboard")
	var legal_door: Array[String] = Core.legal_actions(door_screen.level, door_screen.state)
	await door_screen.request_dispatch(legal_door[0])
	t.check(door_screen.run_timer.is_started(), "timer running before vault-door tap")
	door_screen._handle_pointer(door_center)
	t.eq(door_screen.mode, UI.CONFIRM_VAULT, "vault-door tap opens forfeit warning")
	t.check(door_screen.run_timer.is_paused(), "vault-door warning pauses timer")
	var door_cv_layout: Dictionary = door_screen.overlay_view._panel_button_layout(door_screen.overlay_view._confirm_vault_panel_rect())
	door_screen._handle_pointer(door_cv_layout["left_center"])
	t.check(door_screen.run_timer.is_running(), "cancel vault-door warning resumes timer")
	door_screen._handle_pointer(door_center)
	door_screen._handle_pointer(door_screen.overlay_view._panel_button_layout(door_screen.overlay_view._confirm_vault_panel_rect())["right_center"])
	await _wait_level_screen(app)
	t.check(app.active_level_id == "level-0002", "vault door loads next level in board view")
	t.check(app.current_view != null and app.current_view == app.level_screen, "vault door does not open Vault screen")
	t.check(app.progression.is_vaulted("level-0001"), "vault door marks level vaulted")
	t.check(not app.progression.is_solved("level-0001"), "vault door does not solve level")
	t.eq(app.progression.vault_count(), 1, "vault count 1")
	t.eq(app.level_screen.overlay_view.vault_count, 1, "vault count bubble visible on next level")
	# Top-left Vault on READY/resolved opens Vault screen directly (no timer running).
	var next_screen = app.level_screen
	next_screen._handle_pointer(next_screen.overlay_view._hud_vault_center())
	await process_frame
	var vault_view = app.current_view
	t.eq(vault_view.vault_mode, true, "top-left Vault opens vaulted levels screen directly")
	t.eq(vault_view.card_count(), 1, "vault screen lists vaulted level")
	t.eq(str(vault_view.display_entry(0)["id"]), "level-0001", "vault card is level-0001")
	t.eq(vault_view.button_at(vault_view._header_vault_center()), "vault", "Vault screen Vault top-left hit")
	t.eq(vault_view.button_at(vault_view._header_levels_center()), "levels", "Vault screen Levels button hit")
	t.eq(vault_view.button_at(vault_view._header_settings_center()), "settings", "Vault screen Settings top-right hit")
	# Vault icon keeps the Vault (vaulted levels) open; Levels goes to level select.
	vault_view._handle_pointer(vault_view._header_vault_center())
	await process_frame
	t.eq(app.current_view.vault_mode, true, "Vault icon stays in vaulted levels screen")
	app.current_view._handle_pointer(app.current_view._header_levels_center())
	await process_frame
	var select2 = app.current_view
	t.eq(select2.vault_mode, false, "Levels button returns from Vault to level select")
	t.eq(select2.card_count(), app.catalog.count(), "explorer keeps vaulted level visible")
	var vaulted_card_index: int = -1
	var page_entries: Array = select2.tier_entries()
	for i in range(page_entries.size()):
		if str(page_entries[i]["id"]) == "level-0001":
			vaulted_card_index = i
	t.check(vaulted_card_index >= 0, "vaulted level shown in explorer category")
	if vaulted_card_index >= 0:
		select2._handle_pointer(select2.card_rect_for_index(vaulted_card_index).get_center())
		await process_frame
		t.check(app.current_view == select2 and app.level_screen == null, "vaulted explorer card is not selectable")
	t.check(select2.button_at(select2._header_vault_center()) == "vault", "level select vault icon hit")
	t.eq(select2.button_at(select2._header_levels_center()), "levels", "level select Levels icon hit")
	select2._handle_pointer(select2._header_vault_center())
	await process_frame
	vault_view = app.current_view
	t.eq(vault_view.vault_mode, true, "Vault icon opens vaulted levels")
	vault_view._handle_pointer(vault_view.card_rect_for_index(0).get_center())
	await _wait_level_screen(app)
	t.eq(app.active_level_id, "level-0001", "vault card opens level")
	var screen2 = app.level_screen
	screen2.instant_animations = true
	t.check(screen2.vault_available, "vaulted unsolved level still can be vaulted/replayed")
	# Win from Vault: marks solved, removes from Vault, unlocks next.
	await _play_witness(screen2)
	t.eq(screen2.mode, UI.WON, "vault replay reaches win")
	t.check(app.progression.is_solved("level-0001"), "winning from vault solves level")
	t.check(not app.progression.is_vaulted("level-0001"), "winning from vault removes vault flag")
	t.eq(app.progression.vault_count(), 0, "vault count clears after solve")
	t.eq(screen2.next_level_id, "level-0002", "next level after vault solve")
	screen2._on_back_pressed()
	await process_frame
	t.check(app.current_view != null and app.active_level_id == "", "win back returns to level select")
	var select3 = app.current_view
	t.eq(select3.card_count(), app.catalog.count(), "solved vaulted level back in explorer")
	# Vault from fail overlay on a doomed branch (pick a current shipped level
	# with a losing opening move dynamically).
	var doomed: Dictionary = _find_doomed_catalog_action(app)
	t.check(not doomed.is_empty(), "found a shipped level with a losing opening move")
	var doomed_id: String = str(doomed.get("id", ""))
	var doomed_actions: Array = doomed.get("actions", [])
	var doomed_next_id: String = str(doomed.get("next_id", ""))
	app._open_level(doomed_id)
	await _wait_level_screen(app)
	var fail_screen = app.level_screen
	fail_screen.instant_animations = true
	t.check(fail_screen != null, "opened doomed level for fail vault test")
	for doomed_vid in doomed_actions:
		if fail_screen.mode != UI.READY:
			break
		await fail_screen.request_dispatch(str(doomed_vid))
	t.eq(fail_screen.mode, UI.DOOMED_LOSS, "doomed level losing sequence reaches early doom at full parking")
	var fail_door_center: Vector2 = fail_screen.board_view.vault_door_rect().get_center()
	t.check(fail_screen._vault_door_at(fail_door_center), "fail vault-door hit area")
	t.eq(fail_screen.overlay_view.button_at(fail_screen.overlay_view._hud_vault_center()), "vault", "fail top-bar vault active")
	fail_screen._handle_pointer(fail_door_center)
	await _wait_level_screen(app)
	t.eq(app.active_level_id, doomed_next_id, "vault from fail loads next level")
	t.check(app.current_view != null and app.current_view == app.level_screen, "fail vault does not open Vault screen")
	t.check(app.progression.is_vaulted(doomed_id), "fail-overlay vault sets vaulted")
	t.check(not app.progression.is_solved(doomed_id), "fail-overlay vault not solved")
	t.eq(app.progression.vault_count(), 1, "vaulted fail level counted")
	# Top-bar Vault remains active during RESOLVING/AUTO_FINISHING.
	app._open_level("level-0002")
	await _wait_level_screen(app)
	var lock_screen = app.level_screen
	lock_screen.instant_animations = true
	lock_screen.mode = UI.RESOLVING
	lock_screen.overlay_view.set_mode(UI.RESOLVING)
	t.eq(lock_screen.overlay_view.button_at(lock_screen.overlay_view._hud_vault_center()), "vault", "vault HUD active while RESOLVING")
	t.check(lock_screen._vault_door_at(lock_screen.board_view.vault_door_rect().get_center()), "vault door active while RESOLVING")
	lock_screen._handle_pointer(lock_screen.board_view.vault_door_rect().get_center())
	t.eq(lock_screen.mode, UI.CONFIRM_VAULT, "vault door during RESOLVING opens warning")
	lock_screen._handle_pointer(lock_screen.overlay_view._panel_button_layout(lock_screen.overlay_view._confirm_vault_panel_rect())["right_center"])
	await _wait_level_screen(app)
	t.eq(app.active_level_id, "level-0003", "vault during RESOLVING loads next level")
	t.check(app.current_view != null and app.current_view == app.level_screen, "vault during RESOLVING stays in board view")
	t.check(app.progression.is_vaulted("level-0002"), "vault during RESOLVING marks vaulted")
	app._open_level("level-0003")
	await _wait_level_screen(app)
	var auto_screen = app.level_screen
	auto_screen.instant_animations = true
	auto_screen.mode = UI.AUTO_FINISHING
	auto_screen.overlay_view.set_mode(UI.AUTO_FINISHING)
	t.eq(auto_screen.overlay_view.button_at(auto_screen.overlay_view._hud_vault_center()), "vault", "vault HUD active while AUTO_FINISHING")
	t.check(auto_screen._vault_door_at(auto_screen.board_view.vault_door_rect().get_center()), "vault door active while AUTO_FINISHING")
	auto_screen._handle_pointer(auto_screen.board_view.vault_door_rect().get_center())
	t.eq(auto_screen.mode, UI.CONFIRM_VAULT, "vault door during AUTO_FINISHING opens warning")
	auto_screen._handle_pointer(auto_screen.overlay_view._panel_button_layout(auto_screen.overlay_view._confirm_vault_panel_rect())["right_center"])
	await _wait_level_screen(app)
	t.eq(app.active_level_id, "level-0004", "vault during AUTO_FINISHING loads next level")
	t.check(app.current_view != null and app.current_view == app.level_screen, "vault during AUTO_FINISHING stays in board view")
	t.check(app.progression.is_vaulted("level-0003"), "vault during AUTO_FINISHING marks vaulted")
	# Solved levels cannot be vaulted; top-left Vault still opens Vault screen
	# directly because no timer is running.
	app._open_level("level-0001")
	await _wait_level_screen(app)
	var solved_screen = app.level_screen
	solved_screen.instant_animations = true
	t.check(not solved_screen.vault_available, "solved replay is not vaultable")
	t.eq(solved_screen.overlay_view.button_at(solved_screen.overlay_view._hud_vault_center()), "vault", "solved replay Vault control still actionable")
	t.check(not solved_screen._vault_door_at(solved_screen.board_view.vault_door_rect().get_center()), "solved replay hides vault door hit target")
	solved_screen._handle_pointer(solved_screen.overlay_view._hud_vault_center())
	await process_frame
	t.check(app.current_view != null and app.current_view.vault_mode, "solved replay Vault opens Vault screen directly")
	t.check(app.progression.is_solved("level-0001"), "solved level remains solved")
	t.check(not app.progression.is_vaulted("level-0001"), "solved level not marked vaulted")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)

	# Animated vault path settles/reset board suction and vault state.
	var anim_path: String = "user://operator_ui_m4_vault_anim_%d.json" % OS.get_process_id()
	_cleanup_save_file(anim_path)
	var anim_screen = await _spawn_screen(Callable(), false, anim_path)
	anim_screen.animation_speed_scale = 120.0
	t.eq(anim_screen.mode, UI.READY, "animated vault screen READY")
	await anim_screen._request_vault()
	t.eq(anim_screen.mode, UI.MENU, "animated vault returns MENU when standalone")
	t.eq(anim_screen.board_view.vault_suction, 0.0, "animated vault resets board suction")
	t.eq(anim_screen.overlay_view.vault_progress, 0.0, "animated vault resets overlay progress")
	t.eq(bool(anim_screen.save_store.get_level(anim_screen.level.content_hash()).get("vaulted", false)), true, "animated vault persisted under contentHash")
	await _free_screen(anim_screen, true)
	_cleanup_save_file(anim_path)


func _test_all_vaulted_select() -> void:
	var save_path: String = "user://operator_ui_m4_allvault_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var store = load("res://src/app/save_store.gd").new(save_path)
	store.load_save()
	var catalog = load("res://src/app/level_catalog.gd").new()
	for i in range(catalog.count()):
		store.set_vaulted(catalog.level_hash(str(catalog.level_entry_at(i)["id"])), true)
	var app = await _spawn_app(save_path)
	var select_view = app.current_view
	t.eq(select_view.vault_mode, false, "all-vaulted main select still shows")
	t.eq(select_view.card_count(), app.catalog.count(), "explorer keeps all vaulted levels visible")
	t.eq(select_view.button_at(select_view._header_vault_center()), "vault", "all-vaulted vault button accessible")
	select_view._handle_pointer(select_view.card_rect_for_index(0).get_center())
	await process_frame
	t.check(app.current_view == select_view and app.level_screen == null, "vaulted cards are not selectable")
	select_view._handle_pointer(select_view._header_vault_center())
	await process_frame
	t.eq(app.current_view.vault_mode, true, "all-vaulted opens Vault screen")
	t.eq(app.current_view.card_count(), app.catalog.count(), "Vault screen lists all vaulted levels")
	t.eq(app.current_view.button_at(app.current_view._header_vault_center()), "vault", "Vault top-left hit")
	app.current_view._notification(app.current_view.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	t.eq(app.current_view.vault_mode, false, "Android Back returns from Vault to main select")
	await _free_screen(app, true)
	_cleanup_save_file(save_path)


func _test_call_frank_and_scoring() -> void:
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	var save_path: String = "user://operator_ui_m5_frank_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var screen = await _spawn_screen(clock, true, save_path)
	var level = screen.level
	var initial = Core.initial_state(level)
	var billboard: Rect2 = screen.board_view.frank_billboard_rect()
	var queue_rect: Rect2 = screen.board_view.layout_metrics()["queue_rect"]
	t.check(queue_rect.encloses(billboard), "Better Call Frank billboard sits in upper queue area")
	t.eq(screen.board_view.billboard_text, "Better Call Frank", "billboard shows localized Better Call Frank text")
	t.check(screen._frank_billboard_at(billboard.get_center()), "billboard is the Call Frank hit target")
	t.check(not screen.overlay_view.has_method("_hud_frank_center"), "no Call Frank button in top HUD")
	t.check(screen.audio_service != null, "audio service attached to level screen")
	t.check(is_equal_approx(screen.audio_service._music_player.volume_db, linear_to_db(0.30)), "default music 30% plays at linear 0.30 dB")
	t.check(is_equal_approx(screen.audio_service._sfx_players[0].volume_db, linear_to_db(0.10)), "default SFX 10% play at linear 0.10 dB")
	# Call Frank on the initial READY state via the billboard: proven winning
	# move, no state/timer change.
	var key_before: String = Core.canonical_key(level, screen.state)
	screen._handle_pointer(billboard.get_center())
	var res1: Dictionary = screen.last_frank_call
	t.check(bool(res1.get("ok", false)), "Call Frank returns a winning move on initial winnable state")
	var hinted_id: String = str(res1.get("vehicle_id", ""))
	var proven: Dictionary = Solver.next_winning_action(level, initial)
	t.eq(hinted_id, str(proven.get("vehicle_id", "")), "Frank highlights the exact solver winning bus")
	t.eq(screen.hint_calls, 1, "successful Frank call increments hint count")
	t.check(screen.current_run_assisted, "successful Frank call marks run assisted")
	t.eq(Core.canonical_key(level, screen.state), key_before, "Frank call never mutates state")
	t.check(not screen.run_timer.is_started(), "Frank call never starts timer")
	t.check(screen.overlay_view.frank_visible, "angry Frank face/quip shown")
	t.check(screen.overlay_view.frank_quip != "", "Frank returns a localized quip")
	var first_quip: String = screen.overlay_view.frank_quip
	t.check(screen._vehicle_views[hinted_id].hint_active, "exact garage bus highlighted")
	var highlighted_count: int = 0
	for vid in screen._vehicle_views.keys():
		if screen._vehicle_views[vid].hint_active:
			highlighted_count += 1
	t.eq(highlighted_count, 1, "only one bus highlighted by Frank")
	# Frank quip bubble sizes itself to the wrapped string content; all current
	# localized quips fit without clipping on the portrait screen width.
	var phone_overlay = OverlayView.new()
	phone_overlay.size = Vector2(720.0, 1280.0)
	phone_overlay.show_frank_quip("You again?")
	var short_quip_layout: Dictionary = phone_overlay.frank_quip_metrics()
	phone_overlay.show_frank_quip("Du hast Glück, dass ich gerade zwischen zwei Karotten stecke.")
	var long_quip_layout: Dictionary = phone_overlay.frank_quip_metrics()
	t.check((long_quip_layout["bubble_rect"] as Rect2).size.x > (short_quip_layout["bubble_rect"] as Rect2).size.x, "Frank quip bubble widens for longer German text")
	t.check((long_quip_layout["lines"] as Array).size() > (short_quip_layout["lines"] as Array).size(), "Frank quip wraps longer German text")
	for quip_lang in ["en", "de", "es"]:
		var localized_quips = FrankQuips.new(FrankQuips.DEFAULT_PATH, quip_lang)
		for qi in range(localized_quips.count()):
			phone_overlay.show_frank_quip(localized_quips.quip_at(qi))
			var qm: Dictionary = phone_overlay.frank_quip_metrics()
			var q_bubble: Rect2 = qm["bubble_rect"]
			var q_text_rect: Rect2 = qm["text_rect"]
			var q_font: Font = qm["font"]
			var q_font_size: int = int(qm["font_size"])
			t.check(q_bubble.position.x >= 0.0 and q_bubble.end.x <= phone_overlay.size.x + 0.5, "%s quip %d bubble fits screen width" % [quip_lang, qi])
			t.check(q_text_rect.size.x > 20.0 and q_bubble.encloses(q_text_rect), "%s quip %d text area fits bubble" % [quip_lang, qi])
			t.check((qm["lines"] as Array).size() >= 1, "%s quip %d has wrapped lines" % [quip_lang, qi])
			for q_line in qm["lines"]:
				t.check(q_font.get_string_size(str(q_line), HORIZONTAL_ALIGNMENT_LEFT, -1, q_font_size).x <= q_text_rect.size.x + 0.5, "%s quip %d line fits text area" % [quip_lang, qi])
	phone_overlay.free()
	screen.overlay_view.show_frank_quip(first_quip)
	# Repeat call increments count, rotates quip, still no state/timer change.
	var res2: Dictionary = screen.request_hint()
	t.check(bool(res2.get("ok", false)), "repeat Frank call still returns winning move")
	t.eq(screen.hint_calls, 2, "repeat Frank call increments hint count again")
	t.check(str(res2.get("quip", "")) != first_quip, "Frank quips rotate")
	t.eq(Core.canonical_key(level, screen.state), key_before, "repeat Frank call never mutates state")
	t.check(not screen.run_timer.is_started(), "repeat Frank call never starts timer")
	# Dispatching a move clears the highlight/quip, starts timer, and Frank does
	# not pause a running timer.
	await screen.request_dispatch(hinted_id)
	t.check(not screen._vehicle_views[hinted_id].hint_active, "dispatch clears Frank highlight")
	t.check(not screen.overlay_view.frank_visible, "dispatch hides Frank quip")
	now[0] += 100
	t.eq(screen.run_timer.elapsed_ms(), 100, "timer starts on legal dispatch")
	if screen.mode == UI.READY:
		var res3: Dictionary = screen.request_hint()
		t.check(bool(res3.get("ok", false)), "Frank call works on later READY state")
		t.eq(screen.hint_calls, 3, "later Frank call increments count")
		now[0] += 50
		t.check(screen.run_timer.is_running(), "Frank call does not pause hidden timer")
		t.eq(screen.run_timer.elapsed_ms(), 150, "timer keeps advancing during Frank quip")
		var next_vid: String = str(res3.get("vehicle_id", ""))
		await screen.request_dispatch(next_vid)
	# Finish the run via exact witness from the current state.
	var rest: Array[String] = Solver.witness(level, screen.state)
	for raw_vid in rest:
		if screen.mode != UI.READY:
			break
		now[0] += 100
		await screen.request_dispatch(str(raw_vid))
	t.eq(screen.mode, UI.WON, "hinted run reaches win")
	t.check(screen.score_breakdown.get("assisted", false), "win breakdown marks assisted")
	t.eq(int(screen.score_breakdown.get("scoreVersion", 0)), 3, "win breakdown uses scoreVersion 3")
	t.eq(int(screen.score_breakdown.get("baseScore", 0)), 4712, "ui-flow-level exact composite base score 4712")
	var clean_score: int = int(screen.score_breakdown.get("cleanScore", 0))
	var penalty: int = int(screen.score_breakdown.get("hintPenalty", 0))
	t.eq(penalty, int(floor(float(clean_score * 10) / 100.0)), "hint penalty is 10% of clean score (floored)")
	t.eq(int(screen.score_breakdown.get("finalScore", -1)), max(0, clean_score - 3 * penalty), "linear hint penalty final score")
	t.check(int(screen.score_breakdown.get("finalScore", 0)) <= clean_score, "hinted score never exceeds clean score")
	t.check(screen.current_run_assisted, "run remains assisted")
	t.eq(bool(screen.level_record.get("solved", false)), true, "hinted win marks solved")
	t.eq(bool(screen.level_record.get("solvedClean", false)), false, "hinted-only win not solvedClean")
	t.check(screen.level_record.get("bestCleanScore") == null, "hinted-only win leaves clean best empty")
	t.eq(int(screen.level_record.get("bestHintedScore", -1)), int(screen.score_breakdown.get("finalScore", 0)), "hinted best stored separately")
	t.eq(int(screen.overlay_view.result_breakdown.get("finalScore", -1)), int(screen.score_breakdown.get("finalScore", -1)), "overlay receives score breakdown")
	# Restart resets hint count; clean win stores clean best and ranks above hinted.
	screen._restart_level()
	await process_frame
	t.eq(screen.hint_calls, 0, "restart resets hint count")
	t.check(not screen.current_run_assisted, "restart resets assisted flag")
	now[0] = 0
	for vid2 in ["v0", "v1", "v2", "v4", "v5"]:
		now[0] += 100
		await screen.request_dispatch(vid2)
	t.eq(screen.mode, UI.WON, "clean run reaches win")
	t.check(not bool(screen.score_breakdown.get("assisted", true)), "clean run not assisted")
	t.eq(int(screen.score_breakdown.get("hintCalls", -1)), 0, "clean run zero hint calls")
	t.eq(int(screen.score_breakdown.get("finalScore", 0)), int(screen.score_breakdown.get("cleanScore", -1)), "clean final equals clean score")
	t.check(int(screen.score_breakdown.get("cleanScore", 0)) > int(screen.level_record.get("bestHintedScore", 0)), "clean score ranks above hinted score")
	t.eq(int(screen.level_record.get("bestScore", 0)), int(screen.score_breakdown.get("cleanScore", 0)), "headline best prefers clean score")
	t.eq(bool(screen.level_record.get("solvedClean", false)), true, "clean win sets solvedClean")
	# No-winning-move state: no highlight and no charge.
	var bad: RefCounted = null
	var st0 = Core.initial_state(level)
	var r0 = Core.apply_action(level, st0, "v0")
	var r1 = Core.apply_action(level, r0.state_after, "v3")
	t.eq(r1.outcome, GameState.OUTCOME_DOOMED_LOSS, "fixture doomed branch for Frank no-charge test")
	bad = r1.state_after
	screen._restart_level()
	await process_frame
	screen.mode = UI.READY
	screen._apply_state_to_view(bad)
	screen.mode = UI.READY
	screen.run_outcome = GameState.OUTCOME_ONGOING
	screen.overlay_view.set_mode(UI.READY)
	var charges_before: int = screen.hint_calls
	var res_bad: Dictionary = screen.request_hint()
	t.check(not bool(res_bad.get("ok", true)), "Frank returns no move on unwinnable state")
	t.eq(screen.hint_calls, charges_before, "Frank charges no hint when no winning move exists")
	t.check(not screen.current_run_assisted, "no-charge Frank call does not mark assisted")
	var any_highlight: bool = false
	for vid3 in screen._vehicle_views.keys():
		if screen._vehicle_views[vid3].hint_active:
			any_highlight = true
	t.check(not any_highlight, "no-charge Frank call highlights no bus")
	await _free_screen(screen, false)
	_cleanup_save_file(save_path)


func _test_top_bar_always_active() -> void:
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock, false)
	screen.animation_speed_scale = 1.0
	var level = screen.level
	screen.request_dispatch("v0")
	await process_frame
	t.eq(screen.mode, UI.RESOLVING, "top-bar test enters RESOLVING")
	var ov = screen.overlay_view
	t.check(not ov.has_method("_hud_back_center"), "back HUD button removed during cascade")
	t.eq(ov.button_at(ov._hud_restart_center()), "restart", "restart HUD active during cascade")
	t.eq(ov.button_at(ov._hud_settings_center()), "settings", "settings HUD active during cascade")
	t.eq(ov.button_at(ov._hud_vault_center()), "vault", "vault HUD active during cascade")
	t.eq(ov.button_at(ov._hud_levels_center()), "levels", "levels HUD active during cascade")
	# Settings opens over an active cascade without freezing animations or
	# timer; the timer pauses only once the board becomes idle.
	screen._handle_pointer(ov._hud_settings_center())
	t.eq(screen.mode, UI.SETTINGS, "settings opens from RESOLVING")
	t.check(not screen._animations_paused, "settings does not freeze cascade animations")
	t.check(screen.run_timer.is_running(), "timer continues during cascade with settings open")
	screen._handle_pointer(ov._settings_close_center())
	t.eq(screen.mode, UI.RESOLVING, "settings close returns to RESOLVING")
	t.check(not screen._animations_paused, "settings close keeps animations live")
	t.check(screen.run_timer.is_running(), "settings close keeps timer running")
	# Restart immediately aborts a long cascade and rebuilds the initial board.
	screen._handle_pointer(ov._hud_restart_center())
	await process_frame
	t.eq(screen.mode, UI.READY, "restart during cascade returns READY immediately")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, Core.initial_state(level)), "restart during cascade resets core state")
	t.check(not screen.run_timer.is_started(), "restart during cascade resets timer")
	t.check(not screen._dispatch_processing, "restart during cascade clears processing flag")
	t.check(screen._dispatch_queue.is_empty(), "restart during cascade clears tap queue")
	t.check(screen._departing_vehicles.is_empty(), "restart during cascade clears departures")
	_assert_visual_sync(screen, "restart during cascade")
	# AUTO_FINISHING HUD is active too; restart aborts it cleanly.
	screen.mode = UI.AUTO_FINISHING
	ov.set_mode(UI.AUTO_FINISHING)
	t.eq(ov.button_at(ov._hud_restart_center()), "restart", "restart HUD active during AUTO_FINISHING")
	t.eq(ov.button_at(ov._hud_settings_center()), "settings", "settings HUD active during AUTO_FINISHING")
	screen._handle_pointer(ov._hud_restart_center())
	await process_frame
	t.eq(screen.mode, UI.READY, "restart during AUTO_FINISHING returns READY")
	t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, Core.initial_state(level)), "restart during AUTO_FINISHING resets core state")
	_assert_visual_sync(screen, "restart during auto-finishing")
	await _free_screen(screen)


	# Modal open during an active cascade: animations and timer continue until
	# the board becomes idle, then the timer pauses until the modal closes.
	var screen2 = await _spawn_screen(clock, false)
	screen2.animation_speed_scale = 4.0
	screen2.request_dispatch("v0")
	t.eq(screen2.mode, UI.RESOLVING, "modal idle test enters RESOLVING")
	screen2._handle_pointer(screen2.overlay_view._hud_settings_center())
	t.eq(screen2.mode, UI.SETTINGS, "settings open over active cascade")
	t.check(screen2.run_timer.is_running(), "timer keeps running while cascade animates under modal")
	t.check(not screen2._animations_paused, "animations keep running under modal")
	var modal_frames: int = 0
	while modal_frames < 2000 and not screen2._is_steady_idle():
		await process_frame
		modal_frames += 1
	t.check(screen2._is_steady_idle(), "cascade finishes while modal stays open")
	t.eq(screen2.mode, UI.SETTINGS, "settings modal remains open after cascade idle")
	t.check(screen2.run_timer.is_paused(), "timer pauses once idle with modal open")
	screen2._handle_pointer(screen2.overlay_view._settings_close_center())
	t.eq(screen2.mode, UI.READY, "settings closes back to READY after idle")
	t.check(screen2.run_timer.is_running(), "timer resumes after modal closes")
	await _free_screen(screen2)


func _test_audio_and_coverage() -> void:
	var screen = await _spawn_screen(Callable(), true)
	# No music is bundled; generate test-only cached tracks for audio/ticker tests.
	var test_music_paths: Array = []
	for music_index in range(4):
		var music_path: String = "user://operator_ui_music_%d_%d.wav" % [OS.get_process_id(), music_index + 1]
		_cleanup_save_file(music_path)
		var music_file: FileAccess = FileAccess.open(ProjectSettings.globalize_path(music_path), FileAccess.WRITE)
		music_file.store_buffer(TestWav.tone_bytes(3.0, 330.0 + 110.0 * float(music_index)))
		music_file.close()
		test_music_paths.append(music_path)
	screen.audio_service.set_music_tracks(test_music_paths)
	# CRT camera overlay/vehicle layer wiring and terminal lane.
	t.check(screen._garage_fx != null and screen._garage_fx.get_parent() == screen.board_view, "CRT scanline overlay above garage viewport")
	t.check(screen._garage_layer.clip_contents, "garage layer clipped to CRT viewport")
	t.check(screen.crt_ticker != null, "level screen owns in-universe CRT ticker")
	t.check(screen.crt_ticker.get_parent() == screen._garage_layer, "CRT ticker lives inside clipped garage layer")
	t.check(screen._garage_layer.get_index() < screen._garage_fx.get_index(), "garage layer draws before scanline overlay")
	t.check(screen._garage_fx.get_index() < screen._garage_monitor.get_index(), "scanlines draw before CRT bezel overlay")
	t.check(screen._parking_layer.get_index() < screen._garage_monitor.get_index(), "CRT monitor draws on top of terminal/parking stack")
	t.check(screen._window_overlay != null and screen._window_overlay.get_parent() == screen.board_view, "window pane weather overlay sits on board")
	t.check(screen._parking_layer.get_index() < screen._window_overlay.get_index() \
		and screen._window_overlay.get_index() < screen._garage_layer.get_index(), \
		"window shader stack lies between terminal board and CRT stack")
	var pane_rect: Rect2 = screen.board_view.window_pane_rect()
	t.check(screen._window_overlay.position.distance_to(pane_rect.position) < 0.01 \
		and screen._window_overlay.size.distance_to(pane_rect.size) < 0.01, "window overlay matches pane rect")
	var weather_mat: ShaderMaterial = screen._window_overlay.shader_material()
	t.eq(weather_mat.get_shader_parameter("pane_plasma"), AssetArt.WINDOW_PLASMA, "glass shader uses plasma alpha texture")
	screen._window_overlay.set_weather_mode("hot")
	t.check(is_equal_approx(float(weather_mat.get_shader_parameter("hot_amount")), 1.0), "hot weather shader mode set")
	screen._window_overlay.set_weather_mode("plasma")
	t.check(is_equal_approx(float(weather_mat.get_shader_parameter("plasma_amount")), 1.0), "plasma weather shader mode set")
	screen._window_overlay.set_weather_mode("clear")
	t.check(not screen._window_overlay.visible, "clear weather disables window overlay")
	t.check(screen.weather_mode in ["clear", "hot", "plasma"], "level picks a randomized weather mode")
	screen._window_overlay.set_weather_mode(screen.weather_mode)
	if screen.weather_mode == "clear":
		t.check(not screen._window_overlay.visible, "randomized clear weather hides overlay")
	else:
		var expected_param: String = screen.weather_mode + "_amount"
		t.check(is_equal_approx(float(weather_mat.get_shader_parameter(expected_param)), 1.0), "randomized weather shader mode set")
	var monitor_rect: Rect2 = screen.board_view.garage_monitor_rect()
	var layout_garage_rect: Rect2 = screen.board_view.layout_metrics()["garage_rect"]
	t.check(monitor_rect.position.y < layout_garage_rect.position.y, "restored CRT top bezel extends above old garage top")
	t.check(screen.crt_ticker.active, "CRT ticker starts when music starts on level screen")
	t.check(screen.crt_ticker.current_text().begins_with("Playing now: Idoru Toei's musical version of "), "CRT ticker uses required prefix")
	t.check(screen.crt_ticker.strip_rect().position.y > 0.0 and screen.crt_ticker.strip_rect().end.y <= screen.crt_ticker.size.y + 0.01, "CRT ticker sits inside bottom of internal screen")
	t.check(screen.crt_ticker.warp_material() != null and screen.crt_ticker.warp_bow_pixels() > 0.0, "CRT ticker has curvature warp shader")
	t.check(screen.crt_ticker.display_node() != null and screen.crt_ticker.display_node().visible, "CRT ticker display visible while active")
	# Cached playlist: random track starts on app/level start, 3 s gap after
	# finish, then another least-played track.
	t.eq(screen.audio_service.music_track_count(), 4, "4 test music tracks available")
	t.check(screen.audio_service.current_music_track_index() >= 0, "random music track selected on start")
	var first_track_id: String = screen.audio_service.current_music_track_id()
	t.check(first_track_id != "", "current music track has an id")
	t.check(screen.audio_service._music_player.stream is AudioStreamWAV, "music uses cached WAV stream")
	t.check(screen.audio_service._music_player.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "music track plays one-shot")
	t.check(screen.audio_service._music_player.playing, "music plays by default at 10%")
	t.eq(int(screen.save_store.get_music_play_counts().get(first_track_id, 0)), 1, "first track play count recorded")
	var started_titles: Array = []
	screen.audio_service.music_started.connect(func(track_title: String) -> void: started_titles.append(track_title))
	screen.audio_service.music_gap_seconds = 3.0
	screen.audio_service._on_music_finished()
	t.check(screen.audio_service.is_between_music_tracks(), "music gap starts after track finishes")
	t.eq(screen.audio_service.current_playing_music_title(), "", "no playing title during music gap")
	screen.audio_service._process(2.9)
	t.eq(screen.audio_service.current_music_track_id(), first_track_id, "3 second gap before next track")
	t.check(screen.audio_service.is_between_music_tracks(), "still in gap before 3 seconds")
	screen.audio_service._process(0.2)
	t.check(not screen.audio_service.is_between_music_tracks(), "next track starts after gap")
	var second_track_id: String = screen.audio_service.current_music_track_id()
	t.check(second_track_id != first_track_id, "next track differs from just-finished track")
	t.eq(screen.audio_service.current_playing_music_title(), second_track_id, "playing title reports active track")
	t.eq(int(screen.save_store.get_music_play_counts().get(second_track_id, 0)), 1, "next track play count recorded")
	t.eq(started_titles.size(), 1, "music_started emits once when next track starts")
	t.eq(str(started_titles[0]) if started_titles.size() > 0 else "", second_track_id, "music_started carries track title without extension")
	t.check(second_track_id.find(".") < 0, "music title omits .ogg extension")
	# Next-song control on top of the CRT monitor: starts the next track
	# immediately (skipping the gap) and refreshes the now-playing ticker.
	var next_song_rect: Rect2 = screen.board_view.next_song_rect()
	t.check(next_song_rect.size.x > 0.0, "next song icon has a hit area")
	t.check(absf(next_song_rect.get_center().x - screen.size.x * 0.5) < 0.5, "next song icon horizontally centered on CRT monitor")
	t.check(next_song_rect.get_center().y < screen.board_view.garage_screen_rect().get_center().y, "next song icon near top of CRT monitor")
	var state_before_next: String = Core.canonical_key(screen.level, screen.state)
	var started_before_next: int = started_titles.size()
	screen.audio_service._music_player.stop()
	screen.audio_service._on_music_finished()
	t.check(screen.audio_service.is_between_music_tracks(), "music gap active before next song tap")
	screen._handle_pointer(next_song_rect.get_center())
	t.check(screen.audio_service._music_player.playing, "next song icon starts a song immediately")
	t.check(not screen.audio_service.is_between_music_tracks(), "next song icon skips the inter-track gap")
	var third_track_id: String = screen.audio_service.current_music_track_id()
	t.check(third_track_id != second_track_id, "next song icon advances to a different track")
	t.eq(started_titles.size(), started_before_next + 1, "next song icon emits music_started once")
	t.eq(str(started_titles[started_before_next]) if started_titles.size() > started_before_next else "", third_track_id, "next song event carries new title")
	t.check(screen.crt_ticker.active, "ticker active after next song icon")
	t.check(screen.crt_ticker.current_text().ends_with(third_track_id), "ticker shows new song after next song icon")
	t.eq(Core.canonical_key(screen.level, screen.state), state_before_next, "next song icon leaves board state unchanged")
	t.eq(screen.mode, UI.READY, "next song icon leaves UI mode unchanged")
	t.check(not screen.run_timer.is_started(), "next song icon does not start run timer")
	# Selection picks among tracks with the lowest persisted play count.
	var counts_now: Dictionary = screen.save_store.get_music_play_counts()
	var lowest_id: String = ""
	for i in range(screen.audio_service.music_track_count()):
		var tid: String = screen.audio_service.music_track_id_at(i)
		if int(counts_now.get(tid, 0)) == 0:
			lowest_id = tid
			break
	t.check(lowest_id != "", "unplayed tracks remain after two plays")
	for i2 in range(screen.audio_service.music_track_count()):
		var tid2: String = screen.audio_service.music_track_id_at(i2)
		if tid2 == lowest_id:
			continue
		while int(screen.save_store.get_music_play_counts().get(tid2, 0)) < 3:
			screen.save_store.record_music_play(tid2)
	screen.audio_service._music_track_index = -1
	t.eq(screen.audio_service.music_track_id_at(screen.audio_service._choose_music_track_index()), lowest_id, "random pick restricted to lowest play-count tracks")
	screen.audio_service.play_cue("dispatch")
	t.check(_audio_stream_peak(screen.audio_service._sfx_streams.get("dispatch")) >= 0.95, "SFX stream peak normalized for 0 dB playback")
	screen.audio_service.play_cue("refill")
	t.check(_audio_stream_peak(screen.audio_service._sfx_streams.get("refill")) >= 0.6, "quiet SFX cues normalized to audible level")
	var screen_rect: Rect2 = screen.board_view.garage_screen_rect()
	t.check(screen._garage_layer.position.distance_to(screen_rect.position) < 0.01, "garage layer aligned to CRT screen")
	t.check(screen._garage_fx.size.distance_to(screen_rect.size) < 0.01, "CRT overlay sized to garage screen")
	var lane: Rect2 = screen.board_view.parking_lane_rect()
	t.check(lane.size.x > 100.0 and lane.size.y > 10.0, "terminal drive lane present")
	# Audio cues fire on rejection and obey sound setting; settings toggle audio service.
	await screen.request_dispatch("v3")
	t.eq(screen.audio_service.last_cue, "blocked", "blocked feedback plays audio cue")
	t.check(screen.audio_service.cues_played >= 1, "audio cue count increments")
	var settings_c: Vector2 = screen.overlay_view._hud_settings_center()
	screen._handle_pointer(settings_c)
	t.eq(screen.mode, UI.SETTINGS, "settings opens for audio test")
	screen._handle_pointer(_settings_slider_point(screen.overlay_view, "sound", 0.0))
	t.eq(screen.audio_service.sound_volume, 0, "sound slider 0% mutes audio cues")
	t.eq(int(screen.save_store.get_settings().get("soundVolume", -1)), 0, "sound volume 0% saved")
	var resume_titles: Array = []
	screen.audio_service.music_started.connect(func(track_title: String) -> void: resume_titles.append(track_title))
	screen._handle_pointer(_settings_slider_point(screen.overlay_view, "music", 0.0))
	t.eq(screen.audio_service.music_volume, 0, "music slider 0% mutes music")
	t.check(not screen.audio_service._music_player.playing, "music player stopped at 0%")
	t.eq(screen.audio_service.current_playing_music_title(), "", "no playing title while muted")
	t.eq(int(screen.save_store.get_settings().get("musicVolume", -1)), 0, "music volume 0% saved")
	screen._handle_pointer(_settings_slider_point(screen.overlay_view, "music", 0.5))
	t.eq(screen.audio_service.music_volume, 50, "music slider 50% raises volume and resumes music")
	t.check(screen.audio_service._music_player.playing, "music player playing at 50%")
	t.eq(resume_titles.size(), 1, "resuming muted music emits music_started for ticker")
	t.eq(str(resume_titles[0]) if resume_titles.size() > 0 else "", screen.audio_service.current_music_track_title(), "resume event carries current track title")
	t.check(is_equal_approx(screen.audio_service._music_player.volume_db, linear_to_db(0.5)), "music 50% modulates 0 dB down by 50%")
	screen._handle_pointer(_settings_slider_point(screen.overlay_view, "music", 0.3))
	t.check(is_equal_approx(screen.audio_service._music_player.volume_db, linear_to_db(0.3)), "music 30% modulates 0 dB down to 30%")
	screen._handle_pointer(screen.overlay_view._settings_close_center())
	t.eq(screen.mode, UI.READY, "settings closes after audio test")
	var playing_title: String = screen.audio_service.current_playing_music_title()
	t.check(playing_title != "", "audio service reports playing track title")
	var next_screen: Control = load(SCENE_PATH).instantiate()
	next_screen.level_path = "res://tests/fixtures/ui-flow-level.json"
	next_screen.instant_animations = true
	next_screen.save_store_override = screen.save_store
	next_screen.audio_service_override = screen.audio_service
	root.add_child(next_screen)
	await process_frame
	t.check(next_screen.crt_ticker.active, "new level screen ticker resumes for currently playing track")
	t.check(next_screen.crt_ticker.current_text().ends_with(playing_title), "new level screen ticker shows current song title")
	await _free_screen(next_screen, false)
	var ticker = CrtTicker.new()
	root.add_child(ticker)
	ticker.set_geometry(Vector2(640.0, 320.0))
	ticker.start_track("track-07")
	t.eq(ticker.current_text(), "Playing now: Idoru Toei's musical version of track-07", "CRT ticker text format")
	t.check(ticker.active, "CRT ticker active after song start")
	var strip: Rect2 = ticker.strip_rect()
	t.check(strip.position.y > 0.0 and strip.end.y <= ticker.size.y + 0.01, "CRT ticker strip inside screen bounds")
	t.check(strip.size.x <= ticker.size.x + 0.01, "CRT ticker strip clipped to screen width")
	t.check(is_equal_approx(ticker.background_alpha(), 0.5), "CRT ticker background dimmed to 50% alpha")
	t.check(is_equal_approx(ticker.warp_bow_pixels(), 10.0), "CRT ticker bow curvature configured")
	var start_x: float = ticker.scroll_x()
	ticker._process(0.05)
	t.check(ticker.scroll_x() < start_x, "CRT ticker scrolls right to left")
	var after_x: float = ticker.scroll_x()
	ticker._process(0.05)
	t.check(ticker.scroll_x() < after_x, "CRT ticker moves leftward over time")
	var guard: int = 0
	while ticker.active and guard < 1000:
		ticker._process(0.25)
		guard += 1
	t.check(not ticker.active, "CRT ticker disappears after last letter exits screen")
	t.eq(ticker.current_text(), "", "CRT ticker line removed after finishing")
	t.check(not ticker.display_node().visible, "CRT ticker display hidden after finishing")
	ticker._process(1.0)
	t.check(not ticker.active and ticker.current_text() == "", "CRT ticker does not replay after finishing")
	# New level resumes an active ticker at its previous horizontal position;
	# a finished ticker does not restart for the same song.
	ticker.start_track("track-09")
	ticker._process(0.05)
	var continued_x: float = ticker.scroll_x()
	var ticker_next = CrtTicker.new()
	root.add_child(ticker_next)
	ticker_next.set_geometry(Vector2(640.0, 320.0))
	t.check(ticker_next.resume_track("track-09"), "new level resumes active ticker track")
	t.check(is_equal_approx(ticker_next.scroll_x(), continued_x), "new level ticker continues from previous horizontal position")
	ticker_next.stop()
	t.check(not ticker_next.resume_track("track-09"), "finished ticker does not resume on next level")
	t.check(ticker_next.was_track_finished("track-09"), "finished ticker state recorded per song")
	ticker.queue_free()
	ticker_next.queue_free()
	# Bus taps take priority over the next-song symbol when their hit areas overlap.
	var icon_center: Vector2 = screen.board_view.next_song_rect().get_center()
	var v0_view: Control = screen._vehicle_views["v0"]
	var v0_pos_before: Vector2 = v0_view.position
	var icon_in_layer: Vector2 = screen._garage_layer.get_global_transform_with_canvas().affine_inverse() * icon_center
	v0_view.position = icon_in_layer - v0_view.size * 0.5
	t.check(not screen._next_song_hit(icon_center), "bus covering next song icon takes tap priority")
	var track_before_bus: String = screen.audio_service.current_music_track_id()
	screen._handle_pointer(icon_center)
	t.eq(screen.state.action_count, 1, "tap on bus over next song icon dispatches the bus")
	t.eq(screen.audio_service.current_music_track_id(), track_before_bus, "next song icon does not consume tap over a bus")
	v0_view.position = v0_pos_before
	await _free_screen(screen)
	for music_path_cleanup in test_music_paths:
		_cleanup_save_file(str(music_path_cleanup))


func _test_parallel_triggers() -> void:
	# Boarding evaluation must wait until the dispatched bus has actually
	# arrived at its platform; boarding token flights run concurrently while
	# queue refills animate one tourist at a time.
	var screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 2.0
	var initial = Core.initial_state(screen.level)
	screen.request_dispatch("v0")
	t.eq(screen.mode, UI.RESOLVING, "parallel dispatch starts resolving")
	t.eq(screen.state.action_count, 1, "dispatch applies logically immediately")
	t.eq(str((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("location", "")), "transit", "dispatched bus is still travelling to platform")
	t.eq(screen._visual_waiting, initial.waiting_slots, "waiting row is not evaluated on tap before bus arrival")
	var tokens_now: int = 0
	for child in screen.board_view.get_children():
		if child is TouristToken:
			tokens_now += 1
	t.eq(tokens_now, 0, "no boarding token flights start before bus arrives")
	var frames: int = 0
	var tokens: int = 0
	var refill_stays_opaque: bool = false
	var queue_offsets_zero: bool = true
	while frames < 1200:
		tokens = 0
		refill_stays_opaque = false
		for child in screen.board_view.get_children():
			if child is TouristToken:
				tokens += 1
				if not child.fade_out:
					refill_stays_opaque = true
		for q in range(screen.level.queues.size()):
			if absf(screen.board_view.queue_visual_offset(q)) > 0.001:
				queue_offsets_zero = false
		if tokens >= 4:
			break
		await process_frame
		frames += 1
	t.check(queue_offsets_zero, "vertical queues shift immediately without slide animation offsets")
	t.check(tokens >= 4, "boarding and refill token flights run concurrently after arrival (tokens=%d frames=%d)" % [tokens, frames])
	t.check(refill_stays_opaque, "refill token flights do not fade out before landing")
	t.check(frames > 0, "boarding evaluation waited for arrival animation")
	t.eq(str((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("location", "")), "parking", "bus parked before boarding evaluation triggers")
	var expected_cache: Dictionary = Solver.new_cache()
	var exp0 = Core.apply_action(screen.level, initial, "v0", {"solver_cache": expected_cache})
	await _wait_ui_idle(screen, 1200)
	t.eq(screen._visual_waiting, exp0.state_after.waiting_slots, "waiting row updated after sequential refill animations settle")
	t.eq(screen.mode, UI.READY, "arrival-triggered evaluation settles back to READY")
	t.eq(Core.canonical_key(screen.level, screen.state), Core.canonical_key(screen.level, exp0.state_after), "parallel triggers match core action")
	_assert_visual_sync(screen, "parallel triggers final")
	await _free_screen(screen)

	# Taps during ongoing visual jobs still apply immediately without a queue.
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 4.0
	screen.request_dispatch("v0")
	screen.request_dispatch("v1")
	t.eq(screen.state.action_count, 2, "second tap applies immediately during active visual jobs")
	t.eq(screen.mode, UI.RESOLVING, "visual jobs remain parallel resolving")
	await _wait_ui_idle(screen, 1200)
	var exp_cache2: Dictionary = Solver.new_cache()
	var e0 = Core.apply_action(screen.level, Core.initial_state(screen.level), "v0", {"solver_cache": exp_cache2})
	var e1 = Core.apply_action(screen.level, e0.state_after, "v1", {"solver_cache": exp_cache2})
	t.eq(Core.canonical_key(screen.level, screen.state), Core.canonical_key(screen.level, e1.state_after), "parallel taps match core action sequence")
	_assert_visual_sync(screen, "parallel taps final")
	await _free_screen(screen)

	# Witness playback with real animated arrivals/boarding/departures: parking
	# can reject a tap while bays are occupied, but retrying the next witness
	# step once READY must reach WON without deadlock or leaked bay queues.
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 2.0
	var witness: Array = screen.level.solver_metadata.get("witness", [])
	var witness_index: int = 0
	var last_action_count: int = 0
	var rapid_tokens: bool = false
	var rapid_frames: int = 0
	while rapid_frames < 1400 and screen.mode != UI.WON:
		for child2 in screen.board_view.get_children():
			if child2 is TouristToken:
				rapid_tokens = true
				break
		if screen.mode == UI.READY and witness_index < witness.size():
			screen.request_dispatch(str(witness[witness_index]))
			if screen.state.action_count > last_action_count:
				last_action_count = screen.state.action_count
				witness_index += 1
		await process_frame
		rapid_frames += 1
	t.eq(screen.mode, UI.WON, "animated witness arrival/boarding workflow does not deadlock")
	t.check(rapid_tokens, "witness workflow plays boarding flights after arrivals")
	t.eq(screen._approach_wait_queue.size(), 0, "approach waiting queue drains")
	t.check(screen._preferred_bays.is_empty(), "approach bay preferences drain")
	_assert_visual_sync(screen, "animated witness final")
	await _free_screen(screen)

	# Approaching buses get lane priority over waiting departures.
	screen = await _spawn_screen(Callable(), true)
	var lane_gen: int = screen._animation_generation
	screen._lane_owner_vid = ""
	screen._lane_arrival_queue = ["arrival_bus"]
	screen._lane_departure_queue = ["departure_bus"]
	var dep_done: Array = [false]
	var dep_job: Callable = func() -> void:
		await screen._wait_for_lane_departure("departure_bus", lane_gen)
		dep_done[0] = true
	dep_job.call()
	await process_frame
	t.check(not dep_done[0], "departure waits while an approach is queued")
	t.eq(screen._lane_owner_vid, "", "departure does not take the lane ahead of an approach")
	var arr_done: Array = [false]
	var arr_job: Callable = func() -> void:
		await screen._wait_for_lane_arrival("arrival_bus", lane_gen)
		arr_done[0] = true
	arr_job.call()
	await process_frame
	t.check(arr_done[0], "approaching bus gets lane priority over waiting departure")
	t.eq(screen._lane_owner_vid, "arrival_bus", "approach owns lane while departure waits")
	screen._release_lane("arrival_bus")
	await process_frame
	t.check(dep_done[0], "departure proceeds after approach clears the lane")
	await _free_screen(screen)

	# Prefer a currently vacant platform bay over waiting for an occupied bay:
	# core assigns bay 0, but bay 0 is visibly occupied and bay 1 is free.
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 4.0
	screen._visual_vehicle_state["v5"] = {"location": "parking", "bay": 0, "onboard": 0}
	screen.request_dispatch("v0")
	t.eq(str((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("location", "")), "transit", "dispatched bus starts transit")
	t.eq(int((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("bay", -1)), 1, "approaching bus uses a visually vacant bay instead of occupied core bay")
	t.eq(int(screen.state.parked[0].bay), 1, "parked record bay synced to visually chosen bay")
	await _wait_ui_idle(screen, 1200)
	t.eq(int((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("bay", -1)), 1, "bus parks at visually chosen vacant bay")
	var v0_vis: Dictionary = screen.board_view.parking_vehicle_visual(1, Vector2i(screen.level.vehicles[0].length, screen.level.vehicles[0].width))
	var v0_center: Vector2 = screen._parking_layer.position + screen._vehicle_views["v0"].position + screen._vehicle_views["v0"].pivot_offset
	t.check(v0_center.distance_to(v0_vis["center"]) < 0.05, "bus view centered on chosen vacant bay")
	await _free_screen(screen)

	# Re-evaluate waiting approaching buses on any vacancy: when all bays are
	# occupied, waiting buses get no fixed bay; the first in line takes the next
	# bay that becomes free (wherever it is), then the next waiting bus does too.
	screen = await _spawn_screen(Callable(), false)
	screen.animation_speed_scale = 4.0
	screen._visual_vehicle_state["v2"] = {"location": "parking", "bay": 0, "onboard": 0}
	screen._visual_vehicle_state["v3"] = {"location": "parking", "bay": 1, "onboard": 0}
	screen._visual_vehicle_state["v4"] = {"location": "parking", "bay": 2, "onboard": 0}
	screen._visual_vehicle_state["v5"] = {"location": "parking", "bay": 3, "onboard": 0}
	screen.request_dispatch("v0")
	screen.request_dispatch("v1")
	t.eq(int((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("bay", -1)), -1, "waiting approach bus has no locked bay when platforms full")
	t.eq(int((screen._visual_vehicle_state.get("v1", {}) as Dictionary).get("bay", -1)), -1, "second waiting bus has no locked bay")
	t.arr_eq(screen._approach_wait_queue, ["v0", "v1"], "approach waiting line is FIFO")
	screen._visual_vehicle_state["v4"] = {"location": "departed", "bay": -1, "onboard": 0}
	screen._assign_waiting_approaches()
	t.eq(int((screen._visual_vehicle_state.get("v0", {}) as Dictionary).get("bay", -1)), 2, "first approaching bus assigned newly vacant bay 2")
	t.eq(int(screen.state.parked[0].bay), 2, "first waiting bus parked bay synced")
	t.eq(int((screen._visual_vehicle_state.get("v1", {}) as Dictionary).get("bay", -1)), -1, "second bus still waits for next vacancy")
	t.arr_eq(screen._approach_wait_queue, ["v1"], "second bus stays first in line")
	screen._visual_vehicle_state["v2"] = {"location": "departed", "bay": -1, "onboard": 0}
	screen._assign_waiting_approaches()
	t.eq(int((screen._visual_vehicle_state.get("v1", {}) as Dictionary).get("bay", -1)), 0, "next vacancy assigned to next bus in line")
	t.eq(int(screen.state.parked[1].bay), 0, "second waiting bus parked bay synced")
	t.eq(screen._approach_wait_queue.size(), 0, "approach waiting line drains after assignments")
	screen._restart_level()
	await process_frame
	await _free_screen(screen)

	# Empty-slot pacing must not hold the boarding event queue: landed refill
	# tokens would otherwise vanish before their waiting-slot sprites appear.
	screen = await _spawn_screen(Callable(), false)
	screen._on_bus_arrived("v0")
	t.check(not screen.boarding_director._draining, "empty-slot pacing does not block boarding event draining")
	t.check(screen.boarding_director._feed_spawn_running and not screen.boarding_director._feed_spawn_queue.is_empty(),
		"refill flight spawns are paced asynchronously")
	var settle_frames: int = 0
	while settle_frames < 1200 and (screen.boarding_director.is_busy() or screen._active_visual_jobs() > 0):
		await process_frame
		settle_frames += 1
	t.check(settle_frames < 1200, "paced refill queue drains to idle")
	_assert_visual_sync(screen, "paced refill queue settles")
	await _free_screen(screen)


func _test_continuous_boarding_and_road_clear() -> void:
	var screen = await _spawn_screen(Callable(), true)
	var level = screen.level
	# Reach the pre-auto-finish state instantly, then switch to animated playback.
	for vid in ["v0", "v1", "v2", "v4"]:
		await screen.request_dispatch(vid)
	t.eq(screen.mode, UI.READY, "continuous-boarding setup reaches READY")
	screen.instant_animations = false
	screen.animation_speed_scale = 1.5
	screen.request_dispatch("v5")
	t.eq(str((screen._visual_vehicle_state.get("v5", {}) as Dictionary).get("location", "")), "transit", "auto-finish dispatch starts in transit")
	t.check(screen._departing_vehicles.is_empty(), "no departure starts before dispatched bus arrives")
	var saw_departure: bool = false
	var saw_boarding_while_departing: bool = false
	var saw_visible_departing_bus: bool = false
	var max_departing: int = 0
	var max_arrivals: int = 0
	var first_tokens_frame: int = -1
	var first_departure_frame: int = -1
	var overlap_lane: bool = false
	var frames: int = 0
	while frames < 2200 and screen.mode != UI.WON:
		var has_tokens: bool = false
		for tchild in screen.board_view.get_children():
			if tchild is TouristToken:
				has_tokens = true
				break
		if has_tokens and first_tokens_frame < 0:
			first_tokens_frame = frames
		if not screen._departing_vehicles.is_empty():
			if first_departure_frame < 0:
				first_departure_frame = frames
			saw_departure = true
			max_departing = max(max_departing, screen._departing_vehicles.size())
			for vid2 in screen._departing_vehicles.keys():
				var dv: Control = screen._vehicle_views.get(vid2)
				if dv != null and dv.visible:
					saw_visible_departing_bus = true
			for child in screen.board_view.get_children():
				if child is TouristToken:
					saw_boarding_while_departing = true
		if not screen._departing_vehicles.is_empty() and screen._arrivals_in_flight > 0:
			overlap_lane = true
		max_arrivals = max(max_arrivals, screen._arrivals_in_flight)
		await process_frame
		frames += 1
	t.check(saw_departure, "departure animation runs asynchronously")
	t.check(saw_visible_departing_bus, "departing bus stays visible while driving off")
	t.check(saw_boarding_while_departing, "tourist boarding continues while a full bus drives off")
	t.check(max_departing >= 1 and max_departing <= 1, "at most one bus reverses out on the lane at a time (max=%d)" % max_departing)
	t.check(max_arrivals >= 1 and max_arrivals <= 1, "at most one bus approaches on the lane at a time (max=%d)" % max_arrivals)
	t.check(not overlap_lane, "departures never start overlapping an approaching bus")
	t.check(first_tokens_frame >= 0, "boarding evaluation starts after arrival")
	t.check(first_departure_frame > first_tokens_frame, "boarding happens before full bus departure starts (boards frame=%d depart frame=%d)" % [first_tokens_frame, first_departure_frame])
	await _wait_ui_idle(screen, 1200)
	t.eq(screen.mode, UI.WON, "continuous boarding auto-finish reaches WON")
	t.check(screen.state.is_won(), "continuous boarding final state won")
	t.check(screen._departing_vehicles.is_empty(), "all departures cleared before win panel")
	_assert_visual_sync(screen, "continuous boarding final")
	await _free_screen(screen)


func _test_auto_resolution_steady_state() -> void:
	# Tap-time early trigger: tapping the blocker leaves only an unblocked bus
	# with enough free parking, so auto-resolution starts immediately even
	# though the first bus is still animating toward the terminal.
	var early_path: String = "res://tests/fixtures/ui-early-auto-level.json"
	var no_auto_path: String = "user://operator_ui_no_auto_%d.json" % OS.get_process_id()
	_cleanup_save_file(no_auto_path)
	var no_auto_store = load("res://src/app/save_store.gd").new(no_auto_path)
	no_auto_store.load_save()
	no_auto_store.set_setting("autoResolve", false)
	no_auto_store.save()
	var no_auto_screen = await _spawn_screen(Callable(), true, no_auto_path, early_path)
	no_auto_screen.request_dispatch("a")
	t.check(no_auto_screen.mode != UI.AUTO_FINISHING, "Auto-Resolve off never enters AUTO_FINISHING")
	t.eq(no_auto_screen.auto_resolution_count, 0, "Auto-Resolve off does not auto-dispatch remaining garage buses")
	t.check(no_auto_screen.state.garage_mask != 0, "Auto-Resolve off leaves remaining garage bus for manual play")
	await no_auto_screen.request_dispatch("b")
	t.eq(no_auto_screen.mode, UI.WON, "Auto-Resolve off manual dispatch still reaches WIN")
	t.eq(no_auto_screen.auto_resolution_count, 0, "Auto-Resolve off manual win stays non-auto-resolved")
	_assert_visual_sync(no_auto_screen, "Auto-Resolve off manual completion final")
	await _free_screen(no_auto_screen)
	_cleanup_save_file(no_auto_path)
	var screen = await _spawn_screen(Callable(), false, "", early_path)
	screen.animation_speed_scale = 120.0
	screen.request_dispatch("a")
	t.eq(screen.mode, UI.AUTO_FINISHING, "tap-time auto-resolution locks input immediately")
	t.eq(screen.auto_resolution_count, 1, "tap-time auto-resolution starts immediately")
	t.eq(screen.state.action_count, 2, "remaining garage bus dispatched automatically")
	t.eq(screen.state.garage_mask, 0, "garage empty after tap-time auto dispatch")
	t.check(not screen.run_timer.is_running(), "timer stops at tap-time auto-resolution trigger")
	var frames: int = 0
	while frames < 1200 and screen.mode != UI.WON:
		await process_frame
		frames += 1
	t.eq(screen.mode, UI.WON, "tap-time auto-resolution resolves to WON")
	t.check(screen.state.is_won(), "tap-time auto-resolution final state won")
	_assert_visual_sync(screen, "tap-time auto-resolution final")
	await _free_screen(screen)

	# Departure-time early trigger: after the manual dispatch the auto-finish
	# condition is still false (parking full), then a full bus departs mid-
	# cascade; the freed bay triggers auto-resolution before steady idle.
	screen = await _spawn_screen(Callable(), true)
	for vid in ["v0", "v1", "v2", "v4"]:
		await screen.request_dispatch(vid)
	screen.instant_animations = false
	screen.animation_speed_scale = 4.0
	screen.request_dispatch("v5")
	t.eq(screen.mode, UI.RESOLVING, "v5 tap resolves without premature auto-resolution")
	t.eq(screen.auto_resolution_count, 0, "auto-resolution not triggered before a bay frees")
	var auto_started_mid_cascade: bool = false
	var frames2: int = 0
	while frames2 < 1400 and screen.mode != UI.WON:
		if screen.auto_resolution_count == 1 and not auto_started_mid_cascade:
			auto_started_mid_cascade = true
			t.check(not screen._is_steady_idle(), "departure-triggered auto-resolution starts before steady idle")
		await process_frame
		frames2 += 1
	t.check(auto_started_mid_cascade, "departure bay release triggers auto-resolution")
	t.eq(screen.mode, UI.WON, "departure-triggered auto-resolution resolves to WON")
	t.eq(screen.auto_resolution_count, 1, "departure-triggered auto-resolution runs once")
	t.eq(screen.state.action_count, 6, "remaining bus dispatched by auto-resolution")
	t.check(screen.state.is_won(), "departure-triggered auto-resolution final state won")
	_assert_visual_sync(screen, "departure-triggered auto-resolution final")
	await _free_screen(screen)

	# Modal deferral: a departure that satisfies auto-finish while Settings is
	# open waits; closing Settings triggers auto-resolution promptly.
	screen = await _spawn_screen(Callable(), true)
	for vid2 in ["v0", "v1", "v2", "v4"]:
		await screen.request_dispatch(vid2)
	screen.instant_animations = false
	screen.animation_speed_scale = 4.0
	screen.request_dispatch("v5")
	screen._handle_pointer(screen.overlay_view._hud_settings_center())
	t.eq(screen.mode, UI.SETTINGS, "settings opens over active cascade")
	var frames3: int = 0
	while frames3 < 1400 and screen.mode == UI.SETTINGS and not Core.can_auto_finish(screen.level, screen.state):
		await process_frame
		frames3 += 1
	t.check(Core.can_auto_finish(screen.level, screen.state), "auto-finish condition becomes true under modal")
	for i in range(3):
		await process_frame
	t.eq(screen.mode, UI.SETTINGS, "modal remains open while auto-resolution is deferred")
	t.eq(screen.auto_resolution_count, 0, "auto-resolution waits while modal is open")
	screen._handle_pointer(screen.overlay_view._settings_close_center())
	t.eq(screen.auto_resolution_count, 1, "closing modal triggers pending auto-resolution")
	var frames4: int = 0
	while frames4 < 1400 and screen.mode != UI.WON:
		await process_frame
		frames4 += 1
	t.eq(screen.mode, UI.WON, "deferred modal auto-resolution resolves to WON")
	_assert_visual_sync(screen, "deferred modal auto-resolution final")
	await _free_screen(screen)

	# Manual completion speedup: while blocked-feedback is active the player
	# can manually dispatch every garage bus; when the last one parks (nothing
	# left in garage or on approach), 3x animation speed activates without
	# entering AUTO_FINISHING or incrementing auto_resolution_count.
	screen = await _spawn_screen(Callable(), false, "", early_path)
	screen.animation_speed_scale = 4.0
	screen.request_dispatch("b")
	t.check(screen._feedback_busy, "blocked tap starts feedback animation")
	screen.request_dispatch("a")
	t.eq(screen.auto_resolution_count, 0, "auto-resolution waits while blocked feedback is active")
	t.eq(screen.state.action_count, 1, "first manual dispatch recorded")
	screen.request_dispatch("b")
	t.eq(screen.state.action_count, 2, "second manual dispatch recorded")
	t.eq(screen.state.garage_mask, 0, "garage emptied manually")
	t.check(not screen._completion_speedup_active, "completion speedup waits for last bus to park")
	var frames5: int = 0
	while frames5 < 1200 and not screen._completion_speedup_active and screen.mode != UI.WON:
		await process_frame
		frames5 += 1
	t.check(screen._completion_speedup_active, "manual completion speedup activates when last bus parks")
	t.check(screen.mode != UI.AUTO_FINISHING, "manual completion speedup does not enter AUTO_FINISHING")
	t.eq(screen.auto_resolution_count, 0, "manual completion does not trigger auto-resolution")
	t.check(is_equal_approx(screen._anim_speed(), 8.0), "manual completion applies 2x animation speed")
	while frames5 < 1400 and screen.mode != UI.WON:
		await process_frame
		frames5 += 1
	t.eq(screen.mode, UI.WON, "manual completion path reaches WON")
	t.eq(screen.auto_resolution_count, 0, "manual win remains non-auto-resolved")
	_assert_visual_sync(screen, "manual completion speedup final")
	await _free_screen(screen)


func _test_demo_mode() -> void:
	var save_path: String = "user://operator_ui_m5_demo_%d.json" % OS.get_process_id()
	_cleanup_save_file(save_path)
	var app = await _spawn_app(save_path)
	var select_view = app.current_view
	t.eq(select_view.idle_timeout_seconds, 15.0, "idle auto-play delay starts at 15 seconds")
	t.check(bool(app.save_store.get_settings().get("autoPlay", false)), "auto play on idle defaults on")
	t.check(not select_view.has_method("_header_demo_center"), "no demo icon anywhere on level select")
	# Idle 15 seconds -> solver demo starts automatically.
	select_view._reset_idle()
	select_view._process(14.9)
	t.check(app.current_view == select_view and app.level_screen == null, "no auto play before 15 seconds idle")
	select_view._process(0.2)
	var screen = app.level_screen
	t.check(screen != null and screen.demo_mode, "idle timeout opens solver auto-play mode")
	t.check(screen.overlay_view.demo_mode, "demo overlay marked demo mode")
	t.eq(app.active_level_id, "", "demo does not set active campaign level")
	screen.instant_animations = true
	screen.demo_loop = false
	await process_frame
	t.check(not screen.run_timer.is_started(), "demo does not start hidden run timer")
	var frames: int = 0
	while frames < 200 and screen.mode != UI.WON:
		await process_frame
		frames += 1
	t.eq(screen.mode, UI.WON, "demo auto-plays witness to win")
	t.check(frames < 200, "demo playback completes promptly")
	var demo_hash: String = app.catalog.level_hash("level-0001")
	t.check(not bool(app.save_store.get_level(demo_hash).get("solved", false)), "demo writes no solved progress")
	t.check(not FileAccess.file_exists(save_path) or app.save_store.get_level(demo_hash).get("bestScore") == null, "demo writes no score")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_vault_center()), "vault", "demo keeps Vault top-left")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_levels_center()), "levels", "demo keeps Levels active")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_restart_center()), "restart", "demo keeps Restart top-centre")
	t.eq(screen.overlay_view.button_at(screen.overlay_view._hud_settings_center()), "settings", "demo keeps Settings top-right")
	screen._notification(screen.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	t.check(app.active_level_id == "" and app.current_view != null and app.current_view != screen, "Android Back exits demo to level select")
	# Activity resets idle timer; changing setting to off disables auto-play.
	var select_again = app.current_view
	select_again._process(14.0)
	select_again._handle_pointer(Vector2(2.0, 2.0))
	select_again._process(14.0)
	t.check(app.current_view == select_again and app.level_screen == null, "tap resets idle auto-play timer")
	select_again._handle_pointer(select_again._header_settings_center())
	t.check(select_again.settings_open, "level select settings open for auto-play toggle test")
	t.eq(select_again.button_at(select_again.settings_overlay._settings_auto_play_center()), "settings_auto_play", "auto play on idle toggle hit")
	t.eq(select_again.button_at(select_again.settings_overlay._settings_weather_effects_center()), "settings_weather_effects", "weather effects toggle hit")
	select_again._handle_pointer(select_again.settings_overlay._settings_auto_play_center())
	t.eq(bool(app.save_store.get_settings().get("autoPlay", true)), false, "auto play on idle toggled off on level select")
	select_again._handle_pointer(select_again.settings_overlay._settings_close_center())
	select_again._process(15.1)
	t.check(app.current_view == select_again and app.level_screen == null, "auto play disabled prevents idle demo")
	select_again._handle_pointer(select_again._header_settings_center())
	select_again._handle_pointer(select_again.settings_overlay._settings_auto_play_center())
	select_again._handle_pointer(select_again.settings_overlay._settings_close_center())
	t.eq(bool(app.save_store.get_settings().get("autoPlay", false)), true, "auto play on idle toggled back on")
	select_again._process(15.1)
	var demo2 = app.level_screen
	t.check(demo2 != null and demo2.demo_mode, "demo restarts after idle once re-enabled")
	demo2.instant_animations = true
	demo2.demo_loop = true
	var wait_active: int = 0
	while wait_active < 20 and not demo2._auto_play_active:
		await process_frame
		wait_active += 1
	t.check(demo2._auto_play_active, "auto-play active on demo screen")
	# Board tap stops auto-play and converts the demo into a normal playable level.
	demo2._handle_pointer(Vector2(200.0, 400.0))
	t.check(not demo2._auto_play_active, "board tap stops auto-play")
	t.check(not demo2.demo_mode and not demo2.overlay_view.demo_mode, "board tap converts demo to playable level")
	t.check(app.level_screen == demo2 and app.current_view == demo2, "converted level stays open")
	t.eq(demo2.mode, UI.READY, "converted demo is ready for play")
	t.check(not demo2.run_timer.is_started(), "converted level starts with an idle run timer")
	# Returning via Levels and idling starts a fresh demo for icon tap tests.
	demo2._handle_pointer(demo2.overlay_view._hud_levels_center())
	await process_frame
	t.check(app.level_screen == null and app.current_view != null and not app.current_view.vault_mode, "Levels exits converted level to level select")
	app.current_view._process(15.1)
	var demo3 = app.level_screen
	t.check(demo3 != null and demo3.demo_mode, "fresh demo starts from level select idle")
	demo3.instant_animations = true
	demo3.demo_loop = true
	var wait_demo3: int = 0
	while wait_demo3 < 20 and not demo3._auto_play_active:
		await process_frame
		wait_demo3 += 1
	t.check(demo3._auto_play_active, "demo auto-play active for icon tap test")
	# Tap also stops auto-play but still executes the tapped icon.
	demo3._handle_pointer(demo3.overlay_view._hud_settings_center())
	t.check(not demo3._auto_play_active, "icon tap also switches off auto-play")
	t.eq(demo3.mode, UI.SETTINGS, "icon tap still opens Settings")
	t.check(app.level_screen == demo3 and demo3.demo_mode, "icon tap keeps demo open behind Settings")
	# Toggling Auto Play off/on in demo Settings resumes on idle after close.
	demo3._handle_pointer(demo3.overlay_view._settings_auto_play_center())
	t.eq(bool(app.save_store.get_settings().get("autoPlay", true)), false, "demo Settings toggles auto-play off")
	demo3._handle_pointer(demo3.overlay_view._settings_auto_play_center())
	t.eq(bool(app.save_store.get_settings().get("autoPlay", false)), true, "demo Settings toggles auto-play on")
	demo3._handle_pointer(demo3.overlay_view._settings_close_center())
	t.eq(demo3.mode, UI.READY, "demo Settings closes back to READY")
	t.check(not demo3._auto_play_active, "auto-play waits for idle after settings close")
	demo3._process(15.1)
	t.check(demo3._auto_play_active, "auto-play starts on idle after off/on toggle")
	# Top-bar Levels icon stops auto-play and opens level selector.
	demo3.demo_loop = false
	demo3._handle_pointer(demo3.overlay_view._hud_levels_center())
	await process_frame
	t.check(app.level_screen == null and app.current_view != null and not app.current_view.vault_mode, "Levels button exits auto-play to level select")
	app.current_view._process(15.1)
	var demo4 = app.level_screen
	t.check(demo4 != null and demo4.demo_mode, "demo starts for Vault/Levels navigation test")
	demo4.instant_animations = true
	demo4.demo_loop = false
	await process_frame
	demo4._handle_pointer(demo4.overlay_view._hud_vault_center())
	await process_frame
	t.check(app.current_view != null and app.current_view.vault_mode, "demo Vault button opens vaulted levels")
	t.eq(app.current_view.button_at(app.current_view._header_levels_center()), "levels", "Vault screen Levels hit after demo")
	app.current_view._handle_pointer(app.current_view._header_levels_center())
	await process_frame
	t.eq(app.current_view.vault_mode, false, "Levels button returns from Vault to level select after demo")
	# Idle auto-play is global across views but blocked while a run timer is active.
	app._show_vault()
	await process_frame
	var vault_idle_view = app.current_view
	t.check(vault_idle_view.vault_mode, "Vault screen open for global idle test")
	vault_idle_view._process(15.1)
	var demo_vault = app.level_screen
	t.check(demo_vault != null and demo_vault.demo_mode, "idle auto-play starts from Vault screen")
	demo_vault.instant_animations = true
	demo_vault.demo_loop = false
	await process_frame
	demo_vault._handle_pointer(demo_vault.overlay_view._hud_levels_center())
	await process_frame
	app._open_level("level-0001")
	await _wait_level_screen(app)
	var fresh_level_screen = app.level_screen
	await process_frame
	fresh_level_screen._process(14.9)
	t.check(app.level_screen == fresh_level_screen and not fresh_level_screen.demo_mode, "fresh level screen waits 15s before idle demo")
	fresh_level_screen._process(0.2)
	var demo_from_level = app.level_screen
	t.check(demo_from_level != null and demo_from_level != fresh_level_screen and demo_from_level.demo_mode, "idle auto-play starts from fresh level screen")
	demo_from_level.instant_animations = true
	demo_from_level.demo_loop = false
	await process_frame
	demo_from_level._handle_pointer(demo_from_level.overlay_view._hud_levels_center())
	await process_frame
	# A running level timer blocks idle auto-play.
	app._open_level("level-0001")
	await _wait_level_screen(app)
	var active_screen = app.level_screen
	await process_frame
	var witness_start: Array = active_screen.level.solver_metadata.get("witness", [])
	active_screen.request_dispatch(str(witness_start[0]))
	t.check(active_screen.run_timer.is_running(), "active run timer running for idle-block test")
	active_screen._process(15.1)
	t.check(app.level_screen == active_screen and not active_screen.demo_mode, "active run timer blocks idle auto-play")
	active_screen.instant_animations = true
	await _wait_ui_idle(active_screen, 1200)
	await _free_screen(app, true)
	_cleanup_save_file(save_path)


func _test_randomized_taps() -> void:
	var now: Array = [0]
	var clock := func() -> int: return int(now[0])
	var screen = await _spawn_screen(clock)
	var level = screen.level
	var expected = Core.initial_state(level)
	var expected_cache: Dictionary = Solver.new_cache()
	var ids: Array[String] = level.vehicle_id_list()
	var rng_state: int = 987654321
	var accepted: int = 0
	var rejected: int = 0
	for step in range(100):
		if screen.mode != UI.READY:
			screen._restart_level()
			await process_frame
			expected = Core.initial_state(level)
			expected_cache = Solver.new_cache()
			t.eq(screen.mode, UI.READY, "random step %d restart READY" % step)
			t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, expected), "random step %d restart initial state" % step)
		rng_state = (rng_state * 48271) % 2147483647
		if rng_state == 0:
			rng_state = 1
		var vid: String = ids[rng_state % ids.size()]
		var exp: Dictionary = _expected_after(level, expected, vid, expected_cache)
		await screen.request_dispatch(vid)
		if bool(exp["ok"]):
			accepted += 1
		else:
			rejected += 1
		expected = exp["state"]
		t.eq(Core.canonical_key(level, screen.state), Core.canonical_key(level, expected), "random step %d (%s) state matches core" % [step, vid])
		t.eq(screen.mode, str(exp["mode"]), "random step %d (%s) UI mode matches outcome" % [step, vid])
		if str(exp["mode"]) == UI.READY:
			t.check(screen.run_timer.is_started() == (expected.action_count > 0), "random step %d timer started matches action count" % step)
			if expected.action_count > 0:
				t.check(screen.run_timer.is_running(), "random step %d timer running while READY" % step)
		else:
			t.check(not screen.run_timer.is_running(), "random step %d timer stopped at terminal UI" % step)
		_assert_visual_sync(screen, "random step %d (%s)" % [step, vid])
	t.check(accepted >= 15, "randomized taps exercised legal dispatches (accepted %d)" % accepted)
	t.check(rejected >= 15, "randomized taps exercised rejections/no-ops (rejected %d)" % rejected)
	await _free_screen(screen)
