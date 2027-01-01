extends "res://src/presentation/level_select_view.gd"
## Full-screen leaderboard view using the standard persistent app header and
## top menu template (Vault / Levels / Flag / About / Settings). Shows the
## Play Games ranking per difficulty (stars-only tier tabs matching the level
## explorer) with a Free/Paid toggle available in both editions.

const LeaderboardService = preload("res://src/app/leaderboard_service.gd")
const UiText = preload("res://src/app/ui_text.gd")

const SET_KEYS: Dictionary = {
	"free": UiText.LEADERBOARDS_FREE,
	"paid": UiText.LEADERBOARDS_PAID,
}

var leaderboard_service: RefCounted = null
var board_sets: Array[String] = ["free", "paid"]
var selected_set: String = "free"


func bind_leaderboard(p_leaderboard_service: RefCounted, p_catalog: RefCounted, p_progression: RefCounted, p_save_store: RefCounted = null, p_audio_service: Node = null, p_achievement_service: RefCounted = null) -> void:
	leaderboard_service = p_leaderboard_service
	super.bind(p_catalog, p_progression, false, p_save_store, p_audio_service, "common", p_achievement_service)
	board_sets = ["free", "paid"]
	if leaderboard_service != null and leaderboard_service.has_signal("scores_changed"):
		var callback := Callable(self, "_on_scores_changed")
		if not leaderboard_service.is_connected("scores_changed", callback):
			leaderboard_service.connect("scores_changed", callback)
	selected_set = "free"
	if not TIERS.has(selected_tier):
		selected_tier = "common"
	_request_selected_scores(true)
	queue_redraw()


func _process(_delta: float) -> void:
	# The leaderboard view does not run the idle auto-play timer.
	pass


func _activate_levels_button() -> void:
	levels_requested.emit()


func _card_index_at(_pos: Vector2) -> int:
	return -1


func _on_scores_changed(board_set: String, tier: String) -> void:
	if board_set == selected_set and tier == selected_tier:
		queue_redraw()


func refresh_scores(force_reload: bool = true) -> void:
	_request_selected_scores(force_reload)
	queue_redraw()


func _request_selected_scores(force_reload: bool = false) -> void:
	if leaderboard_service != null and leaderboard_service.has_method("request_scores"):
		leaderboard_service.request_scores(selected_set, selected_tier, force_reload)


func _scores_state() -> Dictionary:
	if leaderboard_service != null and leaderboard_service.has_method("scores_state"):
		var raw: Variant = leaderboard_service.scores_state(selected_set, selected_tier)
		if typeof(raw) == TYPE_DICTIONARY:
			return raw as Dictionary
	return {"status": "unavailable", "entries": [], "self": {}}


func _local_cumulative_score() -> int:
	if leaderboard_service == null or not leaderboard_service.has_method("cumulative_score"):
		return 0
	return max(0, int(leaderboard_service.cumulative_score(selected_set, selected_tier)))


func _ranking_entries() -> Array:
	var state: Dictionary = _scores_state()
	var entries: Array = []
	var raw_entries: Variant = state.get("entries", [])
	if typeof(raw_entries) == TYPE_ARRAY:
		for raw in raw_entries:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var src: Dictionary = raw
			var rank: int = int(src.get("rank", 0))
			var display_rank: String = str(src.get("display_rank", ""))
			if display_rank == "" and rank > 0:
				display_rank = str(rank)
			var score: int = int(src.get("score", 0))
			var display_score: String = str(src.get("display_score", ""))
			if display_score == "":
				display_score = _format_score(score)
			entries.append({
				"rank": rank,
				"display_rank": display_rank,
				"name": str(src.get("name", "")),
				"score": score,
				"display_score": display_score,
				"is_self": bool(src.get("is_self", false)),
				"pinned_self": bool(src.get("pinned_self", false)),
				"fallback_local": false,
			})
	var has_self: bool = false
	for entry in entries:
		if bool((entry as Dictionary).get("is_self", false)):
			has_self = true
			break
	if not has_self:
		var local_score: int = _local_cumulative_score()
		if not entries.is_empty():
			if local_score > 0:
				entries.push_front({
					"rank": 0,
					"display_rank": "–",
					"name": I18n.t(UiText.LEADERBOARDS_YOU),
					"score": local_score,
					"display_score": _format_score(local_score),
					"is_self": true,
					"pinned_self": true,
					"fallback_local": true,
				})
		elif local_score > 0:
			entries.append({
				"rank": 1,
				"display_rank": "1",
				"name": I18n.t(UiText.LEADERBOARDS_YOU),
				"score": local_score,
				"display_score": _format_score(local_score),
				"is_self": true,
				"pinned_self": true,
				"fallback_local": true,
			})
	return entries


