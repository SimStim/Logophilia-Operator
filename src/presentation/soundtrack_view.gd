extends "res://src/presentation/level_select_view.gd"
## Retro Winamp-on-C=64 inspired soundtrack player ("Soundtracker").
## Layout: compact player deck (mini live spectrum + readouts + transport),
## real 10-band EQ deck with presets/on-off switch, and a flexible scrollable
## playlist deck. Uses the existing AudioService and Music bus effects.

const MusicEqPresets = preload("res://src/app/music_eq_presets.gd")
const UiText = preload("res://src/app/ui_text.gd")

const SPECTRUM_BANDS: int = 18
## Deliberate retro display lag: keeps the visualization behind audible audio
## across device output pipelines (emulator measured ~181 ms; add margin so
## visuals never precede the sound).
const VISUALIZER_DELAY_SECONDS: float = 0.25
const SPECTRUM_HISTORY_CAPACITY: int = 128
const MARQUEE_SPEED: float = 42.0
const MARQUEE_WAIT_SECONDS: float = 2.0
const FADER_DB_LIMIT: float = 12.0
const RESTART_ICON: String = "restart"

var _tracks_cache: Array = []
var _tracks_dirty: bool = true
var _tracks_signal_connected: bool = false
var _playlist_clip: Control = null
var _title_clip: Control = null
var _title_label: Label = null
var _marquee_title: String = ""
var _marquee_offset: float = 0.0
var _marquee_max_offset: float = 0.0
var _marquee_wait: float = 0.0
var _marquee_phase: String = "scroll_left"
var _spectrum_levels: PackedFloat32Array = PackedFloat32Array()
var _spectrum_peaks: PackedFloat32Array = PackedFloat32Array()
var _spectrum_history: PackedFloat32Array = PackedFloat32Array()
var _spectrum_history_times: PackedFloat64Array = PackedFloat64Array()
var _spectrum_history_write: int = 0
var _spectrum_history_count: int = 0
var _spectrum_clock: float = 0.0
var _fader_display: Array[float] = []
var _scroll_from_list: bool = false


func _ready() -> void:
	_ensure_visual_children()
	super._ready()
	set_process(true)


func _ensure_visual_children() -> void:
	if _playlist_clip == null:
		_playlist_clip = Control.new()
		_playlist_clip.clip_contents = true
		_playlist_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_playlist_clip)
		_playlist_clip.draw.connect(_draw_playlist_rows)
	if _title_clip == null:
		_title_clip = Control.new()
		_title_clip.clip_contents = true
		_title_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_title_clip)
		_title_label = Label.new()
		_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_title_label.clip_text = false
		_title_label.add_theme_font_override("font", Fonts.heading())
		_title_clip.add_child(_title_label)


func bind_soundtrack(p_audio_service: Node, p_catalog: RefCounted, p_progression: RefCounted, p_save_store: RefCounted = null, p_achievement_service: RefCounted = null) -> void:
	audio_service = p_audio_service
	_ensure_visual_children()
	super.bind(p_catalog, p_progression, false, p_save_store, audio_service, "", p_achievement_service)
	_connect_audio_signals()
	_ensure_visual_state()
	refresh_tracks()
	scroll_offset = 0.0
	_clamp_scroll()
	queue_redraw()


func _connect_audio_signals() -> void:
	if _tracks_signal_connected or audio_service == null:
		return
	if audio_service.has_signal("music_tracks_changed"):
		var cb := Callable(self, "_on_tracks_changed")
		if not audio_service.is_connected("music_tracks_changed", cb):
			audio_service.connect("music_tracks_changed", cb)
	if audio_service.has_signal("music_playback_changed"):
		var cb2 := Callable(self, "_on_audio_state_changed")
		if not audio_service.is_connected("music_playback_changed", cb2):
			audio_service.connect("music_playback_changed", cb2)
	if audio_service.has_signal("music_started"):
		var cb3 := Callable(self, "_on_music_started")
		if not audio_service.is_connected("music_started", cb3):
			audio_service.connect("music_started", cb3)
	_tracks_signal_connected = true


func _exit_tree() -> void:
	if _tracks_signal_connected and audio_service != null:
		if audio_service.has_signal("music_tracks_changed") \
				and audio_service.is_connected("music_tracks_changed", Callable(self, "_on_tracks_changed")):
			audio_service.disconnect("music_tracks_changed", Callable(self, "_on_tracks_changed"))
		if audio_service.has_signal("music_playback_changed") \
				and audio_service.is_connected("music_playback_changed", Callable(self, "_on_audio_state_changed")):
			audio_service.disconnect("music_playback_changed", Callable(self, "_on_audio_state_changed"))
		if audio_service.has_signal("music_started") \
				and audio_service.is_connected("music_started", Callable(self, "_on_music_started")):
			audio_service.disconnect("music_started", Callable(self, "_on_music_started"))
	_tracks_signal_connected = false


func _ensure_visual_state() -> void:
	if _spectrum_levels.size() != SPECTRUM_BANDS:
		_spectrum_levels.resize(SPECTRUM_BANDS)
		_spectrum_levels.fill(0.0)
	if _spectrum_peaks.size() != SPECTRUM_BANDS:
		_spectrum_peaks.resize(SPECTRUM_BANDS)
		_spectrum_peaks.fill(0.0)
	_ensure_spectrum_history()
	_fader_display = _current_display_gains()
	_marquee_title = ""
	_marquee_offset = 0.0
	_marquee_max_offset = 0.0
	_marquee_wait = 0.0
	_marquee_phase = "scroll_left"


func _on_tracks_changed() -> void:
	_tracks_dirty = true
	refresh_tracks()
	queue_redraw()


func _on_audio_state_changed() -> void:
	queue_redraw()
	if _playlist_clip != null:
		_playlist_clip.queue_redraw()


func _on_music_started(_track_title: String) -> void:
	_on_audio_state_changed()


func refresh_entries() -> void:
	_entries = []
	_scroll_kinetics.stop()
	_clamp_scroll()
	queue_redraw()


