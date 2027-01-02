extends Control
## Icon/number-only HUD, result panel, fail overlay, forfeit confirm and menu
## placeholder. No prose labels; numbers appear only on the result panel.

const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const FrankArt = preload("res://src/presentation/frank_art.gd")
const AssetArt = preload("res://src/presentation/asset_art.gd")
const AppHeader = preload("res://src/presentation/app_header.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")
const BoardLayout = preload("res://src/presentation/board_layout.gd")
const AudioSettings = preload("res://src/app/audio_settings.gd")
const FontScale = preload("res://src/app/font_scale.gd")
const I18n = preload("res://src/app/i18n.gd")
const UiText = preload("res://src/app/ui_text.gd")
const FlagArt = preload("res://src/presentation/flag_art.gd")
const IconArt = preload("res://src/themes/icons.gd")
const UI = preload("res://src/presentation/ui_state.gd")
const KineticScroll = preload("res://src/presentation/kinetic_scroll.gd")

const THEME_CHOICES: Array[String] = ["system", "light", "dark", "c64", "zx"]
const THEME_TEXT_KEYS: Dictionary = {
	"system": UiText.THEME_SYSTEM,
	"light": UiText.THEME_LIGHT,
	"dark": UiText.THEME_DARK,
	"c64": UiText.THEME_C64,
	"zx": UiText.THEME_ZX,
}
const LICENSE_KIND_GODOT: String = "godot"
const LICENSE_KIND_OTHER: String = "other"

signal about_license_read_to_end(kind: String)

var mode: String = UI.READY
var elapsed_ms: int = 0
var placeholder_score: int = 0
var result_breakdown: Dictionary = {}
var settings_sound_volume: int = AudioSettings.DEFAULT_SOUND_VOLUME
var settings_music_volume: int = AudioSettings.DEFAULT_MUSIC_VOLUME
var settings_font_scale_index: int = FontScale.DEFAULT_INDEX
var settings_auto_play: bool = true
var settings_weather_effects: bool = true
var settings_auto_resolve: bool = true
var settings_theme: String = "system"
var vault_available: bool = true
var vault_target_rect: Rect2 = Rect2()
var modal_hud_enabled: bool = true
var next_available: bool = false
var demo_mode: bool = false
var frank_visible: bool = false
var frank_quip: String = ""
var about_license_open: bool = false
var about_license_kind: String = LICENSE_KIND_OTHER
var _about_license_scroll: float = 0.0
var _license_scroll_kinetics: RefCounted = KineticScroll.new()
var _about_license_read_emitted: bool = false
var vault_count: int = 0
var frank_progress: float = 0.0:
	set(value):
		frank_progress = value
		queue_redraw()

var vault_progress: float = 0.0:
	set(value):
		vault_progress = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(queue_redraw)
	set_process(false)


func set_mode(new_mode: String) -> void:
	if mode == new_mode:
		queue_redraw()
		return
	mode = new_mode
	about_license_open = false
	about_license_kind = LICENSE_KIND_OTHER
	_about_license_scroll = 0.0
	_about_license_read_emitted = false
	_license_scroll_kinetics.stop()
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not about_license_open or not _license_scroll_kinetics.active:
		return
	_apply_about_license_scroll(_license_scroll_kinetics.step(
		delta, _about_license_scroll, _about_license_max_scroll()))


func set_result(ms: int, score: int) -> void:
	elapsed_ms = ms
	placeholder_score = score
	result_breakdown = {
		"scoreVersion": 2,
		"baseScore": score,
		"elapsedMs": ms,
		"elapsedSeconds": int(ms / 1000),
		"timeLoss": 0,
		"cleanScore": score,
		"hintCalls": 0,
		"hintPenalty": 0,
		"hintTotalPenalty": 0,
		"finalScore": score,
		"assisted": false,
	}
	queue_redraw()


func set_result_breakdown(breakdown: Dictionary) -> void:
	result_breakdown = breakdown.duplicate(true)
	elapsed_ms = int(breakdown.get("elapsedMs", 0))
	placeholder_score = int(breakdown.get("finalScore", 0))
	queue_redraw()


func show_frank_quip(text: String) -> void:
	frank_quip = text
	frank_visible = true
	frank_progress = 0.0
	queue_redraw()


func hide_frank_quip() -> void:
	frank_visible = false
	frank_quip = ""
	frank_progress = 0.0
	queue_redraw()


func set_settings(sound_percent: int, music_percent: int, auto_play_on: bool = true, theme_mode: String = "system", font_scale_index: int = FontScale.DEFAULT_INDEX, weather_effects_on: bool = true, auto_resolve_on: bool = true) -> void:
	settings_sound_volume = AudioSettings.normalize_volume(sound_percent, AudioSettings.DEFAULT_SOUND_VOLUME)
	settings_music_volume = AudioSettings.normalize_volume(music_percent, AudioSettings.DEFAULT_MUSIC_VOLUME)
	settings_auto_play = auto_play_on
	settings_weather_effects = weather_effects_on
	settings_auto_resolve = auto_resolve_on
	settings_theme = theme_mode if THEME_CHOICES.has(theme_mode) else "system"
	settings_font_scale_index = clampi(font_scale_index, 0, FontScale.VALUES.size() - 1)
	queue_redraw()


func set_vault_available(available: bool) -> void:
	vault_available = available
	queue_redraw()


func set_vault_count(count: int) -> void:
	var clamped: int = max(0, count)
	if vault_count == clamped:
		return
	vault_count = clamped
	queue_redraw()


func set_next_available(available: bool) -> void:
	next_available = available
	queue_redraw()


func _metrics() -> Dictionary:
	var hm: Dictionary = BoardLayout.header_metrics(size)
	return {
		"w": float(hm["w"]), "h": float(hm["h"]), "margin": float(hm["margin"]), "gap": float(hm["gap"]),
		"top_bar": float(hm["top_bar"]), "hud_radius": float(hm["hud_radius"]),
		"title_h": float(hm["title_h"]), "menu_h": float(hm["menu_h"]),
		"menu_center_y": float(hm["menu_center_y"]),
	}


func _hud_center_y() -> float:
	var m: Dictionary = _metrics()
	return float(m["menu_center_y"])


func _hud_vault_center() -> Vector2:
	## Persistent top-left Vault button (same position in every view).
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	return Vector2(float(m["margin"]) + r, _hud_center_y())


func _hud_levels_center() -> Vector2:
	## Level explorer button centred between Vault (left) and Restart (centre).
	return (_hud_vault_center() + _hud_restart_center()) * 0.5


func _hud_restart_center() -> Vector2:
	## Persistent top-centre Restart button in the level view.
	var m: Dictionary = _metrics()
	return Vector2(float(m["w"]) * 0.5, _hud_center_y())


func _hud_settings_center() -> Vector2:
	## Persistent top-right Settings button (same position in every view).
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	return Vector2(float(m["w"]) - float(m["margin"]) - r, _hud_center_y())


func _hud_about_center() -> Vector2:
	## About button centred between Restart (centre) and Settings (right).
	return (_hud_restart_center() + _hud_settings_center()) * 0.5


func _hud_vault_radius() -> float:
	var m: Dictionary = _metrics()
	return float(m["hud_radius"])


func _vault_door_center() -> Vector2:
	var m: Dictionary = _metrics()
	return Vector2(float(m["w"]) * 0.5, float(m["h"]) * 0.30)


func _vault_door_radius() -> float:
	var m: Dictionary = _metrics()
	return clampf(min(float(m["w"]), float(m["h"])) * 0.11, 48.0, 110.0)


func _win_next_center(panel: Rect2) -> Vector2:
	var assisted: bool = bool(result_breakdown.get("assisted", false))
	var y_frac: float = 0.835 if assisted else 0.78
	return Vector2(panel.get_center().x, panel.position.y + panel.size.y * y_frac)


func _win_next_radius(panel: Rect2) -> float:
	var layout: Dictionary = _panel_button_layout(panel)
	return float(layout["radius"]) * 0.78


func _win_next_rect(panel: Rect2) -> Rect2:
	var c: Vector2 = _win_next_center(panel)
	var r: float = _win_next_radius(panel)
	var half_w: float = clampf(panel.size.x * 0.25, r * 2.0, 180.0)
	var half_h: float = r * 1.08
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func _menu_settings_center() -> Vector2:
	return _hud_settings_center()


func _hud_button_rect(center: Vector2, radius: float) -> Rect2:
	return Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)


