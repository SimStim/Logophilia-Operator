extends Control
## Single-level presentation controller.
## Core (`src/core/`) owns all legality, boarding, outcomes and solvability.
## This script only renders GameState/events, requests core queries and plays
## presentation animations; it never computes rules.

const LevelDef = preload("res://src/core/level_def.gd")
const VehicleTypes = preload("res://src/core/vehicle_types.gd")
const GameState = preload("res://src/core/game_state.gd")
const Core = preload("res://src/core/core.gd")
const ActionResult = preload("res://src/core/action_result.gd")
const BoardingDirector = preload("res://src/presentation/boarding_director.gd")
const CrtTicker = preload("res://src/presentation/crt_ticker.gd")
const Solver = preload("res://src/core/solver.gd")
const StoredSolutions = preload("res://src/core/stored_solutions.gd")
const RunTimer = preload("res://src/app/run_timer.gd")
const Scoring = preload("res://src/app/scoring.gd")
const FrankQuips = preload("res://src/app/frank_quips.gd")
const AudioService = preload("res://src/app/audio_service.gd")
const AudioSettings = preload("res://src/app/audio_settings.gd")
const FontScale = preload("res://src/app/font_scale.gd")
const SaveStore = preload("res://src/app/save_store.gd")
const I18n = preload("res://src/app/i18n.gd")
const BoardView = preload("res://src/presentation/board_view.gd")
const VehicleView = preload("res://src/presentation/vehicle_view.gd")
const VehicleArt = preload("res://src/presentation/vehicle_art.gd")
const TokenArt = preload("res://src/presentation/token_art.gd")
const OverlayView = preload("res://src/presentation/overlay_view.gd")
const GarageFxView = preload("res://src/presentation/garage_fx.gd")
const CrtMonitorView = preload("res://src/presentation/crt_monitor_view.gd")
const WindowOverlay = preload("res://src/presentation/window_overlay.gd")
const TouristToken = preload("res://src/presentation/tourist_token.gd")
const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const UI = preload("res://src/presentation/ui_state.gd")
const Geometry = preload("res://src/core/geometry.gd")
const ExternalLinks = preload("res://src/app/external_links.gd")

const TYPES_PATH: String = "res://data/vehicle_types.json"
const DEFAULT_LEVEL_PATH: String = "res://data/levels/free/level-0001.json"

signal state_changed
signal sequence_finished
signal run_finished(outcome: int)
signal next_level_requested(level_id: String)
signal level_select_requested
signal home_requested
signal vault_screen_requested
signal level_vaulted(level_id: String)
signal idle_timeout

var level_path: String = DEFAULT_LEVEL_PATH
var save_path: String = SaveStore.DEFAULT_PATH
var async_build: bool = false
var _level_load_ready: bool = false
var instant_animations: bool = false
var animation_speed_scale: float = 1.0
var timer_clock: Callable = Callable()
var last_feedback_kind: String = ""
var demo_mode: bool = false
var demo_loop: bool = true
var auto_play_idle_seconds: float = 15.0
var _demo_internal_call: bool = false
var _auto_play_active: bool = false
var _demo_playback_serial: int = 0
var _demo_idle_elapsed: float = 0.0
const PASS_WAVE_SECONDS: float = 0.16
const BOARDING_FLIGHT_SECONDS: float = 0.72
const REFILL_FLIGHT_SECONDS: float = 0.48 / 1.5
const QUEUE_SHIFT_SECONDS: float = 0.20 / 1.5
const DEMO_HIGHLIGHT_SECONDS: float = 0.65
## All bus motion animations run 25% faster (duration divided by 1.25).
const BUS_ANIMATION_SPEEDUP: float = 1.25
const AUTO_RESOLVE_SPEED_MULTIPLIER: float = 2.0

var _dispatch_queue: Array = []  # kept empty; actions apply immediately (non-blocking workflow)
var _dispatch_processing: bool = false
var _preview_state: RefCounted = null
var _preview_terminal: bool = false
var _departing_vehicles: Dictionary = {}  # vid -> true while a full bus's departure animation is active
var _departure_tweens: Dictionary = {}  # vid -> Tween
var _departures_in_flight: int = 0
var _arrivals_in_flight: int = 0
var _departure_generation: int = 0
var _active_tweens: Array[Tween] = []
var _paused_tweens: Array[Tween] = []
var _animations_paused: bool = false
var _animation_generation: int = 0
var _visual_jobs: int = 0
var _pending_terminal_outcome: int = -1
var _early_doom_timer_paused: bool = false
var _early_auto_resolve_check_pending_gen: int = -1
var _completion_speedup_active: bool = false
var _vehicle_jobs: Dictionary = {}  # vid -> Array[Dictionary{job, gen}]
var _vehicle_job_active: Dictionary = {}  # vid -> true while worker coroutine runs
var _bay_wait_jobs: Dictionary = {}  # vid -> true while dispatch job waits for a vacant bay
var _approach_wait_queue: Array = []  # approaching vids waiting to be assigned a vacant bay (FIFO)
var _preferred_bays: Dictionary = {}  # vid -> core bay preference while waiting for assignment
var _lane_owner_vid: String = ""  # single bus currently using the terminal drive lane
var _lane_arrival_queue: Array = []  # approaching buses waiting for lane access (priority)
var _lane_departure_queue: Array = []  # departing buses waiting for lane access

var save_store_override: RefCounted = null
var save_store: RefCounted = null
var progression_override: RefCounted = null
var audio_service_override: Node = null
var achievement_service_override: RefCounted = null
var achievement_service: RefCounted = null
var level_record: Dictionary = {}
var best_score: int = 0
var current_run_assisted: bool = false
var next_level_id: String = ""
var vault_available: bool = true
var hint_calls: int = 0
var hint_vehicle_id: String = ""
var last_frank_call: Dictionary = {}
var score_breakdown: Dictionary = {}
var _frank_quips: RefCounted = null
var _frank_serial: int = 0
var _pre_settings_mode: String = ""
var _settings_timer_was_running: bool = false
var _pre_about_mode: String = ""
var _about_timer_was_running: bool = false
var perf_probe_enabled: bool = false
var _perf_frames: int = 0
var _perf_delta_sum: float = 0.0
var _perf_delta_max: float = 0.0
var auto_resolution_count: int = 0

var level: RefCounted = null
var state: RefCounted = null
var solver_cache: Dictionary = {}
var solution_tracker: Dictionary = {}
var run_timer: RefCounted = null
var mode: String = UI.READY
var run_outcome: int = GameState.OUTCOME_ONGOING
var final_elapsed_ms: int = 0
var placeholder_score: int = 0

var board_view: Control = null
var overlay_view: Control = null
var boarding_director: Node = null
var crt_ticker: Control = null
var audio_service: Node = null
var _garage_layer: Control = null
var _garage_fx: Control = null
var _garage_monitor: Control = null
var _parking_layer: Control = null
var _window_overlay: Control = null
var weather_mode: String = ""
static var _last_random_weather: String = ""
var _vehicle_views: Dictionary = {}
var _visual_vehicle_state: Dictionary = {}
var _visual_waiting: Array[String] = []
var _visual_feed_cursor: int = 0
var _visual_queues_remaining: Array = []
var _feedback_busy: bool = false
var _preconfirm_mode: String = ""
var _confirm_timer_was_running: bool = false
var _confirm_leave_to_home: bool = false
var _prevault_mode: String = ""
var _vault_timer_was_running: bool = false
var _vault_confirm_action: String = "vault_open"
var _app_paused: bool = false
var _paused_by_background: bool = false
var _leaderboard_overlay_open: bool = false
var _leaderboard_paused_timer: bool = false
var _android_back_guard_until_ms: int = 0
var _license_drag_active: bool = false
var _license_drag_moved: bool = false
var _license_drag_last_y: float = 0.0
var _settings_slider_drag_key: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	achievement_service = achievement_service_override
	var cmd_args: PackedStringArray = OS.get_cmdline_args()
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	perf_probe_enabled = cmd_args.has("--operator-perf-probe") or user_args.has("--operator-perf-probe")
	var weather_override: String = OS.get_environment("OPERATOR_WEATHER")
	for raw_arg in cmd_args:
		if str(raw_arg).begins_with("--operator-weather="):
			weather_override = str(raw_arg).substr("--operator-weather=".length())
	for raw_arg2 in user_args:
		if str(raw_arg2).begins_with("--operator-weather="):
			weather_override = str(raw_arg2).substr("--operator-weather=".length())
	if weather_override != "" and WindowOverlay.WEATHER_MODES.has(weather_override):
		weather_mode = weather_override
	run_timer = RunTimer.new(timer_clock)
	if save_store_override != null:
		save_store = save_store_override
		if not bool(save_store.loaded):
			save_store.load_save()
	else:
		save_store = SaveStore.new(save_path)
		save_store.load_save()
	var initial_settings: Dictionary = save_store.get_settings()
	I18n.apply_language(str(initial_settings.get(I18n.LANGUAGE_SETTING_KEY, I18n.DEFAULT_LANGUAGE)))
	_frank_quips = FrankQuips.new()
	if audio_service_override != null:
		audio_service = audio_service_override
	else:
		audio_service = AudioService.new()
		add_child(audio_service)
	Fonts.apply_from_settings(initial_settings)
	Palette.apply_settings(initial_settings)
	if async_build:
		# AppRoot builds the screen piecewise while the explorer spinner keeps
		# animating; no processing/input until the board is complete.
		set_process(false)
		set_process_input(false)
	else:
		_load_level()
		_finish_ready_after_level_load()


func _finish_ready_after_level_load() -> void:
	_level_load_ready = true
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	set_process(true)
	set_process_input(true)
	if demo_mode:
		call_deferred("_start_auto_play")
	if perf_probe_enabled:
		set_process(true)
		print("OPERATOR_PERF ready_ms=%d viewport=%dx%d godot=%s" % [
			Time.get_ticks_msec(),
			int(size.x), int(size.y),
			str(Engine.get_version_info().get("string", "")),
		])


func build_level_async() -> void:
	## Piecewise LevelScreen build used by AppRoot after adding this screen
	## hidden over the explorer. Yielding between chunks lets the selected-card
	## loading spinner keep animating on the main thread.
	if _level_load_ready:
		return
	if not _load_level_data():
		_finish_ready_after_level_load()
		return
	await _prefetch_level_textures()
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_build_board_view_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_build_window_overlay_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_build_garage_layers_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_vehicle_views.clear()
	var total: int = level.vehicles.size()
	var chunk: int = 4
	var started: int = 0
	while started < total:
		_create_vehicle_views_range(started, started + chunk)
		started += chunk
		if started < total:
			await get_tree().process_frame
			if not is_inside_tree():
				return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_build_director_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_build_ticker_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_build_overlay_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var initial: RefCounted = _prepare_initial_state_stage()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_apply_initial_state_stage(initial)
	_finish_ready_after_level_load()


func reset_idle_timer() -> void:
	_demo_idle_elapsed = 0.0


func _process(delta: float) -> void:
	if demo_mode:
		_process_demo_idle(delta)
	else:
		_process_level_idle(delta)
	if not perf_probe_enabled:
		return
	_perf_frames += 1
	_perf_delta_sum += delta
	_perf_delta_max = max(_perf_delta_max, delta)
	if _perf_frames >= 120:
		var avg_ms: float = (_perf_delta_sum / float(_perf_frames)) * 1000.0
		var max_ms: float = _perf_delta_max * 1000.0
		print("OPERATOR_PERF frames=%d fps=%.1f avg_ms=%.2f max_ms=%.2f" % [
			_perf_frames,
			1000.0 / max(0.001, avg_ms),
			avg_ms,
			max_ms,
		])
		_perf_frames = 0
		_perf_delta_sum = 0.0
		_perf_delta_max = 0.0


func _pick_random_weather_mode() -> String:
	var choices: Array[String] = [
		WindowOverlay.WEATHER_CLEAR,
		WindowOverlay.WEATHER_HOT,
		WindowOverlay.WEATHER_PLASMA,
	]
	if _last_random_weather != "":
		choices.erase(_last_random_weather)
	var picked: String = choices[randi() % choices.size()]
	_last_random_weather = picked
	return picked


func _prefetch_level_textures() -> void:
	## Load dynamically-loaded vehicle/token sprites on worker threads while
	## the explorer spinner is visible; otherwise the first board draw loads
	## each sprite synchronously (tens of ms each on Android).
	if level == null:
		return
	var path_vehicles: Dictionary = {}
	var path_tokens: Dictionary = {}
	var request_paths: Dictionary = {}
	for v in level.vehicles:
		var vtype: String = str(v.type)
		var vcolor: String = str(v.color)
		if VehicleArt.has_texture_for(vtype, vcolor):
			continue
		var vpath: String = VehicleArt.texture_path_for(vtype, vcolor)
		if not path_vehicles.has(vpath):
			path_vehicles[vpath] = []
			request_paths[vpath] = true
		(path_vehicles[vpath] as Array).append({"type": vtype, "color": vcolor})
	for raw_color in level.colors:
		var color_id: String = str(raw_color)
		if TokenArt.has_texture_for(color_id):
			continue
		var tpath: String = TokenArt.texture_path_for(color_id)
		if not path_tokens.has(tpath):
			path_tokens[tpath] = []
			request_paths[tpath] = true
		(path_tokens[tpath] as Array).append(color_id)
	var pending: Array[String] = []
	for raw_path in request_paths.keys():
		var path: String = str(raw_path)
		if not ResourceLoader.exists(path):
			continue
		if ResourceLoader.load_threaded_request(path, "", false) == OK:
			pending.append(path)
	while not pending.is_empty():
		var still_pending: Array[String] = []
		for path in pending:
			var status: int = ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				still_pending.append(path)
			elif status == ResourceLoader.THREAD_LOAD_LOADED:
				var tex: Texture2D = ResourceLoader.load_threaded_get(path) as Texture2D
				for info in path_vehicles.get(path, []):
					VehicleArt.store_texture_for(str(info["type"]), str(info["color"]), tex)
				for token_color in path_tokens.get(path, []):
					TokenArt.store_texture_for(str(token_color), tex)
		if still_pending.is_empty():
			break
		pending = still_pending
		await get_tree().process_frame
		if not is_inside_tree():
			return


func _load_level() -> void:
	if not _load_level_data():
		return
	_build_board_view_stage()
	_build_window_overlay_stage()
	_build_garage_layers_stage()
	_vehicle_views.clear()
	_create_vehicle_views_range(0, level.vehicles.size())
	_build_director_stage()
	_build_ticker_stage()
	_build_overlay_stage()
	var initial: RefCounted = _prepare_initial_state_stage()
	_apply_initial_state_stage(initial)


