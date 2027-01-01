extends "res://src/presentation/level_select_view.gd"
## Full-screen achievements browser using the standard persistent app header
## and top menu template. Lists achieved achievements first (latest unlock
## first), then unachieved achievements alphabetically by name.

const AchievementDefs = preload("res://src/app/achievement_defs.gd")
const UiText = preload("res://src/app/ui_text.gd")

var _items_cache: Array = []
var _items_dirty: bool = true
var _icon_cache: Dictionary = {}


func bind_achievements(p_achievement_service: RefCounted, p_catalog: RefCounted, p_progression: RefCounted, p_save_store: RefCounted = null, p_audio_service: Node = null) -> void:
	achievement_service = p_achievement_service
	super.bind(p_catalog, p_progression, false, p_save_store, p_audio_service, "common", p_achievement_service)
	scroll_offset = 0.0
	refresh_achievements()


func _process(_delta: float) -> void:
	# The achievements view does not run the idle auto-play timer.
	pass


func _activate_levels_button() -> void:
	levels_requested.emit()


func _card_index_at(_pos: Vector2) -> int:
	return -1


func _tier_at(_pos: Vector2) -> String:
	return ""


func refresh_entries() -> void:
	## Override inherited level-catalog entry refresh; achievements own content.
	_entries = []
	scroll_offset = 0.0
	_clamp_scroll()
	queue_redraw()


func refresh_achievements() -> void:
	_items_dirty = true
	_items_cache = _build_content_items()
	scroll_offset = clampf(scroll_offset, 0.0, max_scroll())
	queue_redraw()


func achievement_entries() -> Array:
	var rows: Array = []
	if achievement_service == null:
		return rows
	var is_paid: bool = bool(achievement_service.get("is_paid"))
	var available: Array[String] = []
	for key in AchievementDefs.all_keys():
		if AchievementDefs.is_available(key, is_paid):
			available.append(key)
	var unlocked_order: Array[String] = []
	if achievement_service.has_method("unlock_sequence"):
		unlocked_order = achievement_service.unlock_sequence()
	# Achieved: reverse chronological unlock order (latest first).
	var achieved: Array[String] = []
	var seen: Dictionary = {}
	for i in range(unlocked_order.size() - 1, -1, -1):
		var key: String = str(unlocked_order[i])
		if available.has(key) and achievement_service.is_unlocked(key) and not seen.has(key):
			seen[key] = true
			achieved.append(key)
	for key2 in available:
		if achievement_service.is_unlocked(key2) and not seen.has(key2):
			seen[key2] = true
			achieved.append(key2)
	# Unachieved: alphabetical by display name.
	var unachieved: Array[String] = []
	for key3 in available:
		if not achievement_service.is_unlocked(key3) and not seen.has(key3):
			unachieved.append(key3)
	unachieved.sort_custom(func(a: String, b: String) -> bool:
		var an: String = str((AchievementDefs.CATALOG[a] as Dictionary).get("name", a)).to_lower()
		var bn: String = str((AchievementDefs.CATALOG[b] as Dictionary).get("name", b)).to_lower()
		if an == bn:
			return a < b
		return an < bn
	)
	for key4 in achieved:
		rows.append(_row_for_key(key4, true))
	for key5 in unachieved:
		rows.append(_row_for_key(key5, false))
	return rows


func _row_for_key(key: String, unlocked: bool) -> Dictionary:
	var data: Dictionary = AchievementDefs.CATALOG.get(key, {})
	return {
		"key": key,
		"name": str(data.get("name", key)),
		"description": str(data.get("description", "")),
		"points": int(data.get("points", 0)),
		"unlocked": unlocked,
	}


func _build_content_items() -> Array:
	var items: Array = []
	var rows: Array = achievement_entries()
	var earned_count: int = 0
	var locked_count: int = 0
	for row in rows:
		if bool((row as Dictionary).get("unlocked", false)):
			earned_count += 1
		else:
			locked_count += 1
	var current_group: String = ""
	for row2 in rows:
		var row: Dictionary = row2
		var group: String = "earned" if bool(row.get("unlocked", false)) else "locked"
		if group != current_group:
			current_group = group
			items.append({
				"type": "header",
				"label": I18n.t(UiText.ACHIEVEMENTS_EARNED if group == "earned" else UiText.ACHIEVEMENTS_LOCKED),
				"count": earned_count if group == "earned" else locked_count,
			})
		items.append({"type": "row", "data": row})
	return items


func _cached_items() -> Array:
	if _items_dirty:
		_items_cache = _build_content_items()
		_items_dirty = false
	return _items_cache