func _settings_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.78
	var panel_h: float = h * 0.70
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _settings_theme_button_rect(index: int) -> Rect2:
	## System on its own row, then Light/Dark, then C=64/ZX Spectrum.
	var panel: Rect2 = _settings_panel_rect()
	var side_pad: float = panel.size.x * 0.07
	var gap: float = panel.size.x * 0.035
	var total_w: float = panel.size.x - side_pad * 2.0
	var col_w: float = (total_w - gap) * 0.5
	var button_h: float = clampf(panel.size.y * 0.050, 34.0, 46.0)
	var row_gap: float = clampf(panel.size.y * 0.014, 8.0, 14.0)
	var top: float = panel.position.y + panel.size.y * 0.065
	var safe_index: int = clampi(index, 0, THEME_CHOICES.size() - 1)
	if safe_index == 0:
		return Rect2(panel.get_center().x - col_w * 0.5, top, col_w, button_h)
	var row: int = 1 if safe_index <= 2 else 2
	var col: int = 0 if safe_index % 2 == 1 else 1
	var x: float = panel.position.x + side_pad + float(col) * (col_w + gap)
	var y: float = top + float(row) * (button_h + row_gap)
	return Rect2(x, y, col_w, button_h)


func _settings_theme_button_center(index: int) -> Vector2:
	return _settings_theme_button_rect(index).get_center()


func _settings_theme_label_area() -> Rect2:
	var panel: Rect2 = _settings_panel_rect()
	return Rect2(panel.position.x + panel.size.x * 0.08, panel.position.y, panel.size.x * 0.84, panel.size.y)


func _settings_theme_label_y() -> float:
	var panel: Rect2 = _settings_panel_rect()
	return panel.position.y + panel.size.y * 0.045


func _settings_slider_track_rect(key: String) -> Rect2:
	var panel: Rect2 = _settings_panel_rect()
	var track_h: float = clampf(panel.size.y * 0.018, 8.0, 14.0)
	var frac: float = 0.350
	if key == "music":
		frac = 0.475
	elif key == "font":
		frac = 0.600
	var x: float = panel.position.x + panel.size.x * 0.12
	var track_w: float = panel.size.x * 0.76
	return Rect2(x, panel.position.y + panel.size.y * frac, track_w, track_h)


func _settings_slider_label_center_y(key: String) -> float:
	var panel: Rect2 = _settings_panel_rect()
	var frac: float = 0.295
	if key == "music":
		frac = 0.420
	elif key == "font":
		frac = 0.545
	return panel.position.y + panel.size.y * frac


func _settings_slider_thumb_radius() -> float:
	var panel: Rect2 = _settings_panel_rect()
	return clampf(panel.size.y * 0.028, 12.0, 22.0)


func _settings_slider_hit_rect(key: String) -> Rect2:
	var track: Rect2 = _settings_slider_track_rect(key)
	var r: float = _settings_slider_thumb_radius()
	var pad_y: float = maxf(r * 1.6, 26.0)
	var bottom_pad: float = pad_y
	if key == "font":
		bottom_pad = pad_y + Fonts.scaled(30)
	return Rect2(track.position.x - r, track.get_center().y - pad_y,
		track.size.x + r * 2.0, track.size.y + pad_y + bottom_pad)


func settings_slider_key_at(pos: Vector2) -> String:
	if _settings_slider_hit_rect("sound").has_point(pos):
		return "sound"
	if _settings_slider_hit_rect("music").has_point(pos):
		return "music"
	if _settings_slider_hit_rect("font").has_point(pos):
		return "font"
	return ""


func settings_slider_value_at(key: String, pos_x: float) -> int:
	var track: Rect2 = _settings_slider_track_rect(key)
	var ratio: float = (pos_x - track.position.x) / maxf(track.size.x, 1.0)
	if key == "font":
		return FontScale.index_from_ratio(ratio)
	return AudioSettings.level_from_ratio(ratio)


func _settings_toggle_radius() -> float:
	var panel: Rect2 = _settings_panel_rect()
	return clampf(min(panel.size.x, panel.size.y) * 0.17, 22.0, 42.0)


func _settings_auto_play_center() -> Vector2:
	var panel: Rect2 = _settings_panel_rect()
	return Vector2(panel.position.x + panel.size.x * 0.20, panel.position.y + panel.size.y * 0.725)


func _settings_weather_effects_center() -> Vector2:
	var panel: Rect2 = _settings_panel_rect()
	return Vector2(panel.position.x + panel.size.x * 0.50, panel.position.y + panel.size.y * 0.725)


func _settings_auto_resolve_center() -> Vector2:
	var panel: Rect2 = _settings_panel_rect()
	return Vector2(panel.position.x + panel.size.x * 0.80, panel.position.y + panel.size.y * 0.725)


func _settings_auto_play_label_area() -> Rect2:
	var panel: Rect2 = _settings_panel_rect()
	return Rect2(panel.position.x + panel.size.x * 0.04, panel.position.y, panel.size.x * 0.32, panel.size.y)


func _settings_weather_effects_label_area() -> Rect2:
	var panel: Rect2 = _settings_panel_rect()
	return Rect2(panel.position.x + panel.size.x * 0.34, panel.position.y, panel.size.x * 0.32, panel.size.y)


func _settings_auto_resolve_label_area() -> Rect2:
	var panel: Rect2 = _settings_panel_rect()
	return Rect2(panel.position.x + panel.size.x * 0.64, panel.position.y, panel.size.x * 0.32, panel.size.y)


func _settings_close_center() -> Vector2:
	var panel: Rect2 = _settings_panel_rect()
	return Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.90)


func _settings_close_rect() -> Rect2:
	var panel: Rect2 = _settings_panel_rect()
	var c: Vector2 = _settings_close_center()
	var half_w: float = clampf(panel.size.x * 0.17, 60.0, 130.0)
	var half_h: float = clampf(min(panel.size.x, panel.size.y) * 0.10, 22.0, 34.0)
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func _about_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.80
	var panel_h: float = h * 0.86
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _about_button_half_w() -> float:
	var panel: Rect2 = _about_panel_rect()
	return clampf(panel.size.x * 0.26, 80.0, 175.0)


func _about_button_half_h() -> float:
	var panel: Rect2 = _about_panel_rect()
	return clampf(min(panel.size.x, panel.size.y) * 0.075, 20.0, 32.0)


func _about_button_gap() -> float:
	var panel: Rect2 = _about_panel_rect()
	return clampf(panel.size.y * 0.016, 12.0, 20.0)


func _about_close_center() -> Vector2:
	var panel: Rect2 = _about_panel_rect()
	return Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.90)


func _about_godot_license_center() -> Vector2:
	## Stacked vertically above Close with a clear gap between the buttons.
	var close_c: Vector2 = _about_close_center()
	var step: float = _about_button_half_h() * 2.0 + _about_button_gap()
	return Vector2(close_c.x, close_c.y - step)


func _about_other_licenses_center() -> Vector2:
	## Credits sit above Godot License with a clear gap.
	var godot_c: Vector2 = _about_godot_license_center()
	var step: float = _about_button_half_h() * 2.0 + _about_button_gap()
	return Vector2(godot_c.x, godot_c.y - step)


func _about_other_licenses_rect() -> Rect2:
	var c: Vector2 = _about_other_licenses_center()
	var half_w: float = _about_button_half_w()
	var half_h: float = _about_button_half_h()
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func _about_godot_license_rect() -> Rect2:
	var c: Vector2 = _about_godot_license_center()
	var half_w: float = _about_button_half_w()
	var half_h: float = _about_button_half_h()
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func _about_close_rect() -> Rect2:
	var c: Vector2 = _about_close_center()
	var half_w: float = _about_button_half_w()
	var half_h: float = _about_button_half_h()
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func _about_license_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.86
	var panel_h: float = h * 0.78
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _about_license_scroll_rect() -> Rect2:
	var panel: Rect2 = _about_license_panel_rect()
	var pad: float = clampf(panel.size.x * 0.045, 16.0, 30.0)
	var top: float = panel.position.y + clampf(panel.size.y * 0.105, 54.0, 84.0)
	var close_rect: Rect2 = _about_license_close_rect()
	var bottom: float = close_rect.position.y - pad * 0.55
	return Rect2(panel.position.x + pad, top, panel.size.x - pad * 2.0, max(10.0, bottom - top))


func _about_license_close_rect() -> Rect2:
	var panel: Rect2 = _about_license_panel_rect()
	var c := Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.905)
	var half_w: float = clampf(panel.size.x * 0.20, 70.0, 150.0)
	var half_h: float = clampf(min(panel.size.x, panel.size.y) * 0.075, 20.0, 32.0)
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func _language_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.74
	var panel_h: float = h * 0.62
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _language_option_rect(index: int) -> Rect2:
	var panel: Rect2 = _language_panel_rect()
	var side_pad: float = panel.size.x * 0.09
	var row_h: float = panel.size.y * 0.12
	var row_gap: float = panel.size.y * 0.022
	var top: float = panel.position.y + panel.size.y * 0.18
	return Rect2(panel.position.x + side_pad,
		top + float(index) * (row_h + row_gap),
		panel.size.x - side_pad * 2.0, row_h)


func _language_option_center(index: int) -> Vector2:
	return _language_option_rect(index).get_center()


func _language_close_center() -> Vector2:
	var panel: Rect2 = _language_panel_rect()
	return Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.88)