func _metrics() -> Dictionary:
	var hm: Dictionary = BoardLayout.header_metrics(size)
	var w: float = float(hm["w"])
	var h: float = float(hm["h"])
	var margin: float = float(hm["margin"])
	var gap: float = float(hm["gap"])
	var top_bar: float = float(hm["top_bar"])
	var content_y: float = top_bar + margin * 0.35
	var page_title_h: float = clampf(h * 0.040, 28.0, 44.0)
	var toggle_y: float = content_y + page_title_h + margin * 0.10
	var toggle_h: float = clampf(h * 0.046, 38.0, 54.0)
	var tabs_y: float = toggle_y + toggle_h + gap * 0.65
	var tabs_h: float = clampf(h * 0.052, 42.0, 58.0)
	var panel_y: float = tabs_y + tabs_h + margin * 0.55
	var panel_rect := Rect2(margin, panel_y, w - margin * 2.0, maxf(120.0, h - panel_y - margin * 0.7))
	var row_pad: float = clampf(panel_rect.size.x * 0.025, 10.0, 20.0)
	var row_gap: float = clampf(panel_rect.size.y * 0.012, 4.0, 10.0)
	var list_h: float = maxf(1.0, panel_rect.size.y - row_pad * 2.0)
	var row_h: float = clampf((list_h - row_gap * 9.0) / 10.0, 40.0, 64.0)
	var max_rows: int = maxi(1, int(floor((list_h + row_gap) / (row_h + row_gap))))
	var card_h: float = clampf((maxf(1.0, h - panel_y - margin * 0.7) - gap * 6.0) / 7.0, 96.0, 175.0)
	return {
		"w": w, "h": h, "margin": margin, "gap": gap,
		"top_bar": top_bar, "hud_radius": float(hm["hud_radius"]),
		"title_h": float(hm["title_h"]), "menu_h": float(hm["menu_h"]),
		"menu_center_y": float(hm["menu_center_y"]),
		"card_w": (w - margin * 2.0 - gap * 2.0) / float(GRID_COLS),
		"card_h": card_h,
		"grid_x": margin, "grid_y": panel_y, "grid_h": maxf(1.0, h - panel_y - margin * 0.7),
		"grid_bottom": h - margin * 0.7,
		"tab_x": margin, "tab_y": tabs_y,
		"tab_w": (w - margin * 2.0 - gap * float(TIERS.size() - 1)) / float(TIERS.size()),
		"tab_h": tabs_h, "tabs_gap": gap,
		"content_y": content_y, "page_title_h": page_title_h,
		"page_title_center_y": content_y + page_title_h * 0.5,
		"toggle_y": toggle_y, "toggle_h": toggle_h,
		"panel_rect": panel_rect, "row_pad": row_pad, "row_gap": row_gap,
		"row_h": row_h, "max_rows": max_rows,
	}


func _set_toggle_rects() -> Dictionary:
	var out: Dictionary = {}
	var m: Dictionary = _metrics()
	var margin: float = float(m["margin"])
	var gap: float = float(m["gap"])
	var count: int = board_sets.size()
	if count <= 0:
		return out
	var total_w: float = float(m["w"]) - margin * 2.0
	var button_w: float = (total_w - gap * float(count - 1)) / float(count)
	for i in range(count):
		var set_name: String = board_sets[i]
		out[set_name] = Rect2(margin + float(i) * (button_w + gap), float(m["toggle_y"]), button_w, float(m["toggle_h"]))
	return out