func refresh_tracks() -> void:
	var out: Array = []
	if audio_service != null and audio_service.has_method("music_track_count"):
		var count: int = int(audio_service.music_track_count())
		for i in range(count):
			var meta: Dictionary = {}
			if audio_service.has_method("music_track_metadata"):
				meta = audio_service.music_track_metadata(i)
			if meta.is_empty():
				meta = {
					"path": audio_service.music_track_path_at(i),
					"title": audio_service.music_track_title_at(i),
					"duration": 0.0,
					"sample_rate": 0,
					"channels": 0,
					"bitrate_kbps": 0,
				}
			meta["index"] = i
			out.append(meta)
	_tracks_cache = out
	_tracks_dirty = false
	_clamp_scroll()
	if _playlist_clip != null:
		_playlist_clip.queue_redraw()


func track_count() -> int:
	return _tracks_cache.size()


func _activate_levels_button() -> void:
	levels_requested.emit()


func _card_index_at(_pos: Vector2) -> int:
	return -1


func _tier_at(_pos: Vector2) -> String:
	return ""


func _process(delta: float) -> void:
	_process_scroll_inertia(delta)
	_update_spectrum(delta)
	_update_faders(delta)
	_update_title_marquee(delta)
	_sync_child_rects()
	if _playlist_clip != null:
		_playlist_clip.queue_redraw()
	queue_redraw()


func max_scroll() -> float:
	if _tracks_cache.is_empty():
		return 0.0
	var m: Dictionary = _metrics()
	var pl: Dictionary = m["playlist_layout"]
	var list_rect: Rect2 = pl["list_rect"]
	var row_h: float = float(pl["row_h"])
	var row_gap: float = float(pl["row_gap"])
	var count: int = _tracks_cache.size()
	var content_h: float = float(count) * row_h + float(maxi(0, count - 1)) * row_gap
	return maxf(0.0, content_h - list_rect.size.y)


func _metrics() -> Dictionary:
	var hm: Dictionary = BoardLayout.header_metrics(size)
	var w: float = float(hm["w"])
	var h: float = float(hm["h"])
	var margin: float = float(hm["margin"])
	var gap: float = float(hm["gap"])
	var top_bar: float = float(hm["top_bar"])
	var content_y: float = top_bar + margin * 0.35
	var page_title_h: float = clampf(h * 0.040, 28.0, 44.0)
	var deck_gap: float = clampf(h * 0.012, 8.0, 14.0)
	var player_y: float = content_y + page_title_h + gap * 0.45
	var player_h: float = clampf(h * 0.205, 150.0, 225.0)
	var eq_y: float = player_y + player_h + deck_gap
	var eq_h: float = clampf(h * 0.150, 112.0, 165.0)
	var playlist_y: float = eq_y + eq_h + deck_gap
	var playlist_bottom: float = h - margin * 0.7
	var playlist_h: float = maxf(110.0, playlist_bottom - playlist_y)
	var deck_w: float = maxf(40.0, w - margin * 2.0)
	var player_rect := Rect2(margin, player_y, deck_w, player_h)
	var eq_rect := Rect2(margin, eq_y, deck_w, eq_h)
	var playlist_rect := Rect2(margin, playlist_y, deck_w, playlist_h)
	var player_layout: Dictionary = _player_layout(player_rect)
	var eq_layout: Dictionary = _eq_layout(eq_rect)
	var playlist_layout: Dictionary = _playlist_layout(playlist_rect)
	return {
		"w": w, "h": h, "margin": margin, "gap": gap,
		"top_bar": top_bar, "hud_radius": float(hm["hud_radius"]),
		"title_h": float(hm["title_h"]), "menu_h": float(hm["menu_h"]),
		"menu_center_y": float(hm["menu_center_y"]),
		"content_y": content_y, "page_title_h": page_title_h,
		"page_title_center_y": content_y + page_title_h * 0.5,
		"player_rect": player_rect, "eq_rect": eq_rect, "playlist_rect": playlist_rect,
		"player_layout": player_layout, "eq_layout": eq_layout, "playlist_layout": playlist_layout,
		"spectrum_rect": player_layout["spectrum_rect"],
		"title_rect": player_layout["title_rect"],
		"list_rect": playlist_layout["list_rect"],
	}


func _player_layout(deck: Rect2) -> Dictionary:
	var header_h: float = clampf(deck.size.y * 0.17, 24.0, 32.0)
	var pad: float = clampf(deck.size.x * 0.018, 10.0, 16.0)
	var body_top: float = deck.position.y + header_h + pad * 0.65
	var body_bottom: float = deck.end.y - pad * 0.75
	var spec_w: float = clampf(deck.size.x * 0.31, 160.0, 240.0)
	var spectrum_rect := Rect2(deck.position.x + pad, body_top, spec_w, maxf(48.0, body_bottom - body_top))
	var right_x: float = spectrum_rect.end.x + pad
	var right_w: float = maxf(60.0, deck.end.x - pad - right_x)
	var controls_h: float = clampf(deck.size.y * 0.20, 34.0, 44.0)
	var controls_y: float = body_bottom - controls_h
	var info_h: float = maxf(40.0, controls_y - body_top - pad * 0.40)
	var title_h: float = info_h * 0.28
	var time_h: float = info_h * 0.34
	var meta_h: float = maxf(16.0, info_h - title_h - time_h)
	var title_rect := Rect2(right_x, body_top, right_w, title_h)
	var time_rect := Rect2(right_x, title_rect.end.y, right_w, time_h)
	var meta_rect := Rect2(right_x, time_rect.end.y, right_w, meta_h)
	var control_gap: float = clampf(right_w * 0.025, 4.0, 10.0)
	var control_w: float = (right_w - control_gap * 3.0) / 4.0
	var controls: Dictionary = {}
	var keys: Array[String] = ["prev", "play_pause", "restart", "next"]
	for i in range(keys.size()):
		controls[keys[i]] = Rect2(
			right_x + float(i) * (control_w + control_gap), controls_y, control_w, controls_h
		)
	return {
		"header_h": header_h, "pad": pad,
		"spectrum_rect": spectrum_rect,
		"title_rect": title_rect, "time_rect": time_rect, "meta_rect": meta_rect,
		"controls": controls,
	}