func _metrics() -> Dictionary:
	var hm: Dictionary = BoardLayout.header_metrics(size)
	var w: float = float(hm["w"])
	var h: float = float(hm["h"])
	var margin: float = float(hm["margin"])
	var gap: float = float(hm["gap"])
	var top_bar: float = float(hm["top_bar"])
	var content_y: float = top_bar + margin * 0.35
	var page_title_h: float = clampf(h * 0.045, 30.0, 48.0)
	var list_y: float = content_y + page_title_h + margin * 0.28
	var list_bottom: float = h - margin * 0.65
	var list_h: float = maxf(1.0, list_bottom - list_y)
	var row_h: float = clampf(float(Fonts.body_size()) * 3.35 + float(Fonts.heading_size()) * 1.30 + 30.0, 120.0, 220.0)
	var row_gap: float = clampf(gap * 0.60, 6.0, 12.0)
	var header_h: float = clampf(float(Fonts.body_size()) * 1.55, 24.0, 44.0)
	var header_gap: float = clampf(gap * 0.55, 6.0, 12.0)
	var scrollbar_w: float = 8.0
	return {
		"w": w, "h": h, "margin": margin, "gap": gap,
		"top_bar": top_bar, "hud_radius": float(hm["hud_radius"]),
		"title_h": float(hm["title_h"]), "menu_h": float(hm["menu_h"]),
		"menu_center_y": float(hm["menu_center_y"]),
		"card_w": (w - margin * 2.0 - gap * 2.0) / float(GRID_COLS),
		"card_h": 120.0,
		"grid_x": margin, "grid_y": list_y, "grid_h": list_h, "grid_bottom": list_bottom,
		"tab_x": margin, "tab_y": list_y, "tab_w": 1.0, "tab_h": 1.0,
		"content_y": content_y, "page_title_h": page_title_h,
		"page_title_center_y": content_y + page_title_h * 0.5,
		"list_y": list_y, "list_bottom": list_bottom, "list_h": list_h,
		"row_h": row_h, "row_gap": row_gap,
		"header_h": header_h, "header_gap": header_gap,
		"scrollbar_w": scrollbar_w,
		"row_x": margin, "row_w": maxf(40.0, w - margin * 2.0 - scrollbar_w - 6.0),
		"scrollbar_x": w - margin - scrollbar_w,
	}


func _content_height(m: Dictionary) -> float:
	var items: Array = _cached_items()
	var total: float = 0.0
	for raw in items:
		var item: Dictionary = raw
		if str(item.get("type", "")) == "header":
			total += float(m["header_h"]) + float(m["header_gap"])
		else:
			total += float(m["row_h"]) + float(m["row_gap"])
	return maxf(0.0, total - float(m["row_gap"]))


func max_scroll() -> float:
	var m: Dictionary = _metrics()
	return maxf(0.0, _content_height(m) - float(m["list_h"]))


func set_scroll_offset(value: float) -> void:
	var next_value: float = clampf(value, 0.0, max_scroll())
	if is_equal_approx(next_value, scroll_offset):
		return
	scroll_offset = next_value
	queue_redraw()


func scroll_by(delta_px: float) -> void:
	set_scroll_offset(scroll_offset + delta_px)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var m: Dictionary = _metrics()
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	# Draw scrollable content first; the opaque header/title band covers rows
	# scrolling underneath it.
	var list_y: float = float(m["list_y"])
	var list_bottom: float = float(m["list_bottom"])
	var y: float = list_y - scroll_offset
	var items: Array = _cached_items()
	for raw in items:
		var item: Dictionary = raw
		if str(item.get("type", "")) == "header":
			var header_h: float = float(m["header_h"])
			if y + header_h >= list_y and y <= list_bottom:
				_draw_section_header(m, item, y, header_h)
			y += header_h + float(m["header_gap"])
		else:
			var row_h: float = float(m["row_h"])
			if y + row_h >= list_y and y <= list_bottom:
				_draw_achievement_row(m, item.get("data", {}), y, row_h)
			y += row_h + float(m["row_gap"])
	# Bottom margin mask.
	draw_rect(Rect2(0.0, list_bottom, size.x, size.y - list_bottom), Palette.BACKGROUND, true)
	# Opaque header + page-title band.
	draw_rect(Rect2(0.0, 0.0, size.x, list_y), Palette.BACKGROUND, true)
	AppHeader.draw_title(self, size)
	_draw_achievements_button(_header_achievements_center(), float(m["hud_radius"]))
	_draw_leaderboard_button(_header_leaderboard_center(), float(m["hud_radius"]))
	var count: int = progression.vault_count() if progression != null else 0
	_draw_vault_button(_header_vault_center(), _header_vault_radius(), count)
	_draw_levels_button(_header_levels_center(), float(m["hud_radius"]))
	_draw_flag_button(_header_flag_center(), float(m["hud_radius"]))
	_draw_about_button(_header_about_center(), float(m["hud_radius"]))
	_draw_settings_button(_header_settings_center(), float(m["hud_radius"]))
	var heading: Font = Fonts.heading()
	if heading != null:
		var title: String = I18n.t(UiText.ACHIEVEMENTS_TITLE)
		var title_size: int = Fonts.fit_size(heading, title, int(clampf(float(m["page_title_h"]) * 0.78, 22.0, 34.0)), float(m["w"]) - float(m["margin"]) * 2.0, 18)
		var tw: Vector2 = heading.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size)
		draw_string(heading,
			Vector2(float(m["w"]) * 0.5 - tw.x * 0.5, float(m["page_title_center_y"]) + tw.y * 0.32),
			title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Palette.WHITE)
	_draw_scrollbar(m)


