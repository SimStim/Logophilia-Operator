extends "res://src/presentation/level_select_view.gd"
## App home screen: Frank headshot, game title and tagline, Play button, and
## the persistent header bar. Reuses the level-select header/settings/input
## machinery; Android Back opens an Exit game / Close confirmation modal.

const AssetArt = preload("res://src/presentation/asset_art.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")

const HOME_TAGLINE: String = "A publisher's nightmare"
const HOME_PLAY_LABEL: String = "Press > on Tape"

signal play_requested
signal levels_requested
signal exit_requested

var exit_confirm_open: bool = false


static func home_title() -> String:
	return AppIdentity.short_name()


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var top: float = float(m["top_bar"])
	AppHeader.draw_title(self, size)
	var count: int = progression.vault_count() if progression != null else 0
	_draw_vault_button(_header_vault_center(), _header_vault_radius(), count)
	_draw_levels_button(_header_levels_center(), float(m["hud_radius"]))
	_draw_flag_button(_header_flag_center(), float(m["hud_radius"]))
	_draw_about_button(_header_about_center(), float(m["hud_radius"]))
	_draw_settings_button(_header_settings_center(), float(m["hud_radius"]))

	var portrait_top: float = top + h * 0.05
	var portrait_h: float = h * 0.29
	var portrait_box := Rect2(w * 0.15, portrait_top, w * 0.70, portrait_h)
	AssetArt.draw_fit(self, AssetArt.FRANK_HEADSHOT, portrait_box)

	var title_baseline: float = portrait_top + portrait_h + h * 0.065
	var title_font: Font = Fonts.heading()
	if title_font != null:
		var label: String = home_title()
		var preferred_size: int = int(clampf(w * 0.090, 40.0, 64.0))
		var title_size: int = Fonts.fit_size(title_font, label, preferred_size, w * 0.90, 24)
		var title_w: float = title_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
		draw_string(title_font,
			Vector2((w - title_w) * 0.5, title_baseline),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Palette.WHITE)
	var tagline_baseline: float = title_baseline + h * 0.038
	var tagline_font: Font = Fonts.body()
	if tagline_font != null:
		var tagline_text: String = I18n.t(HOME_TAGLINE)
		var tagline_size: int = Fonts.scaled(int(clampf(w * 0.038, 20.0, 28.0)))
		var tagline_w: float = tagline_font.get_string_size(tagline_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tagline_size).x
		draw_string(tagline_font,
			Vector2((w - tagline_w) * 0.5, tagline_baseline),
			tagline_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tagline_size, Palette.alpha(Palette.WHITE, 0.92))

	var play_rect: Rect2 = _home_play_rect()
	_draw_box(play_rect, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.WHITE, int(play_rect.size.y * 0.28), 2)
	if title_font != null:
		var play_text: String = I18n.t(HOME_PLAY_LABEL)
		var parts: PackedStringArray = play_text.split(">", true, 1)
		var prefix: String = parts[0].strip_edges() if parts.size() > 0 else play_text
		var suffix: String = parts[1].strip_edges() if parts.size() > 1 else ""
		var glyph_r: float = clampf(play_rect.size.y * 0.21, 8.0, 14.0)
		var glyph_w: float = glyph_r * 1.3
		var base_play_size: int = int(clampf(play_rect.size.y * 0.42, 22.0, 30.0))
		var max_play_w: float = play_rect.size.x - play_rect.size.x * 0.12
		var play_size: int = Fonts.fit_size(title_font, play_text, base_play_size, max_play_w, 14)
		var gap: float = float(play_size) * 0.35
		var prefix_size: Vector2 = title_font.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size)
		var suffix_size: Vector2 = title_font.get_string_size(suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size)
		while play_size > 14 and prefix_size.x + gap + glyph_w + gap + suffix_size.x > max_play_w:
			play_size -= 1
			gap = float(play_size) * 0.35
			prefix_size = title_font.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size)
			suffix_size = title_font.get_string_size(suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size)
		var total_w: float = prefix_size.x + gap + glyph_w + gap + suffix_size.x
		var start_x: float = play_rect.get_center().x - total_w * 0.5
		var baseline_y: float = play_rect.get_center().y + maxf(prefix_size.y, suffix_size.y) * 0.32
		draw_string(title_font,
			Vector2(start_x, baseline_y),
			prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size, Palette.WHITE)
		var glyph_c := Vector2(start_x + prefix_size.x + gap + glyph_w * 0.5, play_rect.get_center().y)
		draw_colored_polygon(PackedVector2Array([
			glyph_c + Vector2(-glyph_r * 0.55, -glyph_r * 0.80),
			glyph_c + Vector2(-glyph_r * 0.55, glyph_r * 0.80),
			glyph_c + Vector2(glyph_r * 0.85, 0.0),
		]), Palette.WHITE)
		draw_string(title_font,
			Vector2(start_x + prefix_size.x + gap + glyph_w + gap, baseline_y),
			suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size, Palette.WHITE)
	if exit_confirm_open:
		_draw_exit_confirm()