func _extra_button_at(pos: Vector2) -> String:
	var toggles: Dictionary = _set_toggle_rects()
	for set_name in toggles.keys():
		if (toggles[set_name] as Rect2).has_point(pos):
			return "set_" + str(set_name)
	return ""


func _handle_extra_button(button: String, _pos: Vector2) -> bool:
	if button.begins_with("set_"):
		var next_set: String = button.substr(4)
		if board_sets.has(next_set):
			selected_set = next_set
			_request_selected_scores(false)
			queue_redraw()
		return true
	return false


func select_tier(tier_name: String) -> void:
	if not TIERS.has(tier_name):
		return
	selected_tier = tier_name
	_request_selected_scores(false)
	queue_redraw()


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	var m: Dictionary = _metrics()
	AppHeader.draw_title(self, size)
	_draw_leaderboard_button(_header_leaderboard_center(), float(m["hud_radius"]))
	var count: int = progression.vault_count() if progression != null else 0
	_draw_vault_button(_header_vault_center(), _header_vault_radius(), count)
	_draw_levels_button(_header_levels_center(), float(m["hud_radius"]))
	_draw_flag_button(_header_flag_center(), float(m["hud_radius"]))
	_draw_about_button(_header_about_center(), float(m["hud_radius"]))
	_draw_settings_button(_header_settings_center(), float(m["hud_radius"]))
	var heading: Font = Fonts.heading()
	if heading != null:
		var title: String = I18n.t(UiText.LEADERBOARDS_TITLE)
		var title_size: int = Fonts.fit_size(heading, title, int(clampf(float(m["page_title_h"]) * 0.78, 22.0, 34.0)), float(m["w"]) - float(m["margin"]) * 2.0, 18)
		var tw: Vector2 = heading.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size)
		draw_string(heading,
			Vector2(float(m["w"]) * 0.5 - tw.x * 0.5, float(m["page_title_center_y"]) + tw.y * 0.32),
			title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Palette.WHITE)
	_draw_set_toggle()
	_draw_tier_tabs(m)
	_draw_ranking_panel(m)


func _draw_set_toggle() -> void:
	var rects: Dictionary = _set_toggle_rects()
	if rects.is_empty():
		return
	var font: Font = Fonts.heading()
	var body_size: int = maxi(Fonts.scaled(20), 16)
	for set_name in board_sets:
		var rect: Rect2 = rects[set_name]
		var selected: bool = set_name == selected_set
		var fill: Color = Palette.PANEL_LIGHT if selected else Palette.PANEL
		var border: Color = Palette.WHITE if selected else Palette.BORDER
		if not Palette.is_retro():
			fill = Palette.alpha(Palette.ACCENT, 0.24) if selected else Palette.alpha(Palette.PANEL, 0.78)
		_draw_box(rect, fill, border, int(clampf(rect.size.y * 0.30, 10.0, 20.0)), 2 if selected else 1)
		if font != null:
			var label: String = I18n.t(str(SET_KEYS.get(set_name, set_name)))
			var text_size: int = Fonts.fit_size(font, label, body_size, rect.size.x - 16.0, 13)
			var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size)
			draw_string(font,
				Vector2(rect.get_center().x - ts.x * 0.5, rect.get_center().y + ts.y * 0.32),
				label, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, Palette.WHITE)


