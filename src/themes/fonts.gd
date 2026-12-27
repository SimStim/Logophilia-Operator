extends RefCounted
## Brand typography shared with Embers: Comfortaa for headings and navigational
## labels, EB Garamond for body copy (regular and italic). OFL license texts are
## bundled beside the font files under assets/fonts/.
##
## Universal typography knob: all UI font sizes are expressed as base logical
## pixels and routed through Fonts.scaled() / body_size() / heading_size() /
## fit_size(). Changing FONT_SCALE scales every text size consistently.

const FontScale = preload("res://src/app/font_scale.gd")

const HEADING_FONT = preload("res://assets/fonts/comfortaa.ttf")
const BODY_FONT = preload("res://assets/fonts/ebgaramond.ttf")
const BODY_ITALIC_FONT = preload("res://assets/fonts/ebgaramond_italic.ttf")
const BASE_BODY_SIZE: int = 22
const BASE_HEADING_SIZE: int = 22

static var FONT_SCALE: float = FontScale.DEFAULT_VALUE


static func apply_from_settings(settings: Dictionary) -> void:
	FONT_SCALE = FontScale.nearest_value(
		settings.get("fontScale", FontScale.DEFAULT_VALUE),
		FontScale.DEFAULT_VALUE
	)


static func apply_scale(value: float) -> void:
	FONT_SCALE = FontScale.nearest_value(value, FontScale.DEFAULT_VALUE)


static func heading() -> Font:
	return HEADING_FONT


static func body() -> Font:
	return BODY_FONT


static func body_italic() -> Font:
	return BODY_ITALIC_FONT


static func scaled(base_px: int) -> int:
	return max(1, int(round(float(base_px) * FONT_SCALE)))


static func body_size() -> int:
	return scaled(BASE_BODY_SIZE)


static func heading_size() -> int:
	return scaled(BASE_HEADING_SIZE)


static func fit_size(font: Font, text: String, preferred: int, max_width: float, min_size: int = 12) -> int:
	var size: int = scaled(preferred)
	var min_scaled: int = scaled(min_size)
	while size > min_scaled and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_width:
		size -= 1
	return size
