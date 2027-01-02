extends Control
## Top-level app shell: level select <-> level screen <-> Vault
## screen. Owns the shared SaveStore, active LevelCatalog and Progression;
## LevelScreen still renders Core state/events only.

const SaveStore = preload("res://src/app/save_store.gd")
const AudioService = preload("res://src/app/audio_service.gd")
const AudioSettings = preload("res://src/app/audio_settings.gd")
const MusicSync = preload("res://src/app/music_sync.gd")
const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const I18n = preload("res://src/app/i18n.gd")
const LevelCatalog = preload("res://src/app/level_catalog.gd")
const Progression = preload("res://src/app/progression.gd")
const AchievementService = preload("res://src/app/achievement_service.gd")
const LeaderboardService = preload("res://src/app/leaderboard_service.gd")
const PlayGamesBackend = preload("res://src/app/play_games_backend.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")
const LevelSelectView = preload("res://src/presentation/level_select_view.gd")
const HomeView = preload("res://src/presentation/home_view.gd")
const LeaderboardView = preload("res://src/presentation/leaderboard_view.gd")
const AchievementsView = preload("res://src/presentation/achievements_view.gd")
const SoundtrackView = preload("res://src/presentation/soundtrack_view.gd")
const AnnouncementModal = preload("res://src/presentation/announcement_modal.gd")
const StartupSpinner = preload("res://src/presentation/startup_spinner.gd")
const WindowOverlay = preload("res://src/presentation/window_overlay.gd")
const CrtTicker = preload("res://src/presentation/crt_ticker.gd")
const GameState = preload("res://src/core/game_state.gd")

const LEVEL_SCREEN_SCENE: String = "res://src/presentation/level_screen.tscn"

var save_path: String = SaveStore.DEFAULT_PATH
var pack_id_override: String = ""
var music_cache_dir: String = "user://music"
var music_sync_state_path: String = "user://music_sync.json"
var music_key_path: String = "user://music_api.json"
var music_sync_client_override: Object = null
var music_network_gate_override: Callable = Callable()
var music_sync_override: Node = null
var save_store: RefCounted = null
var audio_service: Node = null
var music_sync: Node = null
var catalog: RefCounted = null
var progression: RefCounted = null
var achievement_backend_override: RefCounted = null
var leaderboard_backend_override: RefCounted = null
var achievement_service: RefCounted = null
var leaderboard_service: RefCounted = null
var current_view: Control = null
var level_screen: Control = null
var leaderboard_view: Control = null
var achievements_view: Control = null
var soundtrack_view: Control = null
var announcement_modal: Control = null
var startup_spinner: Control = null
var _startup_pending: bool = true
var _startup_announcement_signal_connected: bool = false
var active_level_id: String = ""
var _open_serial: int = 0
var _theme_poll_elapsed: float = 0.0
var _level_scene_load_requested: bool = false
var _level_screen_packed_cache: PackedScene = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_show_startup_spinner()
	save_store = SaveStore.new(save_path)
	save_store.load_save()
	var startup_settings: Dictionary = save_store.get_settings()
	I18n.apply_language(str(startup_settings.get(I18n.LANGUAGE_SETTING_KEY, I18n.DEFAULT_LANGUAGE)))
	Fonts.apply_from_settings(startup_settings)
	Palette.apply_settings(startup_settings)
	if startup_spinner != null and is_instance_valid(startup_spinner):
		startup_spinner.queue_redraw()
	set_process(true)
	audio_service = AudioService.new()
	add_child(audio_service)
	music_sync = music_sync_override
	if music_sync == null:
		music_sync = MusicSync.new()
		add_child(music_sync)
		var sync_options: Dictionary = {
			"cache_dir": music_cache_dir,
			"state_path": music_sync_state_path,
			"key_path": music_key_path,
		}
		if music_sync_client_override != null:
			sync_options["client"] = music_sync_client_override
		if music_network_gate_override.is_valid():
			sync_options["network_gate"] = music_network_gate_override
		music_sync.setup(save_store, audio_service, sync_options)
	if music_sync != null and is_instance_valid(music_sync):
		if music_sync.has_signal("announcement_checked"):
			music_sync.announcement_checked.connect(_on_announcement_checked)
			_startup_announcement_signal_connected = true
		elif music_sync.has_signal("announcement_received"):
			music_sync.announcement_received.connect(_on_announcement_received)
	var initial_settings: Dictionary = save_store.get_settings()
	audio_service.configure(
		int(initial_settings.get("soundVolume", AudioSettings.DEFAULT_SOUND_VOLUME)),
		int(initial_settings.get("musicVolume", AudioSettings.DEFAULT_MUSIC_VOLUME)),
		save_store
	)
	music_sync.trigger_open()
	catalog = LevelCatalog.new(pack_id_override)
	if not catalog.ok:
		push_error("AppRoot catalog failed: " + str(catalog.errors))
		_startup_pending = false
		_remove_startup_spinner()
		return
	progression = Progression.new(catalog, save_store)
	var achievements_backend: RefCounted = achievement_backend_override
	if achievements_backend == null:
		var play_games_backend := PlayGamesBackend.new()
		play_games_backend.initialize(get_tree())
		achievements_backend = play_games_backend
	var leaderboards_backend: RefCounted = leaderboard_backend_override
	if leaderboards_backend == null:
		leaderboards_backend = achievements_backend
	achievement_service = AchievementService.new(save_store, catalog, progression, achievements_backend)
	leaderboard_service = LeaderboardService.new(catalog, progression, leaderboards_backend)
	if music_sync != null and music_sync.has_signal("track_downloaded"):
		if not music_sync.is_connected("track_downloaded", Callable(self, "_on_track_downloaded")):
			music_sync.connect("track_downloaded", Callable(self, "_on_track_downloaded"))
	achievement_service.backfill()
	achievement_service.sync_to_backend()
	leaderboard_service.sync_to_backend()
	if not _startup_announcement_signal_connected:
		call_deferred("_finish_startup")
	call_deferred("_warm_up_level_visuals")


