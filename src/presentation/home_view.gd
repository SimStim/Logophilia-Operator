extends "res://src/presentation/level_select_view.gd"
## App home screen: Frank headshot, game title and tagline, Play button, and
## the persistent header bar. Reuses the level-select header/settings/input
## machinery; Android Back opens an Exit game / Close confirmation modal.

const AppIdentity = preload("res://src/app/app_identity.gd")
const UiText = preload("res://src/app/ui_text.gd")
const EditorArt = preload("res://src/presentation/editor_art.gd")
const GenreArt = preload("res://src/presentation/genre_art.gd")

const INSTRUCTIONS_PAGE_COUNT: int = 3
const INSTRUCTIONS_POLICY_KEYS: Array[String] = [
	UiText.POLICY_PROCESS_ORDER,
	UiText.POLICY_RIGHT_SPECIALIST,
	UiText.POLICY_VAULT_BAD_DAYS,
	UiText.POLICY_PUBLISH_ALL,
]

signal play_requested
signal exit_requested
signal soundtrack_requested

var exit_confirm_open: bool = false
var instructions_open: bool = false
var instructions_page: int = 0
var _instructions_pointer_down: bool = false
var _instructions_drag_start: Vector2 = Vector2.ZERO
var _instructions_drag_current: Vector2 = Vector2.ZERO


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
	var tagline_baseline: float = _home_tagline_baseline()
	var tagline_font: Font = Fonts.body()
	if tagline_font != null:
		var tagline_text: String = I18n.t(UiText.HOME_TAGLINE)
		var tagline_size: int = Fonts.scaled(int(clampf(w * 0.038, 20.0, 28.0)))
		var tagline_w: float = tagline_font.get_string_size(tagline_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tagline_size).x
		draw_string(tagline_font,
			Vector2((w - tagline_w) * 0.5, tagline_baseline),
			tagline_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tagline_size, Palette.alpha(Palette.WHITE, 0.92))

	var play_rect: Rect2 = _home_play_rect()
	_draw_box(play_rect, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.WHITE, int(play_rect.size.y * 0.28), 2)
	if title_font != null:
		var play_text: String = I18n.t(UiText.HOME_PLAY_LABEL)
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
		IconArt.draw(self, glyph_c, glyph_r * 1.95, "play", Palette.WHITE)
		draw_string(title_font,
			Vector2(start_x + prefix_size.x + gap + glyph_w + gap, baseline_y),
			suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, play_size, Palette.WHITE)
	_draw_home_achievements_button()
	_draw_home_soundtrack_button()
	_draw_home_leaderboards_button()
	_draw_home_help_button()
	if instructions_open:
		_draw_instructions()
	elif exit_confirm_open:
		_draw_exit_confirm()


func _home_tagline_baseline() -> float:
	var m: Dictionary = _metrics()
	var h: float = float(m["h"])
	var top: float = float(m["top_bar"])
	return top + h * 0.05 + h * 0.29 + h * 0.065 + h * 0.038


func _home_play_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = float(m["w"])
	var h: float = float(m["h"])
	var r: float = _home_help_radius()
	var gap: float = clampf(h * 0.026, 18.0, 38.0)
	var play_y: float = _home_extras_row_y() + r + gap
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
		var label: String = I18n.t(UiText.EXIT_TITLE)
		var font_size: int = Fonts.scaled(int(clampf(panel.size.y * 0.11, 24.0, 34.0)))
		var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, Vector2(panel.get_center().x - ts.x * 0.5, panel.position.y + panel.size.y * 0.34),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)
	var buttons: Dictionary = _exit_button_rects()
	_draw_text_button(buttons["close"], I18n.t(UiText.COMMON_CLOSE))
	_draw_text_button(buttons["exit"], I18n.t(UiText.EXIT_ACTION))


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
	if instructions_open:
		_close_instructions()
		return
	if exit_confirm_open:
		exit_confirm_open = false
		queue_redraw()
		return
	exit_confirm_open = true
	queue_redraw()


func _handle_modal_pointer(_pos: Vector2) -> bool:
	if instructions_open:
		_handle_instructions_pointer(_pos)
		return true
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
	if instructions_open:
		return _instructions_button_at(pos)
	if exit_confirm_open:
		return _exit_action_at(pos)
	return super.button_at(pos)