func _language_close_rect() -> Rect2:
	var panel: Rect2 = _language_panel_rect()
	var c: Vector2 = _language_close_center()
	var half_w: float = clampf(panel.size.x * 0.17, 60.0, 130.0)
	var half_h: float = clampf(min(panel.size.x, panel.size.y) * 0.095, 20.0, 32.0)
	return Rect2(c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0)


func open_about_license(kind: String = LICENSE_KIND_OTHER) -> void:
	about_license_open = true
	about_license_kind = kind if kind == LICENSE_KIND_GODOT else LICENSE_KIND_OTHER
	_about_license_scroll = 0.0
	_about_license_read_emitted = false
	_license_scroll_kinetics.stop()
	set_process(true)
	queue_redraw()
	_mark_about_license_read_if_at_end()


func close_about_license() -> void:
	about_license_open = false
	_about_license_scroll = 0.0
	_about_license_read_emitted = false
	_license_scroll_kinetics.stop()
	set_process(false)
	queue_redraw()


func _license_text() -> String:
	return I18n.license_text(about_license_kind)


func _license_wrapped_lines(width: float, font_size: int) -> Array[String]:
	var lines: Array[String] = []
	var font: Font = Fonts.body()
	if font == null:
		return lines
	for paragraph in _license_text().split("\n"):
		if paragraph.strip_edges() == "":
			lines.append("")
			continue
		var current: String = ""
		for word in paragraph.split(" ", false):
			var trial: String = word if current == "" else current + " " + word
			if font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
				current = trial
			else:
				if current != "":
					lines.append(current)
				current = word
		if current != "":
			lines.append(current)
	return lines


func _license_link_spans_in_line(line: String) -> Array:
	var spans: Array = []
	var search_from: int = 0
	while search_from < line.length():
		var https_idx: int = line.find("https://", search_from)
		var http_idx: int = line.find("http://", search_from)
		var start: int = -1
		if https_idx >= 0 and http_idx >= 0:
			start = mini(https_idx, http_idx)
		elif https_idx >= 0:
			start = https_idx
		else:
			start = http_idx
		if start < 0:
			break
		var end: int = start
		while end < line.length():
			var ch: String = line.substr(end, 1)
			if ch == " " or ch == "\t" or ch == ")" or ch == "]" or ch == "," or ch == ";":
				break
			end += 1
		var url: String = line.substr(start, end - start)
		while url.ends_with(".") and end > start:
			url = url.substr(0, url.length() - 1)
			end -= 1
		if url.length() > 8:
			spans.append({"start": start, "end": end, "url": url})
		search_from = maxi(end, start + 1)
	return spans


