extends RefCounted
## Raster language flags for the top-bar language switcher:
## USA for English, Germany for German, Bolivia for Spanish, Brazil for
## Brazilian Portuguese. Assets are derived from public-domain Wikimedia
## Commons SVG flag files; fixed colours independent of app themes.

const FLAGS: Dictionary = {
	"usa": preload("res://assets/flags/usa.webp"),
	"germany": preload("res://assets/flags/germany.webp"),
	"bolivia": preload("res://assets/flags/bolivia.webp"),
	"brazil": preload("res://assets/flags/brazil.webp"),
}
const DEFAULT_KIND: String = "usa"


static func texture_for(kind: String) -> Texture2D:
	if FLAGS.has(kind):
		return FLAGS[kind] as Texture2D
	if FLAGS.has(DEFAULT_KIND):
		return FLAGS[DEFAULT_KIND] as Texture2D
	return null


static func draw_flag(canvas: CanvasItem, rect: Rect2, kind: String, border_color: Color = Color.TRANSPARENT) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var tex: Texture2D = texture_for(kind)
	if tex == null:
		return
	var tex_size: Vector2 = tex.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var fit_scale: float = minf(rect.size.x / tex_size.x, rect.size.y / tex_size.y)
	var draw_size: Vector2 = tex_size * fit_scale
	var draw_rect := Rect2(rect.position + (rect.size - draw_size) * 0.5, draw_size)
	canvas.draw_texture_rect(tex, draw_rect, false)
	if border_color.a > 0.0:
		canvas.draw_rect(draw_rect, border_color, false, maxf(1.0, draw_rect.size.y * 0.065))