func _eq_layout(deck: Rect2) -> Dictionary:
	var header_h: float = clampf(deck.size.y * 0.20, 24.0, 34.0)
	var pad: float = clampf(deck.size.x * 0.018, 10.0, 16.0)
	var preset_gap: float = clampf(deck.size.x * 0.012, 4.0, 8.0)
	var preset_h: float = clampf(deck.size.y * 0.24, 28.0, 38.0)
	var preset_y: float = deck.end.y - preset_h - pad * 0.55
	var label_h: float = clampf(deck.size.y * 0.15, 14.0, 22.0)
	var fader_top: float = deck.position.y + header_h + pad * 0.55
	var fader_bottom: float = preset_y - label_h - pad * 0.35
	var fader_h: float = maxf(20.0, fader_bottom - fader_top)
	var fader_gap: float = clampf(deck.size.x * 0.010, 3.0, 8.0)
	var col_w: float = (deck.size.x - pad * 2.0 - fader_gap * 9.0) / 10.0
	var columns: Array = []
	for i in range(10):
		var x: float = deck.position.x + pad + float(i) * (col_w + fader_gap)
		columns.append(Rect2(x, fader_top, col_w, fader_h))
	var preset_w: float = (deck.size.x - pad * 2.0 - preset_gap * 3.0) / 4.0
	var presets: Dictionary = {}
	for i in range(MusicEqPresets.PRESET_ORDER.size()):
		var key: String = MusicEqPresets.PRESET_ORDER[i]
		presets[key] = Rect2(
			deck.position.x + pad + float(i) * (preset_w + preset_gap), preset_y, preset_w, preset_h
		)
	var toggle_w: float = clampf(deck.size.x * 0.105, 60.0, 82.0)
	var toggle_h: float = maxf(20.0, header_h - 8.0)
	var header_inner_y: float = deck.position.y + 2.0
	var header_inner_h: float = maxf(1.0, header_h - 2.0)
	var toggle_rect := Rect2(
		deck.position.x + pad * 0.6,
		header_inner_y + (header_inner_h - toggle_h) * 0.5,
		toggle_w, toggle_h
	)
	return {
		"header_h": header_h, "pad": pad,
		"columns": columns, "fader_top": fader_top, "fader_bottom": fader_bottom,
		"presets": presets, "toggle_rect": toggle_rect,
	}


func _playlist_layout(deck: Rect2) -> Dictionary:
	var header_h: float = clampf(deck.size.y * 0.085, 26.0, 38.0)
	var pad: float = clampf(deck.size.x * 0.014, 8.0, 14.0)
	var list_pad_y: float = pad * 0.55
	var list_rect := Rect2(
		deck.position.x + pad,
		deck.position.y + header_h + list_pad_y,
		deck.size.x - pad * 2.0,
		maxf(40.0, deck.size.y - header_h - list_pad_y * 2.0)
	)
	var row_h: float = clampf(deck.size.y * 0.10, 42.0, 62.0)
	var row_gap: float = clampf(deck.size.y * 0.018, 4.0, 8.0)
	return {"header_h": header_h, "pad": pad, "list_rect": list_rect, "row_h": row_h, "row_gap": row_gap}


func _sync_child_rects() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var m: Dictionary = _metrics()
	var title_rect: Rect2 = m["title_rect"]
	if _title_clip != null:
		if _title_clip.position != title_rect.position or _title_clip.size != title_rect.size:
			_title_clip.position = title_rect.position
			_title_clip.size = title_rect.size
	var list_rect: Rect2 = m["list_rect"]
	if _playlist_clip != null:
		if _playlist_clip.position != list_rect.position or _playlist_clip.size != list_rect.size:
			_playlist_clip.position = list_rect.position
			_playlist_clip.size = list_rect.size


func _current_display_gains() -> Array[float]:
	if audio_service != null and audio_service.has_method("eq_display_gains_db"):
		return audio_service.eq_display_gains_db()
	return MusicEqPresets.gains_for_preset(MusicEqPresets.DEFAULT_PRESET)


func _update_faders(delta: float) -> void:
	var target: Array[float] = _current_display_gains()
	if _fader_display.size() != target.size():
		_fader_display = target.duplicate()
		return
	var blend: float = clampf(delta * 14.0, 0.0, 1.0)
	for i in range(target.size()):
		_fader_display[i] = lerpf(float(_fader_display[i]), float(target[i]), blend)


func _ensure_spectrum_history() -> void:
	var needed: int = SPECTRUM_HISTORY_CAPACITY * SPECTRUM_BANDS
	if _spectrum_history.size() == needed and _spectrum_history_times.size() == SPECTRUM_HISTORY_CAPACITY:
		return
	_spectrum_history.resize(needed)
	_spectrum_history.fill(0.0)
	_spectrum_history_times.resize(SPECTRUM_HISTORY_CAPACITY)
	_spectrum_history_times.fill(-1.0e20)
	_spectrum_history_write = 0
	_spectrum_history_count = 0
	_spectrum_clock = 0.0


func _record_spectrum_frame(live: PackedFloat32Array, delta: float) -> void:
	_spectrum_clock += maxf(0.0, delta)
	var slot: int = _spectrum_history_write
	var base: int = slot * SPECTRUM_BANDS
	for i in range(SPECTRUM_BANDS):
		var value: float = float(live[i]) if i < live.size() else 0.0
		_spectrum_history[base + i] = clampf(value, 0.0, 1.0)
	_spectrum_history_times[slot] = _spectrum_clock
	_spectrum_history_write = (slot + 1) % SPECTRUM_HISTORY_CAPACITY
	if _spectrum_history_count < SPECTRUM_HISTORY_CAPACITY:
		_spectrum_history_count += 1


func _delayed_spectrum_slot() -> int:
	if _spectrum_history_count <= 0:
		return -1
	var target_time: float = _spectrum_clock - VISUALIZER_DELAY_SECONDS
	for age in range(_spectrum_history_count):
		var slot: int = (_spectrum_history_write - 1 - age + SPECTRUM_HISTORY_CAPACITY) % SPECTRUM_HISTORY_CAPACITY
		if _spectrum_history_times[slot] <= target_time:
			return slot
	return -1


