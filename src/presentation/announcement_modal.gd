extends Control
## Full-size scrollable announcement modal: ordered text/image rows with a
## fixed Close button at the bottom. Images wider than the content area are
## scaled down to fit width; narrower images keep their size and are centered.

const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const BoardLayout = preload("res://src/presentation/board_layout.gd")
const I18n = preload("res://src/app/i18n.gd")
const UiText = preload("res://src/app/ui_text.gd")
const ExternalLinks = preload("res://src/app/external_links.gd")
const KineticScroll = preload("res://src/presentation/kinetic_scroll.gd")

signal closed

var _entries: Array = []
var _layout_items: Array = []
var _content_height: float = 0.0
var scroll_offset: float = 0.0
var _pointer_down: bool = false
var _pointer_dragged: bool = false
var _pointer_start: Vector2 = Vector2.ZERO
var _pointer_start_scroll: float = 0.0
var _scroll_clip: Control = null
var _closing_queued: bool = false
var link_open_handler: Callable = Callable()
var link_observer: Callable = Callable()
var _scroll_kinetics: RefCounted = KineticScroll.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(_on_resized)
	set_process(true)
	_scroll_clip = Control.new()
	_scroll_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll_clip.clip_contents = true
	_scroll_clip.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_scroll_clip)
	_scroll_clip.draw.connect(_draw_content)
	_rebuild_layout()
	_sync_scroll_clip()


func set_announcement(entries: Array) -> void:
	_entries = []
	for raw in entries:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw
		var kind: String = str(entry.get("kind", ""))
		if kind == "":
			if entry.has("text"):
				kind = "text"
			elif entry.has("image"):
				kind = "image"
		if kind == "text":
			var text: String = str(entry.get("text", ""))
			if text.strip_edges() != "":
				_entries.append({"kind": "text", "text": text})
		elif kind == "image":
			var tex: Texture2D = decode_base64_image(str(entry.get("image", "")))
			if tex != null:
				_entries.append({"kind": "image", "texture": tex})
	_scroll_kinetics.stop()
	scroll_offset = 0.0
	_rebuild_layout()
	_sync_scroll_clip()
	queue_redraw()


func row_count() -> int:
	return _layout_items.size()


func row_kind(index: int) -> String:
	if index < 0 or index >= _layout_items.size():
		return ""
	return str((_layout_items[index] as Dictionary).get("kind", ""))


func row_text(index: int) -> String:
	if index < 0 or index >= _layout_items.size():
		return ""
	var item: Dictionary = _layout_items[index]
	if str(item.get("kind", "")) != "text":
		return ""
	return "\n".join(PackedStringArray(item.get("lines", [])))


func item_rect(index: int) -> Rect2:
	if index < 0 or index >= _layout_items.size():
		return Rect2()
	return (_layout_items[index] as Dictionary)["rect"]


func content_height() -> float:
	return _content_height


func max_scroll() -> float:
	var sr: Rect2 = _scroll_rect()
	return maxf(0.0, _content_height - sr.size.y)


func scroll_rect() -> Rect2:
	return _scroll_rect()


func close_button_rect() -> Rect2:
	var panel: Rect2 = _panel_rect()
	var btn_w: float = clampf(panel.size.x * 0.42, 180.0, 320.0)
	var btn_h: float = clampf(panel.size.y * 0.045, 44.0, 64.0)
	var bottom_pad: float = clampf(panel.size.y * 0.028, 16.0, 26.0)
	return Rect2(panel.get_center().x - btn_w * 0.5, panel.end.y - bottom_pad - btn_h, btn_w, btn_h)


func button_at(pos: Vector2) -> String:
	if close_button_rect().has_point(pos):
		return "announcement_close"
	return ""


