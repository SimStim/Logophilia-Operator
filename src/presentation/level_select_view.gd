extends Control
## Icon/number-only level select and Vault screen.
## No prose: cards show level number, tier pips, solved check, lock state and
## best-score number; Vault screen lists vaulted levels; bank-vault-door icon
## carries skip/archive meaning. App-layer progression only.

const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const OverlayView = preload("res://src/presentation/overlay_view.gd")
const AppHeader = preload("res://src/presentation/app_header.gd")
const BoardLayout = preload("res://src/presentation/board_layout.gd")
const AudioSettings = preload("res://src/app/audio_settings.gd")
const FontScale = preload("res://src/app/font_scale.gd")
const I18n = preload("res://src/app/i18n.gd")
const FlagArt = preload("res://src/presentation/flag_art.gd")
const AssetArt = preload("res://src/presentation/asset_art.gd")
const IconArt = preload("res://src/themes/icons.gd")
const UI = preload("res://src/presentation/ui_state.gd")
const ExternalLinks = preload("res://src/app/external_links.gd")

const AUTO_PLAY_IDLE_SECONDS: float = 15.0
const LOADING_SPINNER_SPEED: float = TAU * 1.4
const TIERS: Array[String] = ["common", "uncommon", "rare", "epic", "legendary"]
const GRID_COLS: int = 3

signal level_selected(level_id: String)
signal vault_requested
signal levels_requested
signal back_requested
signal home_requested
signal leaderboards_requested
signal achievements_requested
signal idle_timeout

var catalog: RefCounted = null
var progression: RefCounted = null
var save_store: RefCounted = null
var audio_service: Node = null
var achievement_service: RefCounted = null
var vault_mode: bool = false
var settings_open: bool = false
var _about_returns_to_settings: bool = false
var settings_overlay: Control = null
var idle_timeout_seconds: float = AUTO_PLAY_IDLE_SECONDS
var selected_tier: String = "common"
var scroll_offset: float = 0.0
var _idle_elapsed: float = 0.0
var _entries: Array = []
var _pointer_down: bool = false
var _pointer_dragged: bool = false
var _pointer_start: Vector2 = Vector2.ZERO
var _pointer_start_scroll: float = 0.0
var _license_drag_last_y: float = 0.0
var _settings_slider_drag_key: String = ""
var _android_back_guard_until_ms: int = 0
var _app_paused: bool = false
var loading_level_id: String = ""
var _loading_spinner_phase: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(_on_resized)
	set_process(true)
	settings_overlay = OverlayView.new()
	settings_overlay.modal_hud_enabled = false
	add_child(settings_overlay)
	settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_overlay.visible = false
	settings_overlay.set_mode(UI.SETTINGS)
	settings_overlay.about_license_read_to_end.connect(_on_about_license_read_to_end)


func bind(p_catalog: RefCounted, p_progression: RefCounted, p_vault_mode: bool = false, p_save_store: RefCounted = null, p_audio_service: Node = null, p_preferred_tier: String = "", p_achievement_service: RefCounted = null) -> void:
	catalog = p_catalog
	progression = p_progression
	save_store = p_save_store
	audio_service = p_audio_service
	achievement_service = p_achievement_service
	if save_store != null:
		var settings: Dictionary = save_store.get_settings()
		I18n.apply_language(str(settings.get(I18n.LANGUAGE_SETTING_KEY, I18n.DEFAULT_LANGUAGE)))
		Fonts.apply_from_settings(settings)
		Palette.apply_settings(settings)
	vault_mode = p_vault_mode
	settings_open = false
	_about_returns_to_settings = false
	if settings_overlay != null:
		settings_overlay.visible = false
	_idle_elapsed = 0.0
	loading_level_id = ""
	_loading_spinner_phase = 0.0
	selected_tier = p_preferred_tier if TIERS.has(p_preferred_tier) else ""
	scroll_offset = 0.0
	_sync_settings_overlay()
	refresh_entries()


func _reset_idle() -> void:
	_idle_elapsed = 0.0


func begin_level_loading(level_id: String) -> void:
	## Show an animated spinner over the selected card while AppRoot builds
	## the LevelScreen. Input is blocked until this view is replaced.
	loading_level_id = level_id
	_loading_spinner_phase = 0.0
	_reset_idle()
	queue_redraw()


func clear_level_loading() -> void:
	loading_level_id = ""
	_loading_spinner_phase = 0.0
	queue_redraw()


func supports_level_loading_spinner() -> bool:
	return true


func _process(delta: float) -> void:
	if loading_level_id != "":
		_loading_spinner_phase = fposmod(_loading_spinner_phase + maxf(delta, 0.0) * LOADING_SPINNER_SPEED, TAU)
		queue_redraw()
		return
	if _app_paused:
		_idle_elapsed = 0.0
		return
	if save_store != null and not bool(save_store.get_settings().get("autoPlay", true)):
		_idle_elapsed = 0.0
		return
	if idle_timeout_seconds <= 0.0:
		return
	_idle_elapsed += maxf(delta, 0.0)
	if _idle_elapsed >= idle_timeout_seconds:
		_idle_elapsed = 0.0
		idle_timeout.emit()


func _sync_settings_overlay() -> void:
	if settings_overlay == null:
		return
	var s: Dictionary = save_store.get_settings() if save_store != null else {}
	settings_overlay.set_settings(
		int(s.get("soundVolume", AudioSettings.DEFAULT_SOUND_VOLUME)),
		int(s.get("musicVolume", AudioSettings.DEFAULT_MUSIC_VOLUME)),
		bool(s.get("autoPlay", true)),
		str(s.get("theme", "system")),
		clampi(FontScale.index_for_value(s.get("fontScale", FontScale.DEFAULT_VALUE)), 0, FontScale.VALUES.size() - 1),
		bool(s.get("weatherEffects", true))
	)
	settings_overlay.set_mode(UI.SETTINGS)
	settings_overlay.queue_redraw()