func license_link_rects() -> Array:
	## Visible/total clickable license link rects in screen coordinates,
	## including the current scroll offset.
	var out: Array = []
	if not about_license_open:
		return out
	var font: Font = Fonts.body()
	if font == null:
		return out
	var scroll_rect: Rect2 = _about_license_scroll_rect()
	var font_size: int = Fonts.body_size()
	var line_step: float = float(font_size) * 1.35
	var lines: Array[String] = _license_wrapped_lines(scroll_rect.size.x - 16.0, font_size)
	var content_h: float = float(lines.size()) * line_step
	var max_scroll: float = maxf(0.0, content_h - scroll_rect.size.y)
	var scroll: float = clampf(_about_license_scroll, 0.0, max_scroll)
	for i in range(lines.size()):
		var line: String = lines[i]
		var top: float = scroll_rect.position.y - scroll + float(i) * line_step
		if top + line_step < scroll_rect.position.y or top > scroll_rect.end.y:
			continue
		var spans: Array = _license_link_spans_in_line(line)
		for span in spans:
			var start: int = int(span["start"])
			var end: int = int(span["end"])
			var prefix_w: float = font.get_string_size(line.substr(0, start),
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var link_w: float = font.get_string_size(line.substr(start, end - start),
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			out.append({
				"url": str(span["url"]),
				"rect": Rect2(scroll_rect.position.x + prefix_w, top, link_w, line_step),
			})
	return out


func license_link_at(pos: Vector2) -> String:
	if not about_license_open:
		return ""
	var scroll_rect: Rect2 = _about_license_scroll_rect()
	if not scroll_rect.has_point(pos):
		return ""
	for entry in license_link_rects():
		var rect: Rect2 = entry["rect"]
		if rect.grow_individual(8.0, 3.0, 8.0, 3.0).has_point(pos):
			return str(entry["url"])
	return ""


func _draw_license_line(font: Font, font_size: int, line: String, pos: Vector2, color: Color) -> void:
	var spans: Array = _license_link_spans_in_line(line)
	if spans.is_empty():
		draw_string(font, pos, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
		return
	var cursor: int = 0
	var x: float = pos.x
	for span in spans:
		var start: int = int(span["start"])
		var end: int = int(span["end"])
		if start > cursor:
			var segment: String = line.substr(cursor, start - cursor)
			draw_string(font, Vector2(x, pos.y), segment,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
			x += font.get_string_size(segment, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var link_text: String = line.substr(start, end - start)
		var link_w: float = font.get_string_size(link_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, Vector2(x, pos.y), link_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.ACCENT)
		var underline_y: float = pos.y + float(font_size) * 0.20
		draw_line(Vector2(x, underline_y), Vector2(x + link_w, underline_y),
			Palette.ACCENT, maxf(1.5, float(font_size) * 0.06), true)
		x += link_w
		cursor = end
	if cursor < line.length():
		draw_string(font, Vector2(x, pos.y), line.substr(cursor),
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _about_license_max_scroll() -> float:
	var scroll_rect: Rect2 = _about_license_scroll_rect()
	var lines: Array[String] = _license_wrapped_lines(scroll_rect.size.x - 16.0, Fonts.body_size())
	var line_step: float = float(Fonts.body_size()) * 1.35
	var content_h: float = float(lines.size()) * line_step
	return maxf(0.0, content_h - scroll_rect.size.y)


func _apply_about_license_scroll(value: float) -> void:
	if not about_license_open:
		return
	var next_value: float = clampf(value, 0.0, _about_license_max_scroll())
	if is_equal_approx(next_value, _about_license_scroll):
		return
	_about_license_scroll = next_value
	queue_redraw()
	_mark_about_license_read_if_at_end()


func scroll_about_license(delta_px: float) -> void:
	if not about_license_open:
		return
	_license_scroll_kinetics.stop()
	_apply_about_license_scroll(_about_license_scroll + delta_px)


func begin_about_license_drag(y: float, timestamp: float = -1.0) -> void:
	if not about_license_open:
		return
	_license_scroll_kinetics.begin_drag(y, timestamp)


func update_about_license_drag(delta_px: float, y: float, timestamp: float = -1.0) -> void:
	if not about_license_open:
		return
	_license_scroll_kinetics.update_drag(y, timestamp)
	_apply_about_license_scroll(_about_license_scroll + delta_px)


func end_about_license_drag(timestamp: float = -1.0) -> void:
	if not about_license_open:
		return
	_license_scroll_kinetics.end_drag(timestamp)


func _mark_about_license_read_if_at_end() -> void:
	if not about_license_open or _about_license_read_emitted:
		return
	if _about_license_scroll >= _about_license_max_scroll() - 0.5:
		_about_license_read_emitted = true
		about_license_read_to_end.emit(about_license_kind)


func _fail_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var margin: float = float(m["margin"])
	var top_bar: float = float(m["top_bar"])
	var panel_w: float = w - 2.0 * (margin + w * 0.04)
	var panel_h: float = h * 0.16 - 4.0
	return Rect2(margin + w * 0.04, top_bar + margin * 0.25 + 4.0, panel_w, panel_h)


func _fail_restart_radius() -> float:
	var panel: Rect2 = _fail_panel_rect()
	var hud_r: float = float(_metrics()["hud_radius"])
	var panel_r: float = minf(panel.size.y * 0.20, panel.size.x * 0.085)
	return maxf(panel_r, hud_r * 1.35)


func _fail_restart_center() -> Vector2:
	var panel: Rect2 = _fail_panel_rect()
	return Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.69)


func _win_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.84
	var panel_h: float = h * 0.56
	return Rect2((w - panel_w) * 0.5, h * 0.30, panel_w, panel_h)


func _confirm_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.78
	var panel_h: float = h * 0.30
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _confirm_vault_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var panel_w: float = w * 0.82
	var panel_h: float = h * 0.34
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _panel_button_layout(panel: Rect2) -> Dictionary:
	var r: float = clampf(min(panel.size.x, panel.size.y) * 0.17, 20.0, 36.0)
	var y: float = panel.end.y - panel.size.y * 0.22
	var left_c := Vector2(panel.position.x + panel.size.x * 0.27, y)
	var right_c := Vector2(panel.position.x + panel.size.x * 0.73, y)
	var half_w: float = panel.size.x * 0.21
	var half_h: float = r * 1.05
	return {
		"radius": r,
		"left_center": left_c,
		"right_center": right_c,
		"left_rect": Rect2(left_c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0),
		"right_rect": Rect2(right_c - Vector2(half_w, half_h), Vector2(half_w, half_h) * 2.0),
	}


func _menu_play_center() -> Vector2:
	return size * 0.5


func _menu_play_radius() -> float:
	return clampf(min(size.x, size.y) * 0.17, 48.0, 110.0)


func _hud_action_at(pos: Vector2) -> String:
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	if _hud_button_rect(_hud_vault_center(), _hud_vault_radius() * 1.2).has_point(pos):
		return "vault"
	if _hud_button_rect(_hud_levels_center(), r * 1.2).has_point(pos):
		return "levels"
	if _hud_button_rect(_hud_restart_center(), r * 1.2).has_point(pos):
		return "restart"
	if _hud_button_rect(_hud_about_center(), r * 1.2).has_point(pos):
		return "about"
	if _hud_button_rect(_hud_settings_center(), r * 1.2).has_point(pos):
		return "settings"
	if AppHeader.title_hit_rect(size).has_point(pos):
		return "home"
	return ""


func button_at(pos: Vector2) -> String:
	match mode:
		UI.READY, UI.RESOLVING, UI.AUTO_FINISHING:
			# Top-bar controls stay tappable during cascades/animations.
			var hud: String = _hud_action_at(pos)
			if hud != "":
				return hud
		UI.WON:
			var hud_won: String = _hud_action_at(pos)
			if hud_won != "":
				return hud_won
			var win_panel: Rect2 = _win_panel_rect()
			if next_available and _win_next_rect(win_panel).grow(4.0).has_point(pos):
				return "next"
		UI.DEADLOCK_LOSS, UI.DOOMED_LOSS:
			var hud_fail: String = _hud_action_at(pos)
			if hud_fail != "":
				return hud_fail
			if _hud_button_rect(_fail_restart_center(), _fail_restart_radius() * 1.2).has_point(pos):
				return "restart"
		UI.CONFIRM_FORFEIT:
			if modal_hud_enabled:
				var hud_mode_confirm: String = _hud_action_at(pos)
				if hud_mode_confirm != "":
					return hud_mode_confirm
			var confirm_panel: Rect2 = _confirm_panel_rect()
			var layout3: Dictionary = _panel_button_layout(confirm_panel)
			if (layout3["left_rect"] as Rect2).has_point(pos):
				return "cancel"
			if (layout3["right_rect"] as Rect2).has_point(pos):
				return "forfeit"
			if not confirm_panel.has_point(pos):
				return "cancel"
			return ""
		UI.CONFIRM_VAULT:
			if modal_hud_enabled:
				var hud_mode_vault: String = _hud_action_at(pos)
				if hud_mode_vault != "":
					return hud_mode_vault
			var vault_confirm_panel: Rect2 = _confirm_vault_panel_rect()
			var layout4: Dictionary = _panel_button_layout(vault_confirm_panel)
			if (layout4["left_rect"] as Rect2).has_point(pos):
				return "cancel_vault"
			if (layout4["right_rect"] as Rect2).has_point(pos):
				return "confirm_vault"
			if not vault_confirm_panel.has_point(pos):
				return "cancel_vault"
			return ""
		UI.MENU:
			var m2: Dictionary = _metrics()
			var hr: float = float(m2["hud_radius"])
			if AppHeader.title_hit_rect(size).has_point(pos):
				return "home"
			if _hud_button_rect(_hud_about_center(), hr * 1.2).has_point(pos):
				return "about"
			if _hud_button_rect(_menu_settings_center(), hr * 1.2).has_point(pos):
				return "settings"
			var c: Vector2 = _menu_play_center()
			var r2: float = _menu_play_radius() * 1.2
			if Rect2(c - Vector2(r2, r2), Vector2(r2, r2) * 2.0).has_point(pos):
				return "play"
		UI.SETTINGS:
			if modal_hud_enabled:
				var hud_mode_settings: String = _hud_action_at(pos)
				if hud_mode_settings != "":
					return hud_mode_settings
			var settings_panel: Rect2 = _settings_panel_rect()
			for i in range(THEME_CHOICES.size()):
				if _settings_theme_button_rect(i).grow(3.0).has_point(pos):
					return "settings_theme_" + THEME_CHOICES[i]
			var slider_key: String = settings_slider_key_at(pos)
			if slider_key == "sound":
				return "settings_sound"
			if slider_key == "music":
				return "settings_music"
			if slider_key == "font":
				return "settings_font_size"
			var toggle_r: float = _settings_toggle_radius() * 1.25
			if _hud_button_rect(_settings_auto_play_center(), toggle_r).has_point(pos):
				return "settings_auto_play"
			if _hud_button_rect(_settings_weather_effects_center(), toggle_r).has_point(pos):
				return "settings_weather_effects"
			if _hud_button_rect(_settings_auto_resolve_center(), toggle_r).has_point(pos):
				return "settings_auto_resolve"
			if _settings_close_rect().has_point(pos):
				return "settings_close"
			if not settings_panel.has_point(pos):
				return "settings_close"
			return ""
		UI.LANGUAGE:
			for i in range(I18n.LANGUAGES.size()):
				if _language_option_rect(i).grow(2.0).has_point(pos):
					return "language_" + I18n.LANGUAGES[i]
			if _language_close_rect().has_point(pos):
				return "language_close"
			if not _language_panel_rect().has_point(pos):
				return "language_close"
			return ""
		UI.ABOUT:
			if about_license_open:
				if _about_license_close_rect().has_point(pos):
					return "about_license_close"
				if not _about_license_panel_rect().has_point(pos):
					return "about_license_close"
				return ""
			var about_panel: Rect2 = _about_panel_rect()
			if _about_godot_license_rect().has_point(pos):
				return "about_godot_license"
			if _about_other_licenses_rect().has_point(pos):
				return "about_other_licenses"
			if _about_close_rect().has_point(pos):
				return "about_close"
			if not about_panel.has_point(pos):
				return "about_close"
			return ""
	return ""


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	match mode:
		UI.MENU:
			_draw_menu()
		UI.READY:
			_draw_hud(true)
			_draw_frank_quip()
		UI.RESOLVING, UI.AUTO_FINISHING:
			_draw_hud(true)
		UI.WON:
			if not demo_mode:
				_draw_win()
			_draw_hud(true)
		UI.DEADLOCK_LOSS, UI.DOOMED_LOSS:
			_draw_fail()
			_draw_hud(true)
		UI.CONFIRM_FORFEIT:
			_draw_confirm()
			if modal_hud_enabled:
				_draw_hud(true)
		UI.CONFIRM_VAULT:
			_draw_confirm_vault()
			if modal_hud_enabled:
				_draw_hud(true)
		UI.SETTINGS:
			_draw_settings()
			if modal_hud_enabled:
				_draw_hud(true)
		UI.ABOUT:
			_draw_about()
		UI.LANGUAGE:
			_draw_language()
		UI.VAULTING:
			_draw_vaulting()


func _draw_menu() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	AppHeader.draw_title(self, size)
	var c: Vector2 = _menu_play_center()
	var r: float = _menu_play_radius()
	_draw_box(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), Palette.PANEL, Palette.BORDER, int(r * 0.45), 3)
	_draw_play_icon(c + Vector2(r * 0.08, 0.0), r * 0.42, Palette.WHITE)
	var m: Dictionary = _metrics()
	_draw_icon_button(_hud_about_center(), float(m["hud_radius"]), "about", 1.0)
	_draw_icon_button(_menu_settings_center(), float(m["hud_radius"]), "settings", 1.0)


func _draw_hud(active: bool) -> void:
	var m: Dictionary = _metrics()
	var r: float = float(m["hud_radius"])
	var alpha: float = 1.0 if active else 0.28
	AppHeader.draw_title(self, size)
	_draw_vault_button(_hud_vault_center(), _hud_vault_radius(), alpha, true)
	_draw_icon_button(_hud_levels_center(), r, "levels", alpha)
	_draw_icon_button(_hud_restart_center(), r, "restart", alpha)
	_draw_icon_button(_hud_about_center(), r, "about", alpha)
	_draw_icon_button(_hud_settings_center(), r, "settings", alpha)


func _draw_fail() -> void:
	var panel: Rect2 = _fail_panel_rect()
	_draw_box(panel, Palette.alpha(Palette.PANEL, 0.97), Palette.WHITE, 16, 3)
	var font: Font = Fonts.heading()
	if font != null:
		var fail_text: String = I18n.t(UiText.OUT_OF_MOVES)
		var text_size: int = Fonts.scaled(int(clampf(panel.size.y * 0.115, 22.0, 34.0)))
		var text_w: float = font.get_string_size(fail_text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
		draw_string(font,
			Vector2(panel.get_center().x - text_w * 0.5, panel.position.y + panel.size.y * 0.34 + float(text_size) * 0.34),
			fail_text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, Palette.WHITE)
	_draw_icon_button(_fail_restart_center(), _fail_restart_radius(), "restart", 1.0)


func _draw_confirm() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55), true)
	var panel: Rect2 = _confirm_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 18, 3)
	var icon_center := Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.27)
	_draw_warning_icon(icon_center, min(panel.size.y * 0.12, panel.size.x * 0.07), Palette.WHITE)
	_draw_centered_panel_text(I18n.t(UiText.LEAVE_TITLE), Rect2(panel.position.x + panel.size.x * 0.08, panel.position.y, panel.size.x * 0.84, panel.size.y), panel.position.y + panel.size.y * 0.50, Fonts.heading_size())
	var layout: Dictionary = _panel_button_layout(panel)
	_draw_text_button(layout["left_rect"], I18n.t(UiText.COMMON_CANCEL))
	_draw_text_button(layout["right_rect"], I18n.t(UiText.LEAVE_FORFEIT))


func _draw_confirm_vault() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55), true)
	var panel: Rect2 = _confirm_vault_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 18, 3)
	var icon_center := Vector2(panel.get_center().x, panel.position.y + panel.size.y * 0.24)
	var icon_side: float = min(panel.size.y * 0.18, panel.size.x * 0.14)
	AssetArt.draw_fit(self, AssetArt.VAULT_DOOR, Rect2(icon_center - Vector2(icon_side, icon_side) * 0.5, Vector2(icon_side, icon_side)))
	var font: Font = Fonts.body()
	if font != null:
		var font_size: int = Fonts.body_size()
		var text: String = I18n.t(UiText.VAULT_WARNING)
		draw_multiline_string(font,
			Vector2(panel.position.x + panel.size.x * 0.12, panel.position.y + panel.size.y * 0.46),
			text, HORIZONTAL_ALIGNMENT_CENTER, panel.size.x * 0.76, font_size, 2, Palette.WHITE)
	var layout: Dictionary = _panel_button_layout(panel)
	_draw_text_button(layout["left_rect"], I18n.t(UiText.COMMON_CANCEL))
	_draw_text_button(layout["right_rect"], I18n.t(UiText.VAULT_ENTER))