func _load_level_data() -> bool:
	var types_res: Dictionary = VehicleTypes.load_file(TYPES_PATH)
	var capacities: Dictionary = types_res.get("capacities", {}) if bool(types_res.get("ok", false)) else {}
	var parsed: Dictionary = LevelDef.from_file(level_path, capacities)
	if not bool(parsed.get("ok", false)):
		push_error("LevelScreen failed to load level: " + str(parsed.get("errors", [])))
		return false
	level = parsed["level"]
	if weather_mode == "":
		weather_mode = _pick_random_weather_mode()
	solver_cache = Core.new_solver_cache()
	solution_tracker = StoredSolutions.new_tracker(level)
	return true


func _build_board_view_stage() -> void:
	board_view = BoardView.new()
	add_child(board_view)
	board_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	board_view.billboard_text = _frank_quips.billboard_text() if _frank_quips != null else "Better Call Frank"
	board_view.bind_level(level)

	_parking_layer = Control.new()
	_parking_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board_view.add_child(_parking_layer)


func _build_window_overlay_stage() -> void:
	# Window weather/glass shader stack: above the terminal board/parking
	# layer, below the CRT monitor stack.
	_window_overlay = WindowOverlay.new()
	_window_overlay.weather_mode = weather_mode
	board_view.add_child(_window_overlay)
	_apply_weather_effect_visibility()


func _build_garage_layers_stage() -> void:
	_garage_layer = Control.new()
	_garage_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_garage_layer.clip_contents = true
	board_view.add_child(_garage_layer)
	_garage_fx = GarageFxView.new()
	board_view.add_child(_garage_fx)
	_garage_monitor = CrtMonitorView.new()
	board_view.add_child(_garage_monitor)


func _create_vehicle_views_range(start_index: int, end_index: int) -> void:
	var count: int = level.vehicles.size()
	var stop: int = mini(end_index, count)
	for i in range(maxi(0, start_index), stop):
		var v = level.vehicles[i]
		var vv: Control = VehicleView.new()
		vv.vehicle_id = v.id
		vv.logical_color = v.color
		vv.vehicle_type = v.type
		vv.footprint_size = Vector2i(v.length, v.width)
		_garage_layer.add_child(vv)
		_vehicle_views[v.id] = vv


func _build_director_stage() -> void:
	boarding_director = BoardingDirector.new()
	add_child(boarding_director)
	boarding_director.setup(self, board_view, level)


func _build_ticker_stage() -> void:
	crt_ticker = CrtTicker.new()
	crt_ticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_garage_layer.add_child(crt_ticker)
	if audio_service != null and audio_service.has_signal("music_started"):
		if not audio_service.is_connected("music_started", Callable(self, "_on_music_started")):
			audio_service.connect("music_started", Callable(self, "_on_music_started"))


func _build_overlay_stage() -> void:
	overlay_view = OverlayView.new()
	add_child(overlay_view)
	overlay_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_view.about_license_read_to_end.connect(_on_about_license_read_to_end)
	if save_store != null:
		var saved_settings: Dictionary = save_store.get_settings()
		_apply_settings_to_overlay(saved_settings)
		if audio_service != null:
			audio_service.configure(
				int(saved_settings.get("soundVolume", AudioSettings.DEFAULT_SOUND_VOLUME)),
				int(saved_settings.get("musicVolume", AudioSettings.DEFAULT_MUSIC_VOLUME)),
				save_store
			)
	_refresh_level_record()
	overlay_view.demo_mode = demo_mode
	overlay_view.set_next_available(next_level_id != "" and not demo_mode)
	if demo_mode:
		vault_available = true
		overlay_view.set_vault_available(true)
		if board_view != null:
			board_view.vault_available = true


func _prepare_initial_state_stage() -> RefCounted:
	mode = UI.READY
	run_outcome = GameState.OUTCOME_ONGOING
	final_elapsed_ms = 0
	placeholder_score = 0
	hint_calls = 0
	hint_vehicle_id = ""
	current_run_assisted = false
	score_breakdown = {}
	auto_resolution_count = 0
	run_timer.reset()
	return Core.initial_state(level)


func _apply_initial_state_stage(initial: RefCounted) -> void:
	_apply_state_to_view(initial)
	_clear_result()
	overlay_view.set_mode(mode)
	_on_resized()
	# Entering a new level screen while a song is already playing must resume
	# the now-playing ticker even though music_started fired on the prior screen.
	if crt_ticker != null and not crt_ticker.active and audio_service != null \
			and audio_service.has_method("current_playing_music_title"):
		var playing_title: String = str(audio_service.current_playing_music_title())
		if playing_title != "":
			if not crt_ticker.resume_track(playing_title) \
					and not crt_ticker.was_track_finished(playing_title):
				_on_music_started(playing_title)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if bool(get_meta("operator_modal_open", false)):
			return
		if not _level_load_ready:
			return
		# Godot/Android can deliver the back request more than once per press.
		if OS.get_name() == "Android":
			var now_ms: int = Time.get_ticks_msec()
			if now_ms < _android_back_guard_until_ms:
				return
			_android_back_guard_until_ms = now_ms + 180
		_on_back_pressed()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		_app_paused = true
		_demo_idle_elapsed = 0.0
		if not _paused_by_background and mode != UI.CONFIRM_FORFEIT and mode != UI.CONFIRM_VAULT and mode != UI.SETTINGS and mode != UI.ABOUT and mode != UI.VAULTING and run_timer != null and run_timer.is_running():
			run_timer.pause()
			_paused_by_background = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_app_paused = false
		_demo_idle_elapsed = 0.0
		if save_store != null and Palette.apply_settings(save_store.get_settings()) and is_inside_tree():
			Palette.redraw_tree(get_tree().root)
		if _paused_by_background:
			_paused_by_background = false
			if mode != UI.CONFIRM_FORFEIT and mode != UI.CONFIRM_VAULT and mode != UI.SETTINGS and mode != UI.ABOUT and mode != UI.VAULTING and run_timer != null and run_timer.is_paused():
				run_timer.resume()


func _handle_settings_slider_input(event: InputEvent) -> bool:
	if overlay_view == null or mode != UI.SETTINGS:
		return false
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			var key: String = overlay_view.settings_slider_key_at(mb.position)
			if key != "":
				_settings_slider_drag_key = key
				_apply_settings_slider(key, overlay_view.settings_slider_value_at(key, mb.position.x))
				return true
		elif _settings_slider_drag_key != "":
			_settings_slider_drag_key = ""
			return true
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _settings_slider_drag_key != "" and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_apply_settings_slider(_settings_slider_drag_key,
				overlay_view.settings_slider_value_at(_settings_slider_drag_key, mm.position.x))
			return true
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			var key2: String = overlay_view.settings_slider_key_at(st.position)
			if key2 != "":
				_settings_slider_drag_key = key2
				_apply_settings_slider(key2, overlay_view.settings_slider_value_at(key2, st.position.x))
				return true
		elif _settings_slider_drag_key != "":
			_settings_slider_drag_key = ""
			return true
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if _settings_slider_drag_key != "":
			_apply_settings_slider(_settings_slider_drag_key,
				overlay_view.settings_slider_value_at(_settings_slider_drag_key, sd.position.x))
			return true
	return false


func _input(event: InputEvent) -> void:
	if _handle_about_license_input(event):
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
		return
	if _handle_settings_slider_input(event):
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_pointer(mb.position)
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_handle_pointer(st.position)
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		# Android back arrives as NOTIFICATION_WM_GO_BACK_REQUEST; avoid
		# handling it a second time as a desktop Escape key.
		if OS.get_name() == "Android":
			return
		var key: InputEventKey = event
		if key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.is_action_pressed("ui_cancel")):
			_on_back_pressed()
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()


func _open_about_license_link_at(pos: Vector2) -> bool:
	if overlay_view == null:
		return false
	var url: String = overlay_view.license_link_at(pos)
	if url == "":
		return false
	var observer: Callable = Callable(achievement_service, "on_external_link") if achievement_service != null and not demo_mode else Callable()
	if ExternalLinks.is_http_url(url):
		ExternalLinks.open(url, "license", observer)
	return true


func _on_about_license_read_to_end(kind: String) -> void:
	if achievement_service != null and not demo_mode:
		achievement_service.on_license_read_to_end(kind)


func _handle_about_license_input(event: InputEvent) -> bool:
	if overlay_view == null or mode != UI.ABOUT or not overlay_view.about_license_open:
		_license_drag_active = false
		return false
	var scroll_step: float = float(Fonts.body_size()) * 2.0
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			overlay_view.scroll_about_license(-scroll_step)
			return true
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			overlay_view.scroll_about_license(scroll_step)
			return true
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_license_drag_active = true
				_license_drag_moved = false
				_license_drag_last_y = mb.position.y
				overlay_view.begin_about_license_drag(mb.position.y)
			elif _license_drag_active:
				_license_drag_active = false
				if _license_drag_moved:
					overlay_view.end_about_license_drag()
				else:
					_handle_pointer(mb.position)
			return true
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _license_drag_active and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			var dy: float = _license_drag_last_y - mm.position.y
			if absf(dy) > 6.0:
				_license_drag_moved = true
			if _license_drag_moved:
				overlay_view.update_about_license_drag(dy, mm.position.y)
				_license_drag_last_y = mm.position.y
		return _license_drag_active
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_license_drag_active = true
			_license_drag_moved = false
			_license_drag_last_y = st.position.y
			overlay_view.begin_about_license_drag(st.position.y)
		elif _license_drag_active:
			_license_drag_active = false
			if _license_drag_moved:
				overlay_view.end_about_license_drag()
			else:
				_handle_pointer(st.position)
		return true
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if _license_drag_active:
			var dy2: float = _license_drag_last_y - sd.position.y
			if absf(dy2) > 6.0:
				_license_drag_moved = true
			if _license_drag_moved:
				overlay_view.update_about_license_drag(dy2, sd.position.y)
				_license_drag_last_y = sd.position.y
		return true
	return false


func _convert_demo_to_playable() -> void:
	if not demo_mode:
		return
	demo_mode = false
	if overlay_view != null:
		overlay_view.demo_mode = false
	# Start a clean, normal run from the initial state so auto-play progress is
	# never carried into the player's save/score.
	_restart_level()


func _handle_pointer(pos: Vector2) -> void:
	_demo_idle_elapsed = 0.0
	if mode == UI.SETTINGS and overlay_view != null:
		var slider_key: String = overlay_view.settings_slider_key_at(pos)
		if slider_key != "":
			if demo_mode and _auto_play_active:
				_stop_auto_play()
			_apply_settings_slider(slider_key, overlay_view.settings_slider_value_at(slider_key, pos.x))
			return
	if demo_mode:
		if _auto_play_active:
			# Stop auto-play on any tap, but never swallow the tap: an icon
			# under the pointer still performs its own action.
			_stop_auto_play()
		var demo_button: String = overlay_view.button_at(pos)
		if demo_button == "":
			if _next_song_hit(pos):
				_request_next_song()
				return
			# Board tap: take over the level for normal play from its start.
			_convert_demo_to_playable()
		elif demo_button == "restart":
			# Restart while watching the demo should yield a playable level.
			_convert_demo_to_playable()
			return
		else:
			_on_overlay_button(demo_button)
			return
	match mode:
		UI.CONFIRM_FORFEIT, UI.CONFIRM_VAULT, UI.MENU, UI.WON, UI.DEADLOCK_LOSS, UI.DOOMED_LOSS, UI.SETTINGS, UI.ABOUT:
			if mode == UI.ABOUT and overlay_view.about_license_open and _open_about_license_link_at(pos):
				return
			var button: String = overlay_view.button_at(pos)
			if button != "":
				_on_overlay_button(button)
				return
			if (mode == UI.WON or mode == UI.DEADLOCK_LOSS or mode == UI.DOOMED_LOSS) and _vault_door_at(pos):
				_on_overlay_button("vault_door")
				return
			if _next_song_hit(pos):
				_request_next_song()
		UI.RESOLVING:
			# Top-bar menu buttons always remain active; bus taps apply
			# immediately against the latest logical state (no queue wait).
			var resolving_hud: String = overlay_view.button_at(pos)
			if resolving_hud != "":
				_on_overlay_button(resolving_hud)
				return
			if not _feedback_busy and _frank_billboard_at(pos):
				request_hint()
				return
			if _vault_door_at(pos):
				_on_overlay_button("vault_door")
				return
			var queued_tapped: String = _vehicle_at(pos)
			if queued_tapped != "":
				request_dispatch(queued_tapped)
				return
			if _next_song_hit(pos):
				_request_next_song()
			return
		UI.AUTO_FINISHING:
			var auto_hud: String = overlay_view.button_at(pos)
			if auto_hud != "":
				_on_overlay_button(auto_hud)
				return
			if _vault_door_at(pos):
				_on_overlay_button("vault_door")
				return
			if _next_song_hit(pos):
				_request_next_song()
			return
		UI.VAULTING:
			return
		UI.READY:
			var hud_button: String = overlay_view.button_at(pos)
			if hud_button != "":
				_on_overlay_button(hud_button)
				return
			if not _feedback_busy and _frank_billboard_at(pos):
				request_hint()
				return
			if _vault_door_at(pos):
				_on_overlay_button("vault_door")
				return
			var tapped: String = _vehicle_at(pos)
			if tapped != "":
				request_dispatch(tapped)
				return
			if _next_song_hit(pos):
				_request_next_song()


func _next_song_control_active() -> bool:
	return mode == UI.READY or mode == UI.RESOLVING or mode == UI.AUTO_FINISHING \
		or mode == UI.DEADLOCK_LOSS or mode == UI.DOOMED_LOSS


func _next_song_at(pos: Vector2) -> bool:
	if board_view == null:
		return false
	return board_view.next_song_rect().has_point(pos)


func _next_song_hit(pos: Vector2) -> bool:
	if not _next_song_control_active():
		return false
	if _vehicle_at(pos) != "":
		return false
	return _next_song_at(pos)


func _request_next_song() -> void:
	var advanced: bool = false
	if audio_service != null and audio_service.has_method("next_music_track"):
		advanced = bool(audio_service.next_music_track())
	if advanced and not demo_mode and achievement_service != null:
		achievement_service.on_next_song_skipped()


func _frank_billboard_at(pos: Vector2) -> bool:
	if board_view == null or demo_mode:
		return false
	return board_view.frank_billboard_rect().grow(6.0).has_point(pos)