func _open_settings() -> void:
	settings_open = true
	_settings_slider_drag_key = ""
	_about_returns_to_settings = false
	_reset_idle()
	if settings_overlay != null:
		_sync_settings_overlay()
		settings_overlay.visible = true
		settings_overlay.queue_redraw()
	queue_redraw()


func _close_settings() -> void:
	settings_open = false
	_settings_slider_drag_key = ""
	_about_returns_to_settings = false
	_reset_idle()
	if settings_overlay != null:
		settings_overlay.visible = false
		settings_overlay.set_mode(UI.SETTINGS)
	queue_redraw()


func _open_about_direct() -> void:
	settings_open = true
	_about_returns_to_settings = false
	_reset_idle()
	if settings_overlay != null:
		settings_overlay.set_mode(UI.ABOUT)
		settings_overlay.visible = true
		settings_overlay.queue_redraw()
	queue_redraw()


func _show_about_overlay() -> void:
	if settings_overlay == null:
		return
	_about_returns_to_settings = true
	settings_overlay.set_mode(UI.ABOUT)
	settings_overlay.queue_redraw()


func _show_settings_overlay() -> void:
	if settings_overlay == null:
		return
	_about_returns_to_settings = false
	_sync_settings_overlay()
	settings_overlay.visible = true
	settings_overlay.queue_redraw()


func _close_about_overlay() -> void:
	if _about_returns_to_settings:
		_show_settings_overlay()
	else:
		_close_settings()


func _settings_modal_active() -> bool:
	return settings_open and settings_overlay != null and settings_overlay.mode == UI.SETTINGS


func _toggle_setting(key: String) -> void:
	if not _settings_modal_active() or save_store == null:
		return
	var current: Dictionary = save_store.get_settings()
	save_store.set_setting(key, not bool(current.get(key, true)))
	_reset_idle()
	_sync_settings_overlay()
	queue_redraw()


func _apply_settings_slider(key: String, value: int) -> void:
	if key == "font":
		_set_font_scale_index(value)
		return
	_set_volume_setting(key, value)


func _set_font_scale_index(index: int) -> void:
	if not _settings_modal_active() or save_store == null:
		return
	var safe_index: int = clampi(index, 0, FontScale.VALUES.size() - 1)
	var scale_value: float = FontScale.value_for_index(safe_index)
	if not save_store.set_setting("fontScale", scale_value):
		return
	Fonts.FONT_SCALE = scale_value
	_reset_idle()
	_sync_settings_overlay()
	if is_inside_tree():
		Palette.redraw_tree(get_tree().root)
	queue_redraw()


func _set_volume_setting(key: String, percent: int) -> void:
	if not _settings_modal_active() or save_store == null:
		return
	var volume_key: String = "soundVolume" if key == "sound" else "musicVolume"
	if not save_store.set_setting(volume_key, percent):
		return
	if audio_service != null:
		if volume_key == "soundVolume":
			audio_service.set_sound_volume(percent)
		else:
			audio_service.set_music_volume(percent)
	if volume_key == "soundVolume" and percent == 0 and achievement_service != null:
		achievement_service.on_sfx_muted()
	_reset_idle()
	_sync_settings_overlay()
	queue_redraw()


func _set_theme_setting(theme_id: String) -> void:
	if not _settings_modal_active() or save_store == null:
		return
	if not Palette.THEME_MODES.has(theme_id):
		return
	if not save_store.set_setting("theme", theme_id):
		return
	if achievement_service != null:
		achievement_service.on_theme_selected(theme_id)
	_reset_idle()
	_sync_settings_overlay()
	Palette.apply_settings(save_store.get_settings())
	if is_inside_tree():
		Palette.redraw_tree(get_tree().root)
	queue_redraw()


func _open_language_modal() -> void:
	settings_open = true
	_about_returns_to_settings = false
	_reset_idle()
	if settings_overlay != null:
		settings_overlay.set_mode(UI.LANGUAGE)
		settings_overlay.visible = true
		settings_overlay.queue_redraw()
	queue_redraw()


func _set_language(language_id: String) -> void:
	if not I18n.is_supported_language(language_id):
		return
	var previous_language: String = I18n.current_language()
	if save_store != null:
		if not save_store.set_setting(I18n.LANGUAGE_SETTING_KEY, language_id):
			return
	I18n.apply_language(language_id)
	if achievement_service != null and previous_language != language_id:
		achievement_service.on_language_changed(previous_language, language_id)
	_reset_idle()
	_close_settings()
	if is_inside_tree():
		Palette.redraw_tree(get_tree().root)
	queue_redraw()


func refresh_entries() -> void:
	_entries = []
	if progression != null:
		if vault_mode:
			_entries = progression.vault_entries()
		else:
			_entries = progression.main_path_entries()
	if not TIERS.has(selected_tier) or _entries_for_tier(selected_tier).is_empty():
		selected_tier = _tier_for_next_playable()
	scroll_offset = 0.0
	_focus_next_playable_in_tier(false)
	_clamp_scroll()
	queue_redraw()


func tier_entries() -> Array:
	return _entries_for_tier(selected_tier)


func max_scroll() -> float:
	var entries: Array = _entries_for_tier(selected_tier)
	if entries.is_empty():
		return 0.0
	var m: Dictionary = _metrics()
	var rows: int = int(ceil(float(entries.size()) / float(GRID_COLS)))
	var gap: float = float(m["gap"])
	var content_h: float = float(rows) * float(m["card_h"]) + float(max(0, rows - 1)) * gap
	return maxf(0.0, content_h - float(m["grid_h"]))