func _draw_centered_panel_text(text: String, area: Rect2, y: float, font_size: int, heading: bool = true) -> void:
	var font: Font = Fonts.heading() if heading else Fonts.body()
	if font == null:
		return
	draw_string(font, Vector2(area.position.x, y),
		text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x, font_size, Palette.WHITE)


func _draw_text_button(rect: Rect2, label: String) -> void:
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.BORDER, int(clampf(rect.size.y * 0.28, 10.0, 24.0)), 2)
	var font: Font = Fonts.heading()
	if font == null:
		return
	var font_size: int = Fonts.heading_size()
	var text_size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(font, Vector2(rect.get_center().x - text_size.x * 0.5, rect.get_center().y + text_size.y * 0.32),
		label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _draw_win() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.58), true)
	var panel: Rect2 = _win_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 20, 3)
	var bd: Dictionary = result_breakdown
	if bd.is_empty():
		bd = {
			"baseScore": placeholder_score, "elapsedMs": elapsed_ms, "timeLoss": 0,
			"cleanScore": placeholder_score, "hintCalls": 0, "hintTotalPenalty": 0,
			"finalScore": placeholder_score, "assisted": false,
		}
	var body_font: Font = Fonts.body()
	var heading_font: Font = Fonts.heading()
	var text_color: Color = Palette.WHITE
	var cx: float = panel.get_center().x
	var total_score: int = int(bd.get("finalScore", placeholder_score))
	var assisted: bool = bool(bd.get("assisted", false))
	var hint_calls: int = int(bd.get("hintCalls", 0))
	# Assisted Frank badge (portrait + call count), top-left inside the panel.
	if assisted:
		var badge_h: float = min(panel.size.y * 0.085, panel.size.x * 0.10)
		var badge_w: float = badge_h * 0.75
		var badge_rect := Rect2(
			panel.position.x + panel.size.x * 0.07,
			panel.position.y + panel.size.y * 0.035,
			badge_w,
			badge_h
		)
		AssetArt.draw_fit(self, AssetArt.FRANK_PORTRAIT, badge_rect)
		if heading_font != null:
			var badge_text: String = "×" + str(max(1, hint_calls))
			var badge_font: int = Fonts.heading_size()
			draw_string(heading_font, Vector2(badge_rect.end.x + panel.size.x * 0.025, badge_rect.get_center().y + badge_font * 0.34),
				badge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, badge_font, text_color)
	# Top row: final total (star icon + big number).
	var total_font: int = Fonts.scaled(int(clampf(panel.size.y * 0.115, 26.0, 62.0)))
	var star_r: float = min(panel.size.y * 0.070, panel.size.x * 0.080)
	var total_text: String = str(total_score)
	var total_w: float = 0.0
	if body_font != null:
		total_w = body_font.get_string_size(total_text, HORIZONTAL_ALIGNMENT_LEFT, -1, total_font).x
	var group_w: float = star_r * 2.0 + total_font * 0.35 + total_w
	var total_y: float = panel.position.y + panel.size.y * 0.165
	var star_x: float = cx - group_w * 0.5 + star_r
	_draw_star_icon(Vector2(star_x, total_y), star_r, Palette.GOLD)
	if body_font != null:
		draw_string(body_font, Vector2(star_x + star_r * 1.35, total_y + total_font * 0.35), total_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, total_font, text_color)
	# Word/number score breakdown rows (time penalty only; elapsed seconds omitted).
	var rows: Array = [
		{"label": I18n.t(UiText.SCORE_TARGET), "value": str(int(bd.get("baseScore", 0))), "negative": false},
		{"label": I18n.t(UiText.SCORE_TIMER), "value": str(int(bd.get("timeLoss", 0))), "negative": true},
	]
	if assisted:
		rows.append({"label": "Frank", "value": str(int(bd.get("hintTotalPenalty", 0))), "negative": true})
	var row_font: int = Fonts.body_size() * 1.5
	var row_start: float = panel.position.y + panel.size.y * 0.305
	var row_step: float = panel.size.y * (0.078 if assisted else 0.092)
	var center_gap: float = float(row_font) * 0.45
	var label_right_x: float = cx - center_gap * 0.5
	var value_left_x: float = cx + center_gap * 0.5
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		var row_y: float = row_start + row_step * float(i)
		var baseline: float = row_y + float(row_font) * 0.34
		if heading_font != null:
			var label_text: String = str(row["label"])
			var label_w: float = heading_font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, row_font).x
			draw_string(heading_font, Vector2(label_right_x - label_w, baseline), label_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, row_font, text_color)
		if body_font != null:
			var value_text: String = str(row["value"])
			if bool(row.get("negative", false)):
				value_text = "-" + value_text
			draw_string(body_font, Vector2(value_left_x, baseline), value_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, row_font, text_color)
	if next_available:
		_draw_win_next_button(panel)


func _draw_win_next_button(panel: Rect2) -> void:
	var rect: Rect2 = _win_next_rect(panel)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.BORDER, int(clampf(rect.size.y * 0.28, 10.0, 24.0)), 2)
	var font: Font = Fonts.heading()
	if font == null:
		return
	var label: String = I18n.t(UiText.NEXT_LEVEL)
	var font_size: int = Fonts.heading_size()
	var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var glyph_r: float = clampf(rect.size.y * 0.22, 7.0, 14.0)
	var gap: float = font_size * 0.35
	var glyph_w: float = glyph_r * 1.65
	var total_w: float = ts.x + gap + glyph_w
	var start_x: float = rect.get_center().x - total_w * 0.5
	draw_string(font, Vector2(start_x, rect.get_center().y + ts.y * 0.32), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)
	var glyph_c := Vector2(start_x + ts.x + gap + glyph_w * 0.5, rect.get_center().y)
	_draw_play_icon(glyph_c, glyph_r, Palette.WHITE)


func _draw_breakdown_icon(c: Vector2, r: float, kind: String, color: Color) -> void:
	match kind:
		"base":
			IconArt.draw(self, c, r * 1.65, "medal", color)
		"timeloss":
			_draw_clock_icon(c, r * 0.92, color)
			draw_line(c + Vector2(r * 0.55, r * 0.55), c + Vector2(r * 1.05, r * 1.05), Palette.PANEL, max(3.0, r * 0.42), false)
			draw_line(c + Vector2(r * 0.55, r * 0.55), c + Vector2(r * 1.05, r * 1.05), color, max(1.8, r * 0.18), true)
		"clean":
			IconArt.draw(self, c, r * 1.65, "check_circle", color)
		"frank":
			FrankArt.draw_bunny_face(self, c + Vector2(0.0, r * 0.30), r * 0.68, color)
		_:
			draw_circle(c, r * 0.55, color)