func link_rects() -> Array:
	## Clickable link rects in modal coordinates, including scroll offset.
	var out: Array = []
	var font: Font = Fonts.body()
	if font == null:
		return out
	var sr: Rect2 = _scroll_rect()
	for raw in _layout_items:
		var item: Dictionary = raw
		if str(item.get("kind", "")) != "text":
			continue
		var rect: Rect2 = item["rect"]
		var font_size: int = int(item.get("font_size", Fonts.body_size()))
		var line_h: float = float(item.get("line_h", float(font_size) * 1.35))
		var lines: Array = item.get("lines", [])
		for i in range(lines.size()):
			var line: String = str(lines[i])
			var line_top: float = sr.position.y + rect.position.y - scroll_offset + float(i) * line_h
			if line_top + line_h < sr.position.y or line_top > sr.end.y:
				continue
			for span in _link_spans_in_line(line):
				var start: int = int(span["start"])
				var end: int = int(span["end"])
				var prefix_w: float = font.get_string_size(line.substr(0, start),
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
				var link_w: float = font.get_string_size(line.substr(start, end - start),
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
				out.append({
					"url": str(span["url"]),
					"rect": Rect2(sr.position.x + rect.position.x + prefix_w, line_top, link_w, line_h),
				})
	return out


func link_at(pos: Vector2) -> String:
	if not _scroll_rect().has_point(pos):
		return ""
	for entry in link_rects():
		var rect: Rect2 = entry["rect"]
		if rect.grow_individual(8.0, 3.0, 8.0, 3.0).has_point(pos):
			return str(entry["url"])
	return ""


func _apply_scroll_offset(value: float) -> void:
	var next_value: float = clampf(value, 0.0, max_scroll())
	if is_equal_approx(next_value, scroll_offset):
		return
	scroll_offset = next_value
	if _scroll_clip != null:
		_scroll_clip.queue_redraw()
	queue_redraw()


func set_scroll_offset(value: float) -> void:
	_scroll_kinetics.stop()
	_apply_scroll_offset(value)


func scroll_by(delta_px: float) -> void:
	_scroll_kinetics.stop()
	_apply_scroll_offset(scroll_offset + delta_px)


func _process(delta: float) -> void:
	if not visible or not _scroll_kinetics.active:
		return
	_apply_scroll_offset(_scroll_kinetics.step(delta, scroll_offset, max_scroll()))


func _panel_margin() -> float:
	return float(BoardLayout.header_metrics(size)["margin"])


func _panel_rect() -> Rect2:
	var margin: float = _panel_margin()
	var w: float = maxf(1.0, size.x - margin * 2.0)
	var h: float = maxf(1.0, size.y - margin * 2.0)
	return Rect2(margin, margin, w, h)


func _panel_pad(panel: Rect2) -> float:
	return clampf(panel.size.x * 0.05, 20.0, 34.0)


func _title_height() -> float:
	var panel: Rect2 = _panel_rect()
	return clampf(panel.size.y * 0.085, 54.0, 82.0)


func _title_rect() -> Rect2:
	var panel: Rect2 = _panel_rect()
	var pad: float = _panel_pad(panel)
	return Rect2(panel.position.x + pad, panel.position.y, panel.size.x - pad * 2.0, _title_height())


func _scroll_rect() -> Rect2:
	var panel: Rect2 = _panel_rect()
	var pad: float = _panel_pad(panel)
	var close_rect: Rect2 = close_button_rect()
	var gap: float = clampf(panel.size.y * 0.028, 16.0, 28.0)
	var title_gap: float = clampf(panel.size.y * 0.012, 6.0, 14.0)
	var top: float = panel.position.y + _title_height() + title_gap
	var bottom: float = close_rect.position.y - gap
	return Rect2(
		panel.position.x + pad,
		top,
		maxf(1.0, panel.size.x - pad * 2.0),
		maxf(1.0, bottom - top)
	)


func _sync_scroll_clip() -> void:
	if _scroll_clip == null:
		return
	var sr: Rect2 = _scroll_rect()
	_scroll_clip.position = sr.position
	_scroll_clip.size = sr.size
	_scroll_clip.queue_redraw()


func _on_resized() -> void:
	_rebuild_layout()
	_sync_scroll_clip()
	queue_redraw()


func _rebuild_layout() -> void:
	_layout_items = []
	var sr: Rect2 = _scroll_rect()
	var content_w: float = maxf(1.0, sr.size.x)
	var font: Font = Fonts.body()
	var font_size: int = Fonts.body_size()
	var line_h: float = float(font_size) * 1.35
	var gap: float = clampf(content_w * 0.03, 12.0, 22.0)
	var cursor_y: float = 0.0
	for raw in _entries:
		var entry: Dictionary = raw
		var kind: String = str(entry.get("kind", ""))
		if kind == "text":
			var lines: Array[String] = _wrap_text(font, str(entry.get("text", "")), font_size, content_w)
			if lines.is_empty():
				continue
			var text_h: float = float(lines.size()) * line_h
			_layout_items.append({
				"kind": "text",
				"rect": Rect2(0.0, cursor_y, content_w, text_h),
				"lines": lines,
				"font_size": font_size,
				"line_h": line_h,
			})
			cursor_y += text_h + gap
		elif kind == "image":
			var tex: Texture2D = entry.get("texture", null)
			if tex == null:
				continue
			var tex_size: Vector2 = tex.get_size()
			if tex_size.x <= 0.0 or tex_size.y <= 0.0:
				continue
			var scale: float = 1.0
			if tex_size.x > content_w:
				scale = content_w / tex_size.x
			var draw_size: Vector2 = tex_size * scale
			var draw_x: float = (content_w - draw_size.x) * 0.5
			_layout_items.append({
				"kind": "image",
				"rect": Rect2(draw_x, cursor_y, draw_size.x, draw_size.y),
				"texture": tex,
			})
			cursor_y += draw_size.y + gap
	if not _layout_items.is_empty():
		cursor_y -= gap
	_content_height = maxf(0.0, cursor_y)
	scroll_offset = clampf(scroll_offset, 0.0, max_scroll())


func _wrap_text(font: Font, text: String, font_size: int, max_width: float) -> Array[String]:
	var out: Array[String] = []
	if font == null:
		return out
	for raw_para in text.replace("\r", "").split("\n", true):
		var para: String = str(raw_para)
		if para == "":
			out.append("")
			continue
		var current: String = ""
		for raw_word in para.split(" ", false):
			var word: String = str(raw_word)
			var trial: String = word if current == "" else current + " " + word
			if font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
				current = trial
				continue
			if current != "":
				out.append(current)
				current = ""
			if font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= max_width:
				current = word
			else:
				var chunk: String = ""
				for ci in range(word.length()):
					var ch: String = word.substr(ci, 1)
					var test: String = chunk + ch
					if chunk != "" and font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width:
						out.append(chunk)
						chunk = ch
					else:
						chunk = test
				current = chunk
		if current != "":
			out.append(current)
	return out


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.68), true)
	var panel: Rect2 = _panel_rect()
	_draw_box(panel, Palette.PANEL, Palette.WHITE, int(clampf(panel.size.x * 0.025, 14.0, 24.0)), 3)
	_draw_title()
	_draw_text_button(close_button_rect(), I18n.t(UiText.COMMON_CLOSE))