func set_scroll_offset(value: float) -> void:
	var next_value: float = clampf(value, 0.0, max_scroll())
	if is_equal_approx(next_value, scroll_offset):
		return
	scroll_offset = next_value
	queue_redraw()


func scroll_by(delta_px: float) -> void:
	set_scroll_offset(scroll_offset + delta_px)


func _clamp_scroll() -> void:
	scroll_offset = clampf(scroll_offset, 0.0, max_scroll())


func _tier_for_next_playable() -> String:
	## Pick the tier containing the next playable level when opening the
	## explorer; vault mode has no unlock progression so use its first entry.
	if progression != null and not vault_mode:
		for entry in _entries:
			var lid: String = str(entry.get("id", ""))
			if progression.is_unlocked(lid) and not progression.is_vaulted(lid) and not progression.is_solved(lid):
				return str(entry.get("tier", ""))
		for entry in _entries:
			var lid2: String = str(entry.get("id", ""))
			if progression.is_unlocked(lid2) and not progression.is_vaulted(lid2):
				return str(entry.get("tier", ""))
	return _first_non_empty_tier()


func _next_playable_entry_in_tier(tier_name: String) -> Dictionary:
	var entries: Array = _entries_for_tier(tier_name)
	if entries.is_empty():
		return {}
	if vault_mode or progression == null:
		return entries[0]
	var fallback: Dictionary = {}
	for entry in entries:
		var lid: String = str(entry.get("id", ""))
		if progression.is_unlocked(lid) and not progression.is_vaulted(lid):
			if not progression.is_solved(lid):
				return entry
			if fallback.is_empty():
				fallback = entry
	return fallback


func _focus_next_playable_in_tier(reset_to_top: bool = true) -> void:
	if reset_to_top:
		scroll_offset = 0.0
	var target: Dictionary = _next_playable_entry_in_tier(selected_tier)
	if target.is_empty():
		if reset_to_top:
			scroll_offset = 0.0
		_clamp_scroll()
		return
	var target_id: String = str(target.get("id", ""))
	var tier_list: Array = _entries_for_tier(selected_tier)
	var target_index: int = -1
	for i in range(tier_list.size()):
		if str(tier_list[i].get("id", "")) == target_id:
			target_index = i
			break
	if target_index >= 0:
		_scroll_entry_into_view(target_index)
	_clamp_scroll()


func _scroll_entry_into_view(index: int) -> void:
	var m: Dictionary = _metrics()
	var card_h: float = float(m["card_h"])
	var gap: float = float(m["gap"])
	var grid_h: float = float(m["grid_h"])
	var row: int = index / GRID_COLS
	var top: float = float(row) * (card_h + gap)
	var bottom: float = top + card_h
	var view_top: float = scroll_offset
	var view_bottom: float = scroll_offset + grid_h
	if top < view_top or bottom > view_bottom:
		scroll_offset = top - (grid_h - card_h) * 0.5
	_clamp_scroll()


func card_count() -> int:
	return _entries.size()


func display_entry(index: int) -> Dictionary:
	if index < 0 or index >= _entries.size():
		return {}
	return _entries[index]


func _first_non_empty_tier() -> String:
	for tier_name in TIERS:
		if _entries_for_tier(tier_name).size() > 0:
			return tier_name
	return "common"


func _entries_for_tier(tier_name: String) -> Array:
	var out: Array = []
	for entry in _entries:
		if str(entry.get("tier", "")) == tier_name:
			out.append(entry)
	return out


func tier_entry_count() -> int:
	return _entries_for_tier(selected_tier).size()


func select_tier(tier_name: String) -> void:
	if not TIERS.has(tier_name):
		return
	selected_tier = tier_name
	_focus_next_playable_in_tier(true)
	queue_redraw()


func _metrics() -> Dictionary:
	var hm: Dictionary = BoardLayout.header_metrics(size)
	var w: float = float(hm["w"])
	var h: float = float(hm["h"])
	var margin: float = float(hm["margin"])
	var gap: float = float(hm["gap"])
	var top_bar: float = float(hm["top_bar"])
	var hud_radius: float = float(hm["hud_radius"])
	var menu_center_y: float = float(hm["menu_center_y"])
	var tab_h: float = clampf(h * 0.052, 42.0, 58.0)
	var tab_y: float = top_bar + margin * 0.35
	var grid_y: float = tab_y + tab_h + margin * 0.55
	var grid_bottom: float = h - margin * 0.7
	var grid_h: float = max(1.0, grid_bottom - grid_y)
	var card_h: float = clampf((grid_h - gap * 6.0) / 7.0, 96.0, 175.0)
	var card_w: float = (w - margin * 2.0 - gap * 2.0) / float(GRID_COLS)
	return {
		"w": w, "h": h, "margin": margin, "gap": gap,
		"top_bar": top_bar, "hud_radius": hud_radius,
		"title_h": float(hm["title_h"]), "menu_h": float(hm["menu_h"]),
		"menu_center_y": menu_center_y,
		"card_w": card_w, "card_h": card_h,
		"grid_x": margin, "grid_y": grid_y, "grid_h": grid_h,
		"grid_bottom": grid_bottom,
		"tab_x": margin, "tab_y": tab_y, "tab_w": (w - margin * 2.0 - gap * float(TIERS.size() - 1)) / float(TIERS.size()), "tab_h": tab_h,
	}


func _header_center_y() -> float:
	var m: Dictionary = _metrics()
	return float(m["menu_center_y"])


func _header_leaderboard_center() -> Vector2:
	## Leaderboard button at top-right on the app-name/title row.
	var hm: Dictionary = BoardLayout.header_metrics(size)
	return hm["leaderboard_center"]


func _header_achievements_center() -> Vector2:
	## Achievements button just left of the leaderboard button on the title row.
	var hm: Dictionary = BoardLayout.header_metrics(size)
	return hm["achievements_center"]