func _vault_door_at(pos: Vector2) -> bool:
	if board_view == null or demo_mode or not vault_available:
		return false
	return board_view.vault_door_rect().grow(4.0).has_point(pos)


func _vehicle_at(pos: Vector2) -> String:
	for vid in _vehicle_views.keys():
		var vs: Dictionary = _visual_vehicle_state.get(vid, {})
		if str(vs.get("location", "")) != "garage":
			continue
		var vv: Control = _vehicle_views[vid]
		if not vv.visible:
			continue
		var local: Vector2 = vv.get_global_transform_with_canvas().affine_inverse() * pos
		if Rect2(Vector2.ZERO, vv.size).has_point(local):
			return str(vid)
	return ""


func begin_leaderboard_overlay() -> void:
	## AppRoot overlays the leaderboard screen above this level screen; pause
	## the running timer and demo until it closes without forfeiting the run.
	_leaderboard_overlay_open = true
	_demo_idle_elapsed = 0.0
	if _auto_play_active:
		_stop_auto_play()
	if run_timer != null and run_timer.is_running():
		run_timer.pause()
		_leaderboard_paused_timer = true


func end_leaderboard_overlay() -> void:
	_leaderboard_overlay_open = false
	_demo_idle_elapsed = 0.0
	if _leaderboard_paused_timer:
		_leaderboard_paused_timer = false
		if run_timer != null and run_timer.is_paused() and not _app_paused and not _paused_by_background:
			run_timer.resume()


func _on_overlay_button(button: String) -> void:
	if button.begins_with("settings_theme_"):
		_set_theme_setting(button.trim_prefix("settings_theme_"))
		return
	if button == "about_godot_license":
		overlay_view.open_about_license(OverlayView.LICENSE_KIND_GODOT)
		return
	if button == "about_other_licenses":
		overlay_view.open_about_license(OverlayView.LICENSE_KIND_OTHER)
		return
	if button == "about_license":
		overlay_view.open_about_license(OverlayView.LICENSE_KIND_OTHER)
		return
	if button == "about_license_close":
		overlay_view.close_about_license()
		return
	if demo_mode:
		match button:
			"back", "levels":
				_exit_demo()
			"home":
				_exit_demo(true)
			"restart":
				_restart_level()
			"settings":
				if mode == UI.SETTINGS:
					_close_settings()
				else:
					_open_settings()
			"about":
				if mode == UI.ABOUT:
					_close_about()
				else:
					_open_about_from_bar()
			"settings_auto_play":
				_toggle_setting("autoPlay")
			"settings_weather_effects":
				_toggle_setting("weatherEffects")
			"settings_auto_resolve":
				_toggle_setting("autoResolve")
			"settings_about":
				_open_about()
			"about_close":
				_close_about()
			"settings_close":
				_close_settings()
			"vault":
				_abort_runtime_animations()
				demo_mode = false
				vault_screen_requested.emit()
		return
	match button:
		"back":
			_on_back_pressed()
		"home":
			_handle_home_button()
		"levels":
			_handle_levels_button()
		"restart", "play":
			_restart_level()
		"cancel":
			_cancel_confirm()
		"forfeit":
			_confirm_forfeit()
		"cancel_vault":
			_cancel_vault_confirm()
		"confirm_vault":
			_confirm_vault()
		"settings":
			if mode == UI.SETTINGS:
				_close_settings()
			else:
				_open_settings()
		"about":
			if mode == UI.ABOUT:
				_close_about()
			else:
				_open_about_from_bar()
		"settings_auto_play":
			_toggle_setting("autoPlay")
		"settings_weather_effects":
			_toggle_setting("weatherEffects")
		"settings_auto_resolve":
			_toggle_setting("autoResolve")
		"settings_about":
			_open_about()
		"about_close":
			_close_about()
		"settings_close":
			_close_settings()
		"vault":
			if mode == UI.CONFIRM_VAULT:
				_cancel_vault_confirm()
			elif mode == UI.CONFIRM_FORFEIT:
				_cancel_confirm(false)
				_request_open_vault_screen()
			elif mode == UI.SETTINGS:
				_close_settings(false)
				_request_open_vault_screen()
			else:
				_request_open_vault_screen()
		"vault_door":
			_request_vault_door()
		"next":
			_request_next_level()


func _handle_home_button() -> void:
	## App-name / logo tap: leave the level and return Home. While a run is
	## active, confirm first via the leave-level modal (same pause/resume
	## semantics as leaving to the level selector).
	if demo_mode:
		_exit_demo(true)
		return
	if mode == UI.VAULTING:
		return
	if mode == UI.MENU:
		_leave_level(true)
		return
	if mode == UI.CONFIRM_FORFEIT:
		_cancel_confirm(false)
	elif mode == UI.SETTINGS:
		_close_settings(false)
		if mode == UI.CONFIRM_FORFEIT:
			_cancel_confirm(false)
		elif mode == UI.CONFIRM_VAULT:
			_cancel_vault_confirm(false)
	elif mode == UI.CONFIRM_VAULT:
		_cancel_vault_confirm(false)
	if _run_needs_leave_confirm():
		_preconfirm_mode = mode
		_confirm_leave_to_home = true
		_pause_timer_for_modal_if_idle(UI.CONFIRM_FORFEIT)
		mode = UI.CONFIRM_FORFEIT
		overlay_view.set_mode(mode)
		return
	_leave_level(true)


func _handle_levels_button() -> void:
	## Top-bar Choose Level button: returns to level select (forfeiting an
	## active run via the leave-level confirm), matching the current leave
	## behavior without marking the level vaulted.
	if demo_mode:
		_exit_demo()
		return
	if mode == UI.VAULTING:
		return
	if mode == UI.MENU:
		level_select_requested.emit()
		return
	if mode == UI.CONFIRM_FORFEIT:
		_cancel_confirm()
		return
	if mode == UI.SETTINGS:
		_close_settings(false)
		if mode == UI.CONFIRM_FORFEIT:
			_cancel_confirm(false)
		elif mode == UI.CONFIRM_VAULT:
			_cancel_vault_confirm(false)
	elif mode == UI.CONFIRM_VAULT:
		_cancel_vault_confirm(false)
	_on_back_pressed()


func _run_needs_leave_confirm() -> bool:
	## Leaving/vaulting only needs a forfeit confirmation while a run is in
	## progress: before the first dispatch or after the level has fully settled
	## (score saved / fail resolved) no confirmation is needed.
	if run_timer == null:
		return false
	if run_timer.is_running() or run_timer.is_paused():
		return true
	if run_outcome != GameState.OUTCOME_ONGOING:
		return false
	if mode == UI.RESOLVING or mode == UI.AUTO_FINISHING:
		return true
	return false


func _on_back_pressed() -> void:
	if mode == UI.ABOUT:
		if overlay_view != null and overlay_view.about_license_open:
			overlay_view.close_about_license()
		else:
			_close_about()
		return
	if mode == UI.SETTINGS:
		_close_settings()
		return
	if demo_mode:
		_exit_demo()
		return
	if mode == UI.CONFIRM_FORFEIT:
		_cancel_confirm()
		return
	if mode == UI.CONFIRM_VAULT:
		_cancel_vault_confirm()
		return
	if mode == UI.MENU or mode == UI.VAULTING:
		return
	if not _run_needs_leave_confirm():
		_leave_level_to_select()
		return
	_preconfirm_mode = mode
	_confirm_leave_to_home = false
	_pause_timer_for_modal_if_idle(UI.CONFIRM_FORFEIT)
	mode = UI.CONFIRM_FORFEIT
	overlay_view.set_mode(mode)


func _cancel_confirm(allow_auto: bool = true) -> void:
	if mode != UI.CONFIRM_FORFEIT:
		return
	var return_mode: String = _preconfirm_mode if _preconfirm_mode != "" else UI.READY
	_preconfirm_mode = ""
	_confirm_leave_to_home = false
	mode = return_mode
	_resume_after_modal(UI.CONFIRM_FORFEIT, return_mode)
	overlay_view.set_mode(mode)
	_refresh_overlay_result()
	if allow_auto:
		_settle_or_resolve_after_action()


func _confirm_forfeit() -> void:
	if mode != UI.CONFIRM_FORFEIT:
		return
	var to_home: bool = _confirm_leave_to_home
	_confirm_leave_to_home = false
	_leave_level(to_home)


func _leave_level_to_select() -> void:
	_leave_level(false)


func _leave_level(to_home: bool = false) -> void:
	_abort_runtime_animations()
	mode = UI.MENU
	run_timer.stop()
	_confirm_timer_was_running = false
	_preconfirm_mode = ""
	_confirm_leave_to_home = false
	_prevault_mode = ""
	_vault_timer_was_running = false
	_vault_confirm_action = "vault_open"
	_pre_settings_mode = ""
	_settings_timer_was_running = false
	_pre_about_mode = ""
	_about_timer_was_running = false
	final_elapsed_ms = 0
	placeholder_score = 0
	score_breakdown = {}
	hint_calls = 0
	hint_vehicle_id = ""
	run_outcome = GameState.OUTCOME_ONGOING
	current_run_assisted = false
	_feedback_busy = false
	_clear_hint_visuals(true)
	_clear_result()
	overlay_view.set_mode(mode)
	if to_home:
		home_requested.emit()
	else:
		level_select_requested.emit()


func _request_open_vault_screen() -> void:
	if mode != UI.READY and mode != UI.RESOLVING and mode != UI.AUTO_FINISHING \
			and mode != UI.WON and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS:
		return
	if _run_needs_leave_confirm():
		_open_vault_confirm("vault_open")
	else:
		_exit_run_to_vault_screen()


func _request_vault_door() -> void:
	if demo_mode or not vault_available:
		return
	if _run_needs_leave_confirm():
		_open_vault_confirm("vault_door")
	else:
		_request_vault()


func _open_vault_confirm(action: String = "vault_open") -> void:
	if demo_mode:
		return
	if mode != UI.READY and mode != UI.RESOLVING and mode != UI.AUTO_FINISHING \
			and mode != UI.WON and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS:
		return
	if level == null or state == null:
		return
	_vault_confirm_action = action
	_prevault_mode = mode
	_pause_timer_for_modal_if_idle(UI.CONFIRM_VAULT)
	mode = UI.CONFIRM_VAULT
	overlay_view.set_mode(mode)


func _cancel_vault_confirm(allow_auto: bool = true) -> void:
	if mode != UI.CONFIRM_VAULT:
		return
	var return_mode: String = _prevault_mode if _prevault_mode != "" else UI.READY
	_prevault_mode = ""
	_vault_confirm_action = "vault_open"
	mode = return_mode
	_resume_after_modal(UI.CONFIRM_VAULT, return_mode)
	overlay_view.set_mode(mode)
	_refresh_overlay_result()
	if allow_auto:
		_settle_or_resolve_after_action()


func _confirm_vault() -> void:
	if mode != UI.CONFIRM_VAULT:
		return
	var action: String = _vault_confirm_action
	mode = _prevault_mode if _prevault_mode != "" else UI.READY
	_prevault_mode = ""
	_vault_timer_was_running = false
	_vault_confirm_action = "vault_open"
	if action == "vault_door" and vault_available:
		_request_vault()
		return
	# Top-left Vault opens the vaulted-levels screen; it forfeits an active
	# run without adding the current level to the Vault (that is the vault-door
	# image's action). Solved levels also land here.
	_exit_run_to_vault_screen()


func _exit_run_to_vault_screen() -> void:
	_abort_runtime_animations()
	mode = UI.MENU
	run_timer.stop()
	_confirm_timer_was_running = false
	_preconfirm_mode = ""
	_pre_settings_mode = ""
	_settings_timer_was_running = false
	_pre_about_mode = ""
	_about_timer_was_running = false
	final_elapsed_ms = 0
	placeholder_score = 0
	score_breakdown = {}
	hint_calls = 0
	hint_vehicle_id = ""
	run_outcome = GameState.OUTCOME_ONGOING
	current_run_assisted = false
	_feedback_busy = false
	_clear_hint_visuals(true)
	_clear_result()
	overlay_view.set_mode(mode)
	vault_screen_requested.emit()


func _is_pure_modal_mode(m: String) -> bool:
	return m == UI.SETTINGS or m == UI.ABOUT or m == UI.CONFIRM_FORFEIT or m == UI.CONFIRM_VAULT


func _get_modal_pause_flag(m: String) -> bool:
	match m:
		UI.SETTINGS:
			return _settings_timer_was_running
		UI.ABOUT:
			return _about_timer_was_running
		UI.CONFIRM_FORFEIT:
			return _confirm_timer_was_running
		UI.CONFIRM_VAULT:
			return _vault_timer_was_running
	return false


func _set_modal_pause_flag(m: String, value: bool) -> void:
	match m:
		UI.SETTINGS:
			_settings_timer_was_running = value
		UI.ABOUT:
			_about_timer_was_running = value
		UI.CONFIRM_FORFEIT:
			_confirm_timer_was_running = value
		UI.CONFIRM_VAULT:
			_vault_timer_was_running = value


func _pause_timer_for_modal_if_idle(modal_mode: String) -> void:
	## Modals do not freeze active cascades. If the board is already idle when
	## the modal opens, pause the run timer immediately.
	if run_timer == null or not run_timer.is_running():
		return
	if level == null or state == null:
		return
	if not _is_steady_idle():
		return
	run_timer.pause()
	_set_modal_pause_flag(modal_mode, true)


func _resume_after_modal(from_mode: String, to_mode: String) -> void:
	var was_paused: bool = _get_modal_pause_flag(from_mode)
	_set_modal_pause_flag(from_mode, false)
	if _is_pure_modal_mode(to_mode):
		if was_paused:
			_set_modal_pause_flag(to_mode, _get_modal_pause_flag(to_mode) or true)
		return
	if was_paused and run_timer != null and run_timer.is_paused() and run_outcome == GameState.OUTCOME_ONGOING:
		run_timer.resume()


func _open_settings() -> void:
	if mode != UI.READY and mode != UI.MENU and mode != UI.RESOLVING and mode != UI.AUTO_FINISHING \
			and mode != UI.WON and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS \
			and mode != UI.CONFIRM_FORFEIT and mode != UI.CONFIRM_VAULT:
		return
	_pre_settings_mode = mode
	_settings_timer_was_running = false
	_demo_idle_elapsed = 0.0
	_settings_slider_drag_key = ""
	mode = UI.SETTINGS
	_pause_timer_for_modal_if_idle(UI.SETTINGS)
	if save_store != null:
		_apply_settings_to_overlay(save_store.get_settings())
	overlay_view.set_mode(mode)