func _update_spectrum(delta: float) -> void:
	var live := PackedFloat32Array()
	if audio_service != null and audio_service.has_method("spectrum_band_magnitudes"):
		live = audio_service.spectrum_band_magnitudes(SPECTRUM_BANDS)
	if _spectrum_levels.size() != SPECTRUM_BANDS:
		_spectrum_levels.resize(SPECTRUM_BANDS)
		_spectrum_levels.fill(0.0)
	if _spectrum_peaks.size() != SPECTRUM_BANDS:
		_spectrum_peaks.resize(SPECTRUM_BANDS)
		_spectrum_peaks.fill(0.0)
	_ensure_spectrum_history()
	_record_spectrum_frame(live, delta)
	var delayed_slot: int = _delayed_spectrum_slot()
	var delayed_base: int = delayed_slot * SPECTRUM_BANDS
	var attack: float = clampf(delta * 18.0, 0.0, 1.0)
	for i in range(SPECTRUM_BANDS):
		var t: float = clampf(
			float(_spectrum_history[delayed_base + i]) if delayed_slot >= 0 else 0.0,
			0.0,
			1.0
		)
		var level: float = float(_spectrum_levels[i])
		if t > level:
			level = lerpf(level, t, attack)
		else:
			level = maxf(t, level - delta * 1.9)
		_spectrum_levels[i] = clampf(level, 0.0, 1.0)
		if _spectrum_levels[i] >= _spectrum_peaks[i]:
			_spectrum_peaks[i] = _spectrum_levels[i]
		else:
			_spectrum_peaks[i] = maxf(_spectrum_levels[i], float(_spectrum_peaks[i]) - delta * 0.55)


func _update_title_marquee(delta: float) -> void:
	if _title_label == null or _title_clip == null:
		return
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var m: Dictionary = _metrics()
	var title_rect: Rect2 = m["title_rect"]
	var title: String = ""
	if audio_service != null and audio_service.has_method("current_music_track_title"):
		title = str(audio_service.current_music_track_title())
	if title != _marquee_title:
		_marquee_title = title
		_marquee_offset = 0.0
		_marquee_max_offset = 0.0
		_marquee_wait = 0.0
		_marquee_phase = "scroll_left"
		_title_label.text = title
	var font: Font = Fonts.heading()
	var font_size: int = int(clampf(title_rect.size.y * 0.72, 14.0, 24.0))
	_title_label.add_theme_font_size_override("font_size", font_size)
	_title_label.add_theme_color_override("font_color", Palette.WHITE)
	var text_w: float = 0.0
	if font != null and title != "":
		text_w = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var available: float = maxf(1.0, title_rect.size.x)
	if text_w <= available + 0.5 or title == "":
		_marquee_offset = 0.0
		_marquee_max_offset = 0.0
		_marquee_phase = "scroll_left"
		_marquee_wait = 0.0
	else:
		_marquee_max_offset = maxf(0.0, text_w - available)
		match _marquee_phase:
			"wait_left":
				if _marquee_offset > 0.0:
					_marquee_offset = 0.0
				_marquee_wait = maxf(0.0, _marquee_wait - delta)
				if _marquee_wait <= 0.0:
					_marquee_phase = "scroll_left"
			"scroll_left":
				_marquee_offset = minf(_marquee_max_offset, _marquee_offset + MARQUEE_SPEED * delta)
				if _marquee_offset >= _marquee_max_offset - 0.01:
					_marquee_offset = _marquee_max_offset
					_marquee_phase = "wait_right"
					_marquee_wait = MARQUEE_WAIT_SECONDS
			"wait_right":
				_marquee_wait = maxf(0.0, _marquee_wait - delta)
				if _marquee_wait <= 0.0:
					_marquee_phase = "scroll_right"
			"scroll_right":
				_marquee_offset = maxf(0.0, _marquee_offset - MARQUEE_SPEED * delta)
				if _marquee_offset <= 0.01:
					_marquee_offset = 0.0
					_marquee_phase = "wait_left"
					_marquee_wait = MARQUEE_WAIT_SECONDS
	_title_label.position = Vector2(-_marquee_offset, 0.0)
	_title_label.size = Vector2(maxf(text_w, available), maxf(1.0, title_rect.size.y))


func _current_track_metadata() -> Dictionary:
	if audio_service == null or _tracks_cache.is_empty():
		return {}
	var idx: int = int(audio_service.current_music_track_index())
	if idx < 0 or idx >= _tracks_cache.size():
		return {}
	return _tracks_cache[idx]


func _extra_button_at(pos: Vector2) -> String:
	if size.x <= 0.0 or size.y <= 0.0:
		return ""
	var m: Dictionary = _metrics()
	var pl: Dictionary = m["player_layout"]
	var controls: Dictionary = pl["controls"]
	if (controls["prev"] as Rect2).has_point(pos):
		return "soundtrack_prev"
	if (controls["play_pause"] as Rect2).has_point(pos):
		return "soundtrack_play_pause"
	if (controls["restart"] as Rect2).has_point(pos):
		return "soundtrack_restart"
	if (controls["next"] as Rect2).has_point(pos):
		return "soundtrack_next"
	var eq: Dictionary = m["eq_layout"]
	if (eq["toggle_rect"] as Rect2).has_point(pos):
		return "eq_toggle"
	var presets: Dictionary = eq["presets"]
	for key in presets.keys():
		if (presets[key] as Rect2).has_point(pos):
			return "preset:" + str(key)
	var idx: int = _playlist_index_at(pos)
	if idx >= 0:
		return "track:" + str(idx)
	return ""


func _is_playlist_list_pos(pos: Vector2) -> bool:
	if size.x <= 0.0 or size.y <= 0.0:
		return false
	var m: Dictionary = _metrics()
	var list_rect: Rect2 = m["list_rect"]
	return list_rect.has_point(pos)