func _draw_title() -> void:
	var font: Font = Fonts.heading()
	if font == null:
		return
	var title: String = I18n.t(UiText.ANNOUNCEMENT_TITLE)
	var title_rect: Rect2 = _title_rect()
	var font_size: int = Fonts.fit_size(font, title, 30, title_rect.size.x, 18)
	var baseline: float = Fonts.centered_baseline(font, font_size, title_rect.get_center().y)
	draw_string(font, Vector2(title_rect.position.x, baseline), title,
		HORIZONTAL_ALIGNMENT_CENTER, title_rect.size.x, font_size, Palette.WHITE)


func _draw_content() -> void:
	if _scroll_clip == null:
		return
	var clip_h: float = _scroll_clip.size.y
	for raw in _layout_items:
		var item: Dictionary = raw
		var rect: Rect2 = item["rect"]
		var y: float = rect.position.y - scroll_offset
		if y > clip_h or y + rect.size.y < 0.0:
			continue
		if str(item.get("kind", "")) == "image":
			var tex: Texture2D = item.get("texture", null)
			if tex != null:
				_scroll_clip.draw_texture_rect(tex,
					Rect2(rect.position.x, y, rect.size.x, rect.size.y), false, Color.WHITE)
		else:
			var font: Font = Fonts.body()
			if font == null:
				continue
			var font_size: int = int(item.get("font_size", Fonts.body_size()))
			var line_h: float = float(item.get("line_h", float(font_size) * 1.35))
			var lines: Array = item.get("lines", [])
			for i in range(lines.size()):
				var line_top: float = y + float(i) * line_h
				if line_top + line_h < 0.0 or line_top > clip_h:
					continue
				var baseline: float = Fonts.centered_baseline(font, font_size, line_top + line_h * 0.5)
				_draw_text_line(font, font_size, str(lines[i]),
					Vector2(rect.position.x, baseline), Palette.WHITE)