func _show_startup_spinner() -> void:
	if startup_spinner != null and is_instance_valid(startup_spinner):
		return
	startup_spinner = StartupSpinner.new()
	add_child(startup_spinner)
	startup_spinner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_child(startup_spinner, get_child_count() - 1)


func _remove_startup_spinner() -> void:
	if startup_spinner == null or not is_instance_valid(startup_spinner):
		startup_spinner = null
		return
	startup_spinner.visible = false
	if startup_spinner.get_parent() == self:
		remove_child(startup_spinner)
	startup_spinner.queue_free()
	startup_spinner = null


func _finish_startup() -> void:
	if not _startup_pending:
		return
	_startup_pending = false
	_remove_startup_spinner()
	if catalog != null and catalog.ok:
		_show_home()


func _warm_up_level_visuals() -> void:
	## One-time render warm-up (the weather and ticker shaders plus the
	## ticker's SubViewport/Label) behind the opaque home screen so first-level
	## build chunks and the first level frame don't stall the main thread.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var overlay: Control = WindowOverlay.new()
	overlay.weather_mode = WindowOverlay.WEATHER_PLASMA
	add_child(overlay)
	move_child(overlay, 0)
	overlay.set_pane_geometry(Rect2(0.0, 0.0, 32.0, 32.0))
	var ticker: Control = CrtTicker.new()
	add_child(ticker)
	move_child(ticker, 0)
	ticker.warm_up_render()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if is_instance_valid(overlay):
		overlay.queue_free()
	if is_instance_valid(ticker):
		ticker.queue_free()
	if catalog != null:
		_prefetch_level_screen_scene()


func _process(delta: float) -> void:
	if save_store == null:
		return
	if (_announcement_open() or _secondary_overlay_open()) and current_view != null and is_instance_valid(current_view):
		if current_view.has_method("_reset_idle"):
			current_view._reset_idle()
		elif current_view.has_method("reset_idle_timer"):
			current_view.reset_idle_timer()
	_theme_poll_elapsed += maxf(delta, 0.0)
	if _theme_poll_elapsed < 0.25:
		return
	_theme_poll_elapsed = 0.0
	if Palette.apply_settings(save_store.get_settings()):
		Palette.redraw_tree(self)


func _on_track_downloaded(file_name: String) -> void:
	if achievement_service != null:
		achievement_service.on_track_downloaded(file_name)