func _open_about() -> void:
	if mode != UI.SETTINGS:
		return
	_pre_about_mode = UI.SETTINGS
	_about_timer_was_running = false
	mode = UI.ABOUT
	overlay_view.set_mode(mode)


func _open_about_from_bar() -> void:
	if mode == UI.ABOUT:
		return
	if mode == UI.SETTINGS:
		_pre_about_mode = UI.SETTINGS
		_about_timer_was_running = false
		mode = UI.ABOUT
		overlay_view.set_mode(mode)
		return
	if mode != UI.READY and mode != UI.MENU and mode != UI.RESOLVING and mode != UI.AUTO_FINISHING \
			and mode != UI.WON and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS \
			and mode != UI.CONFIRM_FORFEIT and mode != UI.CONFIRM_VAULT:
		return
	_pre_about_mode = mode
	_about_timer_was_running = false
	_demo_idle_elapsed = 0.0
	mode = UI.ABOUT
	_pause_timer_for_modal_if_idle(UI.ABOUT)
	overlay_view.set_mode(mode)


func _close_about() -> void:
	if mode != UI.ABOUT:
		return
	var return_mode: String = _pre_about_mode if _pre_about_mode != "" else UI.READY
	_pre_about_mode = ""
	if return_mode == UI.SETTINGS:
		if _about_timer_was_running:
			_settings_timer_was_running = true
		_about_timer_was_running = false
		mode = UI.SETTINGS
		overlay_view.set_mode(mode)
		return
	mode = return_mode
	_resume_after_modal(UI.ABOUT, return_mode)
	overlay_view.set_mode(mode)
	if mode == UI.WON or mode == UI.DEADLOCK_LOSS or mode == UI.DOOMED_LOSS:
		_refresh_overlay_result()
	if not _is_modal_mode():
		_settle_or_resolve_after_action()


func _close_settings(allow_auto: bool = true) -> void:
	if mode != UI.SETTINGS:
		return
	_settings_slider_drag_key = ""
	var return_mode: String = _pre_settings_mode if _pre_settings_mode != "" else UI.READY
	_pre_settings_mode = ""
	mode = return_mode
	_resume_after_modal(UI.SETTINGS, return_mode)
	if demo_mode:
		_demo_idle_elapsed = 0.0
		if not _is_auto_play_enabled():
			_stop_auto_play()
	overlay_view.set_mode(mode)
	if mode == UI.WON or mode == UI.DEADLOCK_LOSS or mode == UI.DOOMED_LOSS:
		_refresh_overlay_result()
	if allow_auto and not _is_modal_mode():
		_settle_or_resolve_after_action()


func _apply_settings_to_overlay(settings: Dictionary) -> void:
	if overlay_view == null:
		return
	overlay_view.set_settings(
		int(settings.get("soundVolume", AudioSettings.DEFAULT_SOUND_VOLUME)),
		int(settings.get("musicVolume", AudioSettings.DEFAULT_MUSIC_VOLUME)),
		bool(settings.get("autoPlay", true)),
		str(settings.get("theme", "system")),
		clampi(FontScale.index_for_value(settings.get("fontScale", FontScale.DEFAULT_VALUE)), 0, FontScale.VALUES.size() - 1),
		bool(settings.get("weatherEffects", true)),
		bool(settings.get("autoResolve", true))
	)


func _is_weather_effects_enabled() -> bool:
	if save_store == null:
		return true
	return bool(save_store.get_settings().get("weatherEffects", true))


func _apply_weather_effect_visibility() -> void:
	if _window_overlay == null:
		return
	if _is_weather_effects_enabled():
		_window_overlay.set_weather_mode(weather_mode)
	else:
		_window_overlay.visible = false


func _apply_settings_slider(key: String, value: int) -> void:
	if key == "font":
		_set_font_scale_index(value)
		return
	_set_volume_setting(key, value)


func _set_font_scale_index(index: int) -> void:
	if mode != UI.SETTINGS or save_store == null:
		return
	var safe_index: int = clampi(index, 0, FontScale.VALUES.size() - 1)
	var scale_value: float = FontScale.value_for_index(safe_index)
	if not save_store.set_setting("fontScale", scale_value):
		return
	Fonts.FONT_SCALE = scale_value
	var updated: Dictionary = save_store.get_settings()
	_apply_settings_to_overlay(updated)
	if is_inside_tree():
		Palette.redraw_tree(get_tree().root)
	if audio_service != null:
		audio_service.play_cue("settings")


func _set_volume_setting(key: String, percent: int) -> void:
	if mode != UI.SETTINGS or save_store == null:
		return
	var volume_key: String = "soundVolume" if key == "sound" else "musicVolume"
	if not save_store.set_setting(volume_key, percent):
		return
	var updated: Dictionary = save_store.get_settings()
	_apply_settings_to_overlay(updated)
	if audio_service != null:
		var volume: int = int(updated.get(volume_key, AudioSettings.default_volume_for_key(volume_key)))
		if volume_key == "soundVolume":
			audio_service.set_sound_volume(volume)
		else:
			audio_service.set_music_volume(volume)
		audio_service.play_cue("settings")
	if volume_key == "soundVolume" and percent == 0 and not demo_mode and achievement_service != null:
		achievement_service.on_sfx_muted()


func _toggle_setting(key: String) -> void:
	if mode != UI.SETTINGS or save_store == null:
		return
	var current: Dictionary = save_store.get_settings()
	var next_value: bool = not bool(current.get(key, true))
	save_store.set_setting(key, next_value)
	var updated: Dictionary = save_store.get_settings()
	_apply_settings_to_overlay(updated)
	if key == "weatherEffects":
		_apply_weather_effect_visibility()
	var auto_play_on: bool = bool(updated.get("autoPlay", true))
	if key == "autoPlay" and demo_mode:
		_demo_idle_elapsed = 0.0
		if not auto_play_on:
			_stop_auto_play()
	if audio_service != null:
		audio_service.play_cue("settings")


func _set_theme_setting(theme_id: String) -> void:
	if mode != UI.SETTINGS or save_store == null:
		return
	if not Palette.THEME_MODES.has(theme_id):
		return
	if not save_store.set_setting("theme", theme_id):
		return
	if not demo_mode and achievement_service != null:
		achievement_service.on_theme_selected(theme_id)
	var updated: Dictionary = save_store.get_settings()
	_apply_settings_to_overlay(updated)
	Palette.apply_settings(updated)
	if is_inside_tree():
		Palette.redraw_tree(get_tree().root)
	if audio_service != null:
		audio_service.play_cue("settings")


func _refresh_vault_count() -> void:
	if overlay_view == null:
		return
	var count: int = 0
	if progression_override != null:
		count = progression_override.vault_count()
	overlay_view.set_vault_count(count)


func _refresh_level_record() -> void:
	level_record = {}
	best_score = 0
	if save_store == null or level == null:
		_refresh_vault_count()
		return
	level_record = save_store.get_level(level.content_hash())
	var best_raw: Variant = level_record.get("bestScore", null)
	if best_raw != null:
		best_score = int(best_raw)
	vault_available = not bool(level_record.get("solved", false))
	if overlay_view != null:
		overlay_view.set_vault_available(vault_available)
	if board_view != null:
		board_view.vault_available = vault_available
	_refresh_vault_count()


func _restart_level() -> void:
	if level == null:
		return
	if mode != UI.READY and mode != UI.RESOLVING and mode != UI.AUTO_FINISHING \
			and mode != UI.WON and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS \
			and mode != UI.MENU and mode != UI.CONFIRM_FORFEIT and mode != UI.CONFIRM_VAULT \
			and mode != UI.SETTINGS and mode != UI.ABOUT:
		return
	_abort_runtime_animations()
	run_timer.reset()
	run_outcome = GameState.OUTCOME_ONGOING
	final_elapsed_ms = 0
	placeholder_score = 0
	score_breakdown = {}
	hint_calls = 0
	hint_vehicle_id = ""
	current_run_assisted = false
	auto_resolution_count = 0
	_refresh_level_record()
	if demo_mode:
		vault_available = true
		overlay_view.set_vault_available(true)
		if board_view != null:
			board_view.vault_available = true
	_feedback_busy = false
	last_feedback_kind = ""
	_demo_idle_elapsed = 0.0
	_preconfirm_mode = ""
	_confirm_timer_was_running = false
	_prevault_mode = ""
	_vault_timer_was_running = false
	_vault_confirm_action = "vault_open"
	_pre_settings_mode = ""
	_settings_timer_was_running = false
	_pre_about_mode = ""
	_about_timer_was_running = false
	_paused_by_background = false
	board_view.parking_shake_offset = Vector2.ZERO
	board_view.parking_warning = 0.0
	board_view.highlight_slot = -1
	board_view.vault_suction = 0.0
	board_view.vault_target = Vector2.ZERO
	overlay_view.vault_target_rect = Rect2()
	overlay_view.vault_progress = 0.0
	_clear_hint_visuals(true)
	solution_tracker = StoredSolutions.new_tracker(level)
	mode = UI.READY
	var initial = Core.initial_state(level)
	_apply_state_to_view(initial)
	_clear_result()
	overlay_view.set_mode(mode)


func _make_tween() -> Tween:
	var tw: Tween = create_tween()
	_active_tweens.append(tw)
	tw.finished.connect(_on_tween_finished.bind(tw))
	return tw


func _on_tween_finished(tw: Tween) -> void:
	_active_tweens.erase(tw)


func _pause_animations() -> void:
	if _animations_paused:
		return
	_animations_paused = true
	_paused_tweens.clear()
	for tw in _active_tweens:
		if tw != null and tw.is_valid() and tw.is_running():
			tw.pause()
			_paused_tweens.append(tw)


func _resume_animations() -> void:
	if not _animations_paused:
		return
	_animations_paused = false
	for tw in _paused_tweens:
		if tw != null and tw.is_valid():
			tw.play()
	_paused_tweens.clear()


func _cleanup_transient_tokens() -> void:
	if board_view == null:
		return
	for child in board_view.get_children():
		if child is TouristToken:
			child.queue_free()


func _abort_runtime_animations() -> void:
	## Cancel every in-flight tween/coroutine cleanly for immediate Restart,
	## Vault or forfeit. Coroutines check `_animation_generation` after awaits.
	_animation_generation += 1
	_animations_paused = false
	_paused_tweens.clear()
	for tw in _active_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_active_tweens.clear()
	_cleanup_transient_tokens()
	_visual_jobs = 0
	_pending_terminal_outcome = -1
	_early_doom_timer_paused = false
	_early_auto_resolve_check_pending_gen = -1
	_completion_speedup_active = false
	_vehicle_jobs.clear()
	_vehicle_job_active.clear()
	_bay_wait_jobs.clear()
	_approach_wait_queue.clear()
	_preferred_bays.clear()
	_lane_owner_vid = ""
	_lane_arrival_queue.clear()
	_lane_departure_queue.clear()
	if board_view != null:
		board_view.clear_queue_visual_offsets()
	if boarding_director != null:
		boarding_director.reset_state()
	if crt_ticker != null:
		crt_ticker.stop()
	_clear_dispatch_queue()
	_feedback_busy = false


func _clear_dispatch_queue() -> void:
	_dispatch_queue.clear()
	_dispatch_processing = false
	_preview_state = null
	_preview_terminal = false
	_cancel_all_departures()


func _cancel_all_departures() -> void:
	_departure_generation += 1
	for vid in _departure_tweens.keys():
		var tw: Tween = _departure_tweens[vid]
		if tw != null and tw.is_valid() and tw.is_running():
			tw.kill()
	_departure_tweens.clear()
	_departing_vehicles.clear()
	_departures_in_flight = 0
	_arrivals_in_flight = 0
	_lane_owner_vid = ""
	_lane_arrival_queue.clear()
	_lane_departure_queue.clear()
	_approach_wait_queue.clear()
	_preferred_bays.clear()


func _active_visual_jobs() -> int:
	## Dispatch jobs waiting for a bay are paused in presentation terms; they
	## should not keep the board from evaluating idle/loss/mode transitions.
	return maxi(0, _visual_jobs - _bay_wait_jobs.size())


func _finish_visual_job_count(gen: int) -> void:
	if gen != _animation_generation:
		return
	_visual_jobs = max(0, _visual_jobs - 1)
	if _active_visual_jobs() == 0:
		_on_visual_jobs_settled()


func _on_visual_jobs_settled() -> void:
	if not _is_steady_idle():
		return
	if _is_modal_mode():
		_maybe_pause_modal_idle_timer()
		return
	_cancel_transient_early_doom_if_parking_free()
	if _pending_terminal_outcome != -1:
		var outcome: int = _pending_terminal_outcome
		_pending_terminal_outcome = -1
		_finish_run(outcome)
		return
	if mode != UI.AUTO_FINISHING and run_outcome == GameState.OUTCOME_ONGOING \
			and state != null and state.outcome == GameState.OUTCOME_ONGOING:
		var loss: int = _evaluate_loss_at_idle()
		if loss != GameState.OUTCOME_ONGOING:
			_pending_terminal_outcome = -1
			_finish_run(loss)
			return
	if mode == UI.RESOLVING:
		mode = UI.READY
		overlay_view.set_mode(mode)
		_refresh_overlay_result()
		sequence_finished.emit()
	_maybe_start_auto_resolution()


func _is_steady_idle() -> bool:
	if level == null or state == null:
		return false
	if _active_visual_jobs() != 0 or _feedback_busy:
		return false
	if boarding_director != null and boarding_director.is_busy():
		return false
	if _lane_owner_vid != "" or not _lane_arrival_queue.is_empty() \
			or not _lane_departure_queue.is_empty():
		return false
	return true


func _maybe_start_auto_resolution() -> void:
	_try_start_auto_resolution()


func _try_start_auto_resolution() -> bool:
	## Auto-resolution is identified as soon as the auto-finish condition holds
	## (on manual dispatch or a bay-freeing departure), even while a cascade is
	## still animating. The steady-idle check remains a fallback for cases such
	## as closing a modal after the condition became true under it.
	if not _is_auto_resolve_enabled():
		return false
	if mode != UI.READY and mode != UI.RESOLVING:
		return false
	if demo_mode or _is_modal_mode():
		return false
	if _pending_terminal_outcome != -1 or run_outcome != GameState.OUTCOME_ONGOING:
		return false
	if state == null or state.outcome != GameState.OUTCOME_ONGOING:
		return false
	if _feedback_busy:
		return false
	if level == null or not Core.can_auto_finish(level, state):
		return false
	_start_auto_resolution()
	return true