func _extra_button_at(pos: Vector2) -> String:
	if _home_play_rect().has_point(pos):
		return "home_play"
	if pos.distance_to(_home_achievements_center()) <= _home_help_radius() * 1.25:
		return "home_achievements"
	if pos.distance_to(_home_soundtrack_center()) <= _home_help_radius() * 1.25:
		return "home_soundtrack"
	if pos.distance_to(_home_help_center()) <= _home_help_radius() * 1.25:
		return "home_help"
	if pos.distance_to(_home_leaderboards_center()) <= _home_help_radius() * 1.25:
		return "home_leaderboards"
	return ""


func _handle_extra_button(button: String, _pos: Vector2) -> bool:
	if button == "home_play":
		play_requested.emit()
		return true
	if button == "home_help":
		_open_instructions()
		return true
	if button == "home_achievements":
		achievements_requested.emit()
		return true
	if button == "home_soundtrack":
		soundtrack_requested.emit()
		return true
	if button == "home_leaderboards":
		leaderboards_requested.emit()
		return true
	return false


func _activate_levels_button() -> void:
	levels_requested.emit()


func _process(delta: float) -> void:
	if instructions_open or exit_confirm_open:
		_reset_idle()
		return
	super._process(delta)


func _input(event: InputEvent) -> void:
	if not instructions_open:
		super._input(event)
		return
	_reset_idle()
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_instructions_pointer_down = true
				_instructions_drag_start = mb.position
				_instructions_drag_current = mb.position
			elif _instructions_pointer_down:
				_instructions_pointer_down = false
				_finish_instructions_pointer(mb.position)
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _instructions_pointer_down and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_instructions_drag_current = mm.position
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_instructions_pointer_down = true
			_instructions_drag_start = st.position
			_instructions_drag_current = st.position
		elif _instructions_pointer_down:
			_instructions_pointer_down = false
			_finish_instructions_pointer(st.position)
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if _instructions_pointer_down:
			_instructions_drag_current = sd.position
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.is_action_pressed("ui_cancel")):
			_close_instructions()
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()


func _finish_instructions_pointer(pos: Vector2) -> void:
	var delta: Vector2 = pos - _instructions_drag_start
	var swipe_threshold: float = maxf(48.0, size.x * 0.08)
	if absf(delta.x) >= swipe_threshold and absf(delta.x) > absf(delta.y) * 1.2:
		if delta.x < 0.0:
			_set_instructions_page(instructions_page + 1)
		else:
			_set_instructions_page(instructions_page - 1)
		return
	if delta.length() <= 16.0:
		_handle_instructions_pointer(pos)


func _home_help_radius() -> float:
	var m: Dictionary = _metrics()
	return clampf(float(m["w"]) * 0.040, 22.0, 30.0)


func _home_extras_row_y() -> float:
	## Shared centre y of the HUD icon row (Achievements / Music / Leaderboards)
	## placed between the tagline and the Press button.
	var m: Dictionary = _metrics()
	var h: float = float(m["h"])
	var r: float = _home_help_radius()
	var gap: float = clampf(h * 0.020, 14.0, 28.0)
	return _home_tagline_baseline() + gap + r


func _home_help_center() -> Vector2:
	var play_rect: Rect2 = _home_play_rect()
	var m: Dictionary = _metrics()
	var h: float = float(m["h"])
	var r: float = _home_help_radius()
	var gap: float = clampf(h * 0.026, 18.0, 38.0)
	return Vector2(play_rect.get_center().x, play_rect.end.y + gap + r)


func _home_achievements_center() -> Vector2:
	## Left HUD button, vertically aligned under the Levels top icon.
	return Vector2(_header_levels_center().x, _home_extras_row_y())


func _home_soundtrack_center() -> Vector2:
	## Centre HUD button, centered above the Press button.
	return Vector2(_home_play_rect().get_center().x, _home_extras_row_y())


func _home_leaderboards_center() -> Vector2:
	## Right HUD button, vertically aligned under the About top icon.
	return Vector2(_header_about_center().x, _home_extras_row_y())