func _clear_current() -> void:
	if _leaderboard_overlay_open():
		_close_leaderboards()
	if _achievements_overlay_open():
		_close_achievements()
	if _soundtrack_overlay_open():
		_close_soundtrack()
	if current_view != null and is_instance_valid(current_view):
		if current_view.get_parent() == self:
			remove_child(current_view)
		current_view.queue_free()
	current_view = null
	level_screen = null


func _announcement_open() -> bool:
	return announcement_modal != null and is_instance_valid(announcement_modal) \
			and announcement_modal.visible


func _leaderboard_overlay_open() -> bool:
	return leaderboard_view != null and is_instance_valid(leaderboard_view)


func _achievements_overlay_open() -> bool:
	return achievements_view != null and is_instance_valid(achievements_view)


func _soundtrack_overlay_open() -> bool:
	return soundtrack_view != null and is_instance_valid(soundtrack_view)


func _secondary_overlay_open() -> bool:
	return _leaderboard_overlay_open() or _achievements_overlay_open() or _soundtrack_overlay_open()


func _pause_underlying_for_overlay() -> void:
	if current_view == null or not is_instance_valid(current_view):
		return
	if current_view.has_method("begin_leaderboard_overlay"):
		current_view.begin_leaderboard_overlay()
	else:
		if current_view.has_method("_reset_idle"):
			current_view._reset_idle()
		current_view.set_process(false)


func _resume_underlying_after_overlay() -> void:
	if current_view == null or not is_instance_valid(current_view):
		return
	if current_view.has_method("end_leaderboard_overlay"):
		current_view.end_leaderboard_overlay()
	else:
		current_view.set_process(true)


func _show_leaderboards() -> void:
	if _announcement_open():
		return
	if _leaderboard_overlay_open():
		_refresh_leaderboards()
		return
	if _achievements_overlay_open():
		_close_achievements()
	if _soundtrack_overlay_open():
		_close_soundtrack()
	if current_view == null or not is_instance_valid(current_view):
		return
	leaderboard_view = LeaderboardView.new()
	add_child(leaderboard_view)
	leaderboard_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	leaderboard_view.bind_leaderboard(leaderboard_service, catalog, progression, save_store, audio_service, achievement_service)
	leaderboard_view.back_requested.connect(_close_leaderboards)
	leaderboard_view.home_requested.connect(_show_home)
	leaderboard_view.levels_requested.connect(_show_level_select)
	leaderboard_view.vault_requested.connect(_show_vault.bind("levels"))
	_pause_underlying_for_overlay()
	move_child(leaderboard_view, get_child_count() - 1)
	_apply_announcement_block()


func _refresh_leaderboards() -> void:
	if _leaderboard_overlay_open() and leaderboard_view.has_method("refresh_scores"):
		leaderboard_view.refresh_scores(true)


func _close_leaderboards() -> void:
	if not _leaderboard_overlay_open():
		return
	var closing: Control = leaderboard_view
	leaderboard_view = null
	if closing.get_parent() == self:
		remove_child(closing)
	closing.queue_free()
	_resume_underlying_after_overlay()
	_apply_announcement_block()


func _show_achievements() -> void:
	if _announcement_open():
		return
	if _achievements_overlay_open():
		_refresh_achievements()
		return
	if _leaderboard_overlay_open():
		_close_leaderboards()
	if _soundtrack_overlay_open():
		_close_soundtrack()
	if current_view == null or not is_instance_valid(current_view):
		return
	achievements_view = AchievementsView.new()
	add_child(achievements_view)
	achievements_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	achievements_view.bind_achievements(achievement_service, catalog, progression, save_store, audio_service)
	achievements_view.back_requested.connect(_close_achievements)
	achievements_view.home_requested.connect(_show_home)
	achievements_view.levels_requested.connect(_show_level_select)
	achievements_view.vault_requested.connect(_show_vault.bind("levels"))
	_pause_underlying_for_overlay()
	move_child(achievements_view, get_child_count() - 1)
	_apply_announcement_block()


func _refresh_achievements() -> void:
	if _achievements_overlay_open() and achievements_view.has_method("refresh_achievements"):
		achievements_view.refresh_achievements()