func _draw_ranking_panel(m: Dictionary) -> void:
	var panel: Rect2 = m["panel_rect"]
	_draw_box(panel, Palette.PANEL if Palette.is_retro() else Color(Palette.PANEL, 0.92), Palette.BORDER, int(clampf(panel.size.x * 0.025, 12.0, 22.0)), 2)
	var entries: Array = _ranking_entries()
	var heading: Font = Fonts.heading()
	if entries.is_empty():
		if heading != null:
			var state: Dictionary = _scores_state()
			var status: String = str(state.get("status", "unavailable"))
			var text_key: String = UiText.LEADERBOARDS_LOADING if (status == "loading" or status == "idle") else UiText.LEADERBOARDS_EMPTY
			var label: String = I18n.t(text_key)
			var font_size: int = int(clampf(panel.size.y * 0.035, 18.0, 28.0))
			var ts: Vector2 = heading.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			draw_string(heading,
				Vector2(panel.get_center().x - ts.x * 0.5, panel.get_center().y + ts.y * 0.32),
				label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.alpha(Palette.WHITE, 0.85))
		return
	var pad: float = float(m["row_pad"])
	var gap: float = float(m["row_gap"])
	var row_h: float = float(m["row_h"])
	var max_rows: int = int(m["max_rows"])
	var shown: int = mini(entries.size(), max_rows)
	for i in range(shown):
		var entry: Dictionary = entries[i]
		var rect := Rect2(panel.position.x + pad, panel.position.y + pad + float(i) * (row_h + gap), panel.size.x - pad * 2.0, row_h)
		var is_self: bool = bool(entry.get("is_self", false))
		var fill: Color = Palette.PANEL_LIGHT if is_self else Palette.PANEL
		var border: Color = Palette.ACCENT if is_self else Palette.BORDER
		if not Palette.is_retro():
			fill = Palette.alpha(Palette.ACCENT, 0.26) if is_self else Palette.alpha(Palette.PANEL_LIGHT, 0.55)
			border = Palette.alpha(Palette.ACCENT, 0.95) if is_self else Palette.alpha(Palette.BORDER, 0.55)
		_draw_box(rect, fill, border, int(clampf(row_h * 0.28, 8.0, 18.0)), 2 if is_self else 1)
		var rank_text: String = str(entry.get("display_rank", ""))
		if rank_text != "" and not rank_text.begins_with("#") and not rank_text.begins_with("–"):
			rank_text = "#" + rank_text
		elif rank_text == "":
			rank_text = "–"
		var name_text: String = str(entry.get("name", ""))
		if name_text == "":
			name_text = I18n.t(UiText.LEADERBOARDS_YOU) if is_self else "?"
		var score_text: String = str(entry.get("display_score", ""))
		if score_text == "":
			score_text = _format_score(int(entry.get("score", 0)))
		if heading == null:
			continue
		var row_center_y: float = rect.get_center().y
		var text_size: int = int(clampf(row_h * 0.38, 18.0, 30.0))
		var rank_w: float = clampf(rect.size.x * 0.16, 64.0, 120.0)
		var rank_fit: int = Fonts.fit_size(heading, rank_text, text_size, rank_w - 12.0, 14)
		var rs: Vector2 = heading.get_string_size(rank_text, HORIZONTAL_ALIGNMENT_LEFT, -1, rank_fit)
		draw_string(heading,
			Vector2(rect.position.x + 14.0, row_center_y + rs.y * 0.32),
			rank_text, HORIZONTAL_ALIGNMENT_LEFT, -1, rank_fit, Palette.alpha(Palette.WHITE, 0.86))
		var score_w: float = clampf(rect.size.x * 0.28, 110.0, 240.0)
		var score_fit: int = Fonts.fit_size(heading, score_text, text_size, score_w - 14.0, 14)
		var ss: Vector2 = heading.get_string_size(score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, score_fit)
		draw_string(heading,
			Vector2(rect.end.x - 14.0 - ss.x, row_center_y + ss.y * 0.32),
			score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, score_fit, Palette.WHITE)
		var name_x: float = rect.position.x + 14.0 + rank_w
		var name_max_w: float = maxf(40.0, rect.end.x - 14.0 - score_w - name_x)
		var name_fit: int = Fonts.fit_size(heading, name_text, text_size, name_max_w, 12)
		var ns: Vector2 = heading.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fit)
		draw_string(heading,
			Vector2(name_x, row_center_y + ns.y * 0.32),
			name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fit, Palette.WHITE)


static func _format_score(score: int) -> String:
	var text: String = str(max(0, score))
	var out: String = ""
	while text.length() > 3:
		out = "," + text.substr(text.length() - 3) + out
		text = text.substr(0, text.length() - 3)
	return text + out
