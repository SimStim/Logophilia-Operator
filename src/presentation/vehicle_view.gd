extends Control
## Raster vehicle visual. Draws a color-specific sprite fitted aspect-preserving
## into the vehicle footprint box; source art faces up and is rotated +90° in
## _draw so the nose points along local +x. Call Frank's solver highlight is a
## separate pulsing hint ring (never a persistent state marker).

const Palette = preload("res://src/themes/default_palette.gd")
const VehicleArt = preload("res://src/presentation/vehicle_art.gd")

const SHADOW_TINT: Color = Color(0.0, 0.0, 0.0, 0.44)
const SHADOW_WORLD_OFFSET: Vector2 = Vector2(4.5, 6.5)
const SHADOW_SCALE: float = 1.025

var vehicle_id: String = ""
var logical_color: String = ""
var vehicle_type: String = ""
var footprint_size: Vector2i = Vector2i(2, 1)
var hint_active: bool = false
var shadow_enabled: bool = false
var _hint_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	resized.connect(queue_redraw)
	set_process(hint_active)


func set_shadow_enabled(enabled: bool) -> void:
	if shadow_enabled == enabled:
		return
	shadow_enabled = enabled
	queue_redraw()


func set_hint_highlight(active: bool) -> void:
	if hint_active == active:
		return
	hint_active = active
	if active:
		_hint_time = 0.0
		set_process(true)
	else:
		set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not hint_active:
		set_process(false)
		return
	_hint_time += delta
	queue_redraw()


func _draw() -> void:
	if size.x <= 2.0 or size.y <= 2.0:
		return
	var tex: Texture2D = VehicleArt.texture_for(vehicle_type, logical_color)
	var tex_size: Vector2 = Vector2.ZERO
	if tex != null:
		tex_size = tex.get_size()
	if tex != null and tex_size.x > 0.0 and tex_size.y > 0.0:
		var rotated_size: Vector2 = VehicleArt.rotated_draw_size(tex_size)
		var fit_scale: float = minf(size.x / rotated_size.x, size.y / rotated_size.y)
		if fit_scale > 0.0:
			if shadow_enabled:
				# Keep the drop shadow down-right on screen regardless of the
				# vehicle's current heading/rotation.
				var local_shift: Vector2 = SHADOW_WORLD_OFFSET.rotated(-rotation)
				draw_set_transform(size * 0.5 + local_shift, PI * 0.5,
					Vector2(fit_scale, fit_scale) * SHADOW_SCALE)
				draw_texture_rect(tex, Rect2(-tex_size * 0.5, tex_size), false, SHADOW_TINT)
			draw_set_transform(size * 0.5, PI * 0.5, Vector2(fit_scale, fit_scale))
			draw_texture_rect(tex, Rect2(-tex_size * 0.5, tex_size), false)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		if shadow_enabled:
			draw_rect(Rect2(SHADOW_WORLD_OFFSET, size), SHADOW_TINT, true)
		draw_rect(Rect2(Vector2.ZERO, size), Palette.NEUTRAL_MID, true)
	if hint_active:
		var body := Rect2(Vector2(1.5, 1.5), size - Vector2(3.0, 3.0))
		var radius: int = int(clampf(min(body.size.x, body.size.y) * 0.28, 4.0, 14.0))
		_draw_hint_highlight(body, radius)


func _draw_hint_highlight(body: Rect2, radius: int) -> void:
	# Call Frank highlight: pulsing double ring + corner brackets. Shape/pulse
	# based (not hue alone), disappears after the move/input/timeout.
	var pulse: float = 0.5 + 0.5 * sin(_hint_time * 8.5)
	for i in range(2):
		var grow_amt: float = 1.5 + float(i) * 3.0 + pulse * 1.8
		var border_w: int = max(1, int(round(2.0 + pulse * 2.0 - float(i))))
		var box := StyleBoxFlat.new()
		box.bg_color = Color.TRANSPARENT
		box.border_color = Color(1.0, 0.87, 0.35, 0.55 + 0.40 * pulse - float(i) * 0.18)
		box.border_width_left = border_w
		box.border_width_top = border_w
		box.border_width_right = border_w
		box.border_width_bottom = border_w
		box.corner_radius_top_left = radius + int(grow_amt)
		box.corner_radius_top_right = radius + int(grow_amt)
		box.corner_radius_bottom_left = radius + int(grow_amt)
		box.corner_radius_bottom_right = radius + int(grow_amt)
		box.anti_aliasing = true
		draw_style_box(box, body.grow(grow_amt))
