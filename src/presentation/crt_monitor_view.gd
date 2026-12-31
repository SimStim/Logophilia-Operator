extends Control
## Overlay drawing the final CRT monitor art over the garage section. The
## semi-transparent screen glass lets the garage vehicles and CRT scanlines
## show through; the opaque bezel frames the viewport.

const AssetArt = preload("res://src/presentation/asset_art.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	if size.x <= 1.0 or size.y <= 1.0:
		return
	draw_texture_rect(AssetArt.CRT_MONITOR, Rect2(Vector2.ZERO, size), false)