func _begin_scroll_press(pos: Vector2, timestamp: float = -1.0) -> void:
	_reset_idle()
	_scroll_from_list = _is_playlist_list_pos(pos)
	_pointer_down = true
	_pointer_dragged = false
	_pointer_start = pos
	_pointer_start_scroll = scroll_offset
	if _scroll_from_list:
		_scroll_kinetics.begin_drag(pos.y, timestamp)
	else:
		_scroll_kinetics.stop()


func _update_scroll_drag(pos: Vector2, timestamp: float = -1.0) -> void:
	if not _pointer_down:
		return
	if not _pointer_dragged and _pointer_start.distance_to(pos) > 10.0:
		_pointer_dragged = true
	if _pointer_dragged and _scroll_from_list:
		_scroll_kinetics.update_drag(pos.y, timestamp)
		_apply_scroll_offset(_pointer_start_scroll + (_pointer_start.y - pos.y))


func _end_scroll_press(pos: Vector2, timestamp: float = -1.0) -> void:
	if not _pointer_down:
		return
	var was_drag: bool = _pointer_dragged
	var from_list: bool = _scroll_from_list
	if was_drag and from_list:
		_apply_scroll_offset(_pointer_start_scroll + (_pointer_start.y - pos.y))
		_scroll_kinetics.end_drag(timestamp)
	else:
		_scroll_kinetics.stop()
	_pointer_down = false
	_pointer_dragged = false
	_scroll_from_list = false
	if was_drag:
		return
	_handle_pointer(pos)


func _playlist_index_at(pos: Vector2) -> int:
	var m: Dictionary = _metrics()
	var pl: Dictionary = m["playlist_layout"]
	var list_rect: Rect2 = pl["list_rect"]
	if not list_rect.has_point(pos):
		return -1
	var row_h: float = float(pl["row_h"])
	var row_gap: float = float(pl["row_gap"])
	var stride: float = row_h + row_gap
	var local_y: float = pos.y - list_rect.position.y + scroll_offset
	if local_y < 0.0:
		return -1
	var idx: int = int(floor(local_y / maxf(1.0, stride)))
	if idx < 0 or idx >= _tracks_cache.size():
		return -1
	var row_offset: float = local_y - float(idx) * stride
	if row_offset > row_h:
		return -1
	return idx


func _handle_extra_button(button: String, _pos: Vector2) -> bool:
	if audio_service == null:
		return false
	if button == "soundtrack_prev":
		if audio_service.has_method("previous_music_track"):
			audio_service.previous_music_track()
		return true
	if button == "soundtrack_play_pause":
		if audio_service.has_method("toggle_music_pause"):
			audio_service.toggle_music_pause()
		return true
	if button == "soundtrack_restart":
		if audio_service.has_method("restart_current_music_track"):
			audio_service.restart_current_music_track()
		return true
	if button == "soundtrack_next":
		if audio_service.has_method("next_playlist_music_track"):
			audio_service.next_playlist_music_track()
		return true
	if button == "eq_toggle":
		if audio_service.has_method("toggle_eq_enabled"):
			audio_service.toggle_eq_enabled()
		return true
	if button.begins_with("preset:"):
		var preset_key: String = button.substr(7)
		if audio_service.has_method("select_eq_preset"):
			audio_service.select_eq_preset(preset_key)
		return true
	if button.begins_with("track:"):
		var idx: int = int(button.substr(6))
		if audio_service.has_method("play_music_track_index"):
			audio_service.play_music_track_index(idx, false)
		return true
	return false


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	var m: Dictionary = _metrics()
	_sync_child_rects()
	AppHeader.draw_title(self, size)
	var count: int = progression.vault_count() if progression != null else 0
	_draw_vault_button(_header_vault_center(), _header_vault_radius(), count)
	_draw_levels_button(_header_levels_center(), float(m["hud_radius"]))
	_draw_flag_button(_header_flag_center(), float(m["hud_radius"]))
	_draw_about_button(_header_about_center(), float(m["hud_radius"]))
	_draw_settings_button(_header_settings_center(), float(m["hud_radius"]))
	var heading: Font = Fonts.heading()
	if heading != null:
		var title: String = I18n.t(UiText.SOUNDTRACK_TITLE)
		var title_size: int = Fonts.fit_size(
			heading, title,
			int(clampf(float(m["page_title_h"]) * 0.78, 22.0, 34.0)),
			float(m["w"]) - float(m["margin"]) * 2.0, 18
		)
		var tw: Vector2 = heading.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size)
		draw_string(heading,
			Vector2(float(m["w"]) * 0.5 - tw.x * 0.5, float(m["page_title_center_y"]) + tw.y * 0.32),
			title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Palette.WHITE)
	_draw_player_deck(m)
	_draw_eq_deck(m)
	_draw_playlist_deck(m)


func _deck_fill() -> Color:
	return Palette.PANEL if Palette.is_retro() else Color(Palette.PANEL, 0.94)


func _deck_header_fill() -> Color:
	return Palette.PANEL_LIGHT if Palette.is_retro() else Color(Palette.PANEL_LIGHT, 0.96)


func _draw_deck_shell(rect: Rect2, title_text: String, header_h: float, title_size: int = 14) -> void:
	_draw_box(rect, _deck_fill(), Palette.BORDER, 6, 2)
	var header_rect := Rect2(rect.position.x + 2.0, rect.position.y + 2.0, rect.size.x - 4.0, maxf(1.0, header_h - 2.0))
	_draw_box(header_rect, _deck_header_fill(), Palette.BORDER, 4, 1)
	draw_line(
		Vector2(rect.position.x + 4.0, rect.position.y + header_h),
		Vector2(rect.end.x - 4.0, rect.position.y + header_h),
		Palette.BORDER, 1.0
	)
	var font: Font = Fonts.heading()
	if font != null:
		var size_px: int = Fonts.fit_size(font, title_text, title_size, maxf(20.0, header_rect.size.x - 16.0), 10)
		var ts: Vector2 = font.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px)
		draw_string(font,
			Vector2(header_rect.get_center().x - ts.x * 0.5, header_rect.get_center().y + ts.y * 0.32),
			title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Palette.WHITE)