func _close_achievements() -> void:
	if not _achievements_overlay_open():
		return
	var closing: Control = achievements_view
	achievements_view = null
	if closing.get_parent() == self:
		remove_child(closing)
	closing.queue_free()
	_resume_underlying_after_overlay()
	_apply_announcement_block()


func _show_soundtrack() -> void:
	if _announcement_open():
		return
	if _soundtrack_overlay_open():
		if soundtrack_view.has_method("refresh_tracks"):
			soundtrack_view.refresh_tracks()
		return
	if _leaderboard_overlay_open():
		_close_leaderboards()
	if _achievements_overlay_open():
		_close_achievements()
	if current_view == null or not is_instance_valid(current_view):
		return
	soundtrack_view = SoundtrackView.new()
	add_child(soundtrack_view)
	soundtrack_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	soundtrack_view.bind_soundtrack(audio_service, catalog, progression, save_store, achievement_service)
	soundtrack_view.back_requested.connect(_close_soundtrack)
	soundtrack_view.home_requested.connect(_show_home)
	soundtrack_view.levels_requested.connect(_show_level_select)
	soundtrack_view.vault_requested.connect(_show_vault.bind("levels"))
	_pause_underlying_for_overlay()
	move_child(soundtrack_view, get_child_count() - 1)
	_apply_announcement_block()


func _close_soundtrack() -> void:
	if not _soundtrack_overlay_open():
		return
	var closing: Control = soundtrack_view
	soundtrack_view = null
	if closing.get_parent() == self:
		remove_child(closing)
	closing.queue_free()
	_resume_underlying_after_overlay()
	_apply_announcement_block()


func _apply_announcement_block() -> void:
	if _announcement_open():
		move_child(announcement_modal, get_child_count() - 1)
	if _leaderboard_overlay_open():
		move_child(leaderboard_view, get_child_count() - 1)
	if _achievements_overlay_open():
		move_child(achievements_view, get_child_count() - 1)
	if _soundtrack_overlay_open():
		move_child(soundtrack_view, get_child_count() - 1)
	if current_view == null or not is_instance_valid(current_view):
		return
	var blocked: bool = _announcement_open() or _secondary_overlay_open()
	current_view.set_meta("operator_modal_open", blocked)
	current_view.set_process_input(not blocked)


func _on_announcement_checked(entries: Array) -> void:
	if not _startup_pending:
		return
	if AppIdentity.is_paid() or entries.is_empty():
		_finish_startup()
		return
	# The spinner has done its job once the announcement check completes; stop
	# and remove it before the announcement modal appears.
	_remove_startup_spinner()
	_show_announcement_modal(entries)


func _on_announcement_received(entries: Array) -> void:
	if AppIdentity.is_paid() or entries.is_empty():
		return
	_show_announcement_modal(entries)


func _show_announcement_modal(entries: Array) -> void:
	if announcement_modal == null or not is_instance_valid(announcement_modal):
		announcement_modal = AnnouncementModal.new()
		add_child(announcement_modal)
		announcement_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		announcement_modal.closed.connect(_on_announcement_closed)
	else:
		move_child(announcement_modal, get_child_count() - 1)
	if achievement_service != null:
		announcement_modal.link_observer = Callable(achievement_service, "on_external_link")
	announcement_modal.set_announcement(entries)
	announcement_modal.visible = true
	move_child(announcement_modal, get_child_count() - 1)
	_apply_announcement_block()


func _on_announcement_closed() -> void:
	if announcement_modal != null and is_instance_valid(announcement_modal):
		announcement_modal.queue_free()
	announcement_modal = null
	_apply_announcement_block()
	if _startup_pending:
		_finish_startup()


func _show_home() -> void:
	_open_serial += 1
	_clear_current()
	active_level_id = ""
	var view = HomeView.new()
	current_view = view
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.bind(catalog, progression, false, save_store, audio_service, "", achievement_service)
	view.play_requested.connect(_show_level_select)
	view.levels_requested.connect(_show_level_select)
	view.vault_requested.connect(_show_vault.bind("home"))
	view.leaderboards_requested.connect(_show_leaderboards)
	view.achievements_requested.connect(_show_achievements)
	view.soundtrack_requested.connect(_show_soundtrack)
	view.idle_timeout.connect(_show_demo.bind("home"))
	view.exit_requested.connect(_on_exit_requested)
	_apply_announcement_block()
	if achievement_service != null:
		achievement_service.on_home_shown()