func _link_spans_in_line(line: String) -> Array:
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
			if ch == " " or ch == "\t" or ch == ")" or ch == "]" or ch == "," or ch == ";" or ch == "\n":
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


func _draw_text_line(font: Font, font_size: int, line: String, pos: Vector2, color: Color) -> void:
	var spans: Array = _link_spans_in_line(line)
	if spans.is_empty():
		_scroll_clip.draw_string(font, pos, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
		return
	var cursor: int = 0
	var x: float = pos.x
	for span in spans:
		var start: int = int(span["start"])
		var end: int = int(span["end"])
		if start > cursor:
			var segment: String = line.substr(cursor, start - cursor)
			_scroll_clip.draw_string(font, Vector2(x, pos.y), segment,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
			x += font.get_string_size(segment, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var link_text: String = line.substr(start, end - start)
		var link_w: float = font.get_string_size(link_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		_scroll_clip.draw_string(font, Vector2(x, pos.y), link_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.ACCENT)
		var underline_y: float = pos.y + float(font_size) * 0.20
		_scroll_clip.draw_line(Vector2(x, underline_y), Vector2(x + link_w, underline_y),
			Palette.ACCENT, maxf(1.5, float(font_size) * 0.06), true)
		x += link_w
		cursor = end
	if cursor < line.length():
		_scroll_clip.draw_string(font, Vector2(x, pos.y), line.substr(cursor),
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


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


func _draw_text_button(rect: Rect2, label: String) -> void:
	_draw_box(rect, Palette.alpha(Palette.PANEL_LIGHT, 0.98), Palette.BORDER,
		int(clampf(rect.size.y * 0.28, 10.0, 24.0)), 2)
	var font: Font = Fonts.heading()
	if font == null:
		return
	var font_size: int = Fonts.heading_size()
	var text_size: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(font,
		Vector2(rect.get_center().x - text_size.x * 0.5, rect.get_center().y + text_size.y * 0.32),
		label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			scroll_by(-_wheel_scroll_step())
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			scroll_by(_wheel_scroll_step())
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_press(mb.position)
			else:
				_end_press(mb.position)
		_consume_event()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event
		if _pointer_down and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_update_drag(mm.position)
		_consume_event()
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_begin_press(st.position)
		else:
			_end_press(st.position)
		_consume_event()
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if _pointer_down:
			_update_drag(sd.position)
		_consume_event()
	elif event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.is_action_pressed("ui_cancel")):
			_close()
		_consume_event()


func _begin_press(pos: Vector2, timestamp: float = -1.0) -> void:
	if close_button_rect().has_point(pos):
		_close()
		return
	if _scroll_rect().has_point(pos):
		_scroll_kinetics.begin_drag(pos.y, timestamp)
		_pointer_down = true
		_pointer_dragged = false
		_pointer_start = pos
		_pointer_start_scroll = scroll_offset


func _update_drag(pos: Vector2, timestamp: float = -1.0) -> void:
	if not _pointer_down:
		return
	if not _pointer_dragged and _pointer_start.distance_to(pos) > 10.0:
		_pointer_dragged = true
	if _pointer_dragged:
		_scroll_kinetics.update_drag(pos.y, timestamp)
		_apply_scroll_offset(_pointer_start_scroll + (_pointer_start.y - pos.y))


func _end_press(pos: Vector2, timestamp: float = -1.0) -> void:
	if not _pointer_down:
		return
	var was_drag: bool = _pointer_dragged
	if was_drag:
		_apply_scroll_offset(_pointer_start_scroll + (_pointer_start.y - pos.y))
		_scroll_kinetics.end_drag(timestamp)
	else:
		_scroll_kinetics.stop()
	_pointer_down = false
	_pointer_dragged = false
	if not was_drag:
		_handle_pointer(pos)


func _handle_pointer(pos: Vector2) -> void:
	if close_button_rect().has_point(pos):
		_close()
		return
	_open_link_at(pos)


func _open_link_at(pos: Vector2) -> bool:
	var url: String = link_at(pos)
	if url == "":
		return false
	if link_open_handler.is_valid():
		if link_observer.is_valid() and ExternalLinks.is_http_url(url):
			link_observer.call(url, "announcement")
		link_open_handler.call(url)
	elif ExternalLinks.is_http_url(url):
		ExternalLinks.open(url, "announcement", link_observer)
	return true


func _wheel_scroll_step() -> float:
	return clampf(size.y * 0.12, 80.0, 180.0)


func _consume_event() -> void:
	if is_inside_tree() and get_viewport() != null:
		get_viewport().set_input_as_handled()


func _close() -> void:
	if not visible:
		return
	_scroll_kinetics.stop()
	visible = false
	set_process_input(false)
	closed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and visible and not _closing_queued:
		# Close after the back notification finishes propagating so the view
		# underneath still sees its modal guard for this same event.
		_closing_queued = true
		call_deferred("_deferred_close")


func _deferred_close() -> void:
	_closing_queued = false
	_close()


static func decode_base64_image(raw: String) -> Texture2D:
	var text: String = raw.strip_edges()
	if text.begins_with("data:"):
		var comma: int = text.find(",")
		if comma < 0:
			return null
		text = text.substr(comma + 1)
	text = text.replace("\r", "").replace("\n", "").replace(" ", "").replace("\t", "").strip_edges()
	if text == "":
		return null
	var bytes: PackedByteArray = Marshalls.base64_to_raw(text)
	if bytes.is_empty():
		return null
	var loader: String = ""
	if bytes.size() >= 12 and bytes[0] == 82 and bytes[1] == 73 and bytes[2] == 70 and bytes[3] == 70 \
			and bytes[8] == 87 and bytes[9] == 69 and bytes[10] == 66 and bytes[11] == 80:
		loader = "load_webp_from_buffer"
	elif bytes.size() >= 4 and bytes[0] == 137 and bytes[1] == 80 and bytes[2] == 78 and bytes[3] == 71:
		loader = "load_png_from_buffer"
	elif bytes.size() >= 3 and bytes[0] == 255 and bytes[1] == 216 and bytes[2] == 255:
		loader = "load_jpg_from_buffer"
	elif bytes.size() >= 2 and bytes[0] == 66 and bytes[1] == 77:
		loader = "load_bmp_from_buffer"
	else:
		return null
	var img := Image.new()
	var err: int = int(img.call(loader, bytes))
	if err != OK or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
