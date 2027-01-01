extends Control
## Startup plain-color page with the level-selector loading spinner centered
## until the initial announcement check and optional announcement modal finish.

const Palette = preload("res://src/themes/default_palette.gd")

const SPINNER_SPEED: float = TAU * 1.4

var _phase: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	_phase = fposmod(_phase + maxf(delta, 0.0) * SPINNER_SPEED, TAU)
	queue_redraw()


func spinner_center() -> Vector2:
	return size * 0.5


func spinner_radius() -> float:
	return clampf(minf(size.x, size.y) * 0.065, 24.0, 48.0)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BACKGROUND, true)
	var center: Vector2 = spinner_center()
	var radius: float = spinner_radius()
	var line_w: float = maxf(4.0, radius * 0.20)
	draw_arc(center, radius, 0.0, TAU, 48, Palette.alpha(Palette.BORDER, 0.55), line_w, true)
	draw_arc(center, radius, _phase, _phase + TAU * 0.72, 40, Palette.ACCENT, line_w, true)