func _header_vault_center() -> Vector2:
	## Persistent top-left Vault button (same position in every view).
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	return Vector2(float(m["margin"]) + r, _header_center_y())


func _header_vault_radius() -> float:
	var m: Dictionary = _metrics()
	return float(m["hud_radius"])


func _header_levels_center() -> Vector2:
	## Level explorer button centred between Vault (left) and the centre slot.
	var m: Dictionary = _metrics()
	var center_slot := Vector2(float(m["w"]) * 0.5, _header_center_y())
	return (_header_vault_center() + center_slot) * 0.5


func _header_flag_center() -> Vector2:
	## Language flag centred in the top menu bar between Levels and About.
	var m: Dictionary = _metrics()
	return Vector2(float(m["w"]) * 0.5, _header_center_y())


func _header_settings_center() -> Vector2:
	## Persistent top-right Settings button (same position in every view).
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	return Vector2(float(m["w"]) - float(m["margin"]) - r, _header_center_y())


func _header_about_center() -> Vector2:
	## About button centred between the centre slot and Settings (right).
	var m: Dictionary = _metrics()
	var center_slot := Vector2(float(m["w"]) * 0.5, _header_center_y())
	return (center_slot + _header_settings_center()) * 0.5


func tier_tab_rect(tier_index: int) -> Rect2:
	var m: Dictionary = _metrics()
	var gap: float = float(m["gap"])
	var x: float = float(m["tab_x"]) + float(tier_index) * (float(m["tab_w"]) + gap)
	return Rect2(x, float(m["tab_y"]), float(m["tab_w"]), float(m["tab_h"]))


func card_rect_for_index(index: int) -> Rect2:
	var m: Dictionary = _metrics()
	var gap: float = float(m["gap"])
	var col: int = index % GRID_COLS
	var row: int = index / GRID_COLS
	var x: float = float(m["grid_x"]) + float(col) * (float(m["card_w"]) + gap)
	var y: float = float(m["grid_y"]) + float(row) * (float(m["card_h"]) + gap) - scroll_offset
	return Rect2(x, y, float(m["card_w"]), float(m["card_h"]))


func _card_index_at(pos: Vector2) -> int:
	var m: Dictionary = _metrics()
	var view_top: float = float(m["grid_y"])
	var view_bottom: float = view_top + float(m["grid_h"])
	if pos.y < view_top or pos.y > view_bottom:
		return -1
	var entries: Array = _entries_for_tier(selected_tier)
	for i in range(entries.size()):
		if card_rect_for_index(i).has_point(pos):
			return i
	return -1


func _tier_at(pos: Vector2) -> String:
	for i in range(TIERS.size()):
		if tier_tab_rect(i).has_point(pos):
			return TIERS[i]
	return ""


func _header_button_at(pos: Vector2) -> String:
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	var title_hit_radius: float = r * 1.15
	if _hud_square_rect(_header_achievements_center(), title_hit_radius).has_point(pos):
		return "achievements"
	if _hud_square_rect(_header_leaderboard_center(), title_hit_radius).has_point(pos):
		return "leaderboards"
	if _hud_square_rect(_header_settings_center(), r * 1.15).has_point(pos):
		return "settings"
	if _hud_square_rect(_header_about_center(), r * 1.15).has_point(pos):
		return "about"
	if _hud_square_rect(_header_flag_center(), r * 1.15).has_point(pos):
		return "language"
	var vr: float = _header_vault_radius()
	if _hud_square_rect(_header_vault_center(), vr * 1.15).has_point(pos):
		return "vault"
	if _hud_square_rect(_header_levels_center(), r * 1.15).has_point(pos):
		return "levels"
	if _app_name_is_home_button() and AppHeader.title_hit_rect(size).has_point(pos):
		return "home"
	return ""


func _app_name_is_home_button() -> bool:
	return true


func _extra_button_at(_pos: Vector2) -> String:
	return ""


func button_at(pos: Vector2) -> String:
	if loading_level_id != "":
		return ""
	if settings_open and settings_overlay != null:
		return settings_overlay.button_at(pos)
	var header_hit: String = _header_button_at(pos)
	if header_hit != "":
		return header_hit
	var extra_hit: String = _extra_button_at(pos)
	if extra_hit != "":
		return extra_hit
	var tier_hit: String = _tier_at(pos)
	if tier_hit != "":
		return "tier:" + tier_hit
	var idx: int = _card_index_at(pos)
	if idx >= 0:
		var entries: Array = _entries_for_tier(selected_tier)
		if idx < entries.size():
			return "level:" + str(entries[idx]["id"])
	return ""


func _hud_square_rect(center: Vector2, half: float) -> Rect2:
	return Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)


func _begin_scroll_press(pos: Vector2) -> void:
	_reset_idle()
	_pointer_down = true
	_pointer_dragged = false
	_pointer_start = pos
	_pointer_start_scroll = scroll_offset


func _update_scroll_drag(pos: Vector2) -> void:
	if not _pointer_down:
		return
	if not _pointer_dragged and _pointer_start.distance_to(pos) > 10.0:
		_pointer_dragged = true
	if _pointer_dragged:
		set_scroll_offset(_pointer_start_scroll + (_pointer_start.y - pos.y))


func _end_scroll_press(pos: Vector2) -> void:
	if not _pointer_down:
		return
	var was_drag: bool = _pointer_dragged
	if was_drag:
		set_scroll_offset(_pointer_start_scroll + (_pointer_start.y - pos.y))
	_pointer_down = false
	_pointer_dragged = false
	if was_drag:
		return
	_handle_pointer(pos)


func _wheel_scroll_step() -> float:
	return clampf(size.y * 0.18, 110.0, 220.0)


