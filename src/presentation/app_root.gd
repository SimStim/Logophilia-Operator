extends Control
## Top-level app shell (Milestone 4): level select <-> level screen <-> Vault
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
const LevelSelectView = preload("res://src/presentation/level_select_view.gd")
const HomeView = preload("res://src/presentation/home_view.gd")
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
var current_view: Control = null
var level_screen: Control = null
var active_level_id: String = ""
var _open_serial: int = 0
var _theme_poll_elapsed: float = 0.0
var _level_scene_load_requested: bool = false
var _level_screen_packed_cache: PackedScene = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	save_store = SaveStore.new(save_path)
	save_store.load_save()
	var startup_settings: Dictionary = save_store.get_settings()
	I18n.apply_language(str(startup_settings.get(I18n.LANGUAGE_SETTING_KEY, I18n.DEFAULT_LANGUAGE)))
	Fonts.apply_from_settings(startup_settings)
	Palette.apply_settings(startup_settings)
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
		return
	progression = Progression.new(catalog, save_store)
	_show_home()
	call_deferred("_warm_up_level_visuals")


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
	_theme_poll_elapsed += maxf(delta, 0.0)
	if _theme_poll_elapsed < 0.25:
		return
	_theme_poll_elapsed = 0.0
	if Palette.apply_settings(save_store.get_settings()):
		Palette.redraw_tree(self)


func _clear_current() -> void:
	if current_view != null and is_instance_valid(current_view):
		if current_view.get_parent() == self:
			remove_child(current_view)
		current_view.queue_free()
	current_view = null
	level_screen = null


func _show_home() -> void:
	_open_serial += 1
	_clear_current()
	active_level_id = ""
	var view = HomeView.new()
	current_view = view
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.bind(catalog, progression, false, save_store, audio_service)
	view.play_requested.connect(_show_level_select)
	view.levels_requested.connect(_show_level_select)
	view.vault_requested.connect(_show_vault.bind("home"))
	view.idle_timeout.connect(_show_demo.bind("home"))
	view.exit_requested.connect(_on_exit_requested)


func _on_exit_requested() -> void:
	get_tree().quit()


func _show_level_select() -> void:
	_open_serial += 1
	_clear_current()
	active_level_id = ""
	var view = LevelSelectView.new()
	current_view = view
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.bind(catalog, progression, false, save_store, audio_service)
	view.level_selected.connect(_open_level)
	view.vault_requested.connect(_show_vault.bind("levels"))
	view.back_requested.connect(_show_home)
	view.home_requested.connect(_show_home)
	view.idle_timeout.connect(_show_demo.bind("levels"))
	_prefetch_level_screen_scene()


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
	view.bind(catalog, progression, true, save_store, audio_service)
	view.level_selected.connect(_open_level)
	view.levels_requested.connect(_show_level_select)
	view.back_requested.connect(_on_vault_back.bind(back_to))
	view.home_requested.connect(_show_home)
	view.idle_timeout.connect(_show_demo.bind(back_to))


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
	scene.run_finished.connect(_on_run_finished.bind(level_id))
	scene.next_level_requested.connect(_open_level)
	scene.level_select_requested.connect(_show_level_select)
	scene.home_requested.connect(_show_home)
	scene.vault_screen_requested.connect(_show_vault.bind("levels"))
	scene.level_vaulted.connect(_on_level_vaulted)
	scene.idle_timeout.connect(_show_demo.bind("levels"))


func _show_demo(origin: String = "levels") -> void:
	## Solver-driven attract/auto-play mode triggered by level-select idleness:
	## plays level-0001 using the exact witness with no save/progress/score
	## writes; player can exit at any time via Android Back/restart/settings.
	if catalog == null:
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
