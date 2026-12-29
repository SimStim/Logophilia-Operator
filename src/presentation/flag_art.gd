extends RefCounted
## Small programmatic language flags for the top-bar language switcher:
## USA for English, Germany for German, Bolivia for Spanish, Brazil for
## Brazilian Portuguese. Flag colours stay fixed across app themes.

const USA_RED: Color = Color("#b22234")
const USA_BLUE: Color = Color("#3c3b6e")
const USA_WHITE: Color = Color("#ffffff")
const GERMANY_BLACK: Color = Color("#1a1a1a")
const GERMANY_RED: Color = Color("#dd0000")
const GERMANY_GOLD: Color = Color("#ffce00")
const BOLIVIA_RED: Color = Color("#d52b1e")
const BOLIVIA_YELLOW: Color = Color("#f9e300")
const BOLIVIA_GREEN: Color = Color("#007a33")
const BRAZIL_GREEN: Color = Color("#009c3b")
const BRAZIL_YELLOW: Color = Color("#ffdf00")
const BRAZIL_BLUE: Color = Color("#002776")
const BRAZIL_WHITE: Color = Color("#ffffff")


static func draw_flag(canvas: CanvasItem, rect: Rect2, kind: String, border_color: Color = Color.TRANSPARENT) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	match kind:
		"germany":
			_draw_germany(canvas, rect)
		"bolivia":
			_draw_bolivia(canvas, rect)
		"brazil":
			_draw_brazil(canvas, rect)
		_:
			_draw_usa(canvas, rect)
	if border_color.a > 0.0:
		canvas.draw_rect(rect, border_color, false, maxf(1.0, rect.size.y * 0.065))


static func _draw_usa(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, USA_WHITE, true)
	var stripes: int = 7
	var stripe_h: float = rect.size.y / float(stripes)
	for i in range(stripes):
		if i % 2 == 0:
			canvas.draw_rect(Rect2(rect.position.x, rect.position.y + float(i) * stripe_h, rect.size.x, stripe_h + 0.5), USA_RED, true)
	var canton := Rect2(rect.position, Vector2(rect.size.x * 0.44, stripe_h * 4.0))
	canvas.draw_rect(canton, USA_BLUE, true)
	var dot_r: float = maxf(0.45, rect.size.y * 0.024)
	for col in range(4):
		for row in range(3):
			var cx: float = canton.position.x + canton.size.x * (0.20 + 0.20 * float(col))
			var cy: float = canton.position.y + canton.size.y * (0.22 + 0.28 * float(row))
			canvas.draw_circle(Vector2(cx, cy), dot_r, USA_WHITE)


static func _draw_germany(canvas: CanvasItem, rect: Rect2) -> void:
	var band_h: float = rect.size.y / 3.0
	canvas.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, band_h + 0.5), GERMANY_BLACK, true)
	canvas.draw_rect(Rect2(rect.position.x, rect.position.y + band_h, rect.size.x, band_h + 0.5), GERMANY_RED, true)
	canvas.draw_rect(Rect2(rect.position.x, rect.position.y + band_h * 2.0, rect.size.x, band_h + 0.5), GERMANY_GOLD, true)


static func _draw_bolivia(canvas: CanvasItem, rect: Rect2) -> void:
	var band_h: float = rect.size.y / 3.0
	canvas.draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, band_h + 0.5), BOLIVIA_RED, true)
	canvas.draw_rect(Rect2(rect.position.x, rect.position.y + band_h, rect.size.x, band_h + 0.5), BOLIVIA_YELLOW, true)
	canvas.draw_rect(Rect2(rect.position.x, rect.position.y + band_h * 2.0, rect.size.x, band_h + 0.5), BOLIVIA_GREEN, true)


static func _draw_brazil(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, BRAZIL_GREEN, true)
	var c: Vector2 = rect.get_center()
	var w: float = rect.size.x
	var h: float = rect.size.y
	var diamond: PackedVector2Array = PackedVector2Array([
		Vector2(c.x, c.y - h * 0.40),
		Vector2(c.x + w * 0.38, c.y),
		Vector2(c.x, c.y + h * 0.40),
		Vector2(c.x - w * 0.38, c.y),
	])
	canvas.draw_colored_polygon(diamond, BRAZIL_YELLOW)
	var r: float = minf(w, h) * 0.25
	canvas.draw_circle(c, r, BRAZIL_BLUE)
	var band_w: float = maxf(1.0, r * 0.24)
	canvas.draw_line(c + Vector2(-r * 0.66, r * 0.20), c + Vector2(r * 0.66, -r * 0.20), BRAZIL_WHITE, band_w, true)
