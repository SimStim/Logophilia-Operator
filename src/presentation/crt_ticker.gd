extends Control
## In-universe CRT now-playing ticker for the level board. Renders a single
## transparent strip + scrolling line into an offscreen SubViewport, then
## displays it inside the clipped garage screen area through a curvature shader
## so the line bows downward in the middle like the monitor glass. It sits
## below GarageFxView/CrtMonitorView in the layer order, so scanlines and glass
## render over it.

const Fonts = preload("res://src/themes/fonts.gd")
const I18n = preload("res://src/app/i18n.gd")
const UiText = preload("res://src/app/ui_text.gd")

const SCROLL_SPEED: float = 140.0
const FONT_BASE_SIZE: int = 20
const BACKGROUND_ALPHA: float = 0.5
const STRIP_PADDING: float = 12.0
const BOW_PIXELS: float = 10.0
const CRT_TEXT_COLOR: Color = Color("#e8e2d5")
const CRT_STRIP_COLOR: Color = Color(0.0, 0.0, 0.0, 0.5)
const BOTTOM_MARGIN_MIN: float = 16.0

const WARP_SHADER_CODE: String = """shader_type canvas_item;
uniform float bow_pixels : hint_range(0.0, 64.0) = 10.0;
uniform float viewport_height = 300.0;

void fragment() {
	vec2 c = UV - vec2(0.5);
	float bow = max(0.0, 1.0 - 4.0 * c.x * c.x);
	vec2 uv = UV;
	uv.y -= (bow_pixels / max(1.0, viewport_height)) * bow;
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		discard;
	}
	COLOR = texture(TEXTURE, uv);
}
"""

static var _shared_title: String = ""
static var _shared_text: String = ""
static var _shared_scroll_x: float = 0.0
static var _shared_text_width: float = 0.0
static var _shared_active: bool = false
static var _shared_finished: bool = false
static var _shared_warp_shader: Shader = null

var active: bool = false
var _title: String = ""
var _text: String = ""
var _scroll_x: float = 0.0
var _text_width: float = 0.0
var _strip_height: float = 0.0
var _font_size: int = FONT_BASE_SIZE
var _needs_start: bool = true
var _viewport: SubViewport = null
var _strip: ColorRect = null
var _label: Label = null
var _display: TextureRect = null
var _material: ShaderMaterial = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	set_process(false)


func _ensure_nodes() -> void:
	if _viewport != null:
		return
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.size = Vector2i(1, 1)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	_strip = ColorRect.new()
	_strip.color = CRT_STRIP_COLOR
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(_strip)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_override("font", Fonts.body())
	_label.add_theme_color_override("font_color", CRT_TEXT_COLOR)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.clip_text = false
	_viewport.add_child(_label)

	_display = TextureRect.new()
	_display.texture = _viewport.get_texture()
	_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_display.stretch_mode = TextureRect.STRETCH_SCALE
	_display.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_display.visible = false
	add_child(_display)

	_material = ShaderMaterial.new()
	if _shared_warp_shader == null:
		_shared_warp_shader = Shader.new()
		_shared_warp_shader.code = WARP_SHADER_CODE
	_material.shader = _shared_warp_shader
	_material.set_shader_parameter("bow_pixels", BOW_PIXELS)
	_display.material = _material


func warm_up_render() -> void:
	## Draw one tiny frame once so the SubViewport text path and curvature
	## shader are compiled before the first level opens.
	_ensure_nodes()
	set_geometry(Vector2(32.0, 32.0))
	_label.text = " "
	_display.visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func set_geometry(screen_size: Vector2) -> void:
	## Fits the ticker to the clipped CRT internal screen rectangle (local
	## coordinates of the parent garage layer).
	var safe: Vector2 = Vector2(maxf(1.0, screen_size.x), maxf(1.0, screen_size.y))
	position = Vector2.ZERO
	size = safe
	_ensure_nodes()
	var int_size := Vector2i(maxi(1, int(round(safe.x))), maxi(1, int(round(safe.y))))
	if _viewport.size != int_size:
		_viewport.size = int_size
	_display.position = Vector2.ZERO
	_display.size = safe
	_material.set_shader_parameter("viewport_height", float(int_size.y))
	_material.set_shader_parameter("bow_pixels", BOW_PIXELS)
	if active and _needs_start:
		_scroll_x = size.x
		_needs_start = false
	_measure()
	_layout_nodes()