func _wrap_frank_quip_lines(font: Font, text: String, font_size: int, max_width: float) -> Array[String]:
	var lines: Array[String] = []
	if font == null or text == "":
		return lines
	for paragraph in text.split("\n"):
		var current: String = ""
		for word in paragraph.split(" ", false):
			var trial: String = word if current == "" else current + " " + word
			if font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
				current = trial
				continue
			if current != "":
				lines.append(current)
			current = word
			while font.get_string_size(current, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width and current.length() > 1:
				var cut: int = current.length() - 1
				while cut > 1 and font.get_string_size(current.substr(0, cut),
						HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width:
					cut -= 1
				lines.append(current.substr(0, cut))
				current = current.substr(cut)
		if current != "":
			lines.append(current)
	return lines


func frank_quip_metrics() -> Dictionary:
	## Computes a bubble that grows/shrinks with the wrapped quip content
	## (width, height, portrait and text area), so longer German/Spanish quips
	## never get clipped by a fixed two-line box.
	var m: Dictionary = _metrics()
	var w: float = maxf(1.0, float(m["w"]))
	var h: float = maxf(1.0, float(m["h"]))
	var margin: float = float(m["margin"])
	var top_bar: float = float(m["top_bar"])
	var font: Font = Fonts.heading()
	var font_size: int = Fonts.scaled(int(clampf(h * 0.020, 26.0, 32.0)))
	var line_step: float = float(font_size) * 1.25
	var base_h: float = clampf(h * 0.085, 58.0, 126.0)
	var pad: float = clampf(h * 0.012, 10.0, 18.0)
	var text: String = frank_quip
	var single_w: float = 0.0
	if font != null and text != "":
		single_w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var init_ppad: float = base_h * 0.055
	var init_ph: float = maxf(1.0, base_h - init_ppad * 2.0)
	var init_pw: float = init_ph * 0.75
	var init_overhead: float = init_ppad * 1.8 + init_pw + init_ppad * 1.6 + init_ppad * 1.6
	var bubble_w: float = clampf(init_overhead + single_w, w * 0.66, w * 0.90)
	var bubble_h: float = base_h
	var lines: Array[String] = []
	var text_w: float = maxf(40.0, bubble_w - init_overhead)
	for _iter in range(8):
		var portrait_pad: float = bubble_h * 0.055
		var portrait_h: float = maxf(1.0, bubble_h - portrait_pad * 2.0)
		var portrait_w: float = portrait_h * 0.75
		text_w = maxf(40.0, bubble_w - (portrait_pad * 1.8 + portrait_w + portrait_pad * 1.6 + portrait_pad * 1.6))
		lines = _wrap_frank_quip_lines(font, text, font_size, text_w)
		var needed_h: float = maxf(base_h, float(lines.size()) * line_step * 1.08 + pad * 1.2)
		if absf(needed_h - bubble_h) < 0.25:
			bubble_h = needed_h
			break
		bubble_h = needed_h
	var bubble := Rect2((w - bubble_w) * 0.5, top_bar + margin * 0.35, bubble_w, bubble_h)
	var portrait_pad_final: float = bubble_h * 0.055
	var portrait_h_final: float = maxf(1.0, bubble_h - portrait_pad_final * 2.0)
	var portrait_w_final: float = portrait_h_final * 0.75
	var portrait_rect := Rect2(
		bubble.position.x + portrait_pad_final * 1.8,
		bubble.position.y + portrait_pad_final,
		portrait_w_final,
		portrait_h_final
	)
	var text_x: float = portrait_rect.end.x + portrait_pad_final * 1.6
	var text_rect := Rect2(
		text_x,
		bubble.position.y + portrait_pad_final,
		maxf(1.0, bubble.end.x - text_x - portrait_pad_final * 1.6),
		maxf(1.0, bubble.size.y - portrait_pad_final * 2.0)
	)
	lines = _wrap_frank_quip_lines(font, text, font_size, text_rect.size.x)
	return {
		"bubble_rect": bubble,
		"portrait_rect": portrait_rect,
		"text_rect": text_rect,
		"font": font,
		"font_size": font_size,
		"line_step": line_step,
		"lines": lines,
	}


func _draw_frank_quip() -> void:
	if not frank_visible:
		return
	var metrics: Dictionary = frank_quip_metrics()
	var bubble: Rect2 = metrics["bubble_rect"]
	var pop: float = clampf(frank_progress, 0.0, 1.0)
	var scale_pop: float = 0.82 + 0.18 * pop
	var center: Vector2 = bubble.get_center()
	draw_set_transform(center * (1.0 - scale_pop), 0.0, Vector2(scale_pop, scale_pop))
	_draw_box(bubble, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.WHITE,
		int(clampf(bubble.size.y * 0.28, 10.0, 26.0)), 2)
	AssetArt.draw_fit(self, AssetArt.FRANK_PORTRAIT, metrics["portrait_rect"])
	var font: Font = metrics["font"]
	var lines: Array = metrics["lines"]
	if font != null and not lines.is_empty():
		var font_size: int = int(metrics["font_size"])
		var line_step: float = float(metrics["line_step"])
		var text_rect: Rect2 = metrics["text_rect"]
		var total_h: float = float(lines.size()) * line_step
		var first_center: float = text_rect.get_center().y - total_h * 0.5 + line_step * 0.5
		for i in range(lines.size()):
			var line_center: float = first_center + float(i) * line_step
			var baseline: float = Fonts.centered_baseline(font, font_size, line_center)
			draw_string(font, Vector2(text_rect.position.x, baseline), str(lines[i]),
				HORIZONTAL_ALIGNMENT_CENTER, text_rect.size.x, font_size, Palette.WHITE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_vaulting() -> void:
	# Suction rings converge on the on-board vault-door image (drawn by
	# BoardView and used as the suction target); no overlay vault icon.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.14), true)
	var c: Vector2 = _vault_door_center()
	var r: float = _vault_door_radius()
	if vault_target_rect.size.x > 0.0 and vault_target_rect.size.y > 0.0:
		c = vault_target_rect.get_center()
		r = min(vault_target_rect.size.x, vault_target_rect.size.y) * 0.5
	for ring in range(3):
		var phase: float = fposmod(vault_progress * 1.6 + float(ring) / 3.0, 1.0)
		var rr: float = r * (1.12 + phase * 0.72)
		var alpha: float = (1.0 - phase) * 0.50
		draw_arc(c, rr, 0.0, TAU, 36, Palette.alpha(Palette.WHITE, alpha), 2.5, true)


func _draw_vault_button(center: Vector2, radius: float, alpha: float, _available: bool) -> void:
	var effective_alpha: float = alpha
	var rect: Rect2 = Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95 * effective_alpha), Palette.alpha(Palette.BORDER, effective_alpha), int(radius * 0.40), 2)
	IconArt.draw_button_icon(self, center, radius, "vault", Palette.alpha(Palette.WHITE, effective_alpha))
	if vault_count > 0:
		var badge_c: Vector2 = center + Vector2(radius * 0.70, -radius * 0.70)
		var badge_r: float = max(9.0, radius * 0.42)
		draw_circle(badge_c, badge_r, Palette.WHITE)
		var font: Font = Fonts.heading()
		if font != null:
			var font_size: int = Fonts.scaled(int(max(12.0, badge_r * 1.25)))
			var text: String = str(vault_count)
			var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			draw_string(font, badge_c + Vector2(-text_size.x * 0.5, text_size.y * 0.32), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.BACKGROUND)


func _draw_vault_icon(c: Vector2, r: float, color: Color, _open_amount: float) -> void:
	IconArt.draw(self, c, r * 1.85, "vault", color)


func _draw_settings() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55), true)
	var panel: Rect2 = _settings_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 18, 3)
	var body: int = Fonts.heading_size()
	_draw_centered_panel_text(I18n.t(UiText.SETTINGS_THEME), _settings_theme_label_area(), _settings_theme_label_y(), body)
	for i in range(THEME_CHOICES.size()):
		var theme_id: String = THEME_CHOICES[i]
		_draw_theme_button(_settings_theme_button_rect(i), I18n.t(str(THEME_TEXT_KEYS.get(theme_id, theme_id))), theme_id == settings_theme)
	_draw_volume_slider("sound", I18n.t(UiText.SOUND), settings_sound_volume)
	_draw_volume_slider("music", I18n.t(UiText.MUSIC), settings_music_volume)
	_draw_font_scale_slider()
	var tr: float = _settings_toggle_radius()
	var auto_c: Vector2 = _settings_auto_play_center()
	var weather_c: Vector2 = _settings_weather_effects_center()
	var auto_resolve_c: Vector2 = _settings_auto_resolve_center()
	_draw_toggle_button(auto_c, tr, "auto", settings_auto_play)
	_draw_toggle_button(weather_c, tr, "weather", settings_weather_effects)
	_draw_toggle_button(auto_resolve_c, tr, "auto_resolve", settings_auto_resolve)
	var label_y: float = auto_c.y + tr + 30.0
	_draw_fitted_centered_text(I18n.t(UiText.AUTO_PLAY), _settings_auto_play_label_area(), label_y, body, 14)
	_draw_fitted_centered_text(I18n.t(UiText.AUTO_PLAY_IDLE), _settings_auto_play_label_area(), label_y + float(body) * 1.18, body, 12)
	_draw_fitted_centered_text(I18n.t(UiText.WEATHER_EFFECTS), _settings_weather_effects_label_area(), label_y, body, 14)
	_draw_fitted_centered_text(I18n.t(UiText.AUTO_RESOLVE), _settings_auto_resolve_label_area(), label_y, body, 12)
	_draw_text_button(_settings_close_rect(), I18n.t(UiText.COMMON_CLOSE))