func _schedule_early_auto_resolve_check() -> void:
	if not _is_auto_resolve_enabled():
		return
	if mode != UI.READY and mode != UI.RESOLVING:
		return
	if demo_mode or _is_modal_mode():
		return
	if _pending_terminal_outcome != -1 or run_outcome != GameState.OUTCOME_ONGOING:
		return
	var gen: int = _animation_generation
	if _early_auto_resolve_check_pending_gen == gen:
		return
	_early_auto_resolve_check_pending_gen = gen
	call_deferred("_run_early_auto_resolve_check", gen)


func _run_early_auto_resolve_check(gen: int) -> void:
	if _early_auto_resolve_check_pending_gen == gen:
		_early_auto_resolve_check_pending_gen = -1
	if gen != _animation_generation or not is_inside_tree():
		return
	if _is_modal_mode():
		return
	_try_start_auto_resolution()


func _start_auto_resolution() -> void:
	auto_resolution_count += 1
	run_timer.stop()
	mode = UI.AUTO_FINISHING
	overlay_view.set_mode(mode)
	_scale_active_tweens_for_speedup()
	var remaining_ids: Array[String] = []
	for idx in range(level.vehicles.size()):
		if (boarding_director.model.garage_mask & (1 << idx)) != 0:
			remaining_ids.append(level.vehicles[idx].id)
	for vid in remaining_ids:
		var res: Dictionary = boarding_director.model.dispatch(vid)
		if not bool(res.get("ok", false)):
			_pending_terminal_outcome = GameState.OUTCOME_DEADLOCK_LOSS
			break
		_sync_state_from_boarding_model(GameState.OUTCOME_ONGOING)
		for raw_eff in (res.get("effects", []) as Array):
			var eff: Dictionary = raw_eff
			if str(eff.get("type", "")) == "bus_dispatched":
				_trigger_vehicle_dispatched(eff)
	_sync_state_from_boarding_model(GameState.OUTCOME_ONGOING)
	state_changed.emit()
	if _pending_terminal_outcome == -1 and state.is_won():
		state.outcome = GameState.OUTCOME_WIN
		_pending_terminal_outcome = GameState.OUTCOME_WIN
	_settle_or_resolve_after_action()


func _queue_vehicle_job(vid: String, job: Callable) -> void:
	## Per-vehicle motion jobs (garage exit -> lane -> parking, then departure)
	## run sequentially for the same bus but fully concurrently across buses.
	var gen: int = _animation_generation
	_visual_jobs += 1
	if not _vehicle_jobs.has(vid):
		_vehicle_jobs[vid] = []
	(_vehicle_jobs[vid] as Array).append({"job": job, "gen": gen})
	if not bool(_vehicle_job_active.get(vid, false)):
		_vehicle_job_active[vid] = true
		_run_vehicle_worker(vid, gen)


func _run_vehicle_worker(vid: String, gen: int) -> void:
	while is_inside_tree() and gen == _animation_generation:
		var q: Array = _vehicle_jobs.get(vid, [])
		if q.is_empty():
			break
		var entry: Dictionary = q.pop_front()
		await (entry["job"] as Callable).call()
		if gen != _animation_generation:
			return
		_visual_jobs = max(0, _visual_jobs - 1)
		if _active_visual_jobs() == 0:
			_on_visual_jobs_settled()
	if gen != _animation_generation:
		return
	_vehicle_job_active.erase(vid)
	_vehicle_jobs.erase(vid)


func _vehicle_has_pending_job(vid: String) -> bool:
	return bool(_vehicle_job_active.get(vid, false)) or _vehicle_jobs.has(vid)


func _visual_bay_vacant(bay: int, except_vid: String) -> bool:
	## Presentation-only check for a platform bay that is not visibly occupied
	## or reserved by another bus approaching it right now.
	for other_vid in _visual_vehicle_state.keys():
		if str(other_vid) == except_vid:
			continue
		var vs: Dictionary = _visual_vehicle_state[other_vid]
		var loc: String = str(vs.get("location", ""))
		if bay >= 0 and int(vs.get("bay", -1)) == bay and (loc == "parking" or loc == "transit"):
			return false
	return true


func _choose_visual_bay(core_bay: int, vid: String) -> int:
	## Bays are interchangeable in the rules. Prefer the core-assigned bay if
	## it is visually vacant; otherwise use any currently vacant platform bay
	## instead of waiting for an occupied bay to be vacated. Returns -1 when no
	## bay is vacant right now (bus waits for dynamic assignment on a vacancy).
	if core_bay >= 0 and _visual_bay_vacant(core_bay, vid):
		return core_bay
	for b in range(level.parking_bays):
		if _visual_bay_vacant(b, vid):
			return b
	return -1


func _assign_waiting_approaches() -> void:
	## Re-evaluate buses waiting for a platform: whenever any bay becomes vacant,
	## the first bus in the approach line gets that vacant slot (FIFO), so a bus
	## never stays stuck waiting for one specific bay to vacate.
	var i: int = 0
	while i < _approach_wait_queue.size():
		var vid: String = str(_approach_wait_queue[i])
		var vs: Dictionary = _visual_vehicle_state.get(vid, {})
		if str(vs.get("location", "")) != "transit" or int(vs.get("bay", -1)) >= 0:
			_approach_wait_queue.remove_at(i)
			_preferred_bays.erase(vid)
			continue
		var picked: int = -1
		var pref: int = int(_preferred_bays.get(vid, -1))
		if pref >= 0 and _visual_bay_vacant(pref, vid):
			picked = pref
		else:
			for b in range(level.parking_bays):
				if _visual_bay_vacant(b, vid):
					picked = b
					break
		if picked < 0:
			break
		_approach_wait_queue.remove_at(i)
		_preferred_bays.erase(vid)
		_visual_vehicle_state[vid] = {"location": "transit", "bay": picked, "onboard": 0}
		var idx: int = level.vehicle_index(vid)
		if idx >= 0:
			_reassign_state_parked_bay(idx, picked)
		if instant_animations:
			_complete_instant_approach_parking(vid, picked)


func _complete_instant_approach_parking(vid: String, bay: int) -> void:
	## Instant-animation path: a waiting approach bus takes its bay immediately
	## without a lane tween, then triggers the normal arrival/boarding event.
	var idx: int = level.vehicle_index(vid)
	_visual_vehicle_state[vid] = {"location": "parking", "bay": bay, "onboard": 0}
	var vv: Control = _vehicle_views.get(vid)
	if vv != null and idx >= 0:
		_place_vehicle_in_parking(vv, bay, Vector2i(level.vehicles[idx].length, level.vehicles[idx].width))
	_on_bus_arrived(vid)


func _wait_for_bay_assignment(vid: String, gen: int) -> bool:
	var waiting_marked: bool = false
	while is_inside_tree() and gen == _animation_generation:
		if _animations_paused:
			await get_tree().process_frame
			continue
		var vs: Dictionary = _visual_vehicle_state.get(vid, {})
		if str(vs.get("location", "")) == "transit" and int(vs.get("bay", -1)) >= 0:
			if waiting_marked:
				_bay_wait_jobs.erase(vid)
			return true
		if not _approach_wait_queue.has(vid):
			_approach_wait_queue.append(vid)
		if not waiting_marked:
			waiting_marked = true
			_bay_wait_jobs[vid] = true
			if _active_visual_jobs() == 0:
				_on_visual_jobs_settled()
		_assign_waiting_approaches()
		var vs2: Dictionary = _visual_vehicle_state.get(vid, {})
		if str(vs2.get("location", "")) == "transit" and int(vs2.get("bay", -1)) >= 0:
			if waiting_marked:
				_bay_wait_jobs.erase(vid)
			return true
		await get_tree().process_frame
	if waiting_marked:
		_bay_wait_jobs.erase(vid)
	return false


func _has_ready_approach_waiting() -> bool:
	## True while any approaching bus already has a bay assignment and is still
	## travelling toward / parking at the terminal. Departures yield to it.
	for vid in _visual_vehicle_state.keys():
		var vs: Dictionary = _visual_vehicle_state[vid]
		if str(vs.get("location", "")) == "transit" and int(vs.get("bay", -1)) >= 0:
			return true
	return false


func _reassign_state_parked_bay(vehicle_index: int, new_bay: int) -> void:
	## `bay` is presentation/determinism metadata (not part of the solver key);
	## keep the logical parked record aligned with the visually chosen bay so
	## later dispatches see the same bay as occupied.
	if boarding_director != null and boarding_director.model != null \
			and level != null and vehicle_index >= 0 and vehicle_index < level.vehicles.size():
		boarding_director.model.set_bus_bay(level.vehicles[vehicle_index].id, new_bay)
	var target_state: RefCounted = state
	if target_state != null:
		for p in target_state.parked:
			if p.vehicle_index == vehicle_index:
				p.bay = new_bay
				break
	if _preview_state != null and _preview_state != target_state:
		for p2 in _preview_state.parked:
			if p2.vehicle_index == vehicle_index:
				p2.bay = new_bay
				break


func _trigger_vehicle_dispatched(ev: Dictionary) -> void:
	## Non-blocking dispatch trigger: garage exit + right-lane approach + park
	## run as one per-vehicle motion job. The new boarding model announces seats
	## only when this bus actually finishes parking at its platform.
	var vid: String = str(ev.get("vehicle_id", ""))
	var core_bay: int = int(ev.get("bay", -1))
	var idx: int = level.vehicle_index(vid)
	var queued_in_core: bool = idx >= 0 and boarding_director != null \
		and boarding_director.model != null and boarding_director.model.approach.has(idx)
	var bay: int = -1 if queued_in_core else _choose_visual_bay(core_bay, vid)
	if bay >= 0 and bay != core_bay and idx >= 0:
		_reassign_state_parked_bay(idx, bay)
	var vv: Control = _vehicle_views.get(vid)
	_visual_vehicle_state[vid] = {"location": "transit", "bay": bay, "onboard": 0}
	if vv == null or idx < 0:
		if bay < 0:
			if queued_in_core:
				_preferred_bays[vid] = core_bay
				if not _approach_wait_queue.has(vid):
					_approach_wait_queue.append(vid)
				return
			bay = 0
		_visual_vehicle_state[vid] = {"location": "parking", "bay": bay, "onboard": 0}
		_on_bus_arrived(vid)
		return
	if instant_animations:
		if bay < 0:
			if queued_in_core:
				_preferred_bays[vid] = core_bay
				if not _approach_wait_queue.has(vid):
					_approach_wait_queue.append(vid)
				vv.visible = false
				return
			bay = core_bay
			if bay < 0:
				for b in range(level.parking_bays):
					if _visual_bay_vacant(b, vid):
						bay = b
						break
			if bay < 0:
				bay = 0
			if idx >= 0:
				_reassign_state_parked_bay(idx, bay)
			if _approach_wait_queue.has(vid):
				_approach_wait_queue.erase(vid)
			_preferred_bays.erase(vid)
		_visual_vehicle_state[vid] = {"location": "parking", "bay": bay, "onboard": 0}
		_place_vehicle_in_parking(vv, bay, Vector2i(level.vehicles[idx].length, level.vehicles[idx].width))
		_on_bus_arrived(vid)
		return
	if bay < 0:
		_preferred_bays[vid] = core_bay
		if not _approach_wait_queue.has(vid):
			_approach_wait_queue.append(vid)
	vv.set_hint_highlight(false)
	_queue_vehicle_job(vid, Callable(self, "_run_vehicle_dispatch_job").bind(vid, idx))


func _wait_for_lane_arrival(vid: String, gen: int) -> bool:
	## Single shared drive lane: approaching buses queue FIFO and take priority
	## over waiting departures.
	while is_inside_tree() and gen == _animation_generation:
		if _animations_paused:
			await get_tree().process_frame
			continue
		if _lane_owner_vid == "" and not _lane_arrival_queue.is_empty() and str(_lane_arrival_queue[0]) == vid:
			_lane_arrival_queue.pop_front()
			_lane_owner_vid = vid
			return true
		await get_tree().process_frame
	return false


func _wait_for_lane_departure(vid: String, gen: int) -> bool:
	## Departures wait until no bus is leaving or approaching; an approaching
	## bus always gets the lane first because it may continue an ongoing cascade.
	if not _lane_departure_queue.has(vid):
		_lane_departure_queue.append(vid)
	while is_inside_tree() and gen == _animation_generation:
		if _animations_paused:
			await get_tree().process_frame
			continue
		if _lane_owner_vid == "" and str(_lane_departure_queue[0]) == vid \
				and _lane_arrival_queue.is_empty() and not _has_ready_approach_waiting():
			_lane_departure_queue.pop_front()
			_lane_owner_vid = vid
			return true
		await get_tree().process_frame
	return false


func _release_lane(vid: String) -> void:
	if _lane_owner_vid == vid:
		_lane_owner_vid = ""