func _draw_home_circle_button(center: Vector2, radius: float, icon_key: String) -> void:
	draw_circle(center, radius, Palette.alpha(Palette.PANEL_LIGHT, 0.95))
	draw_arc(center, radius, 0.0, TAU, 40, Palette.WHITE, 2.5, true)
	IconArt.draw_button_icon(self, center, radius, icon_key, Palette.WHITE)


func _draw_home_achievements_button() -> void:
	_draw_home_circle_button(_home_achievements_center(), _home_help_radius(), "achievements")


func _draw_home_soundtrack_button() -> void:
	_draw_home_circle_button(_home_soundtrack_center(), _home_help_radius(), "music")


func _draw_home_help_button() -> void:
	_draw_home_circle_button(_home_help_center(), _home_help_radius(), "question")


func _draw_home_leaderboards_button() -> void:
	_draw_home_circle_button(_home_leaderboards_center(), _home_help_radius(), "leaderboard")


func _open_instructions() -> void:
	instructions_open = true
	instructions_page = 0
	exit_confirm_open = false
	_instructions_pointer_down = false
	if achievement_service != null:
		achievement_service.on_instructions_page_seen(0)
	_reset_idle()
	queue_redraw()


func _close_instructions() -> void:
	instructions_open = false
	_instructions_pointer_down = false
	_reset_idle()
	queue_redraw()


func _set_instructions_page(page: int) -> void:
	var next_page: int = clampi(page, 0, INSTRUCTIONS_PAGE_COUNT - 1)
	if next_page == instructions_page:
		return
	instructions_page = next_page
	if achievement_service != null:
		achievement_service.on_instructions_page_seen(instructions_page)
	queue_redraw()


func _handle_instructions_pointer(pos: Vector2) -> void:
	var action: String = _instructions_button_at(pos)
	match action:
		"instructions_close":
			_close_instructions()
			return
		"instructions_prev":
			_set_instructions_page(instructions_page - 1)
			return
		"instructions_next":
			_set_instructions_page(instructions_page + 1)
			return
	if action.begins_with("instructions_page_"):
		_set_instructions_page(int(action.trim_prefix("instructions_page_")))
		return
	if not _instructions_panel_rect().has_point(pos):
		_close_instructions()


func _instructions_panel_rect() -> Rect2:
	var m: Dictionary = _metrics()
	var w: float = maxf(1.0, size.x)
	var h: float = maxf(1.0, size.y)
	var margin: float = float(m["margin"])
	return Rect2(margin, margin, w - margin * 2.0, h - margin * 2.0)


func _instructions_title_height(panel: Rect2) -> float:
	return clampf(panel.size.y * 0.10, 64.0, 112.0)


func _instructions_footer_height(panel: Rect2) -> float:
	return clampf(panel.size.y * 0.15, 104.0, 150.0)


func _instructions_pad(panel: Rect2) -> float:
	return clampf(panel.size.x * 0.05, 20.0, 34.0)


func _instructions_content_rect() -> Rect2:
	var panel: Rect2 = _instructions_panel_rect()
	var pad: float = _instructions_pad(panel)
	var title_h: float = _instructions_title_height(panel)
	var footer_h: float = _instructions_footer_height(panel)
	return Rect2(
		panel.position.x + pad,
		panel.position.y + title_h,
		panel.size.x - pad * 2.0,
		maxf(1.0, panel.size.y - title_h - footer_h)
	)


func _instructions_content_rect_no_title() -> Rect2:
	var panel: Rect2 = _instructions_panel_rect()
	var pad: float = _instructions_pad(panel)
	var footer_h: float = _instructions_footer_height(panel)
	var top_pad: float = clampf(panel.size.y * 0.040, 24.0, 44.0)
	return Rect2(
		panel.position.x + pad,
		panel.position.y + top_pad,
		panel.size.x - pad * 2.0,
		maxf(1.0, panel.size.y - top_pad - footer_h)
	)