func _on_exit_requested() -> void:
	get_tree().quit()


func _show_level_select(source_level_id: String = "") -> void:
	var preferred_tier: String = ""
	if source_level_id != "" and catalog != null and catalog.has_level(source_level_id):
		preferred_tier = str(catalog.level_entry(source_level_id).get("tier", ""))
	_open_serial += 1
	_clear_current()
	active_level_id = ""
	var view = LevelSelectView.new()
	current_view = view
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.bind(catalog, progression, false, save_store, audio_service, preferred_tier, achievement_service)
	view.level_selected.connect(_open_level)
	view.vault_requested.connect(_show_vault.bind("levels"))
	view.back_requested.connect(_show_home)
	view.home_requested.connect(_show_home)
	view.idle_timeout.connect(_show_demo.bind("levels"))
	_prefetch_level_screen_scene()
	_apply_announcement_block()


func _prefetch_level_screen_scene() -> void:
	if _level_scene_load_requested:
		return
	var err: Error = ResourceLoader.load_threaded_request(LEVEL_SCREEN_SCENE, "", true)
	if err == OK:
		_level_scene_load_requested = true


func _show_vault(back_to: String = "home") -> void:
	_open_serial += 1
	_clear_current()
	active_level_id = ""
	var view = LevelSelectView.new()
	current_view = view
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.bind(catalog, progression, true, save_store, audio_service, "", achievement_service)
	view.level_selected.connect(_open_level)
	view.levels_requested.connect(_show_level_select)
	view.back_requested.connect(_on_vault_back.bind(back_to))
	view.home_requested.connect(_show_home)
	view.idle_timeout.connect(_show_demo.bind(back_to))
	_apply_announcement_block()


func _on_vault_back(back_to: String) -> void:
	if back_to == "home":
		_show_home()
	else:
		_show_level_select()


func _open_level(level_id: String) -> void:
	if catalog == null or not catalog.has_level(level_id):
		return
	_open_serial += 1
	var serial: int = _open_serial
	active_level_id = ""
	var select_view: Control = current_view
	var show_spinner: bool = select_view != null and is_instance_valid(select_view) \
			and select_view.has_method("supports_level_loading_spinner") \
			and select_view.supports_level_loading_spinner() \
			and select_view.has_method("begin_level_loading")
	if show_spinner:
		# Keep the explorer and its animated spinner visible while the
		# LevelScreen resources load on a worker thread and the screen builds
		# in small frame-spaced chunks. A synchronous build here would freeze
		# the last drawn spinner frame for the whole load.
		select_view.begin_level_loading(level_id)
		await get_tree().process_frame
		if serial != _open_serial or not is_inside_tree():
			return
		var packed: PackedScene = await _load_level_screen_packed(serial)
		if serial != _open_serial or not is_inside_tree():
			return
		if packed != null:
			var scene: Control = packed.instantiate()
			_configure_level_screen(scene, level_id)
			scene.async_build = true
			scene.visible = false
			add_child(scene)
			scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			await scene.build_level_async()
			if (serial != _open_serial or not is_inside_tree()) and is_instance_valid(scene):
				scene.queue_free()
				return
			if not is_instance_valid(scene):
				return
			level_screen = scene
			current_view = scene
			active_level_id = level_id
			scene.visible = true
			_apply_announcement_block()
			if select_view != null and is_instance_valid(select_view) and select_view.get_parent() == self:
				remove_child(select_view)
				select_view.queue_free()
			return
	_clear_current()
	var packed_sync: PackedScene = load(LEVEL_SCREEN_SCENE)
	var scene_sync: Control = packed_sync.instantiate()
	_configure_level_screen(scene_sync, level_id)
	level_screen = scene_sync
	current_view = scene_sync
	active_level_id = level_id
	add_child(scene_sync)
	scene_sync.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_announcement_block()


