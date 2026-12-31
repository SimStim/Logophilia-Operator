extends RefCounted
## Raster manuscript token library. Logical colour IDs are generic; the
## visible hue asset suffix comes from Palette.COLOR_VISUALS. Sprites are the
## six coloured manuscript artworks in assets/genres/manuscript_*.webp, shared
## with the Genres instructions page and future in-game genre sprites.

const Palette = preload("res://src/themes/default_palette.gd")

const FALLBACK_COLOR: String = "color-1"
const SHADOW_TINT: Color = Color(0.0, 0.0, 0.0, 0.30)
const SHADOW_OFFSET_RATIO: Vector2 = Vector2(0.07, 0.10)

static var _texture_cache: Dictionary = {}


static func texture_for(color_id: String) -> Texture2D:
	var visual: String = Palette.visual_name(color_id)
	if visual == "":
		visual = Palette.visual_name(FALLBACK_COLOR)
	if _texture_cache.has(visual):
		return _texture_cache[visual] as Texture2D
	var path: String = "res://assets/genres/manuscript_%s.webp" % visual
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_texture_cache[visual] = tex
	return tex


static func draw_tourist(canvas: CanvasItem, center: Vector2, diameter: float, color_id: String) -> void:
	if color_id == "" or diameter <= 0.0:
		return
	var tex: Texture2D = texture_for(color_id)
	if tex == null:
		return
	var rect := Rect2(center - Vector2(diameter, diameter) * 0.5, Vector2(diameter, diameter))
	var shadow_offset := Vector2(diameter * SHADOW_OFFSET_RATIO.x, diameter * SHADOW_OFFSET_RATIO.y)
	canvas.draw_texture_rect(tex, Rect2(rect.position + shadow_offset, rect.size), false, SHADOW_TINT)
	canvas.draw_texture_rect(tex, rect, false)
