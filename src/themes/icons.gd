extends RefCounted
## Monochrome UI icon library backed by Font Awesome Free 7.3.1 Solid.
## Icons: CC BY 4.0; font: SIL OFL 1.1 (license bundled under assets/fonts/).

const ICON_FONT: Font = preload("res://assets/fonts/fontawesome_free_solid_900.otf")

const GLYPHS: Dictionary = {
	"back": "\uF060",
	"arrow_left": "\uF060",
	"arrow_right": "\uF061",
	"chevron_left": "\uF053",
	"chevron_right": "\uF054",
	"restart": "\uF2F9",
	"forfeit": "\uF2F5",
	"gear": "\uF013",
	"levels": "\uF5FD",
	"next": "\uF051",
	"play": "\uF04B",
	"about": "\uF05A",
	"speaker": "\uF028",
	"music": "\uF001",
	"clock": "\uF017",
	"star": "\uF005",
	"warning": "\uF071",
	"vault": "\uE2C5",
	"tourist": "\uF007",
	"bus": "\uF55E",
	"check": "\uF00C",
	"lock": "\uF023",
	"question": "\uF059",
	"toggle_on": "\uF205",
	"toggle_off": "\uF204",
	"bullseye": "\uF140",
	"medal": "\uF5A2",
	"check_circle": "\uF058",
	"close": "\uF00D",
}


static func glyph_for(key: String) -> String:
	return str(GLYPHS.get(key, ""))


static func draw(canvas: CanvasItem, center: Vector2, size_px: float, key: String, color: Color) -> void:
	if canvas == null:
		return
	var glyph: String = glyph_for(key)
	if glyph == "":
		return
	var font_size: int = maxi(1, int(round(size_px)))
	var text_size: Vector2 = ICON_FONT.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var baseline: float = center.y + (ICON_FONT.get_ascent(font_size) - ICON_FONT.get_descent(font_size)) * 0.5
	canvas.draw_string(ICON_FONT,
		Vector2(center.x - text_size.x * 0.5, baseline),
		glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