func _handle_settings_back() -> bool:
	if not settings_open:
		return false
	if settings_overlay != null and settings_overlay.mode == UI.ABOUT:
		if settings_overlay.about_license_open:
			settings_overlay.close_about_license()
		else:
			_close_about_overlay()
	else:
		_close_settings()
	return true


func _on_back_action() -> void:
	if loading_level_id != "":
		return
	if _handle_settings_back():
		return
	back_requested.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if bool(get_meta("operator_modal_open", false)):
			return
		# Godot/Android can deliver the back request more than once per press.
		if OS.get_name() == "Android":
			var now_ms: int = Time.get_ticks_msec()
			if now_ms < _android_back_guard_until_ms:
				return
			_android_back_guard_until_ms = now_ms + 180
		_on_back_action()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		_app_paused = true
		_reset_idle()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_app_paused = false
		_reset_idle()
		if save_store != null and Palette.apply_settings(save_store.get_settings()) and is_inside_tree():
			Palette.redraw_tree(get_tree().root)


func _open_about_license_link_at(pos: Vector2) -> bool:
	if settings_overlay == null:
		return false
	var url: String = settings_overlay.license_link_at(pos)
	if url == "":
		return false
	var observer: Callable = Callable(achievement_service, "on_external_link") if achievement_service != null else Callable()
	if ExternalLinks.is_http_url(url):
		ExternalLinks.open(url, "license", observer)
	return true


func _on_about_license_read_to_end(kind: String) -> void:
	if achievement_service != null:
		achievement_service.on_license_read_to_end(kind)


func _handle_about_license_input(event: InputEvent) -> bool:
	if not settings_open or settings_overlay == null \
			or settings_overlay.mode != UI.ABOUT or not settings_overlay.about_license_open:
		return false
	var scroll_step: float = float(Fonts.body_size()) * 2.0
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			settings_overlay.scroll_about_license(-scroll_step)
			return true
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			settings_overlay.scroll_about_license(scroll_step)
			return true
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pointer_down = true
				_pointer_dragged = false
				_pointer_start = mb.position
				_license_drag_last_y = mb.position.y
			elif _pointer_down:
				_pointer_down = false
				var was_drag: bool = _pointer_dragged
				_pointer_dragged = false
				if not was_drag:
					_handle_pointer(mb.position)
			return true
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _pointer_down and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_license_drag_update(mm.position)
		return _pointer_down
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_pointer_down = true
			_pointer_dragged = false
			_pointer_start = st.position
			_license_drag_last_y = st.position.y
		elif _pointer_down:
			_pointer_down = false
			var was_drag2: bool = _pointer_dragged
			_pointer_dragged = false
			if not was_drag2:
				_handle_pointer(st.position)
		return true
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if _pointer_down:
			_license_drag_update(sd.position)
		return true
	return false


func _license_drag_update(pos: Vector2) -> void:
	if _pointer_start.distance_to(pos) > 10.0:
		_pointer_dragged = true
	if _pointer_dragged:
		var dy: float = _license_drag_last_y - pos.y
		settings_overlay.scroll_about_license(dy)
		_license_drag_last_y = pos.y


func _handle_settings_slider_input(event: InputEvent) -> bool:
	if not _settings_modal_active():
		return false
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			var key: String = settings_overlay.settings_slider_key_at(mb.position)
			if key != "":
				_settings_slider_drag_key = key
				_apply_settings_slider(key, settings_overlay.settings_slider_value_at(key, mb.position.x))
				return true
		elif _settings_slider_drag_key != "":
			_settings_slider_drag_key = ""
			return true
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _settings_slider_drag_key != "" and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_apply_settings_slider(_settings_slider_drag_key,
				settings_overlay.settings_slider_value_at(_settings_slider_drag_key, mm.position.x))
			return true
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			var key2: String = settings_overlay.settings_slider_key_at(st.position)
			if key2 != "":
				_settings_slider_drag_key = key2
				_apply_settings_slider(key2, settings_overlay.settings_slider_value_at(key2, st.position.x))
				return true
		elif _settings_slider_drag_key != "":
			_settings_slider_drag_key = ""
			return true
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if _settings_slider_drag_key != "":
			_apply_settings_slider(_settings_slider_drag_key,
				settings_overlay.settings_slider_value_at(_settings_slider_drag_key, sd.position.x))
			return true
	return false


func _input(event: InputEvent) -> void:
	# Hovering the mouse over the emulator/desktop window emits motion events
	# without player input; only actual taps/drags/keys should reset the idle
	# auto-play timer.
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		if (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_reset_idle()
	else:
		_reset_idle()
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
		if settings_open:
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_handle_pointer(mb.position)
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			scroll_by(-_wheel_scroll_step())
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			scroll_by(_wheel_scroll_step())
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_scroll_press(mb.position)
			else:
				_end_scroll_press(mb.position)
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if not settings_open and _pointer_down and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_update_scroll_drag(mm.position)
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if settings_open:
			if st.pressed:
				_handle_pointer(st.position)
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
			return
		if st.pressed:
			_begin_scroll_press(st.position)
		else:
			_end_scroll_press(st.position)
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if not settings_open:
			_update_scroll_drag(sd.position)
	elif event is InputEventKey:
		# Android back arrives as NOTIFICATION_WM_GO_BACK_REQUEST; avoid
		# handling it a second time as a desktop Escape key.
		if OS.get_name() == "Android":
			return
		var key: InputEventKey = event
		if key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.is_action_pressed("ui_cancel")):
			_on_back_action()
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()


func _handle_modal_pointer(_pos: Vector2) -> bool:
	return false


func _handle_extra_button(_button: String, _pos: Vector2) -> bool:
	return false


func _activate_levels_button() -> void:
	if vault_mode:
		levels_requested.emit()
	else:
		_focus_next_playable_in_tier(true)
		queue_redraw()