func _draw_fitted_centered_text(text: String, area: Rect2, y: float, size_px: int, min_size_px: int) -> void:
	var font: Font = Fonts.heading()
	if font == null:
		return
	var lines: PackedStringArray = text.split("\n")
	var font_size: int = maxi(min_size_px, size_px)
	while font_size > min_size_px:
		var fits: bool = true
		for raw_line in lines:
			if font.get_string_size(str(raw_line), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > area.size.x - 8.0:
				fits = false
				break
		if fits:
			break
		font_size -= 1
	var line_step: float = float(size_px) * 1.18
	for i in range(lines.size()):
		var line: String = str(lines[i])
		var text_w: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, Vector2(area.get_center().x - text_w * 0.5, y + float(i) * line_step), line,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _draw_volume_slider(key: String, label: String, value: int) -> void:
	var panel: Rect2 = _settings_panel_rect()
	var track: Rect2 = _settings_slider_track_rect(key)
	var label_cy: float = _settings_slider_label_center_y(key)
	var font: Font = Fonts.heading()
	var body: int = Fonts.heading_size()
	var icon_r: float = clampf(panel.size.y * 0.017, 8.0, 12.0)
	var icon_c := Vector2(track.position.x + icon_r, label_cy)
	var icon_color: Color = Palette.WHITE if value > 0 else Palette.alpha(Palette.WHITE, 0.55)
	if key == "sound":
		_draw_speaker_icon(icon_c, icon_r * 1.2, icon_color)
	else:
		_draw_music_icon(icon_c, icon_r * 1.2, icon_color)
	if font != null:
		var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, body)
		draw_string(font, Vector2(track.position.x + icon_r * 2.6, label_cy + ts.y * 0.32),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, body, Palette.WHITE)
		var pct_text: String = str(value) + "%"
		var pct_size: Vector2 = font.get_string_size(pct_text, HORIZONTAL_ALIGNMENT_LEFT, -1, body)
		draw_string(font, Vector2(track.end.x - pct_size.x, label_cy + pct_size.y * 0.32),
			pct_text, HORIZONTAL_ALIGNMENT_LEFT, -1, body, Palette.WHITE)
	_draw_slider_track(track, float(value) / 100.0, AudioSettings.VOLUME_LEVELS.size())


func _draw_font_scale_slider() -> void:
	var track: Rect2 = _settings_slider_track_rect("font")
	var label_cy: float = _settings_slider_label_center_y("font")
	var font: Font = Fonts.heading()
	var body: int = Fonts.heading_size()
	var index: int = clampi(settings_font_scale_index, 0, FontScale.VALUES.size() - 1)
	if font != null:
		var label: String = I18n.t(UiText.FONT_SIZE)
		var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, body)
		draw_string(font, Vector2(track.position.x, label_cy + ts.y * 0.32),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, body, Palette.WHITE)
		var current: String = FontScale.label_for_index(index)
		var cw: Vector2 = font.get_string_size(current, HORIZONTAL_ALIGNMENT_LEFT, -1, body)
		draw_string(font, Vector2(track.end.x - cw.x, label_cy + cw.y * 0.32),
			current, HORIZONTAL_ALIGNMENT_LEFT, -1, body, Palette.WHITE)
	var ratio: float = FontScale.ratio_for_index(index)
	_draw_slider_track(track, ratio, FontScale.VALUES.size())
	if font != null:
		var tick_size: int = Fonts.scaled(13)
		for i in range(FontScale.LABELS.size()):
			var tx: float = track.position.x + track.size.x * FontScale.ratio_for_index(i)
			var text: String = FontScale.label_for_index(i)
			var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, tick_size).x
			draw_string(font,
				Vector2(tx - tw * 0.5, track.end.y + Fonts.scaled(22)),
				text, HORIZONTAL_ALIGNMENT_LEFT, -1, tick_size,
				Palette.alpha(Palette.WHITE, 0.88 if i == index else 0.62))


func _draw_slider_track(track: Rect2, ratio: float, tick_count: int) -> void:
	_draw_box(track, Palette.BACKGROUND, Palette.BORDER, int(track.size.y * 0.5), 1)
	if ratio > 0.0:
		var fill_w: float = maxf(track.size.y, track.size.x * ratio)
		_draw_box(Rect2(track.position.x, track.position.y, fill_w, track.size.y),
			Palette.ACCENT, Palette.ACCENT, int(track.size.y * 0.5), 0)
	var last_tick: int = max(1, tick_count - 1)
	for i in range(tick_count):
		var tx: float = track.position.x + track.size.x * (float(i) / float(last_tick))
		draw_line(Vector2(tx, track.end.y + 4.0), Vector2(tx, track.end.y + 8.0),
			Palette.alpha(Palette.BORDER, 0.8), 2.0)
	var thumb_r: float = _settings_slider_thumb_radius()
	var thumb_c := Vector2(track.position.x + track.size.x * clampf(ratio, 0.0, 1.0), track.get_center().y)
	draw_circle(thumb_c, thumb_r, Palette.PANEL_LIGHT)
	draw_arc(thumb_c, thumb_r, 0.0, TAU, 28, Palette.WHITE, 2.5, true)
	draw_circle(thumb_c, thumb_r * 0.34, Palette.ACCENT)


func _draw_theme_button(rect: Rect2, label: String, selected: bool) -> void:
	var fill: Color = Palette.PANEL_LIGHT if selected else Palette.PANEL
	var border: Color = Palette.ACCENT if selected else Palette.BORDER
	if not Palette.is_retro():
		fill = Palette.alpha(Palette.ACCENT, 0.22) if selected else Palette.alpha(Palette.PANEL, 0.72)
	_draw_box(rect, fill, border, int(clampf(rect.size.y * 0.30, 10.0, 20.0)), 3 if selected else 2)
	var font: Font = Fonts.heading()
	if font == null:
		return
	var font_size: int = Fonts.fit_size(font, label, Fonts.BASE_BODY_SIZE, rect.size.x - 14.0, 14)
	var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(font, Vector2(rect.get_center().x - ts.x * 0.5, rect.get_center().y + ts.y * 0.32),
		label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _draw_about() -> void:
	if about_license_open:
		_draw_about_license()
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.60), true)
	var panel: Rect2 = _about_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 20, 3)
	var title_area := Rect2(panel.position.x, panel.position.y, panel.size.x, panel.size.y)
	var content_w: float = panel.size.x * 0.52
	var godot_h: float = content_w * 0.50
	var title_font: int = Fonts.scaled(34)
	var title_h: float = float(title_font) * 1.15
	var body_h: float = float(Fonts.body_size()) * 1.15
	var button_half_h: float = _about_button_half_h()
	var area_top: float = panel.position.y + panel.size.y * 0.035
	var area_bottom: float = _about_other_licenses_center().y - button_half_h - panel.size.y * 0.02
	var dedication_gap: float = 8.0
	var dedication_h: float = body_h * 2.0
	# Title, version line, an empty line before "Made with Godot", the icon and dedication.
	var fixed_h: float = 10.0 + title_h + body_h * 3.0 + 8.0 + godot_h + dedication_gap + dedication_h
	var portrait_h: float = minf(content_w * (4.0 / 3.0), maxf(80.0, area_bottom - area_top - fixed_h))
	var portrait_w: float = minf(content_w, portrait_h * 0.75)
	var total_h: float = portrait_h + fixed_h
	var cursor_y: float = area_top + maxf(0.0, (area_bottom - area_top - total_h) * 0.5)
	var portrait_rect := Rect2(panel.get_center().x - portrait_w * 0.5, cursor_y, portrait_w, portrait_h)
	AssetArt.draw_fit(self, AssetArt.FRANK_PORTRAIT, portrait_rect)
	cursor_y += portrait_h + 10.0
	var app_name: String = AppIdentity.full_name()
	var fitted_title_font: int = Fonts.fit_size(Fonts.heading(), app_name, title_font, panel.size.x * 0.88, 18)
	_draw_centered_panel_text(app_name, title_area, cursor_y + title_h * 0.78, fitted_title_font)
	cursor_y += title_h
	var version_text: String = _about_version_text()
	var version_font_size: int = Fonts.fit_size(Fonts.body(), version_text, Fonts.body_size(), panel.size.x * 0.88, 14)
	var body_font: Font = Fonts.body()
	if body_font != null:
		draw_string(body_font, Vector2(title_area.position.x, cursor_y + body_h * 0.78),
			version_text, HORIZONTAL_ALIGNMENT_CENTER, title_area.size.x, version_font_size, Palette.ACCENT)
	cursor_y += body_h
	# Leave one empty line between the version and "Made with Godot".
	cursor_y += body_h
	_draw_centered_panel_text(I18n.t(UiText.MADE_WITH_GODOT), title_area, cursor_y + body_h * 0.78, Fonts.body_size(), false)
	cursor_y += body_h + 8.0
	var godot_rect := Rect2(panel.get_center().x - godot_h * 0.5, cursor_y, godot_h, godot_h)
	AssetArt.draw_fit(self, AssetArt.GODOT_ICON, godot_rect)
	cursor_y += godot_h + dedication_gap
	var dedication_text: String = I18n.t(UiText.ABOUT_DEDICATION)
	if body_font != null:
		var dedication_size: int = Fonts.fit_size(body_font, dedication_text.replace("\n", " "), Fonts.body_size(), panel.size.x * 0.88, 14)
		var dedication_lines: PackedStringArray = dedication_text.split("\n")
		var line_step: float = body_h
		for i in range(dedication_lines.size()):
			var line_center_y: float = cursor_y + line_step * (float(i) + 0.5)
			var baseline: float = Fonts.centered_baseline(body_font, dedication_size, line_center_y)
			draw_string(body_font, Vector2(title_area.position.x, baseline),
				dedication_lines[i], HORIZONTAL_ALIGNMENT_CENTER, title_area.size.x, dedication_size, Palette.WHITE)
	cursor_y += dedication_h
	_draw_text_button(_about_other_licenses_rect(), I18n.t(UiText.OTHER_LICENSES))
	_draw_text_button(_about_godot_license_rect(), I18n.t(UiText.GODOT_LICENSE))
	_draw_text_button(_about_close_rect(), I18n.t(UiText.COMMON_CLOSE))