func _draw_player_deck(m: Dictionary) -> void:
	var rect: Rect2 = m["player_rect"]
	var pl: Dictionary = m["player_layout"]
	_draw_deck_shell(rect, I18n.t(UiText.SOUNDTRACK_PLAYER), float(pl["header_h"]), 13)
	var spec: Rect2 = pl["spectrum_rect"]
	_draw_box(spec, Palette.BACKGROUND if Palette.is_retro() else Color(Palette.BACKGROUND, 0.72), Palette.BORDER, 3, 1)
	_draw_spectrum(spec)
	var font: Font = Fonts.heading()
	var body: Font = Fonts.body()
	var meta: Dictionary = _current_track_metadata()
	var playing: bool = audio_service != null and audio_service.has_method("is_music_playing") \
			and bool(audio_service.is_music_playing())
	var elapsed: float = 0.0
	var duration: float = float(meta.get("duration", 0.0))
	if audio_service != null:
		if audio_service.has_method("music_playback_position"):
			elapsed = float(audio_service.music_playback_position())
		if audio_service.has_method("music_stream_length"):
			var live_duration: float = float(audio_service.music_stream_length())
			if live_duration > 0.0:
				duration = live_duration
	var time_rect: Rect2 = pl["time_rect"]
	if font != null:
		var time_text: String = "%s / %s" % [_format_time(elapsed), _format_time(duration)]
		var time_size: int = Fonts.fit_size(
			font, time_text, int(clampf(time_rect.size.y * 0.72, 18.0, 30.0)),
			time_rect.size.x - 4.0, 12
		)
		draw_string(font,
			Vector2(time_rect.position.x, time_rect.position.y + time_rect.size.y * 0.78),
			time_text, HORIZONTAL_ALIGNMENT_LEFT, -1, time_size, Palette.ACCENT if playing else Palette.WHITE)
	var meta_rect: Rect2 = pl["meta_rect"]
	if body != null:
		var rate_text: String = _format_sample_rate(int(meta.get("sample_rate", 0)))
		var bitrate: int = int(meta.get("bitrate_kbps", 0))
		var bitrate_text: String = ("~%d kbps" % bitrate) if bitrate > 0 else "-- kbps"
		var channels: int = int(meta.get("channels", 0))
		var channel_text: String = "MONO" if channels == 1 else ("STEREO" if channels >= 2 else "--")
		var meta_text: String = "%s   %s   %s" % [rate_text, bitrate_text, channel_text]
		var meta_size: int = Fonts.fit_size(
			body, meta_text, int(clampf(meta_rect.size.y * 0.72, 12.0, 18.0)), meta_rect.size.x - 4.0, 10
		)
		draw_string(body,
			Vector2(meta_rect.position.x, meta_rect.position.y + meta_rect.size.y * 0.72),
			meta_text, HORIZONTAL_ALIGNMENT_LEFT, -1, meta_size, Palette.alpha(Palette.WHITE, 0.78))
	var controls: Dictionary = pl["controls"]
	var icon_keys: Dictionary = {
		"prev": "prev",
		"play_pause": "pause" if playing else "play",
		"restart": RESTART_ICON,
		"next": "next",
	}
	for key in ["prev", "play_pause", "restart", "next"]:
		var br: Rect2 = controls[key]
		_draw_box(
			br,
			Palette.PANEL_LIGHT if Palette.is_retro() else Palette.alpha(Palette.PANEL_LIGHT, 0.95),
			Palette.BORDER, int(clampf(br.size.y * 0.24, 4.0, 10.0)), 1
		)
		var icon_size: float = minf(br.size.x, br.size.y) * 0.46
		IconArt.draw(self, br.get_center(), icon_size, str(icon_keys[key]), Palette.WHITE)


func _draw_spectrum(spec: Rect2) -> void:
	var pad: float = clampf(spec.size.x * 0.045, 4.0, 10.0)
	var inner_w: float = maxf(1.0, spec.size.x - pad * 2.0)
	var inner_h: float = maxf(1.0, spec.size.y - pad * 2.0)
	var gap: float = clampf(inner_w * 0.014, 1.0, 3.0)
	var bar_w: float = maxf(1.0, (inner_w - gap * float(SPECTRUM_BANDS - 1)) / float(SPECTRUM_BANDS))
	var base_y: float = spec.end.y - pad
	var bar_color: Color = Palette.ACCENT
	var peak_color: Color = Palette.WHITE
	for i in range(SPECTRUM_BANDS):
		var level: float = clampf(float(_spectrum_levels[i]) if i < _spectrum_levels.size() else 0.0, 0.0, 1.0)
		var x: float = spec.position.x + pad + float(i) * (bar_w + gap)
		var h: float = maxf(1.0, level * inner_h) if level > 0.01 else 0.0
		if h > 0.0:
			draw_rect(Rect2(x, base_y - h, bar_w, h), bar_color, true)
		var peak_level: float = clampf(float(_spectrum_peaks[i]) if i < _spectrum_peaks.size() else 0.0, 0.0, 1.0)
		if peak_level > 0.02:
			var peak_y: float = base_y - maxf(1.0, peak_level * inner_h)
			draw_rect(Rect2(x, peak_y - 1.0, bar_w, 2.0), peak_color, true)


