extends RefCounted
## Shared app header title line: Logophilia logo + edition short name on the
## left (wordmark replaces the "Logophilia" text). Layout metrics live in
## BoardLayout.header_metrics() so the top menu and board/explorer all reserve
## the same notch-safe header strip.

const Palette = preload("res://src/themes/default_palette.gd")
const Fonts = preload("res://src/themes/fonts.gd")
const AssetArt = preload("res://src/presentation/asset_art.gd")
const BoardLayout = preload("res://src/presentation/board_layout.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")


static func title_text() -> String:
	return AppIdentity.short_name()


static func draw_title(canvas: CanvasItem, host_size: Vector2, left_inset: float = 0.0) -> void:
	if host_size.x <= 0.0 or host_size.y <= 0.0:
		return
	var m: Dictionary = BoardLayout.header_metrics(host_size)
	var logo_rect: Rect2 = m["logo_rect"]
	logo_rect.position.x += left_inset
	AssetArt.draw_fit(canvas, AssetArt.LOGOPHILIA_LOGO, logo_rect, Palette.WHITE)
	var font: Font = Fonts.heading()
	if font == null:
		return
	var font_size: int = Fonts.scaled(int(m["title_font_size"]))
	var label: String = title_text()
	var ts: Vector2 = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var x: float = float(m["title_x"]) + left_inset
	var y: float = float(m["title_center_y"]) + ts.y * 0.32
	canvas.draw_string(font, Vector2(x, y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Palette.WHITE)


static func title_rect(host_size: Vector2, left_inset: float = 0.0) -> Rect2:
	var m: Dictionary = BoardLayout.header_metrics(host_size)
	var logo_rect: Rect2 = m["logo_rect"]
	logo_rect.position.x += left_inset
	var font: Font = Fonts.heading()
	var text_w: float = 0.0
	if font != null:
		text_w = font.get_string_size(title_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, Fonts.scaled(int(m["title_font_size"]))).x
	var w: float = (float(m["title_x"]) + left_inset - logo_rect.position.x) + text_w
	return Rect2(logo_rect.position.x, 0.0, w, float(m["title_h"]))


static func title_hit_rect(host_size: Vector2, left_inset: float = 0.0) -> Rect2:
	## The logo + app-name title line is the Home target; add horizontal touch padding.
	return title_rect(host_size, left_inset).grow_individual(8.0, 0.0, 8.0, 0.0)