func _load_level_screen_packed(serial: int) -> PackedScene:
	if _level_screen_packed_cache != null:
		return _level_screen_packed_cache
	if not _level_scene_load_requested:
		var err: Error = ResourceLoader.load_threaded_request(LEVEL_SCREEN_SCENE, "", true)
		if err != OK:
			return load(LEVEL_SCREEN_SCENE) as PackedScene
		_level_scene_load_requested = true
	var status: int = ResourceLoader.load_threaded_get_status(LEVEL_SCREEN_SCENE)
	while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
		if serial != _open_serial or not is_inside_tree():
			return null
		status = ResourceLoader.load_threaded_get_status(LEVEL_SCREEN_SCENE)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_level_screen_packed_cache = ResourceLoader.load_threaded_get(LEVEL_SCREEN_SCENE) as PackedScene
		return _level_screen_packed_cache
	if status == ResourceLoader.THREAD_LOAD_FAILED:
		push_warning("Threaded LevelScreen load failed; falling back to synchronous load")
		return load(LEVEL_SCREEN_SCENE) as PackedScene
	return null


func _configure_level_screen(scene: Control, level_id: String) -> void:
	scene.level_path = catalog.level_path(level_id)
	scene.save_store_override = save_store
	scene.progression_override = progression
	scene.audio_service_override = audio_service
	scene.achievement_service_override = achievement_service
	scene.run_finished.connect(_on_run_finished.bind(level_id))
	scene.next_level_requested.connect(_open_level)
	scene.level_select_requested.connect(_show_level_select.bind(level_id))
	scene.home_requested.connect(_show_home)
	scene.vault_screen_requested.connect(_show_vault.bind("levels"))
	scene.level_vaulted.connect(_on_level_vaulted)
	scene.idle_timeout.connect(_show_demo.bind("levels"))


func _show_demo(origin: String = "levels") -> void:
	## Solver-driven attract/auto-play mode triggered by level-select idleness:
	## plays level-0001 using the exact witness with no save/progress/score
	## writes; player can exit at any time via Android Back/restart/settings.
	if catalog == null or _announcement_open() or _secondary_overlay_open():
		return
	_open_serial += 1
	var demo_id: String = "level-0001"
	if not catalog.has_level(demo_id):
		var first: Dictionary = catalog.level_entry_at(0)
		if first.is_empty():
			return
		demo_id = str(first["id"])
	_clear_current()
	var scene: Control = load(LEVEL_SCREEN_SCENE).instantiate()
	scene.level_path = catalog.level_path(demo_id)
	scene.save_store_override = save_store
	scene.progression_override = progression
	scene.audio_service_override = audio_service
	scene.demo_mode = true
	level_screen = scene
	current_view = scene
	active_level_id = ""
	add_child(scene)
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene.run_finished.connect(_on_run_finished.bind(demo_id))
	scene.next_level_requested.connect(_open_level)
	scene.level_select_requested.connect(_on_demo_exit.bind(origin))
	scene.home_requested.connect(_show_home)
	scene.vault_screen_requested.connect(_show_vault.bind("levels"))
	scene.level_vaulted.connect(_on_level_vaulted)
	scene.idle_timeout.connect(_show_demo.bind(origin))
	_apply_announcement_block()


func _on_demo_exit(origin: String) -> void:
	if level_screen != null and is_instance_valid(level_screen) and not level_screen.demo_mode:
		_show_level_select()
	elif origin == "home":
		_show_home()
	else:
		_show_level_select()


func _on_run_finished(outcome: int, level_id: String) -> void:
	if level_screen == null or not is_instance_valid(level_screen):
		return
	if outcome == GameState.OUTCOME_WIN:
		if leaderboard_service != null and not level_screen.demo_mode:
			leaderboard_service.on_level_won(level_id)
		var next_entry: Dictionary = progression.next_after(level_id)
		level_screen.set_next_level(str(next_entry["id"]) if not next_entry.is_empty() else "")


func _on_level_vaulted(level_id: String) -> void:
	if catalog == null or progression == null:
		return
	var next_entry: Dictionary = progression.next_after(level_id)
	if not next_entry.is_empty():
		_open_level(str(next_entry["id"]))
	else:
		_show_level_select()