func _instructions_footer_rect() -> Rect2:
	var panel: Rect2 = _instructions_panel_rect()
	var pad: float = _instructions_pad(panel)
	var footer_h: float = _instructions_footer_height(panel)
	return Rect2(
		panel.position.x + pad,
		panel.end.y - footer_h,
		panel.size.x - pad * 2.0,
		footer_h
	)


func _instructions_footer_rects() -> Dictionary:
	var panel: Rect2 = _instructions_panel_rect()
	var footer: Rect2 = _instructions_footer_rect()
	var btn_h: float = clampf(footer.size.y * 0.38, 40.0, 56.0)
	var btn_w: float = clampf(footer.size.x * 0.20, 100.0, 156.0)
	var top_y: float = footer.position.y + clampf(footer.size.y * 0.02, 2.0, 8.0)
	var prev_rect := Rect2(footer.position.x, top_y, btn_w, btn_h)
	var next_rect := Rect2(footer.end.x - btn_w, top_y, btn_w, btn_h)
	var close_w: float = clampf(footer.size.x * 0.42, 180.0, 320.0)
	var close_bottom_pad: float = clampf(panel.size.y * 0.024, 14.0, 24.0)
	var close_y: float = footer.end.y - btn_h - close_bottom_pad
	var close_rect := Rect2(footer.get_center().x - close_w * 0.5, close_y, close_w, btn_h)
	var dot_r: float = clampf(footer.size.y * 0.065, 6.0, 9.0)
	var spacing: float = clampf(footer.size.x * 0.07, 28.0, 48.0)
	var dot_y: float = top_y + btn_h * 0.5
	var dots: Array = []
	for i in range(INSTRUCTIONS_PAGE_COUNT):
		var dc := Vector2(footer.get_center().x + (float(i) - 1.0) * spacing, dot_y)
		dots.append({
			"center": dc,
			"radius": dot_r,
			"rect": Rect2(dc.x - spacing * 0.42, dot_y - btn_h * 0.5, spacing * 0.84, btn_h),
		})
	return {"prev": prev_rect, "next": next_rect, "close": close_rect, "dots": dots}


func _instructions_button_at(pos: Vector2) -> String:
	var rects: Dictionary = _instructions_footer_rects()
	if (rects["close"] as Rect2).has_point(pos):
		return "instructions_close"
	if (rects["prev"] as Rect2).has_point(pos):
		return "instructions_prev" if instructions_page > 0 else ""
	if (rects["next"] as Rect2).has_point(pos):
		return "instructions_next" if instructions_page < INSTRUCTIONS_PAGE_COUNT - 1 else ""
	var dots: Array = rects["dots"]
	for i in range(dots.size()):
		var dot: Dictionary = dots[i]
		if (dot["rect"] as Rect2).has_point(pos):
			return "instructions_page_" + str(i)
	return ""


func _draw_instructions() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.68), true)
	var panel: Rect2 = _instructions_panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, int(clampf(panel.size.x * 0.025, 14.0, 24.0)), 3)
	match instructions_page:
		0:
			_draw_instructions_specialists(panel)
		1:
			_draw_instructions_genres(panel)
		_:
			_draw_instructions_policies(panel)
	_draw_instructions_footer()