func _home_play_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var top: float = float(m["top_bar"])
	var play_y: float = top + h * 0.05 + h * 0.29 + h * 0.065 + h * 0.038 + h * 0.045
	var play_w: float = minf(w * 0.72, 420.0)
	var play_h: float = clampf(h * 0.052, 56.0, 76.0)
	return Rect2((w - play_w) * 0.5, play_y, play_w, play_h)


func _exit_panel_rect() -> Rect2:
	var w: float = maxf(1.0, size.x)
	var h: float = maxf(1.0, size.y)
	var panel_w: float = w * 0.80
	var panel_h: float = h * 0.30
	return Rect2((w - panel_w) * 0.5, (h - panel_h) * 0.5, panel_w, panel_h)


func _exit_button_rects() -> Dictionary:
	var panel: Rect2 = _exit_panel_rect()
	var pad: float = panel.size.x * 0.08
	var gap: float = panel.size.x * 0.05
	var button_w: float = (panel.size.x - pad * 2.0 - gap) * 0.5
	var button_h: float = clampf(panel.size.y * 0.22, 48.0, 72.0)
	var y: float = panel.position.y + panel.size.y * 0.60
	var close_rect := Rect2(panel.position.x + pad, y, button_w, button_h)
	var exit_rect := Rect2(close_rect.end.x + gap, y, button_w, button_h)
	return {"close": close_rect, "exit": exit_rect}


func _exit_action_at(pos: Vector2) -> String:
	if not exit_confirm_open:
		return ""
	var buttons: Dictionary = _exit_button_rects()
	if (buttons["exit"] as Rect2).has_point(pos):
		return "home_exit"
	if (buttons["close"] as Rect2).has_point(pos):
		return "home_close"
	if not _exit_panel_rect().has_point(pos):
		return "home_close"
	return ""


func _draw_exit_confirm() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55), true)
	var panel: Rect2 = _exit_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, 18, 3)
	var font: Font = Fonts.heading()
	if font != null:
		var label: String = I18n.t("Exit game?")
		var font_size: int = Fonts.scaled(int(clampf(panel.size.y * 0.11, 24.0, 34.0)))
		var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, Vector2(panel.get_center().x - ts.x * 0.5, panel.position.y + panel.size.y * 0.34),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)
	var buttons: Dictionary = _exit_button_rects()
	_draw_text_button(buttons["close"], I18n.t("Close"))
	_draw_text_button(buttons["exit"], I18n.t("Exit game"))


func _draw_text_button(rect: Rect2, label: String) -> void:
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.BORDER, int(clampf(rect.size.y * 0.28, 10.0, 24.0)), 2)
	var font: Font = Fonts.heading()
	if font == null:
		return
	var font_size: int = Fonts.heading_size()
	var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(font, Vector2(rect.get_center().x - ts.x * 0.5, rect.get_center().y + ts.y * 0.32),
		label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _on_back_action() -> void:
	if _handle_settings_back():
		return
	if exit_confirm_open:
		exit_confirm_open = false
		queue_redraw()
		return
	exit_confirm_open = true
	queue_redraw()


func _handle_modal_pointer(_pos: Vector2) -> bool:
	if not exit_confirm_open:
		return false
	var action: String = _exit_action_at(_pos)
	if action == "home_exit":
		exit_confirm_open = false
		queue_redraw()
		exit_requested.emit()
	elif action == "home_close":
		exit_confirm_open = false
		queue_redraw()
	return true


func button_at(pos: Vector2) -> String:
	if exit_confirm_open:
		return _exit_action_at(pos)
	return super.button_at(pos)


func _extra_button_at(pos: Vector2) -> String:
	if _home_play_rect().has_point(pos):
		return "home_play"
	return ""


func _handle_extra_button(button: String, _pos: Vector2) -> bool:
	if button == "home_play":
		play_requested.emit()
		return true
	return false


func _activate_levels_button() -> void:
	levels_requested.emit()


func _app_name_is_home_button() -> bool:
	return false


func supports_level_loading_spinner() -> bool:
	return false


func _tier_at(_pos: Vector2) -> String:
	return ""


func _card_index_at(_pos: Vector2) -> int:
	return -1