func start_track(title: String) -> void:
	if title == "":
		return
	_ensure_nodes()
	_shared_finished = false
	_title = title
	_text = I18n.t(UiText.TICKER_PREFIX) + title
	active = true
	_measure()
	if size.x > 0.0:
		_scroll_x = size.x
		_needs_start = false
	else:
		_needs_start = true
	_label.text = _text
	_display.visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_layout_nodes()
	_update_shared()
	set_process(true)


func has_active_track(title: String) -> bool:
	return _shared_active and _shared_title == title and _shared_text != ""


func was_track_finished(title: String) -> bool:
	return _shared_finished and _shared_title == title and _shared_text != ""


func resume_track(title: String) -> bool:
	## Continue an already-scrolling ticker from its previous horizontal offset.
	if not has_active_track(title):
		return false
	_ensure_nodes()
	_title = _shared_title
	_text = _shared_text
	active = true
	_shared_finished = false
	_measure()
	_scroll_x = _shared_scroll_x
	_needs_start = false
	_label.text = _text
	_display.visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_layout_nodes()
	_update_shared()
	set_process(true)
	return true


func stop() -> void:
	if not active and _text == "":
		return
	if active and _title != "":
		_shared_finished = true
		_shared_title = _title
		_shared_text = _text
		_shared_scroll_x = _scroll_x
		_shared_text_width = _text_width
	active = false
	_title = ""
	_text = ""
	_shared_active = false
	if _label != null:
		_label.text = ""
	if _display != null:
		_display.visible = false
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	set_process(false)


func refresh_language() -> void:
	if _title == "":
		return
	_text = I18n.t(UiText.TICKER_PREFIX) + _title
	if _label != null:
		_label.text = _text
	_measure()
	_layout_nodes()
	_update_shared()


func _update_shared() -> void:
	_shared_active = active
	_shared_title = _title
	_shared_text = _text
	_shared_scroll_x = _scroll_x
	_shared_text_width = _text_width


func current_text() -> String:
	return _text


func scroll_x() -> float:
	return _scroll_x


func text_width() -> float:
	return _text_width


func strip_rect() -> Rect2:
	if _strip == null:
		return Rect2()
	return Rect2(_strip.position, _strip.size)


func background_alpha() -> float:
	return BACKGROUND_ALPHA


func warp_bow_pixels() -> float:
	return BOW_PIXELS


func warp_material() -> ShaderMaterial:
	return _material


func display_node() -> TextureRect:
	return _display


func _measure() -> void:
	_font_size = Fonts.scaled(FONT_BASE_SIZE)
	var font: Font = Fonts.body()
	_text_width = 0.0
	if font != null and _text != "":
		_text_width = font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size).x
	_strip_height = float(_font_size) + STRIP_PADDING


func _layout_nodes() -> void:
	if _strip == null or _label == null:
		return
	var w: float = maxf(1.0, size.x)
	var h: float = maxf(1.0, size.y)
	var bottom_margin: float = clampf(h * 0.045, BOTTOM_MARGIN_MIN, 24.0)
	var top: float = maxf(0.0, h - bottom_margin - _strip_height)
	_strip.position = Vector2(0.0, top)
	_strip.size = Vector2(w, _strip_height)
	_label.add_theme_font_size_override("font_size", _font_size)
	_label.position = Vector2(_scroll_x, top)
	_label.size = Vector2(maxf(_text_width, 1.0) + 2.0, _strip_height)


func _process(delta: float) -> void:
	if not active:
		return
	if _needs_start:
		if size.x <= 0.0:
			return
		_scroll_x = size.x
		_needs_start = false
	_scroll_x -= SCROLL_SPEED * maxf(delta, 0.0)
	_layout_nodes()
	if _scroll_x + _text_width < 0.0:
		# Last glyph has left the CRT screen edge: remove the line.
		stop()
		return
	_update_shared()
