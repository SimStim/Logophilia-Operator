extends RefCounted
## App typography: JetBrains Mono Regular (Nerd Font Mono build, subset to the
## Latin-1 code page U+0000..U+00FF) replaces both the old heading and body
## faces. Headings still use their own sizes via heading_size()/scaled(), but
## share the same regular upright face; no italics or slanted styles are used.
## OFL license text is bundled beside the font under assets/fonts/.
##
## Universal typography knob: all UI font sizes are expressed as base logical
## pixels and routed through Fonts.scaled() / body_size() / heading_size() /
## fit_size(). Changing FONT_SCALE scales every text size consistently.

const FontScale = preload("res://src/app/font_scale.gd")

const APP_FONT = preload("res://assets/fonts/jetbrains_mono_nerd_font_mono_regular_latin1.ttf")
const HEADING_FONT = APP_FONT
const BODY_FONT = APP_FONT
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
	## Upright regular face only: italic/slanted styles are intentionally gone.
	return BODY_FONT


static func scaled(base_px: int) -> int:
	return max(1, int(round(float(base_px) * FONT_SCALE)))


static func body_size() -> int:
	return scaled(BASE_BODY_SIZE)


static func heading_size() -> int:
	return scaled(BASE_HEADING_SIZE)


static func centered_baseline(font: Font, font_size: int, center_y: float) -> float:
	## Baseline y that vertically centers the font's text box on center_y.
	return center_y + (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5


static func fit_size(font: Font, text: String, preferred: int, max_width: float, min_size: int = 12) -> int:
	var size: int = scaled(preferred)
	var min_scaled: int = scaled(min_size)
	while size > min_scaled and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_width:
		size -= 1
	return size