func _draw_instructions_title(panel: Rect2, title_key: String) -> void:
	var font: Font = Fonts.heading()
	if font == null:
		return
	var title_text: String = I18n.t(title_key)
	var content: Rect2 = _instructions_content_rect()
	var base_size: int = int(clampf(panel.size.y * 0.038, 24.0, 38.0))
	var font_size: int = Fonts.fit_size(font, title_text, base_size, content.size.x, 18)
	var ts: Vector2 = font.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var title_h: float = _instructions_title_height(panel)
	var baseline: float = panel.position.y + title_h * 0.68
	draw_string(font, Vector2(panel.get_center().x - ts.x * 0.5, baseline),
		title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _instructions_row_layout(content: Rect2, row_count: int, row_index: int, with_small_sprite: bool) -> Dictionary:
	var gap: float = clampf(content.size.y * 0.012, 6.0, 14.0)
	var row_h: float = (content.size.y - gap * float(row_count - 1)) / float(row_count)
	var row_y: float = content.position.y + float(row_index) * (row_h + gap)
	var image_side: float = minf(row_h * 0.88, content.size.x * 0.30)
	var image_x: float = content.position.x + clampf(content.size.x * 0.015, 4.0, 14.0)
	var image_rect := Rect2(image_x, row_y + (row_h - image_side) * 0.5, image_side, image_side)
	var text_x: float = image_rect.end.x + clampf(content.size.x * 0.055, 14.0, 36.0)
	var small_rect := Rect2()
	if with_small_sprite:
		var small_side: float = image_side / 3.0
		var small_x: float = image_rect.end.x + clampf(image_side * 0.11, 10.0, 22.0)
		small_rect = Rect2(small_x, row_y + (row_h - small_side) * 0.5, small_side, small_side)
		text_x = small_rect.end.x + clampf(content.size.x * 0.055, 14.0, 36.0)
	var text_rect := Rect2(text_x, row_y, maxf(1.0, content.end.x - text_x), row_h)
	return {
		"row": Rect2(content.position.x, row_y, content.size.x, row_h),
		"image": image_rect,
		"small": small_rect,
		"text": text_rect,
	}


func _draw_instructions_row_text(text_rect: Rect2, text_key: String) -> void:
	var font: Font = Fonts.heading()
	if font == null:
		return
	var text: String = I18n.t(text_key)
	var base_size: int = int(clampf(text_rect.size.y * 0.21, 22.0, 36.0))
	var font_size: int = Fonts.fit_size(font, text, base_size, text_rect.size.x, 16)
	var ts: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var baseline: float = Fonts.centered_baseline(font, font_size, text_rect.get_center().y)
	draw_string(font, Vector2(text_rect.position.x, baseline),
		text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _instructions_specialist_layout(content: Rect2, row_index: int) -> Dictionary:
	var base_row: Dictionary = _instructions_row_layout(content, EditorArt.EDITORS.size(), row_index, true)
	var row_rect: Rect2 = base_row["row"]
	var image_rect: Rect2 = base_row["image"]
	var genre_small_rect: Rect2 = base_row["small"]
	var genre_text_rect: Rect2 = base_row["text"]
	var text_gap: float = maxf(0.0, genre_text_rect.position.x - genre_small_rect.end.x)
	var editor_key: String = EditorArt.EDITORS[row_index]
	var capacity_text: String = str(EditorArt.vehicle_capacity_for(editor_key))
	var font: Font = Fonts.heading()
	var max_car_height: float = genre_small_rect.size.y
	var box_size: Vector2 = EditorArt.vehicle_column_box_size(max_car_height)
	var capacity_size: int = 12
	if font != null and capacity_text != "":
		capacity_size = Fonts.fit_size(font, capacity_text,
			int(clampf(row_rect.size.y * 0.13, 18.0, 24.0)),
			maxf(box_size.x * 1.5, 1.0), 12)
	var capacity_h: float = float(capacity_size) * 1.15
	var line_gap: float = clampf(max_car_height * 0.10, 4.0, 9.0)
	var total_h: float = box_size.y + line_gap + capacity_h
	var group_top: float = row_rect.get_center().y - total_h * 0.5
	var car_box := Rect2(genre_small_rect.position.x, group_top, box_size.x, box_size.y)
	var car_size: Vector2 = EditorArt.vehicle_display_size_for(editor_key, max_car_height)
	var car_rect := Rect2(
		car_box.position.x + (car_box.size.x - car_size.x) * 0.5,
		car_box.position.y + (car_box.size.y - car_size.y) * 0.5,
		car_size.x,
		car_size.y
	)
	var capacity_rect := Rect2(car_box.position.x, car_box.end.y + line_gap, car_box.size.x, capacity_h)
	var text_x: float = car_box.end.x + text_gap
	var text_rect := Rect2(text_x, row_rect.position.y, maxf(1.0, content.end.x - text_x), row_rect.size.y)
	return {
		"row": row_rect,
		"image": image_rect,
		"small": car_box,
		"car_box": car_box,
		"car": car_rect,
		"capacity": capacity_rect,
		"capacity_text": capacity_text,
		"capacity_size": capacity_size,
		"text": text_rect,
		"text_gap": text_gap,
	}


func _draw_instructions_specialists(panel: Rect2) -> void:
	_draw_instructions_title(panel, UiText.INSTRUCTIONS_SPECIALISTS)
	var content: Rect2 = _instructions_content_rect()
	var font: Font = Fonts.heading()
	for i in range(EditorArt.EDITORS.size()):
		var editor_key: String = EditorArt.EDITORS[i]
		var row: Dictionary = _instructions_specialist_layout(content, i)
		var image_rect: Rect2 = row["image"]
		var car_rect: Rect2 = row["car"]
		var capacity_rect: Rect2 = row["capacity"]
		var tex: Texture2D = EditorArt.texture_for(editor_key)
		AssetArt.draw_fit(self, tex, image_rect)
		AssetArt.draw_fit(self, EditorArt.vehicle_texture_for(editor_key), car_rect)
		var capacity_text: String = str(row["capacity_text"])
		if font != null and capacity_text != "":
			var capacity_size: int = int(row["capacity_size"])
			var baseline: float = Fonts.centered_baseline(font, capacity_size, capacity_rect.get_center().y)
			var capacity_w: float = font.get_string_size(capacity_text, HORIZONTAL_ALIGNMENT_LEFT, -1, capacity_size).x
			draw_string(font, Vector2(capacity_rect.get_center().x - capacity_w * 0.5, baseline), capacity_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, capacity_size, Palette.WHITE)
		_draw_instructions_row_text(row["text"], EditorArt.EDITOR_TITLE_KEYS[i])


func _draw_instructions_genres(panel: Rect2) -> void:
	_draw_instructions_title(panel, UiText.INSTRUCTIONS_GENRES)
	var content: Rect2 = _instructions_content_rect()
	for i in range(GenreArt.GENRES.size()):
		var genre_key: String = GenreArt.GENRES[i]
		var row: Dictionary = _instructions_row_layout(content, GenreArt.GENRES.size(), i, true)
		var image_rect: Rect2 = row["image"]
		var small_rect: Rect2 = row["small"]
		var genre_tex: Texture2D = GenreArt.genre_texture_for(genre_key)
		var manuscript_tex: Texture2D = GenreArt.manuscript_texture_for(genre_key)
		AssetArt.draw_fit(self, genre_tex, image_rect)
		var manuscript_shadow_rect := Rect2(
			small_rect.position + Vector2(small_rect.size.x * 0.035, small_rect.size.y * 0.05),
			small_rect.size
		)
		AssetArt.draw_fit(self, manuscript_tex, manuscript_shadow_rect, Color(0.0, 0.0, 0.0, 0.42))
		AssetArt.draw_fit(self, manuscript_tex, small_rect)
		_draw_instructions_row_text(row["text"], GenreArt.GENRE_TITLE_KEYS[i])


func _wrap_instruction_lines(font: Font, text: String, font_size: int, max_width: float) -> Array[String]:
	var lines: Array[String] = []
	if font == null or text == "":
		return lines
	var current: String = ""
	for word in text.split(" ", false):
		var trial: String = word if current == "" else current + " " + word
		if font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
			current = trial
		else:
			if current != "":
				lines.append(current)
			current = word
	if current != "":
		lines.append(current)
	return lines


func _draw_wrapped_instruction_text(font: Font, text: String, font_size: int, rect: Rect2, center_vertical: bool = true) -> void:
	var lines: Array[String] = _wrap_instruction_lines(font, text, font_size, rect.size.x)
	if lines.is_empty():
		return
	var line_h: float = float(font_size) * 1.28
	var total_h: float = float(lines.size()) * line_h
	var start_y: float = rect.position.y
	if center_vertical:
		start_y += maxf(0.0, (rect.size.y - total_h) * 0.5)
	for i in range(lines.size()):
		var baseline: float = start_y + float(i) * line_h + float(font_size) * 0.85
		draw_string(font, Vector2(rect.position.x, baseline),
			lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _draw_instructions_policies(panel: Rect2) -> void:
	var content: Rect2 = _instructions_content_rect_no_title()
	var font: Font = Fonts.body()
	if font == null:
		return
	var base_size: int = int(clampf(content.size.y * 0.034, 22.0, 34.0))
	var line_h: float = float(base_size) * 1.28
	var left_pad: float = clampf(content.size.x * 0.015, 4.0, 14.0)
	var text_x: float = content.position.x + left_pad
	var text_w: float = content.size.x - left_pad * 2.0
	var boss_text: String = I18n.t(UiText.FRANK_BOSS_LINE)
	var head_side: float = minf(content.size.x * 0.27, content.size.y * 0.24)
	var boss_text_x: float = text_x + head_side + clampf(content.size.x * 0.035, 12.0, 26.0)
	var boss_text_w: float = maxf(1.0, content.end.x - left_pad - boss_text_x)
	var boss_lines: Array[String] = _wrap_instruction_lines(font, boss_text, base_size, boss_text_w)
	var boss_h: float = maxf(head_side, maxf(1.0, float(boss_lines.size()) * line_h))
	var policy_keys: Array[String] = INSTRUCTIONS_POLICY_KEYS
	var policy_heights: Array[float] = []
	var policy_lines: Array = []
	var total_h: float = boss_h
	for key in policy_keys:
		var lines: Array[String] = _wrap_instruction_lines(font, I18n.t(key), base_size, text_w)
		var h: float = maxf(1.0, float(lines.size()) * line_h)
		policy_lines.append(lines)
		policy_heights.append(h)
		total_h += h
	var gap: float = maxf(0.0, (content.size.y - total_h) / float(policy_keys.size() + 2))
	var cursor_y: float = content.position.y + gap
	var head_rect := Rect2(text_x, cursor_y + (boss_h - head_side) * 0.5, head_side, head_side)
	AssetArt.draw_fit(self, AssetArt.FRANK_HEADSHOT, head_rect)
	_draw_wrapped_instruction_text(font, boss_text, base_size,
		Rect2(boss_text_x, cursor_y, boss_text_w, boss_h), true)
	cursor_y += boss_h + gap
	for i in range(policy_keys.size()):
		var lines2: Array = policy_lines[i]
		var row_h: float = policy_heights[i]
		var row_rect := Rect2(text_x, cursor_y, text_w, row_h)
		for j in range(lines2.size()):
			var baseline: float = row_rect.position.y + float(j) * line_h + float(base_size) * 0.85
			draw_string(font, Vector2(row_rect.position.x, baseline),
				str(lines2[j]), HORIZONTAL_ALIGNMENT_LEFT, -1, base_size, Palette.WHITE)
		cursor_y += row_h + gap

func _draw_instructions_footer() -> void:
	var rects: Dictionary = _instructions_footer_rects()
	var prev_rect: Rect2 = rects["prev"]
	var next_rect: Rect2 = rects["next"]
	_draw_instructions_nav_button(prev_rect, true, instructions_page > 0)
	_draw_instructions_nav_button(next_rect, false, instructions_page < INSTRUCTIONS_PAGE_COUNT - 1)
	var dots: Array = rects["dots"]
	for i in range(dots.size()):
		var dot: Dictionary = dots[i]
		var active: bool = i == instructions_page
		var color: Color = Palette.WHITE if active else Palette.alpha(Palette.WHITE, 0.35)
		draw_circle(dot["center"], float(dot["radius"]) if active else float(dot["radius"]) * 0.78, color)
	_draw_text_button(rects["close"], I18n.t(UiText.COMMON_CLOSE))


func _draw_instructions_nav_button(rect: Rect2, points_left: bool, active: bool) -> void:
	var alpha: float = 1.0 if active else 0.30
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.85 if active else 0.35),
		Palette.alpha(Palette.BORDER, alpha), int(clampf(rect.size.y * 0.28, 10.0, 20.0)), 2)
	var center: Vector2 = rect.get_center()
	var color: Color = Palette.alpha(Palette.WHITE, alpha)
	IconArt.draw(self, center, rect.size.y * 0.52,
		"chevron_left" if points_left else "chevron_right", color)


func _app_name_is_home_button() -> bool:
	return false


func supports_level_loading_spinner() -> bool:
	return false


func _tier_at(_pos: Vector2) -> String:
	return ""


func _card_index_at(_pos: Vector2) -> int:
	return -1