func _draw_eq_deck(m: Dictionary) -> void:
	var rect: Rect2 = m["eq_rect"]
	var eq: Dictionary = m["eq_layout"]
	_draw_deck_shell(rect, I18n.t(UiText.SOUNDTRACK_EQUALIZER), float(eq["header_h"]), 13)
	var eq_on: bool = audio_service != null and audio_service.has_method("eq_enabled") and bool(audio_service.eq_enabled())
	var toggle_rect: Rect2 = eq["toggle_rect"]
	_draw_box(
		toggle_rect,
		Palette.alpha(Palette.ACCENT, 0.30) if eq_on and not Palette.is_retro() else _deck_header_fill(),
		Palette.ACCENT if eq_on else Palette.BORDER,
		int(clampf(toggle_rect.size.y * 0.28, 4.0, 10.0)), 1
	)
	var led_r: float = clampf(toggle_rect.size.y * 0.22, 4.0, 7.0)
	var led_c := Vector2(toggle_rect.position.x + toggle_rect.size.y * 0.55, toggle_rect.get_center().y)
	draw_circle(led_c, led_r, Palette.ACCENT if eq_on else Palette.alpha(Palette.BORDER, 0.65))
	var label_font: Font = Fonts.heading()
	if label_font != null:
		var eq_label: String = I18n.t(UiText.SOUNDTRACK_EQ)
		var eq_size: int = Fonts.fit_size(label_font, eq_label, 14, toggle_rect.size.x - toggle_rect.size.y, 9)
		var es: Vector2 = label_font.get_string_size(eq_label, HORIZONTAL_ALIGNMENT_LEFT, -1, eq_size)
		draw_string(label_font,
			Vector2(toggle_rect.position.x + toggle_rect.size.y * 0.95, toggle_rect.get_center().y + es.y * 0.32),
			eq_label, HORIZONTAL_ALIGNMENT_LEFT, -1, eq_size, Palette.WHITE if eq_on else Palette.alpha(Palette.WHITE, 0.72))
	var columns: Array = eq["columns"]
	var bands: Array[float] = MusicEqPresets.BANDS_HZ
	var body_font: Font = Fonts.body()
	var fader_top: float = float(eq["fader_top"])
	var fader_bottom: float = float(eq["fader_bottom"])
	for i in range(columns.size()):
		var col: Rect2 = columns[i]
		var gain: float = float(_fader_display[i]) if i < _fader_display.size() else 0.0
		var center_x: float = col.get_center().x
		var track_w: float = maxf(3.0, col.size.x * 0.24)
		var track_rect := Rect2(center_x - track_w * 0.5, fader_top, track_w, maxf(1.0, fader_bottom - fader_top))
		draw_rect(track_rect, Palette.BACKGROUND if Palette.is_retro() else Color(Palette.BACKGROUND, 0.72), true)
		draw_rect(track_rect, Palette.BORDER, false, 1.0)
		var zero_y: float = lerpf(fader_bottom, fader_top, 0.5)
		draw_line(Vector2(col.position.x + col.size.x * 0.12, zero_y),
			Vector2(col.end.x - col.size.x * 0.12, zero_y), Palette.alpha(Palette.BORDER, 0.65), 1.0)
		var pct: float = clampf((gain + FADER_DB_LIMIT) / (FADER_DB_LIMIT * 2.0), 0.0, 1.0)
		var thumb_h: float = clampf(col.size.y * 0.16, 8.0, 14.0)
		var thumb_w: float = minf(col.size.x - 2.0, maxf(14.0, col.size.x * 0.74))
		var thumb_y: float = lerpf(fader_bottom - thumb_h, fader_top, pct)
		var thumb_rect := Rect2(center_x - thumb_w * 0.5, thumb_y, thumb_w, thumb_h)
		_draw_box(
			thumb_rect,
			Palette.ACCENT if eq_on else Palette.PANEL_LIGHT,
			Palette.WHITE if eq_on else Palette.BORDER,
			int(clampf(thumb_h * 0.30, 2.0, 5.0)), 1
		)
		if body_font != null:
			var label_text: String = _format_band_label(float(bands[i]) if i < bands.size() else 0.0)
			var label_size: int = Fonts.fit_size(body_font, label_text, 11, col.size.x + 4.0, 8)
			var ls: Vector2 = body_font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size)
			draw_string(body_font,
				Vector2(col.get_center().x - ls.x * 0.5, fader_bottom + ls.y + 2.0),
				label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Palette.alpha(Palette.WHITE, 0.72))
	var presets: Dictionary = eq["presets"]
	var selected_preset: String = ""
	if audio_service != null and audio_service.has_method("eq_preset"):
		selected_preset = str(audio_service.eq_preset())
	for key in MusicEqPresets.PRESET_ORDER:
		var pr: Rect2 = presets[key]
		var selected: bool = key == selected_preset
		var fill: Color = Palette.PANEL_LIGHT
		var border: Color = Palette.BORDER
		if selected:
			fill = Palette.alpha(Palette.ACCENT, 0.28) if not Palette.is_retro() else Palette.PANEL_LIGHT
			border = Palette.ACCENT if eq_on else Palette.BORDER
		_draw_box(pr, fill, border, int(clampf(pr.size.y * 0.26, 4.0, 10.0)), 2 if selected else 1)
		if label_font != null:
			var label: String = I18n.t(MusicEqPresets.label_key(key))
			var psize: int = Fonts.fit_size(label_font, label, 15, pr.size.x - 10.0, 10)
			var ps: Vector2 = label_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, psize)
			draw_string(label_font,
				Vector2(pr.get_center().x - ps.x * 0.5, pr.get_center().y + ps.y * 0.32),
				label, HORIZONTAL_ALIGNMENT_LEFT, -1, psize,
				Palette.WHITE if (not selected or eq_on) else Palette.alpha(Palette.WHITE, 0.76))