func _draw_scrollbar(m: Dictionary) -> void:
	var max_s: float = max_scroll()
	if max_s <= 0.5:
		return
	var list_y: float = float(m["list_y"])
	var list_h: float = float(m["list_h"])
	var content_h: float = list_h + max_s
	var track_w: float = float(m["scrollbar_w"])
	var track_x: float = float(m["scrollbar_x"])
	var thumb_h: float = clampf(list_h * list_h / maxf(1.0, content_h), 28.0, list_h)
	var thumb_y: float = list_y + (list_h - thumb_h) * clampf(scroll_offset / max_s, 0.0, 1.0)
	draw_rect(Rect2(track_x, list_y, track_w, list_h), Palette.alpha(Palette.BORDER, 0.35), true)
	draw_rect(Rect2(track_x, thumb_y, track_w, thumb_h), Palette.alpha(Palette.WHITE, 0.65), true)


func _draw_section_header(m: Dictionary, item: Dictionary, y: float, header_h: float) -> void:
	var font: Font = Fonts.heading()
	if font == null:
		return
	var label: String = str(item.get("label", ""))
	var count_text: String = str(int(item.get("count", 0)))
	var x: float = float(m["margin"])
	var text_size: int = int(clampf(header_h * 0.52, 14.0, 24.0))
	var baseline: float = y + header_h * 0.66
	draw_string(font, Vector2(x, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, Palette.alpha(Palette.WHITE, 0.86))
	var count_size: Vector2 = font.get_string_size(count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size)
	draw_string(font, Vector2(float(m["w"]) - float(m["margin"]) - count_size.x, baseline), count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, Palette.alpha(Palette.WHITE, 0.62))
	var line_y: float = y + header_h - 2.0
	draw_line(Vector2(x, line_y), Vector2(float(m["w"]) - float(m["margin"]), line_y), Palette.alpha(Palette.BORDER, 0.45), 1.0)


func _icon_for(key: String) -> Texture2D:
	if _icon_cache.has(key):
		return _icon_cache[key] as Texture2D
	var path: String = "res://assets/achievements/%s.png" % key
	var texture: Texture2D = null
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_icon_cache[key] = texture
	return texture


func _draw_texture_fit(texture: Texture2D, target: Rect2, modulate: Color) -> void:
	if texture == null:
		return
	var tex_size: Vector2 = texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var scale_factor: float = minf(target.size.x / tex_size.x, target.size.y / tex_size.y)
	var draw_size: Vector2 = tex_size * scale_factor
	var draw_pos: Vector2 = target.position + (target.size - draw_size) * 0.5
	draw_texture_rect(texture, Rect2(draw_pos, draw_size), false, modulate)


func _draw_achievement_row(m: Dictionary, row: Dictionary, y: float, row_h: float) -> void:
	var unlocked: bool = bool(row.get("unlocked", false))
	var rect := Rect2(float(m["row_x"]), y, float(m["row_w"]), row_h)
	var fill: Color = Palette.PANEL if unlocked else (Palette.BACKGROUND if Palette.is_retro() else Palette.alpha(Palette.PANEL, 0.62))
	var border: Color = Palette.tier_color("legendary") if unlocked else Palette.BORDER
	if not Palette.is_retro():
		fill = Palette.alpha(Palette.PANEL_LIGHT, 0.92) if unlocked else Palette.alpha(Palette.PANEL, 0.55)
		border = Palette.alpha(Palette.tier_color("legendary"), 0.95) if unlocked else Palette.alpha(Palette.BORDER, 0.52)
	_draw_box(rect, fill, border, int(clampf(row_h * 0.22, 10.0, 24.0)), 2 if unlocked else 1)
	var pad: float = clampf(row_h * 0.18, 10.0, 20.0)
	var badge_side: float = clampf(row_h * 0.62, 50.0, 96.0)
	var badge_rect := Rect2(rect.position.x + pad, rect.get_center().y - badge_side * 0.5, badge_side, badge_side)
	var badge_border: Color = Palette.tier_color("legendary") if unlocked else Palette.BORDER
	if not Palette.is_retro():
		badge_border = Palette.alpha(Palette.tier_color("legendary"), 0.95) if unlocked else Palette.alpha(Palette.BORDER, 0.55)
	var texture: Texture2D = _icon_for(str(row.get("key", "")))
	if texture != null:
		var modulate: Color = Color.WHITE if unlocked else Color(0.56, 0.60, 0.68, 0.68)
		_draw_texture_fit(texture, badge_rect.grow(-2.0), modulate)
		_draw_box(badge_rect, Color(0.0, 0.0, 0.0, 0.0), badge_border, int(badge_side * 0.26), 2)
		if not unlocked:
			var lock_side: float = badge_side * 0.36
			var lock_rect := Rect2(badge_rect.end.x - lock_side * 0.85, badge_rect.end.y - lock_side * 0.85, lock_side, lock_side)
			_draw_box(lock_rect, Palette.PANEL, Palette.BORDER, int(lock_side * 0.5), 1)
			IconArt.draw(self, lock_rect.get_center(), lock_side * 0.62, "lock", Palette.alpha(Palette.WHITE, 0.82))
	else:
		var badge_fill: Color = Palette.tier_color("legendary") if unlocked else Palette.PANEL
		if not Palette.is_retro():
			badge_fill = Palette.alpha(Palette.tier_color("legendary"), 0.24) if unlocked else Palette.alpha(Palette.PANEL, 0.72)
		_draw_box(badge_rect, badge_fill, badge_border, int(badge_side * 0.26), 2)
		var icon_color: Color = Palette.WHITE if unlocked else Palette.alpha(Palette.WHITE, 0.55)
		IconArt.draw(self, badge_rect.get_center(), badge_side * 0.56, "achievements" if unlocked else "lock", icon_color)
	var text_x: float = badge_rect.end.x + pad * 0.9
	var points_w: float = clampf(rect.size.x * 0.13, 64.0, 110.0)
	var text_right: float = rect.end.x - pad - points_w
	var text_w: float = maxf(40.0, text_right - text_x)
	var heading: Font = Fonts.heading()
	var body: Font = Fonts.body()
	var name_text: String = str(row.get("name", ""))
	var name_size: int = int(clampf(row_h * 0.21, 18.0, 30.0))
	if heading != null:
		name_size = Fonts.fit_size(heading, name_text, name_size, text_w, 13)
		var ns: Vector2 = heading.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size)
		draw_string(heading,
			Vector2(text_x, rect.position.y + pad + float(name_size) * 0.95),
			name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size,
			Palette.WHITE if unlocked else Palette.alpha(Palette.WHITE, 0.68))
		# Points at right.
		var points_text: String = str(int(row.get("points", 0)))
		var points_size: int = int(clampf(row_h * 0.21, 16.0, 26.0))
		var ps: Vector2 = heading.get_string_size(points_text, HORIZONTAL_ALIGNMENT_LEFT, -1, points_size)
		var points_right: float = rect.end.x - pad
		draw_string(heading,
			Vector2(points_right - ps.x, rect.get_center().y + ps.y * 0.32),
			points_text, HORIZONTAL_ALIGNMENT_LEFT, -1, points_size,
			Palette.alpha(Palette.WHITE, 0.86 if unlocked else 0.5))
		var star_r: float = clampf(points_size * 0.42, 7.0, 12.0)
		IconArt.draw(self, Vector2(points_right - ps.x - star_r * 1.6, rect.get_center().y), star_r * 2.0, "star",
			Palette.tier_color("legendary") if unlocked else Palette.alpha(Palette.WHITE, 0.42))
	if body != null:
		var desc_text: String = str(row.get("description", ""))
		if desc_text != "":
			var desc_size: int = Fonts.body_size()
			var desc_y: float = rect.position.y + pad + float(name_size) * 1.15 + float(desc_size) * 0.95
			var desc_color: Color = Palette.alpha(Palette.WHITE, 0.78) if unlocked else Palette.alpha(Palette.WHITE, 0.50)
			var max_lines: int = 3
			draw_multiline_string(body,
				Vector2(text_x, desc_y),
				desc_text, HORIZONTAL_ALIGNMENT_LEFT, text_w, desc_size, max_lines, desc_color)