func _run_vehicle_dispatch_job(vid: String, idx: int) -> void:
	var gen: int = _animation_generation
	var vv: Control = _vehicle_views.get(vid)
	if vv == null or not is_inside_tree():
		return
	var footprint := Vector2i(level.vehicles[idx].length, level.vehicles[idx].width)
	if vv.get_parent() == _garage_layer:
		# Drive straight out of the clipped CRT camera viewport along the clear corridor.
		var angle_deg: int = int(level.vehicles[idx].pose_angle)
		var vec: Vector2 = Vector2.from_angle(deg_to_rad(float(angle_deg)))
		var exit_distance: float = _garage_exit_travel_distance(vv, vec)
		var out_pos: Vector2 = vv.position + vec * exit_distance
		var exit_tween: Tween = _make_tween()
		exit_tween.tween_property(vv, "position", out_pos, _garage_exit_duration(vv, vec, _bus_anim_speed())).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await exit_tween.finished
		if gen != _animation_generation:
			return
		vv.visible = false
		await _wait(0.04)
		if gen != _animation_generation:
			return
	# Wait until this approaching bus has been assigned a currently vacant bay
	# (either at dispatch time or when any platform slot becomes vacant).
	if not await _wait_for_bay_assignment(vid, gen):
		return
	var bay: int = int((_visual_vehicle_state.get(vid, {}) as Dictionary).get("bay", -1))
	if bay < 0:
		return
	var vis: Dictionary = board_view.parking_vehicle_visual(bay, footprint)
	if vis.is_empty():
		_visual_vehicle_state[vid] = {"location": "parking", "bay": bay, "onboard": 0}
		_on_bus_arrived(vid)
		return
	var target_center: Vector2 = vis["center"]
	var target_size: Vector2 = vis["size"]
	var target_rot: float = deg_to_rad(float(vis["angle"]))
	var lane_y: float = board_view.parking_lane_center_y()
	var entry_rot: float = deg_to_rad(180.0)
	_move_vehicle_to_layer(vv, _parking_layer)
	vv.set_shadow_enabled(true)
	vv.size = target_size
	vv.pivot_offset = target_size * 0.5
	vv.rotation = entry_rot
	vv.set_hint_highlight(false)
	var start_center := Vector2(board_view.size.x + target_size.x * 0.75 + 20.0, lane_y)
	var approach_dx: float = max(18.0, target_size.x * 0.18)
	var approach_center := Vector2(target_center.x + (lane_y - target_center.y) + approach_dx, lane_y)
	vv.position = start_center - target_size * 0.5
	vv.modulate = Color.WHITE
	vv.scale = Vector2.ONE
	vv.visible = true
	vv.queue_redraw()
	_lane_arrival_queue.append(vid)
	if not await _wait_for_lane_arrival(vid, gen):
		return
	_arrivals_in_flight += 1
	var tscale: float = _bus_anim_speed()
	var lane_dist: float = max(1.0, start_center.distance_to(approach_center))
	var lane_time: float = clampf(lane_dist / 1040.0, 0.09, 0.36) / tscale
	var lane_tween: Tween = _make_tween()
	lane_tween.tween_property(vv, "position", approach_center - target_size * 0.5, lane_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await lane_tween.finished
	if gen != _animation_generation:
		return
	var park_time: float = 0.13 / tscale
	var park_tween: Tween = _make_tween()
	park_tween.set_parallel(true)
	park_tween.tween_property(vv, "position", target_center - target_size * 0.5, park_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	park_tween.tween_property(vv, "rotation", target_rot, park_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await park_tween.finished
	if gen != _animation_generation:
		return
	vv.position = target_center - target_size * 0.5
	vv.rotation = target_rot
	_arrivals_in_flight = max(0, _arrivals_in_flight - 1)
	_release_lane(vid)
	_visual_vehicle_state[vid] = {"location": "parking", "bay": bay, "onboard": 0}
	vv.queue_redraw()
	# Arrival at the platform is the new state that triggers seat announcement.
	_on_bus_arrived(vid)


func _trigger_vehicle_departed(ev: Dictionary, cycle: int) -> void:
	var vid: String = str(ev.get("vehicle_id", ""))
	var vv: Control = _vehicle_views.get(vid)
	board_view.highlight_slot = -1
	if vv == null:
		_visual_vehicle_state[vid] = {"location": "departed", "bay": -1, "onboard": 0}
		_assign_waiting_approaches()
		return
	vv.set_hint_highlight(false)
	if instant_animations:
		_visual_vehicle_state[vid] = {"location": "departed", "bay": -1, "onboard": 0}
		_assign_waiting_approaches()
		vv.visible = false
		vv.modulate = Color.WHITE
		vv.scale = Vector2.ONE
		vv.queue_redraw()
		return
	# Keep the bus parked visually (bay occupied) until its departure animation
	# actually begins; boarding token flights finish first.
	_queue_vehicle_job(vid, Callable(self, "_run_vehicle_departure_job").bind(vid, cycle))


func _run_vehicle_departure_job(vid: String, _cycle: int) -> void:
	var gen: int = _animation_generation
	if not is_inside_tree():
		return
	var vv: Control = _vehicle_views.get(vid)
	if vv == null:
		return
	if not await _wait_for_lane_departure(vid, gen):
		return
	_visual_vehicle_state[vid] = {"location": "departed", "bay": -1, "onboard": 0}
	# The platform slot is now vacant: re-evaluate waiting approaching buses and
	# assign the first in line to this newly freed bay.
	_assign_waiting_approaches()
	_departing_vehicles[vid] = true
	_departures_in_flight += 1
	var center: Vector2 = vv.position + vv.pivot_offset
	var lane_y: float = board_view.parking_lane_center_y()
	var back_dir := Vector2(cos(deg_to_rad(45.0)), sin(deg_to_rad(45.0)))
	var reverse_dist: float = max(0.0, (lane_y - center.y) / max(0.001, back_dir.y))
	var lane_center: Vector2 = center + back_dir * reverse_dist
	var tscale: float = _bus_anim_speed()
	var rev_time: float = clampf(reverse_dist / 840.0, 0.08, 0.25) / tscale
	var turn_time: float = 0.09 / tscale
	var out_center := Vector2(-vv.size.x * 0.85 - 40.0, lane_center.y)
	var drive_dist: float = max(1.0, lane_center.distance_to(out_center))
	var drive_time: float = max(0.11, drive_dist / 1040.0) / tscale
	var tw: Tween = _make_tween()
	tw.tween_property(vv, "position", lane_center - vv.size * 0.5, rev_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(vv, "rotation", deg_to_rad(180.0), turn_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(vv, "position", out_center - vv.size * 0.5, drive_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_departure_tweens[vid] = tw
	await tw.finished
	if gen != _animation_generation:
		return
	if _departure_tweens.get(vid) == tw:
		_departure_tweens.erase(vid)
	_departing_vehicles.erase(vid)
	_departures_in_flight = max(0, _departures_in_flight - 1)
	_release_lane(vid)
	vv.visible = false
	vv.modulate = Color.WHITE
	vv.scale = Vector2.ONE
	vv.rotation = deg_to_rad(180.0)
	vv.queue_redraw()


func _garage_exit_travel_distance(vv: Control, vec: Vector2) -> float:
	## Distance the vehicle centre must travel to leave the clipped CRT screen
	## along `vec` (plus half the view diagonal so the body is fully clipped).
	var screen_rect: Rect2 = board_view.garage_screen_rect()
	var center_board: Vector2 = _garage_layer.position + vv.position + vv.pivot_offset
	var t: float = INF
	if vec.x > 0.0001:
		t = min(t, (screen_rect.end.x - center_board.x) / vec.x)
	elif vec.x < -0.0001:
		t = min(t, (screen_rect.position.x - center_board.x) / vec.x)
	if vec.y > 0.0001:
		t = min(t, (screen_rect.end.y - center_board.y) / vec.y)
	elif vec.y < -0.0001:
		t = min(t, (screen_rect.position.y - center_board.y) / vec.y)
	if t == INF or t < 0.0:
		t = 0.0
	return max(24.0, t + vv.size.length() * 0.5 + 12.0)


func _garage_exit_duration(vv: Control, vec: Vector2, time_scale: float) -> float:
	# Halved garage-exit timing (840 logical px/s, QUAD EASE_IN).
	var dist: float = _garage_exit_travel_distance(vv, vec)
	return max(0.06, dist / 840.0) / max(0.05, time_scale)


func _exit_demo(to_home: bool = false) -> void:
	if not demo_mode:
		return
	_stop_auto_play()
	_abort_runtime_animations()
	demo_mode = false
	if to_home:
		home_requested.emit()
	else:
		level_select_requested.emit()


func _is_auto_play_enabled() -> bool:
	if save_store == null:
		return true
	return bool(save_store.get_settings().get("autoPlay", true))


func _is_auto_resolve_enabled() -> bool:
	if save_store == null:
		return true
	return bool(save_store.get_settings().get("autoResolve", true))


func _start_auto_play() -> void:
	if not demo_mode or level == null or not is_inside_tree():
		return
	if _auto_play_active or not _is_auto_play_enabled():
		return
	_auto_play_active = true
	_demo_idle_elapsed = 0.0
	_demo_playback_serial += 1
	_start_demo_playback(_demo_playback_serial)


func _stop_auto_play() -> void:
	if not demo_mode:
		return
	_clear_hint_highlight()
	_auto_play_active = false
	_demo_idle_elapsed = 0.0
	_demo_playback_serial += 1


func _is_level_run_active() -> bool:
	if run_timer != null and (run_timer.is_running() or run_timer.is_paused()):
		return true
	return mode == UI.RESOLVING or mode == UI.AUTO_FINISHING or mode == UI.VAULTING


func _process_level_idle(delta: float) -> void:
	## Auto-play is blocked only while a level run is actually in progress; on
	## a fresh/win/loss level screen the shared 5s idle timer asks AppRoot to
	## open the demo screen like any other view.
	if _leaderboard_overlay_open or _app_paused or _is_level_run_active() or not _is_auto_play_enabled() or auto_play_idle_seconds <= 0.0:
		_demo_idle_elapsed = 0.0
		return
	_demo_idle_elapsed += maxf(delta, 0.0)
	if _demo_idle_elapsed >= auto_play_idle_seconds:
		_demo_idle_elapsed = 0.0
		idle_timeout.emit()


func _process_demo_idle(delta: float) -> void:
	if not demo_mode:
		return
	if _leaderboard_overlay_open:
		_demo_idle_elapsed = 0.0
		return
	if _auto_play_active:
		_demo_idle_elapsed = 0.0
		return
	if _app_paused:
		_demo_idle_elapsed = 0.0
		return
	if mode != UI.READY and mode != UI.WON and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS:
		_demo_idle_elapsed = 0.0
		return
	if not _is_auto_play_enabled() or auto_play_idle_seconds <= 0.0:
		_demo_idle_elapsed = 0.0
		return
	_demo_idle_elapsed += maxf(delta, 0.0)
	if _demo_idle_elapsed >= auto_play_idle_seconds:
		_demo_idle_elapsed = 0.0
		_start_auto_play()


func _demo_highlight_before_dispatch(vehicle_id: String, serial: int) -> bool:
	## Tutorial cue: reuse Call Frank's pulsing ring to show which bus is about
	## to leave the garage, then let it move.
	_set_hint_highlight(vehicle_id)
	await _wait(DEMO_HIGHLIGHT_SECONDS)
	if not demo_mode or not _auto_play_active or not is_inside_tree() \
			or serial != _demo_playback_serial or mode != UI.READY:
		_clear_hint_highlight()
		return false
	return true


func _start_demo_playback(serial: int) -> void:
	if not demo_mode or level == null:
		return
	await get_tree().process_frame
	var need_between_delay: bool = false
	while demo_mode and _auto_play_active and is_inside_tree() \
			and serial == _demo_playback_serial:
		if mode == UI.SETTINGS or mode == UI.CONFIRM_FORFEIT or mode == UI.CONFIRM_VAULT:
			await get_tree().process_frame
			continue
		if mode == UI.READY:
			if need_between_delay:
				await _wait(0.35)
				need_between_delay = false
				if not demo_mode or not _auto_play_active or serial != _demo_playback_serial:
					return
			var next_vid: String = ""
			if StoredSolutions.has_stored(level):
				next_vid = StoredSolutions.next_witness_step(level, state)
			else:
				var wit: Array[String] = Solver.witness(level, state, solver_cache)
				if not wit.is_empty():
					next_vid = str(wit[0])
			if next_vid == "":
				break
			if not await _demo_highlight_before_dispatch(next_vid, serial):
				if not demo_mode or not _auto_play_active or serial != _demo_playback_serial:
					return
				await get_tree().process_frame
				continue
			_demo_internal_call = true
			request_dispatch(next_vid)
			_demo_internal_call = false
			need_between_delay = true
			await get_tree().process_frame
			continue
		if mode == UI.RESOLVING or mode == UI.AUTO_FINISHING or mode == UI.VAULTING:
			await get_tree().process_frame
			continue
		if mode == UI.WON:
			if not demo_loop:
				break
			if not instant_animations:
				await _wait(1.2)
				if not demo_mode or not _auto_play_active or serial != _demo_playback_serial:
					return
			_restart_level()
			need_between_delay = false
			await get_tree().process_frame
			continue
		if mode == UI.DEADLOCK_LOSS or mode == UI.DOOMED_LOSS:
			break
		await get_tree().process_frame
	if demo_mode and serial == _demo_playback_serial:
		_auto_play_active = false


func request_dispatch(vehicle_id: String) -> void:
	## Accepts bus taps immediately (READY or while previous triggers/animation
	## jobs are still running). The boarding model transition is synchronous;
	## arrivals/boarding/departures then race through the event-driven director.
	if demo_mode and not _demo_internal_call:
		return
	if level == null or state == null:
		return
	if mode != UI.READY and mode != UI.RESOLVING:
		return
	if _pending_terminal_outcome != -1:
		return
	if state.outcome != GameState.OUTCOME_ONGOING:
		return
	_clear_hint_visuals(true)
	var reason: String = Core.rejection_reason(level, state, vehicle_id)
	if reason != "":
		_handle_rejected_action(vehicle_id, ActionResult.new(false, reason, state, [], state.outcome))
		return
	if boarding_director == null or boarding_director.model == null:
		return
	var res: Dictionary = boarding_director.model.dispatch(vehicle_id)
	if not bool(res.get("ok", false)):
		_handle_rejected_action(vehicle_id, ActionResult.new(false, str(res.get("reason", "rejected")), state, [], state.outcome))
		return
	if StoredSolutions.has_stored(level):
		StoredSolutions.advance_tracker(solution_tracker, level.vehicle_index(vehicle_id))
	if not run_timer.is_started() and not demo_mode:
		run_timer.start()
	if audio_service != null:
		audio_service.play_cue("dispatch")
	_sync_state_from_boarding_model(GameState.OUTCOME_ONGOING)
	_preview_terminal = false
	_maybe_mark_early_doom_at_full_parking()
	state_changed.emit()
	for raw_eff in (res.get("effects", []) as Array):
		var eff: Dictionary = raw_eff
		if str(eff.get("type", "")) == "bus_dispatched":
			_trigger_vehicle_dispatched(eff)
	_settle_or_resolve_after_action()


func _sync_state_from_boarding_model(outcome: int = GameState.OUTCOME_ONGOING) -> void:
	if boarding_director == null or boarding_director.model == null:
		return
	state = boarding_director.model.build_state(outcome)
	_preview_state = state
	_visual_waiting = _copy_string_array(state.waiting_slots)
	_apply_visuals_to_board()


func _on_boarding_model_updated(effects: Array) -> void:
	if boarding_director == null or boarding_director.model == null:
		return
	var freed_bay: bool = false
	for raw_eff in effects:
		if str((raw_eff as Dictionary).get("type", "")) == "departure_requested":
			freed_bay = true
			break
	var outcome: int = GameState.OUTCOME_ONGOING
	if state != null and state.outcome != GameState.OUTCOME_ONGOING and _pending_terminal_outcome != -1:
		outcome = state.outcome
	_sync_state_from_boarding_model(outcome)
	_preview_terminal = false
	_maybe_mark_early_doom_at_full_parking()
	state_changed.emit()
	if _pending_terminal_outcome == -1 and state.is_won() and run_outcome == GameState.OUTCOME_ONGOING:
		state.outcome = GameState.OUTCOME_WIN
		run_timer.stop()
		_pending_terminal_outcome = GameState.OUTCOME_WIN
	if freed_bay:
		_schedule_early_auto_resolve_check()


func _boarding_animation_started() -> void:
	_visual_jobs += 1


func _boarding_animation_finished() -> void:
	_visual_jobs = max(0, _visual_jobs - 1)
	if _active_visual_jobs() == 0:
		_on_visual_jobs_settled()


func _on_music_started(track_title: String) -> void:
	if crt_ticker != null:
		crt_ticker.start_track(track_title)


func _on_bus_arrived(vehicle_id: String) -> void:
	_maybe_activate_completion_speedup()
	if boarding_director != null:
		boarding_director.on_bus_arrived(vehicle_id)


func _all_buses_parked_or_departed() -> bool:
	if state == null or state.garage_mask != 0 or not state.approach.is_empty():
		return false
	for vid in _visual_vehicle_state.keys():
		var loc: String = str((_visual_vehicle_state[vid] as Dictionary).get("location", ""))
		if loc == "garage" or loc == "transit":
			return false
	return true


func _maybe_activate_completion_speedup() -> void:
	## Player dispatched every bus manually: once the last one parks (nothing
	## left in garage or on approach), speed up the remaining cascade so the
	## still-running run timer is not penalized by animation time.
	if _completion_speedup_active or demo_mode:
		return
	if mode == UI.AUTO_FINISHING or mode == UI.MENU or mode == UI.VAULTING:
		return
	if level == null or state == null or run_outcome != GameState.OUTCOME_ONGOING:
		return
	if not _all_buses_parked_or_departed():
		return
	_completion_speedup_active = true
	_scale_active_tweens_for_speedup()


func _scale_active_tweens_for_speedup() -> void:
	for tw in _active_tweens:
		if tw != null and tw.is_valid() and tw.is_running():
			tw.set_speed_scale(AUTO_RESOLVE_SPEED_MULTIPLIER)


func _on_boarding_departure_requested(eff: Dictionary) -> void:
	var ev: Dictionary = eff.duplicate()
	ev["cycle"] = 1
	_trigger_vehicle_departed(ev, 1)


func _is_modal_mode() -> bool:
	return mode == UI.SETTINGS or mode == UI.ABOUT or mode == UI.CONFIRM_FORFEIT \
		or mode == UI.CONFIRM_VAULT or mode == UI.VAULTING or mode == UI.MENU


func _maybe_pause_modal_idle_timer() -> void:
	## Modals do not freeze active cascades; the timer keeps running while
	## animations play and pauses only once the board has become idle.
	if run_timer == null or not run_timer.is_running():
		return
	if boarding_director != null and not boarding_director.is_busy() and _is_steady_idle():
		run_timer.pause()
		if _is_pure_modal_mode(mode):
			_set_modal_pause_flag(mode, true)


func _cancel_transient_early_doom_if_parking_free() -> bool:
	## Early doom may latch while a cascade is still animating and terminal
	## parking is transiently full (e.g. newly dispatched buses occupy bays in
	## the model before earlier buses finish boarding and depart). If a bay
	## frees before the loss overlay shows, release the latch and resume play:
	## deadlock/doom presentation is only valid while terminal parking stays
	## full.
	if _pending_terminal_outcome != GameState.OUTCOME_DOOMED_LOSS:
		return false
	if level == null or state == null:
		return false
	if Core.is_parking_full(level, state):
		return false
	_pending_terminal_outcome = -1
	if state.outcome == GameState.OUTCOME_DOOMED_LOSS:
		state.outcome = GameState.OUTCOME_ONGOING
	if _early_doom_timer_paused:
		_early_doom_timer_paused = false
		if run_timer != null and run_timer.is_paused() \
				and run_outcome == GameState.OUTCOME_ONGOING \
				and not _app_paused and not _paused_by_background:
			run_timer.resume()
	return true


func _maybe_mark_early_doom_at_full_parking() -> bool:
	## Latch early doom as soon as terminal parking is full (using the exact
	## stored action tracker while cascades animate). This stops further garage
	## dispatches from draining into the approach lane; the loss overlay still
	## waits for active cascade/visual jobs before showing the final board.
	if level == null or state == null:
		return false
	if _pending_terminal_outcome == GameState.OUTCOME_DOOMED_LOSS \
			and not Core.is_parking_full(level, state):
		_cancel_transient_early_doom_if_parking_free()
	if _pending_terminal_outcome != -1 or run_outcome != GameState.OUTCOME_ONGOING:
		return false
	if state.outcome != GameState.OUTCOME_ONGOING:
		return false
	if mode == UI.MENU or mode == UI.VAULTING or mode == UI.WON \
			or mode == UI.AUTO_FINISHING or mode == UI.DEADLOCK_LOSS \
			or mode == UI.DOOMED_LOSS:
		return false
	if not Core.is_parking_full(level, state):
		return false
	if not StoredSolutions.has_stored(level):
		return false
	var outcome: int = Core.evaluate_outcome(level, state, {
		"auto_finish": false,
		"early_doom": true,
		"solution_tracker": solution_tracker,
	})
	if outcome != GameState.OUTCOME_DOOMED_LOSS:
		return false
	state.outcome = outcome
	if run_timer != null and run_timer.is_running():
		run_timer.pause()
		_early_doom_timer_paused = true
	_pending_terminal_outcome = outcome
	return true


func _evaluate_loss_at_idle() -> int:
	if level == null or state == null or run_outcome != GameState.OUTCOME_ONGOING:
		return GameState.OUTCOME_ONGOING
	if state.is_won():
		return GameState.OUTCOME_ONGOING
	if not _is_steady_idle():
		return GameState.OUTCOME_ONGOING
	# Fallback idle evaluation for legacy levels; stored-solution levels latch
	# early doom as soon as terminal parking fills, before further dispatches.
	var early_doom_allowed: bool = Core.is_parking_full(level, state)
	var outcome: int = Core.evaluate_outcome(level, state, {
		"auto_finish": false,
		"early_doom": early_doom_allowed,
		"solver_cache": solver_cache,
		"solution_tracker": solution_tracker,
	})
	if outcome == GameState.OUTCOME_DEADLOCK_LOSS or outcome == GameState.OUTCOME_DOOMED_LOSS:
		state.outcome = outcome
		run_timer.stop()
		return outcome
	return GameState.OUTCOME_ONGOING


func _settle_or_resolve_after_action() -> void:
	if _is_modal_mode():
		_maybe_pause_modal_idle_timer()
		return
	_cancel_transient_early_doom_if_parking_free()
	if _try_start_auto_resolution():
		return
	if _pending_terminal_outcome != -1:
		if _active_visual_jobs() == 0 and (boarding_director == null or not boarding_director.is_busy()):
			var outcome: int = _pending_terminal_outcome
			_pending_terminal_outcome = -1
			_finish_run(outcome)
			return
		mode = UI.RESOLVING
		overlay_view.set_mode(mode)
		return
	if _active_visual_jobs() != 0 or (boarding_director != null and boarding_director.is_busy()):
		if mode != UI.AUTO_FINISHING:
			mode = UI.RESOLVING
			overlay_view.set_mode(mode)
		return
	_on_visual_jobs_settled()


func request_hint() -> Dictionary:
	## Call Frank: one proven winning dispatch highlighted for the player.
	## Never dispatches, mutates GameState or pauses the timer. No charge when
	## no winning move exists.
	last_frank_call = {"ok": false, "vehicle_id": "", "quip": "", "reason": "not_ready"}
	if demo_mode or (mode != UI.READY and mode != UI.RESOLVING) or _feedback_busy or _pending_terminal_outcome != -1 or level == null or state == null or run_outcome != GameState.OUTCOME_ONGOING or state.outcome != GameState.OUTCOME_ONGOING:
		return last_frank_call
	var next: Dictionary
	if StoredSolutions.has_stored(level):
		next = StoredSolutions.next_winning_action(level, state, solution_tracker)
	else:
		next = Solver.next_winning_action(level, state, solver_cache)
	var quip: String = _frank_quips.next_quip() if _frank_quips != null else ""
	_frank_serial += 1
	var serial: int = _frank_serial
	if bool(next.get("ok", false)):
		hint_calls += 1
		current_run_assisted = true
		hint_vehicle_id = str(next.get("vehicle_id", ""))
		_set_hint_highlight(hint_vehicle_id)
		if audio_service != null:
			audio_service.play_cue("frank")
		if not instant_animations:
			Input.vibrate_handheld(35)
		last_frank_call = {
			"ok": true, "vehicle_id": hint_vehicle_id, "quip": quip,
			"hint_calls": hint_calls, "reason": "",
		}
		if not demo_mode and achievement_service != null:
			achievement_service.on_hint_granted()
	else:
		hint_vehicle_id = ""
		_clear_hint_highlight()
		if audio_service != null:
			audio_service.play_cue("frank")
		last_frank_call = {
			"ok": false, "vehicle_id": "", "quip": quip,
			"hint_calls": hint_calls, "reason": str(next.get("reason", "not_winnable")),
		}
	overlay_view.show_frank_quip(quip)
	if instant_animations:
		overlay_view.frank_progress = 1.0
	else:
		_animate_frank_quip(serial)
	return last_frank_call


func _animate_frank_quip(serial: int) -> void:
	if overlay_view == null:
		return
	var tscale: float = _anim_speed()
	var tw: Tween = _make_tween()
	tw.tween_property(overlay_view, "frank_progress", 1.0, 0.14 / tscale).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished
	await get_tree().create_timer(2.2 / tscale).timeout
	if not is_inside_tree() or serial != _frank_serial:
		return
	if mode == UI.READY:
		_clear_hint_visuals(true)


func _set_hint_highlight(vehicle_id: String) -> void:
	for vid in _vehicle_views.keys():
		var v: Control = _vehicle_views[vid]
		if v != null:
			v.set_hint_highlight(false)
	hint_vehicle_id = vehicle_id
	var vv: Control = _vehicle_views.get(vehicle_id)
	if vv != null:
		vv.set_hint_highlight(true)


func _clear_hint_highlight() -> void:
	for vid in _vehicle_views.keys():
		var vv: Control = _vehicle_views[vid]
		if vv != null:
			vv.set_hint_highlight(false)
	hint_vehicle_id = ""


func _clear_hint_visuals(clear_quip: bool) -> void:
	_clear_hint_highlight()
	if clear_quip:
		_frank_serial += 1
		if overlay_view != null:
			overlay_view.hide_frank_quip()


func set_next_level(next_id: String) -> void:
	next_level_id = next_id
	if overlay_view != null:
		overlay_view.set_next_available(next_level_id != "" and not demo_mode)


func _request_next_level() -> void:
	if mode != UI.WON or next_level_id == "":
		return
	next_level_requested.emit(next_level_id)


func _request_vault() -> void:
	if demo_mode:
		return
	if mode != UI.READY and mode != UI.RESOLVING and mode != UI.AUTO_FINISHING \
			and mode != UI.DEADLOCK_LOSS and mode != UI.DOOMED_LOSS:
		return
	if not vault_available or level == null or state == null:
		return
	_prevault_mode = ""
	_vault_timer_was_running = false
	if run_timer.is_running() or run_timer.is_paused():
		run_timer.stop()
	_abort_runtime_animations()
	# Snap to the last applied logical state so the suction starts from a clean
	# board even if Vault was pressed mid-cascade.
	_apply_state_to_view(state)
	_feedback_busy = true
	_clear_hint_visuals(true)
	if audio_service != null:
		audio_service.play_cue("vault")
	mode = UI.VAULTING
	overlay_view.set_mode(mode)
	overlay_view.vault_progress = 0.0
	var door_rect: Rect2 = board_view.vault_door_rect()
	overlay_view.vault_target_rect = door_rect
	board_view.vault_target = door_rect.get_center()
	board_view.vault_suction = 0.0
	overlay_view.queue_redraw()
	board_view.queue_redraw()
	if not instant_animations:
		var tscale: float = _anim_speed()
		var tw: Tween = _make_tween()
		tw.set_parallel(true)
		tw.tween_property(overlay_view, "vault_progress", 1.0, 0.55 / tscale).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(board_view, "vault_suction", 1.0, 0.55 / tscale).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await tw.finished
	else:
		overlay_view.vault_progress = 1.0
		board_view.vault_suction = 1.0
	_finish_vault()


func _finish_vault() -> void:
	var lid: String = level.id if level != null else ""
	if save_store != null and level != null:
		level_record = save_store.set_vaulted(level.content_hash(), true)
		_refresh_vault_count()
	var did_vault: bool = bool(level_record.get("vaulted", false))
	if did_vault and not demo_mode and achievement_service != null:
		achievement_service.on_level_vaulted(lid)
	run_timer.stop()
	overlay_view.vault_progress = 0.0
	overlay_view.vault_target_rect = Rect2()
	board_view.vault_suction = 0.0
	board_view.vault_target = Vector2.ZERO
	overlay_view.queue_redraw()
	board_view.queue_redraw()
	_clear_dispatch_queue()
	_feedback_busy = false
	run_outcome = GameState.OUTCOME_ONGOING
	final_elapsed_ms = 0
	placeholder_score = 0
	score_breakdown = {}
	hint_calls = 0
	hint_vehicle_id = ""
	current_run_assisted = false
	mode = UI.MENU
	_clear_hint_visuals(true)
	_clear_result()
	overlay_view.set_mode(mode)
	if did_vault:
		level_vaulted.emit(lid)
	else:
		vault_screen_requested.emit()


func _finish_run(outcome: int) -> void:
	var elapsed_at_finish: int = run_timer.elapsed_ms()
	run_timer.stop()
	_early_doom_timer_paused = false
	_dispatch_queue.clear()
	_preview_state = null
	_preview_terminal = false
	run_outcome = outcome
	final_elapsed_ms = elapsed_at_finish
	if outcome == GameState.OUTCOME_WIN:
		current_run_assisted = hint_calls > 0
		score_breakdown = Scoring.compute(level, final_elapsed_ms, hint_calls)
		placeholder_score = int(score_breakdown.get("finalScore", 0))
		mode = UI.WON
		var was_vaulted: bool = false
		if progression_override != null and level != null:
			was_vaulted = progression_override.is_vaulted(level.id)
		if not demo_mode and save_store != null and level != null:
			level_record = save_store.record_win(
				level.content_hash(),
				placeholder_score,
				level.rules_version,
				int(score_breakdown.get("scoreVersion", Scoring.SCORE_VERSION)),
				current_run_assisted
			)
			var best_raw: Variant = level_record.get("bestScore", null)
			best_score = int(best_raw) if best_raw != null else placeholder_score
			_refresh_vault_count()
			if achievement_service != null:
				achievement_service.on_level_won(level, current_run_assisted, hint_calls, was_vaulted)
		if not demo_mode:
			vault_available = false
			if overlay_view != null:
				overlay_view.set_vault_available(false)
			if board_view != null:
				board_view.vault_available = false
		if audio_service != null:
			audio_service.play_cue("win")
	elif outcome == GameState.OUTCOME_DEADLOCK_LOSS:
		score_breakdown = {}
		placeholder_score = 0
		mode = UI.DEADLOCK_LOSS
		if audio_service != null:
			audio_service.play_cue("fail")
	else:
		score_breakdown = {}
		placeholder_score = 0
		mode = UI.DOOMED_LOSS
		if audio_service != null:
			audio_service.play_cue("fail")
	_refresh_overlay_result()
	overlay_view.set_mode(mode)
	board_view.queue_redraw()
	sequence_finished.emit()
	run_finished.emit(outcome)


func _handle_rejected_action(vehicle_id: String, result: RefCounted) -> void:
	var reason: String = str(result.reason)
	last_feedback_kind = ""
	if _feedback_busy:
		return
	if reason == "blocked":
		last_feedback_kind = "blocked"
		if audio_service != null:
			audio_service.play_cue("blocked")
		await _play_blocked_bump(vehicle_id)
	elif reason == "parking_full":
		last_feedback_kind = "parking_full"
		if audio_service != null:
			audio_service.play_cue("parking_full")
		await _play_parking_full(vehicle_id)
	else:
		await get_tree().process_frame


func _play_blocked_bump(vehicle_id: String) -> void:
	var gen: int = _animation_generation
	_feedback_busy = true
	var fb: Dictionary = Core.blocked_feedback(level, state, vehicle_id)
	if not bool(fb.get("ok", false)) or not bool(fb.get("blocked", false)):
		_feedback_busy = false
		return
	var vv: Control = _vehicle_views.get(vehicle_id)
	if vv == null:
		_feedback_busy = false
		return
	var blocker_id: String = str(fb.get("blocker_id", ""))
	var blocker: Control = _vehicle_views.get(blocker_id)
	var angle_deg: int = int(fb.get("angle", 0))
	var vec: Vector2 = Vector2.from_angle(deg_to_rad(float(angle_deg)))
	var dist_design: float = float(int(fb.get("distance_fixed", 0))) / float(Geometry.FIXED)
	var bump_dist: float = max(4.0, dist_design * board_view.garage_design_scale() - 1.0)
	var base_pos: Vector2 = vv.position
	var target_pos: Vector2 = base_pos + vec * bump_dist
	if instant_animations:
		_feedback_busy = false
		return
	var tscale: float = _bus_anim_speed()
	var move_time: float = clampf(bump_dist / 420.0, 0.08, 0.35) / tscale
	# Phase 1: the tapped bus drives forward to exact contact. The blocker must
	# stay still until it is actually bumped.
	var move_tween: Tween = _make_tween()
	move_tween.tween_property(vv, "position", target_pos, move_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await move_tween.finished
	if gen != _animation_generation:
		return
	vv.position = target_pos
	# Phase 2: at contact the blocker starts shaking while the bumped bus backs
	# off to its original position.
	var return_tween: Tween = _make_tween()
	return_tween.tween_property(vv, "position", base_pos, 0.12 / tscale).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var blocker_base: Vector2 = Vector2.ZERO
	var shake: Tween = null
	if blocker != null:
		blocker_base = blocker.position
		var perp := Vector2(-vec.y, vec.x)
		shake = _make_tween()
		for i in range(4):
			var sgn: float = 1.0 if i % 2 == 0 else -1.0
			shake.tween_property(blocker, "position", blocker_base + perp * sgn * 4.0, 0.035 / tscale)
		shake.tween_property(blocker, "position", blocker_base, 0.035 / tscale)
	await return_tween.finished
	if gen != _animation_generation:
		return
	if blocker != null:
		if shake != null and shake.is_running():
			await shake.finished
		if gen != _animation_generation:
			return
		blocker.position = blocker_base
	vv.position = base_pos
	_feedback_busy = false
	_maybe_start_auto_resolution()


func _play_parking_full(vehicle_id: String) -> void:
	var gen: int = _animation_generation
	_feedback_busy = true
	var vv: Control = _vehicle_views.get(vehicle_id)
	if vv == null:
		_feedback_busy = false
		return
	if instant_animations:
		board_view.parking_shake_offset = Vector2.ZERO
		board_view.parking_warning = 0.0
		_feedback_busy = false
		return
	var base_pos: Vector2 = vv.position
	var nudge: Vector2 = Vector2(0.0, -22.0)
	var tscale2: float = _bus_anim_speed()
	var tween: Tween = _make_tween()
	tween.tween_property(vv, "position", base_pos + nudge, 0.08 / tscale2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(vv, "position", base_pos, 0.12 / tscale2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var shake: Tween = _make_tween()
	shake.tween_property(board_view, "parking_shake_offset", Vector2(8, 0), 0.04 / tscale2)
	shake.tween_property(board_view, "parking_shake_offset", Vector2(-8, 0), 0.06 / tscale2)
	shake.tween_property(board_view, "parking_shake_offset", Vector2(6, 0), 0.05 / tscale2)
	shake.tween_property(board_view, "parking_shake_offset", Vector2.ZERO, 0.05 / tscale2)
	var warn: Tween = _make_tween()
	warn.tween_property(board_view, "parking_warning", 1.0, 0.05 / tscale2)
	warn.tween_property(board_view, "parking_warning", 0.0, 0.15 / tscale2)
	await tween.finished
	if gen != _animation_generation:
		return
	if shake.is_running():
		await shake.finished
	if gen != _animation_generation:
		return
	if warn.is_running():
		await warn.finished
	if gen != _animation_generation:
		return
	board_view.parking_shake_offset = Vector2.ZERO
	board_view.parking_warning = 0.0
	vv.position = base_pos
	_feedback_busy = false
	_maybe_start_auto_resolution()


func _parking_target_center(vid: String) -> Vector2:
	var vs: Dictionary = _visual_vehicle_state.get(vid, {})
	var idx: int = level.vehicle_index(vid)
	if str(vs.get("location", "")) == "parking" and idx >= 0:
		var bay: int = int(vs.get("bay", 0))
		var vis: Dictionary = board_view.parking_vehicle_visual(bay, Vector2i(level.vehicles[idx].length, level.vehicles[idx].width))
		if not vis.is_empty():
			return vis["center"]
	var vv: Control = _vehicle_views.get(vid)
	if vv != null:
		var vv_global_center: Vector2 = vv.get_global_transform_with_canvas() * (vv.size * 0.5)
		return board_view.get_global_transform_with_canvas().affine_inverse() * vv_global_center
	return Vector2.ZERO


func _move_vehicle_to_layer(vv: Control, layer: Control) -> void:
	if vv.get_parent() == layer:
		return
	var old_parent: Node = vv.get_parent()
	if old_parent != null:
		old_parent.remove_child(vv)
	layer.add_child(vv)


func _place_vehicle_in_parking(vv: Control, bay: int, footprint: Vector2i) -> void:
	var vis: Dictionary = board_view.parking_vehicle_visual(bay, footprint)
	if vis.is_empty():
		return
	_move_vehicle_to_layer(vv, _parking_layer)
	vv.set_shadow_enabled(true)
	var center: Vector2 = vis["center"]
	var dims: Vector2 = vis["size"]
	vv.size = dims
	vv.pivot_offset = dims * 0.5
	vv.rotation = deg_to_rad(float(vis["angle"]))
	vv.position = center - dims * 0.5
	vv.visible = true
	vv.modulate = Color.WHITE
	vv.scale = Vector2.ONE
	vv.queue_redraw()


func _place_vehicle_in_garage(vv: Control, vehicle_index: int) -> void:
	var data: Dictionary = board_view.garage_vehicle_visual_rect(vehicle_index)
	if data.is_empty():
		return
	_move_vehicle_to_layer(vv, _garage_layer)
	vv.set_shadow_enabled(false)
	if crt_ticker != null and crt_ticker.get_parent() == _garage_layer:
		_garage_layer.move_child(crt_ticker, _garage_layer.get_child_count() - 1)
	var dims: Vector2 = data["size"]
	vv.size = dims
	vv.pivot_offset = dims * 0.5
	vv.rotation = deg_to_rad(float(data["angle"]))
	var center_board: Vector2 = data["center"]
	var center_local: Vector2 = center_board - _garage_layer.position
	vv.position = center_local - dims * 0.5
	vv.visible = true
	vv.modulate = Color.WHITE
	vv.scale = Vector2.ONE
	vv.queue_redraw()

func _anim_speed() -> float:
	var speed: float = animation_speed_scale
	if mode == UI.AUTO_FINISHING or _completion_speedup_active:
		speed *= AUTO_RESOLVE_SPEED_MULTIPLIER
	return maxf(0.05, speed)


func _bus_anim_speed() -> float:
	return _anim_speed() * BUS_ANIMATION_SPEEDUP


func _wait(seconds: float) -> void:
	if instant_animations:
		return
	var remaining: float = seconds / _anim_speed()
	var gen: int = _animation_generation
	while remaining > 0.0 and is_inside_tree() and gen == _animation_generation:
		if _animations_paused:
			await get_tree().process_frame
			continue
		await get_tree().process_frame
		remaining -= get_process_delta_time()


func _apply_state_to_view(new_state: RefCounted) -> void:
	state = new_state
	if board_view != null:
		board_view.clear_queue_visual_offsets()
	_clear_hint_highlight()
	var parked_by_index: Dictionary = {}
	for p in state.parked:
		parked_by_index[p.vehicle_index] = p
	_visual_vehicle_state.clear()
	for i in range(level.vehicles.size()):
		var v = level.vehicles[i]
		var vv: Control = _vehicle_views[v.id]
		if (state.garage_mask & (1 << i)) != 0:
			_visual_vehicle_state[v.id] = {"location": "garage", "bay": -1, "onboard": 0}
		elif parked_by_index.has(i):
			var p = parked_by_index[i]
			_visual_vehicle_state[v.id] = {"location": "parking", "bay": p.bay, "onboard": p.onboard}
		else:
			_visual_vehicle_state[v.id] = {"location": "departed", "bay": -1, "onboard": 0}
		vv.set_hint_highlight(false)
		vv.modulate = Color.WHITE
		vv.scale = Vector2.ONE
		vv.queue_redraw()
	_visual_waiting = _copy_string_array(state.waiting_slots)
	_visual_feed_cursor = state.feed_cursor
	_visual_queues_remaining = _compute_queues_remaining(_visual_feed_cursor)
	_position_vehicle_views_from_visual()
	_apply_visuals_to_board()
	_refresh_overlay_result()
	overlay_view.set_mode(mode)
	overlay_view.queue_redraw()
	state_changed.emit()


func _refresh_overlay_result() -> void:
	if overlay_view == null:
		return
	if mode == UI.WON and not score_breakdown.is_empty():
		overlay_view.set_result_breakdown(score_breakdown)
	else:
		overlay_view.set_result(final_elapsed_ms, placeholder_score)


func _clear_result() -> void:
	if overlay_view != null:
		overlay_view.set_result(0, 0)


func _apply_visuals_to_board() -> void:
	if board_view == null:
		return
	board_view.waiting_visual = _copy_string_array(_visual_waiting)
	board_view.queues_remaining = _visual_queues_remaining
	board_view.queue_redraw()


func _compute_queues_remaining(cursor: int) -> Array:
	var q_count: int = level.queues.size()
	var cols: Array = []
	for q in range(q_count):
		cols.append([])
	for i in range(max(0, cursor), level.feed_stream.size()):
		var src: int = int(level.feed_sources[i])
		if src >= 0 and src < q_count:
			(cols[src] as Array).append(level.feed_stream[i])
	return cols


func _position_vehicle_views_from_visual() -> void:
	if board_view == null or level == null:
		return
	var screen_rect: Rect2 = board_view.garage_screen_rect()
	_garage_layer.position = screen_rect.position
	_garage_layer.size = screen_rect.size.max(Vector2(1.0, 1.0))
	if crt_ticker != null:
		crt_ticker.set_geometry(_garage_layer.size)
		if crt_ticker.get_parent() == _garage_layer:
			_garage_layer.move_child(crt_ticker, _garage_layer.get_child_count() - 1)
	if _garage_fx != null:
		_garage_fx.position = screen_rect.position
		_garage_fx.size = screen_rect.size.max(Vector2(1.0, 1.0))
	if _garage_monitor != null:
		var monitor_rect: Rect2 = board_view.garage_monitor_rect()
		_garage_monitor.position = monitor_rect.position
		_garage_monitor.size = monitor_rect.size.max(Vector2(1.0, 1.0))
	_parking_layer.position = Vector2.ZERO
	_parking_layer.size = board_view.size
	if _window_overlay != null:
		_window_overlay.set_pane_geometry(board_view.window_pane_rect())
	for vid in _vehicle_views.keys():
		var vv: Control = _vehicle_views[vid]
		var vs: Dictionary = _visual_vehicle_state.get(vid, {})
		var loc: String = str(vs.get("location", "departed"))
		if _vehicle_has_pending_job(vid) or _departing_vehicles.has(vid):
			# Active per-vehicle motion job owns this view until it finishes.
			continue
		if loc == "garage":
			var idx: int = level.vehicle_index(vid)
			_place_vehicle_in_garage(vv, idx)
		elif loc == "parking":
			var idx2: int = level.vehicle_index(vid)
			var bay: int = int(vs.get("bay", 0))
			var footprint := Vector2i(level.vehicles[idx2].length, level.vehicles[idx2].width)
			_place_vehicle_in_parking(vv, bay, footprint)
		else:
			vv.visible = false
		vv.queue_redraw()


func _on_resized() -> void:
	if board_view == null or overlay_view == null:
		return
	_position_vehicle_views_from_visual()
	board_view.queue_redraw()
	overlay_view.queue_redraw()


func _copy_string_array(src: Variant) -> Array[String]:
	var out: Array[String] = []
	if typeof(src) == TYPE_ARRAY:
		for item in src:
			out.append(str(item))
	return out