func _about_version_text() -> String:
	return I18n.t(UiText.ABOUT_VERSION) % AppIdentity.version()


func _draw_language() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55), true)
	var panel: Rect2 = _language_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 18, 3)
	var body: int = Fonts.heading_size()
	var title_area := Rect2(panel.position.x, panel.position.y, panel.size.x, panel.size.y)
	_draw_centered_panel_text(I18n.t(UiText.LANGUAGE_TITLE), title_area,
		panel.position.y + panel.size.y * 0.115, body)
	var font: Font = Fonts.heading()
	for i in range(I18n.LANGUAGES.size()):
		var lang: String = I18n.LANGUAGES[i]
		var rect: Rect2 = _language_option_rect(i)
		var selected: bool = lang == I18n.current_language()
		var fill: Color = Palette.PANEL_LIGHT if selected else Palette.PANEL
		var border: Color = Palette.ACCENT if selected else Palette.BORDER
		if not Palette.is_retro():
			fill = Palette.alpha(Palette.ACCENT, 0.22) if selected else Palette.alpha(Palette.PANEL, 0.72)
		_draw_box(rect, fill, border, int(clampf(rect.size.y * 0.28, 10.0, 20.0)), 3 if selected else 2)
		var flag_h: float = rect.size.y * 0.54
		var flag_w: float = flag_h * 1.5
		var flag_rect := Rect2(rect.position.x + rect.size.x * 0.10, rect.get_center().y - flag_h * 0.5, flag_w, flag_h)
		FlagArt.draw_flag(self, flag_rect, I18n.flag_name(lang), Palette.alpha(Palette.WHITE, 0.60))
		if font != null:
			var label: String = I18n.language_label(lang)
			var lines: Array[String] = _language_label_lines(label)
			var max_label_w: float = rect.size.x - flag_w - rect.size.x * 0.28
			var preferred_size: int = Fonts.scaled(26)
			var fit_line: String = lines[0]
			var fit_width: float = font.get_string_size(fit_line, HORIZONTAL_ALIGNMENT_LEFT, -1, preferred_size).x
			for li in range(1, lines.size()):
				var line_width: float = font.get_string_size(lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, preferred_size).x
				if line_width > fit_width:
					fit_width = line_width
					fit_line = lines[li]
			var font_size: int = Fonts.fit_size(font, fit_line, 26, max_label_w, 14)
			var line_h: float = float(font_size) * 1.15
			var total_h: float = line_h * float(lines.size())
			var label_x: float = rect.position.x + rect.size.x * 0.36
			for li in range(lines.size()):
				var line_center_y: float = rect.get_center().y - total_h * 0.5 + line_h * (float(li) + 0.5)
				draw_string(font,
					Vector2(label_x, Fonts.centered_baseline(font, font_size, line_center_y)),
					lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)
	_draw_text_button(_language_close_rect(), I18n.t(UiText.COMMON_CLOSE))


func _language_label_lines(label: String) -> Array[String]:
	var split_index: int = label.find(" (")
	if split_index > 0:
		var second: String = label.substr(split_index + 1)
		if second != "":
			return [label.substr(0, split_index), second]
	return [label]


func _draw_about_license() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.72), true)
	var panel: Rect2 = _about_license_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 20, 3)
	var heading_font: Font = Fonts.heading()
	var body_font: Font = Fonts.body()
	if heading_font != null:
		var title_key: String = UiText.GODOT_LICENSE if about_license_kind == LICENSE_KIND_GODOT else UiText.OTHER_LICENSES
		var license_title: String = I18n.t(title_key)
		var title_size: int = Fonts.heading_size()
		var title_w: float = heading_font.get_string_size(license_title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
		draw_string(heading_font, Vector2(panel.get_center().x - title_w * 0.5, panel.position.y + clampf(panel.size.y * 0.065, 32.0, 52.0)),
			license_title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Palette.WHITE)
	var scroll_rect: Rect2 = _about_license_scroll_rect()
	var line_step: float = float(Fonts.body_size()) * 1.35
	if body_font != null:
		var lines: Array[String] = _license_wrapped_lines(scroll_rect.size.x - 16.0, Fonts.body_size())
		var content_h: float = float(lines.size()) * line_step
		var max_scroll: float = maxf(0.0, content_h - scroll_rect.size.y)
		_about_license_scroll = clampf(_about_license_scroll, 0.0, max_scroll)
		for i in range(lines.size()):
			var y: float = scroll_rect.position.y - _about_license_scroll + float(i) * line_step
			if y < scroll_rect.position.y - 0.01 or y + line_step > scroll_rect.end.y + 0.01:
				continue
			_draw_license_line(body_font, Fonts.body_size(), lines[i],
				Vector2(scroll_rect.position.x, y + float(Fonts.body_size()) * 0.82), Palette.WHITE)
		# No fake scrollbar here: this canvas view scrolls by dragging the text
		# or mouse wheel only; a drawn thumb would not be a grabbable control.
	_draw_text_button(_about_license_close_rect(), I18n.t(UiText.COMMON_CLOSE))


func _draw_toggle_button(center: Vector2, radius: float, icon_name: String, active: bool) -> void:
	var rect: Rect2 = Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	var fill: Color = Palette.alpha(Palette.PANEL_LIGHT, 0.95) if active else Palette.alpha(Palette.PANEL, 0.85)
	var border: Color = Palette.WHITE if active else Palette.BORDER
	_draw_box(rect, fill, border, int(radius * 0.42), 2)
	var color: Color = Palette.WHITE if active else Palette.alpha(Palette.WHITE, 0.55)
	if icon_name == "sound":
		_draw_speaker_icon(center, radius * 0.50, color)
	elif icon_name == "auto" or icon_name == "weather" or icon_name == "auto_resolve":
		IconArt.draw(self, center, radius * 1.15,
			"toggle_on" if active else "toggle_off", color)
		return
	else:
		_draw_music_icon(center, radius * 0.50, color)
	if not active:
		var w: float = max(2.5, radius * 0.14)
		draw_line(center + Vector2(-radius * 0.48, -radius * 0.48), center + Vector2(radius * 0.48, radius * 0.48), Palette.WHITE, w, true)


func _draw_icon_button(center: Vector2, radius: float, icon_name: String, alpha: float) -> void:
	var rect: Rect2 = Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.95 * alpha), Palette.alpha(Palette.BORDER, alpha), int(radius * 0.45), 2)
	var color: Color = Palette.alpha(Palette.WHITE, alpha)
	var icon_key: String = icon_name
	match icon_name:
		"settings":
			icon_key = "gear"
		"back", "restart", "forfeit", "about", "levels", "next", "leaderboard", "achievements":
			pass
		_:
			icon_key = ""
	if icon_key != "":
		IconArt.draw_button_icon(self, center, radius, icon_key, color)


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


func _draw_back_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "back", color)


func _draw_restart_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.80, "restart", color)


func _draw_play_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c + Vector2(r * 0.08, 0.0), r * 1.90, "play", color)


func _draw_forfeit_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "forfeit", color)


func _draw_gear_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "gear", color)


func _draw_levels_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "levels", color)


func _draw_speaker_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "speaker", color)


func _draw_music_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "music", color)


func _draw_next_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "next", color)


func _draw_about_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "about", color)


func _draw_clock_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.80, "clock", color)


func _draw_star_icon(c: Vector2, r: float, color: Color) -> void:
	AssetArt.draw_star(self, c, r, color)


func _draw_warning_icon(c: Vector2, r: float, color: Color) -> void:
	IconArt.draw(self, c, r * 1.85, "warning", color)