func _handle_pointer(pos: Vector2) -> void:
	_reset_idle()
	if loading_level_id != "":
		return
	if _handle_modal_pointer(pos):
		return
	if settings_open and settings_overlay != null:
		if settings_overlay.mode == UI.SETTINGS:
			var slider_key: String = settings_overlay.settings_slider_key_at(pos)
			if slider_key != "":
				_apply_settings_slider(slider_key, settings_overlay.settings_slider_value_at(slider_key, pos.x))
				return
		if settings_overlay.mode == UI.ABOUT and settings_overlay.about_license_open:
			if _open_about_license_link_at(pos):
				return
		var sbtn: String = settings_overlay.button_at(pos)
		if sbtn.begins_with("settings_theme_"):
			_set_theme_setting(sbtn.trim_prefix("settings_theme_"))
		elif sbtn == "language_close":
			_close_settings()
		elif sbtn.begins_with("language_"):
			_set_language(sbtn.trim_prefix("language_"))
		else:
			match sbtn:
				"settings_auto_play":
					_toggle_setting("autoPlay")
				"settings_weather_effects":
					_toggle_setting("weatherEffects")
				"settings_about":
					_show_about_overlay()
				"about_close":
					_close_about_overlay()
				"about_godot_license":
					settings_overlay.open_about_license(OverlayView.LICENSE_KIND_GODOT)
				"about_other_licenses":
					settings_overlay.open_about_license(OverlayView.LICENSE_KIND_OTHER)
				"about_license":
					settings_overlay.open_about_license(OverlayView.LICENSE_KIND_OTHER)
				"about_license_close":
					settings_overlay.close_about_license()
				"settings_close":
					_close_settings()
		return
	var button: String = button_at(pos)
	if button == "settings":
		_open_settings()
		return
	if button == "about":
		_open_about_direct()
		return
	if button == "language":
		_open_language_modal()
		return
	if button.begins_with("tier:"):
		select_tier(button.substr(5))
		return
	if button == "levels":
		_activate_levels_button()
		return
	if button == "home":
		home_requested.emit()
		return
	if button == "leaderboards":
		leaderboards_requested.emit()
		return
	if button == "achievements":
		achievements_requested.emit()
		return
	if button == "vault":
		if vault_mode:
			refresh_entries()
		else:
			vault_requested.emit()
		return
	if _handle_extra_button(button, pos):
		return
	var idx: int = _card_index_at(pos)
	if idx < 0:
		return
	var entries: Array = _entries_for_tier(selected_tier)
	if idx >= entries.size():
		return
	var entry: Dictionary = entries[idx]
	var lid: String = str(entry["id"])
	var vaulted: bool = progression != null and progression.is_vaulted(lid)
	if vault_mode or (progression != null and progression.is_unlocked(lid) and not vaulted):
		level_selected.emit(lid)


func _on_resized() -> void:
	_clamp_scroll()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var m: Dictionary = _metrics()
	var entries: Array = _entries_for_tier(selected_tier)
	var grid_top: float = float(m["grid_y"])
	var grid_bottom: float = grid_top + float(m["grid_h"])
	for i in range(entries.size()):
		var rect: Rect2 = card_rect_for_index(i)
		if rect.end.y < grid_top or rect.position.y > grid_bottom:
			continue
		_draw_card(i)
	var header_rect := Rect2(0.0, 0.0, size.x, float(m["grid_y"]))
	draw_rect(header_rect, Palette.BACKGROUND, true)
	AppHeader.draw_title(self, size)
	_draw_achievements_button(_header_achievements_center(), float(m["hud_radius"]))
	_draw_leaderboard_button(_header_leaderboard_center(), float(m["hud_radius"]))
	var count: int = progression.vault_count() if progression != null else 0
	_draw_vault_button(_header_vault_center(), _header_vault_radius(), count)
	_draw_levels_button(_header_levels_center(), float(m["hud_radius"]))
	_draw_flag_button(_header_flag_center(), float(m["hud_radius"]))
	_draw_about_button(_header_about_center(), float(m["hud_radius"]))
	_draw_settings_button(_header_settings_center(), float(m["hud_radius"]))
	_draw_tier_tabs(m)
	if entries.is_empty():
		_draw_empty_state()
	_draw_scrollbar(m)


func _draw_tier_tabs(_m: Dictionary) -> void:
	for i in range(TIERS.size()):
		var tier_name: String = TIERS[i]
		var rect: Rect2 = tier_tab_rect(i)
		var selected: bool = tier_name == selected_tier
		var has_entries: bool = _entries_for_tier(tier_name).size() > 0
		var alpha: float = 1.0 if selected else (0.80 if has_entries else 0.34)
		var tier_color: Color = Palette.tier_color(tier_name)
		var fill: Color = Palette.PANEL_LIGHT if selected else Palette.PANEL
		var border: Color = Palette.WHITE if selected else (Palette.BORDER if Palette.is_retro() else Palette.alpha(Palette.BORDER, alpha))
		_draw_box(rect, fill if Palette.is_retro() else Color(fill, 0.96), border, int(clampf(rect.size.y * 0.30, 10.0, 18.0)), 2 if selected else 1)
		var star_count: int = i + 1
		var star_r: float = clampf(rect.size.y * 0.115, 4.5, 7.0)
		var star_spacing: float = star_r * 2.5
		var star_start_x: float = rect.get_center().x - float(star_count - 1) * star_spacing * 0.5
		var star_y: float = rect.get_center().y
		var star_color: Color = tier_color if Palette.is_retro() else Color(tier_color, alpha)
		for s in range(star_count):
			_draw_star_icon(Vector2(star_start_x + float(s) * star_spacing, star_y), star_r, star_color)