func _draw_playlist_deck(m: Dictionary) -> void:
	var rect: Rect2 = m["playlist_rect"]
	var pl: Dictionary = m["playlist_layout"]
	_draw_box(rect, _deck_fill(), Palette.BORDER, 6, 2)
	var header_h: float = float(pl["header_h"])
	var header_rect := Rect2(rect.position.x + 2.0, rect.position.y + 2.0, rect.size.x - 4.0, maxf(1.0, header_h - 2.0))
	_draw_box(header_rect, _deck_header_fill(), Palette.BORDER, 4, 1)
	draw_line(Vector2(rect.position.x + 4.0, rect.position.y + header_h),
		Vector2(rect.end.x - 4.0, rect.position.y + header_h), Palette.BORDER, 1.0)
	var font: Font = Fonts.heading()
	if font != null:
		var title_text: String = I18n.t(UiText.SOUNDTRACK_PLAYLIST)
		var title_size: int = Fonts.fit_size(font, title_text, 14, maxf(20.0, header_rect.size.x - 80.0), 10)
		var ts: Vector2 = font.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size)
		draw_string(font,
			Vector2(header_rect.get_center().x - ts.x * 0.5, header_rect.get_center().y + ts.y * 0.32),
			title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Palette.WHITE)
		var count_text: String = str(_tracks_cache.size())
		var count_size: int = 12
		var cs: Vector2 = font.get_string_size(count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, count_size)
		draw_string(font,
			Vector2(header_rect.end.x - cs.x - 10.0, header_rect.get_center().y + cs.y * 0.32),
			count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, count_size, Palette.alpha(Palette.WHITE, 0.72))
	var list_rect: Rect2 = pl["list_rect"]
	if _tracks_cache.is_empty() and font != null:
		var empty_label: String = I18n.t(UiText.SOUNDTRACK_EMPTY)
		var empty_size: int = Fonts.fit_size(font, empty_label, 20, list_rect.size.x - 24.0, 12)
		var es: Vector2 = font.get_string_size(empty_label, HORIZONTAL_ALIGNMENT_LEFT, -1, empty_size)
		draw_string(font,
			Vector2(list_rect.get_center().x - es.x * 0.5, list_rect.get_center().y + es.y * 0.32),
			empty_label, HORIZONTAL_ALIGNMENT_LEFT, -1, empty_size, Palette.alpha(Palette.WHITE, 0.78))


func _draw_playlist_rows() -> void:
	if _playlist_clip == null or _tracks_cache.is_empty():
		return
	var clip_size: Vector2 = _playlist_clip.size
	if clip_size.x <= 0.0 or clip_size.y <= 0.0:
		return
	var m: Dictionary = _metrics()
	var pl: Dictionary = m["playlist_layout"]
	var row_h: float = float(pl["row_h"])
	var row_gap: float = float(pl["row_gap"])
	var stride: float = row_h + row_gap
	var current_idx: int = -1
	if audio_service != null:
		current_idx = int(audio_service.current_music_track_index())
	var font: Font = Fonts.heading()
	var body: Font = Fonts.body()
	var pad: float = clampf(clip_size.x * 0.018, 8.0, 14.0)
	for i in range(_tracks_cache.size()):
		var y: float = float(i) * stride - scroll_offset
		if y + row_h < 0.0 or y > clip_size.y:
			continue
		var row_rect := Rect2(0.0, y, clip_size.x, row_h)
		var is_current: bool = i == current_idx
		var fill: Color = Palette.HIGHLIGHT_BG if is_current else Palette.PANEL
		var border: Color = Palette.ACCENT if is_current else Palette.BORDER
		if not Palette.is_retro():
			fill = Palette.HIGHLIGHT_BG if is_current else Palette.alpha(Palette.PANEL_LIGHT, 0.42)
			border = Palette.alpha(Palette.ACCENT, 0.90) if is_current else Palette.alpha(Palette.BORDER, 0.48)
		_draw_clip_box(row_rect.grow(-1.0), fill, border, int(clampf(row_h * 0.24, 4.0, 10.0)), 1)
		var meta: Dictionary = _tracks_cache[i]
		var title: String = str(meta.get("title", ""))
		var duration: float = float(meta.get("duration", 0.0))
		var row_center_y: float = row_rect.get_center().y
		var index_text: String = "%d" % (i + 1)
		var index_w: float = clampf(row_rect.size.x * 0.055, 28.0, 46.0)
		var duration_w: float = clampf(row_rect.size.x * 0.13, 58.0, 96.0)
		if font != null:
			var idx_size: int = Fonts.fit_size(font, index_text, 16, index_w - 6.0, 10)
			var isz: Vector2 = font.get_string_size(index_text, HORIZONTAL_ALIGNMENT_LEFT, -1, idx_size)
			_playlist_clip.draw_string(font,
				Vector2(pad, row_center_y + isz.y * 0.32),
				index_text, HORIZONTAL_ALIGNMENT_LEFT, -1, idx_size, Palette.alpha(Palette.WHITE, 0.60))
		var title_x: float = pad + index_w
		var title_max_w: float = maxf(30.0, row_rect.size.x - title_x - duration_w - pad)
		if font != null:
			var title_size: int = Fonts.fit_size(font, title, 18, title_max_w, 11)
			var tsz: Vector2 = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size)
			_playlist_clip.draw_string(font,
				Vector2(title_x, row_center_y + tsz.y * 0.32),
				title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size,
				Palette.WHITE if is_current else Palette.alpha(Palette.WHITE, 0.88))
		if body != null:
			var dur_text: String = _format_time(duration) if duration > 0.0 else "--:--"
			var dur_size: int = Fonts.fit_size(body, dur_text, 14, duration_w - 4.0, 10)
			var dsz: Vector2 = body.get_string_size(dur_text, HORIZONTAL_ALIGNMENT_LEFT, -1, dur_size)
			_playlist_clip.draw_string(body,
				Vector2(row_rect.end.x - pad - dsz.x, row_center_y + dsz.y * 0.32),
				dur_text, HORIZONTAL_ALIGNMENT_LEFT, -1, dur_size, Palette.alpha(Palette.WHITE, 0.72))


func _draw_clip_box(rect: Rect2, fill: Color, border: Color, radius: int, border_width: int) -> void:
	if _playlist_clip == null:
		return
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
	_playlist_clip.draw_style_box(style, rect)


static func _format_time(seconds: float) -> String:
	var total: int = maxi(0, int(floor(seconds + 0.0001)))
	var minutes: int = total / 60
	var secs: int = total % 60
	return "%d:%02d" % [minutes, secs]


static func _format_band_label(hz: float) -> String:
	if hz >= 1000.0:
		var k: float = hz / 1000.0
		if is_equal_approx(k, round(k)):
			return "%dk" % int(round(k))
		return "%.1fk" % k
	return "%d" % int(round(hz))


static func _format_sample_rate(hz: int) -> String:
	if hz <= 0:
		return "-- kHz"
	var khz: float = float(hz) / 1000.0
	if is_equal_approx(khz, round(khz)):
		return "%d kHz" % int(round(khz))
	return "%.1f kHz" % khz