func _draw_scrollbar(m: Dictionary) -> void:
	var max_s: float = max_scroll()
	if max_s <= 0.5:
		return
	var grid_y: float = float(m["grid_y"])
	var grid_h: float = float(m["grid_h"])
	var content_h: float = grid_h + max_s
	var track_w: float = 4.0
	var track_x: float = float(m["w"]) - float(m["margin"]) * 0.5 - track_w * 0.5
	var thumb_h: float = clampf(grid_h * grid_h / maxf(1.0, content_h), 28.0, grid_h)
	var thumb_y: float = grid_y + (grid_h - thumb_h) * clampf(scroll_offset / max_s, 0.0, 1.0)
	draw_rect(Rect2(track_x, grid_y, track_w, grid_h), Palette.alpha(Palette.BORDER, 0.35), true)
	draw_rect(Rect2(track_x, thumb_y, track_w, thumb_h), Palette.alpha(Palette.WHITE, 0.65), true)


func _draw_achievements_button(center: Vector2, radius: float) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.45), 2)
	IconArt.draw_button_icon(self, center, radius, "achievements", Palette.WHITE)


func _draw_leaderboard_button(center: Vector2, radius: float) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.45), 2)
	IconArt.draw_button_icon(self, center, radius, "leaderboard", Palette.WHITE)


func _draw_levels_button(center: Vector2, radius: float) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.45), 2)
	IconArt.draw_button_icon(self, center, radius, "levels", Palette.WHITE)


func _draw_flag_button(center: Vector2, radius: float) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.45), 2)
	var flag_w: float = radius * 0.95
	var flag_h: float = flag_w * (2.0 / 3.0)
	var flag_rect := Rect2(center - Vector2(flag_w, flag_h) * 0.5, Vector2(flag_w, flag_h))
	FlagArt.draw_flag(self, flag_rect, I18n.flag_name(), Palette.alpha(Palette.WHITE, 0.55))


func _draw_about_button(center: Vector2, radius: float) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.45), 2)
	IconArt.draw_button_icon(self, center, radius, "about", Palette.WHITE)


func _draw_settings_button(center: Vector2, radius: float) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.45), 2)
	IconArt.draw_button_icon(self, center, radius, "gear", Palette.WHITE)


func _draw_vault_button(center: Vector2, radius: float, count: int) -> void:
	var rect := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95), Palette.BORDER, int(radius * 0.4), 2)
	IconArt.draw_button_icon(self, center, radius, "vault", Palette.WHITE)
	if count > 0:
		var badge_c: Vector2 = center + Vector2(radius * 0.70, -radius * 0.70)
		var badge_r: float = max(9.0, radius * 0.42)
		draw_circle(badge_c, badge_r, Palette.WHITE)
		var font: Font = Fonts.heading()
		if font != null:
			var font_size: int = Fonts.scaled(int(max(12.0, badge_r * 1.25)))
			var text: String = str(count)
			var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			draw_string(font, badge_c + Vector2(-text_size.x * 0.5, text_size.y * 0.32), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.BACKGROUND)


func _draw_vault_emblem(c: Vector2, r: float, alpha: float) -> void:
	IconArt.draw(self, c, r * 1.85, "vault", Palette.alpha(Palette.WHITE, alpha))


func _draw_card(display_index: int) -> void:
	var entries: Array = _entries_for_tier(selected_tier)
	if display_index < 0 or display_index >= entries.size():
		return
	var entry: Dictionary = entries[display_index]
	var lid: String = str(entry["id"])
	var rec: Dictionary = progression.record_for(lid) if progression != null else {}
	var unlocked: bool = vault_mode or (progression != null and progression.is_unlocked(lid))
	var vaulted: bool = progression != null and progression.is_vaulted(lid)
	var selectable: bool = vault_mode or (unlocked and not vaulted)
	var solved: bool = bool(rec.get("solved", false))
	var best: int = progression.best_score(lid) if progression != null else 0
	var rect: Rect2 = card_rect_for_index(display_index)
	var alpha: float = 1.0 if (selectable or Palette.is_retro()) else 0.42
	var tier_color: Color = Palette.tier_color(str(entry.get("tier", "")))
	var fill: Color = Palette.PANEL_LIGHT if selectable else Palette.PANEL
	var border: Color = tier_color
	if not Palette.is_retro():
		fill = Palette.PANEL_LIGHT.lerp(tier_color, 0.10) if selectable else Palette.PANEL.lerp(tier_color, 0.04)
		border = Color(tier_color, 1.0 if solved else (0.82 if selectable else 0.34))
	_draw_box(rect, fill if Palette.is_retro() else Color(fill, 0.96), border, 16, 3 if solved else 2)
	var font: Font = Fonts.heading()
	var level_number: int = _category_level_number(entry)
	var content_color: Color = Palette.WHITE if Palette.is_retro() else Palette.alpha(Palette.WHITE, alpha if not solved else 1.0)
	var big_font: int = Fonts.scaled(int(clampf(min(rect.size.x, rect.size.y) * 0.36, 22.0, 58.0)))
	if font != null:
		var text: String = str(level_number)
		var ts: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, big_font)
		var number_baseline: float = Fonts.centered_baseline(font, big_font, rect.get_center().y)
		draw_string(font, Vector2(rect.get_center().x - ts.x * 0.5, number_baseline), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, big_font, content_color)
	var card_min: float = min(rect.size.x, rect.size.y)
	var info_r: float = clampf(card_min * 0.062, 6.5, 12.0)
	var info_font: int = Fonts.heading_size()
	var info_color: Color = Palette.WHITE if Palette.is_retro() else Palette.alpha(Palette.WHITE, alpha * 0.92)
	var top_y: float = rect.position.y + clampf(rect.size.y * 0.145, 18.0, 25.0)
	var item_pad: float = clampf(rect.size.x * 0.065, 12.0, 18.0)
	# Top-left: tourist count; top-right: bus count.
	var tourist_c := Vector2(rect.position.x + item_pad + info_r, top_y)
	_draw_tourist_icon(tourist_c, info_r, info_color)
	if font != null:
		var tourist_text: String = str(int(entry.get("touristCount", 0)))
		draw_string(font, Vector2(tourist_c.x + info_r * 1.65, top_y + info_font * 0.34), tourist_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, info_font, info_color)
	var bus_text: String = str(int(entry.get("vehicleCount", 0)))
	var bus_text_w: float = 0.0
	if font != null:
		bus_text_w = font.get_string_size(bus_text, HORIZONTAL_ALIGNMENT_LEFT, -1, info_font).x
	var bus_total_w: float = info_r * 2.0 + info_r * 0.65 + bus_text_w
	var bus_start_x: float = rect.end.x - item_pad - bus_total_w
	var bus_c := Vector2(bus_start_x + info_r, top_y)
	_draw_bus_icon(bus_c, info_r, info_color, Palette.alpha(fill, 0.96))
	if font != null:
		draw_string(font, Vector2(bus_c.x + info_r * 1.65, top_y + info_font * 0.34), bus_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, info_font, info_color)
	# Bottom-left: solved check + saved score (replaces the old star).
	var bottom_y: float = rect.end.y - clampf(rect.size.y * 0.145, 18.0, 25.0)
	var mark_r: float = clampf(card_min * 0.060, 6.0, 11.0)
	if solved:
		var check_c := Vector2(rect.position.x + item_pad + mark_r, bottom_y)
		_draw_check_icon(check_c, mark_r, content_color)
		if best > 0 and font != null:
			var score_font: int = Fonts.heading_size()
			draw_string(font, Vector2(check_c.x + mark_r * 1.65, bottom_y + score_font * 0.34), str(best),
				HORIZONTAL_ALIGNMENT_LEFT, -1, score_font, content_color)
	# Bottom-right: lock for locked levels, vault emblem for vaulted levels.
	if not unlocked and not vault_mode and not vaulted:
		_draw_lock_icon(Vector2(rect.end.x - item_pad - mark_r, bottom_y), mark_r, Palette.alpha(Palette.WHITE, alpha))
	elif vaulted and not solved:
		_draw_vault_emblem(Vector2(rect.end.x - item_pad - mark_r, bottom_y), clampf(card_min * 0.070, 7.0, 13.0), 0.85 if vault_mode else 0.75)
	if loading_level_id != "" and lid == loading_level_id:
		_draw_loading_spinner(rect)


func _draw_loading_spinner(card_rect: Rect2) -> void:
	_draw_box(card_rect, Color(0.0, 0.0, 0.0, 0.35), Color.TRANSPARENT, 16, 0)
	var center: Vector2 = card_rect.get_center()
	var radius: float = clampf(min(card_rect.size.x, card_rect.size.y) * 0.17, 14.0, 28.0)
	var line_w: float = maxf(3.5, radius * 0.24)
	draw_arc(center, radius, 0.0, TAU, 32, Palette.alpha(Palette.BORDER, 0.55), line_w, true)
	draw_arc(center, radius, _loading_spinner_phase, _loading_spinner_phase + TAU * 0.72, 28, Palette.ACCENT, line_w, true)


func _draw_empty_state() -> void:
	var m: Dictionary = _metrics()
	var c: Vector2 = Vector2(size.x * 0.5, float(m["grid_y"]) + float(m["grid_h"]) * 0.42)
	var r: float = clampf(min(size.x, size.y) * 0.16, 60.0, 130.0)
	if vault_mode:
		_draw_vault_emblem(c, r, 0.35)
		_draw_check_icon(c + Vector2(r * 1.15, r * 0.85), r * 0.28, Palette.alpha(Palette.WHITE, 0.35))
	else:
		var pips: int = _tier_rank(selected_tier)
		var pip_r: float = clampf(r * 0.14, 7.0, 16.0)
		var spacing: float = pip_r * 2.7
		var start_x: float = c.x - float(max(0, pips - 1)) * spacing * 0.5
		for p in range(pips):
			draw_circle(Vector2(start_x + float(p) * spacing, c.y), pip_r, Palette.alpha(Palette.WHITE, 0.26))


func _tier_rank(tier: String) -> int:
	match tier:
		"common":
			return 1
		"uncommon":
			return 2
		"rare":
			return 3
		"epic":
			return 4
		"legendary":
			return 5
	return 1


func _category_level_number(entry: Dictionary) -> int:
	var tier: String = str(entry.get("tier", ""))
	var lid: String = str(entry.get("id", ""))
	if catalog != null:
		var n: int = 0
		for i in range(catalog.count()):
			var candidate: Dictionary = catalog.level_entry_at(i)
			if str(candidate.get("tier", "")) != tier:
				continue
			n += 1
			if str(candidate.get("id", "")) == lid:
				return n
	var fallback: int = 0
	for item in _entries:
		if str(item.get("tier", "")) != tier:
			continue
		fallback += 1
		if str(item.get("id", "")) == lid:
			return fallback
	return int(entry.get("index", 0)) + 1


func _draw_tourist_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.90, "tourist", color)


func _draw_bus_icon(c: Vector2, r: float, color: Color, _cut_color: Color) -> void:
	IconArt.draw(self, c, r * 1.90, "bus", color)


func _draw_check_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.75, "check", color)


func _draw_lock_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.75, "lock", color)


func _draw_star_icon(c: Vector2, r: float, color: Color) -> void:
	AssetArt.draw_star(self, c, r, color)


func _draw_box(rect: Rect2, fill: Color, border: Color, radius: int, border_width: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.border_width_left = border_width
	style.border_width_top = border_width
	style.border_width_right = border_width
	style.border_width_bottom = border_width
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.anti_aliasing = true
	draw_style_box(style, rect)
