extends RefCounted
## Logophilia theme tokens. Fixed palettes share one semantic API:
##   Light — Pearled Ivory base with a warm surface ladder and Ink text.
##   Dark  — Bright Cobalt surface ladder with Pearled Ivory text and Rich Gold accent.
##   C64   — exact Pepto Commodore 64 palette: Light blue border / Blue background.
##   ZX    — exact ZX Spectrum palette: Black ink on Bright white background.
## Logical colour IDs map to ink colours plus distinct non-hue shapes for UI
## tokens; raster vehicle/tourist sprites use authored colour variants selected
## by colour ID. Retro themes use only exact palette hex codes for palette
## tokens (no shading/lightening/lerping).

const THEME_MODES: Array[String] = ["system", "light", "dark", "c64", "zx"]
const DEFAULT_THEME: String = "system"
const RETRO_THEME_KEYS: Array[String] = ["c64", "zx"]

const DEFAULT_COLOR_ID: String = "color-1"
const COLOR_IDS: Array[String] = ["color-1", "color-2", "color-3", "color-4", "color-5", "color-6"]
## Logical colour IDs are generic; actual visible hue assignments are centralized
## here so level data and gameplay stay colour-name agnostic.
const COLOR_VISUALS: Dictionary = {
	"color-1": "red",
	"color-2": "blue",
	"color-3": "green",
	"color-4": "yellow",
	"color-5": "teal",
	"color-6": "purple",
}

const SHAPES: Dictionary = {
	"color-1": "circle",
	"color-2": "square",
	"color-3": "triangle",
	"color-4": "diamond",
	"color-5": "cross",
	"color-6": "hexagon",
}

const LIGHT_THEME: Dictionary = {
	"ink": {
		"color-1": Color("#b33b32"),
		"color-2": Color("#416392"),
		"color-3": Color("#36482e"),
		"color-4": Color("#9a7b2e"),
		"color-5": Color("#2f7f7f"),
		"color-6": Color("#7a4fa8"),
	},
	"neutral_body": Color("#dfe2e6"),
	"neutral_dark": Color("#3e4837"),
	"neutral_mid": Color("#6c6f69"),
	"skin": Color("#e7c3a0"),
	"hair": Color("#5a3f2d"),
	"background": Color("#f0e4d2"),
	"panel": Color("#faf4ea"),
	"panel_light": Color("#fffdf8"),
	"border": Color("#b8a88d"),
	"white": Color("#1c1b1f"),
	"accent": Color("#416392"),
	"gold": Color("#c8b273"),
	"on_ink": Color("#fffdf8"),
	"highlight_bg": Color("#dce7f4"),
	"terminal_bg": Color("#efe6d7"),
	"terminal_lane_bg": Color("#e7dccb"),
	"terminal_slot_bg": Color("#faf4ea"),
	"warning": Color("#8a6a28"),
	"warning_bg": Color("#f5e1b8"),
}

const DARK_THEME: Dictionary = {
	"ink": {
		"color-1": Color("#f28b82"),
		"color-2": Color("#8fb4e0"),
		"color-3": Color("#9cc49a"),
		"color-4": Color("#e6d08f"),
		"color-5": Color("#7ac7c7"),
		"color-6": Color("#c4a0ec"),
	},
	"neutral_body": Color("#dfe2e6"),
	"neutral_dark": Color("#1e2e46"),
	"neutral_mid": Color("#939597"),
	"skin": Color("#e7c3a0"),
	"hair": Color("#5a3f2d"),
	"background": Color("#20324e"),
	"panel": Color("#2a4061"),
	"panel_light": Color("#304a70"),
	"border": Color("#4c6e9e"),
	"white": Color("#f0e4d2"),
	"accent": Color("#c8b273"),
	"gold": Color("#c8b273"),
	"on_ink": Color("#1c1b1f"),
	"highlight_bg": Color("#355179"),
	"terminal_bg": Color("#1e2e46"),
	"terminal_lane_bg": Color("#182640"),
	"terminal_slot_bg": Color("#2a4061"),
	"warning": Color("#e6d08f"),
	"warning_bg": Color("#60522e"),
}

const C64_THEME: Dictionary = {
	"ink": {
		"color-1": Color("#9A6759"),     # Light red
		"color-2": Color("#6C5EB5"),     # Light blue
		"color-3": Color("#9AD284"),     # Light green
		"color-4": Color("#B8C76F"),     # Yellow
		"color-5": Color("#70A4B2"),     # Cyan
		"color-6": Color("#6F3D86"),     # Purple
	},
	"neutral_body": Color("#959595"), # Light gray
	"neutral_dark": Color("#444444"), # Dark gray
	"neutral_mid": Color("#6C6C6C"),  # Gray
	"skin": Color("#9A6759"),         # Light red
	"hair": Color("#433900"),         # Brown
	"background": Color("#352879"),   # Blue (BASIC 2.0 background)
	"panel": Color("#352879"),        # Blue
	"panel_light": Color("#352879"),  # Blue (flat)
	"border": Color("#6C5EB5"),       # Light blue (BASIC 2.0 border)
	"white": Color("#FFFFFF"),        # White
	"accent": Color("#B8C76F"),       # Yellow
	"gold": Color("#B8C76F"),         # Yellow
	"on_ink": Color("#000000"),       # Black
	"highlight_bg": Color("#6C5EB5"), # Light blue
	"terminal_bg": Color("#352879"),  # Blue
	"terminal_lane_bg": Color("#352879"), # Blue
	"terminal_slot_bg": Color("#352879"), # Blue
	"warning": Color("#B8C76F"),      # Yellow
	"warning_bg": Color("#6F4F25"),   # Brown
}

const ZX_THEME: Dictionary = {
	"ink": {
		"color-1": Color("#FF0000"),      # Bright red
		"color-2": Color("#0000D7"),      # Blue
		"color-3": Color("#00D700"),      # Green
		"color-4": Color("#D7D700"),      # Yellow
		"color-5": Color("#00D7D7"),      # Cyan
		"color-6": Color("#D700D7"),      # Magenta
	},
	"neutral_body": Color("#D7D7D7"), # White
	"neutral_dark": Color("#000000"), # Black
	"neutral_mid": Color("#000000"),  # Black
	"skin": Color("#D7D7D7"),         # White
	"hair": Color("#000000"),         # Black
	"background": Color("#FFFFFF"),   # Bright white
	"panel": Color("#FFFFFF"),        # Bright white
	"panel_light": Color("#FFFFFF"),  # Bright white (flat)
	"border": Color("#000000"),       # Black
	"white": Color("#000000"),        # Black ink
	"accent": Color("#0000FF"),       # Bright blue
	"gold": Color("#D7D700"),         # Yellow
	"on_ink": Color("#000000"),       # Black
	"highlight_bg": Color("#D7D7D7"), # White
	"terminal_bg": Color("#FFFFFF"),  # Bright white
	"terminal_lane_bg": Color("#D7D7D7"), # White
	"terminal_slot_bg": Color("#FFFFFF"), # Bright white
	"warning": Color("#D70000"),      # Red
	"warning_bg": Color("#FFFF00"),   # Bright yellow
}

const C64_TIER_COLORS: Dictionary = {
	"common": Color("#959595"),     # Light gray
	"uncommon": Color("#9AD284"),   # Light green
	"rare": Color("#6C5EB5"),       # Light blue
	"epic": Color("#6F3D86"),       # Purple
	"legendary": Color("#B8C76F"),  # Yellow
}

const ZX_TIER_COLORS: Dictionary = {
	"common": Color("#000000"),     # Black
	"uncommon": Color("#00D700"),   # Green
	"rare": Color("#0000D7"),       # Blue
	"epic": Color("#D700D7"),       # Magenta
	"legendary": Color("#D70000"),  # Red
}

static var INK: Dictionary = DARK_THEME["ink"]
static var NEUTRAL_BODY: Color = Color("#dfe2e6")
static var NEUTRAL_DARK: Color = Color("#1e2e46")
static var NEUTRAL_MID: Color = Color("#939597")
static var SKIN: Color = Color("#e7c3a0")
static var HAIR: Color = Color("#5a3f2d")
static var BACKGROUND: Color = Color("#20324e")
static var PANEL: Color = Color("#2a4061")
static var PANEL_LIGHT: Color = Color("#304a70")
static var BORDER: Color = Color("#4c6e9e")
static var WHITE: Color = Color("#f0e4d2")
static var ACCENT: Color = Color("#c8b273")
static var GOLD: Color = Color("#c8b273")
static var ON_INK: Color = Color("#1c1b1f")
static var HIGHLIGHT_BG: Color = Color("#355179")
static var TERMINAL_BG: Color = Color("#1e2e46")
static var TERMINAL_LANE_BG: Color = Color("#182640")
static var TERMINAL_SLOT_BG: Color = Color("#2a4061")
static var WARNING: Color = Color("#e6d08f")
static var WARNING_BG: Color = Color("#60522e")

static var EXACT_PALETTE: bool = false
static var _theme_setting: String = DEFAULT_THEME
static var _resolved_theme: String = "dark"
static var _resolved_dark: bool = true
static var _palette_applied: bool = false


static func ink(color_id: String) -> Color:
	return (INK as Dictionary).get(color_id, NEUTRAL_MID)


static func visual_name(color_id: String) -> String:
	return str(COLOR_VISUALS.get(color_id, COLOR_VISUALS.get(DEFAULT_COLOR_ID, "")))


static func shape(color_id: String) -> String:
	return str(SHAPES.get(color_id, "circle"))


static func tier_color(tier_name: String) -> Color:
	if _resolved_theme == "c64":
		return C64_TIER_COLORS.get(tier_name, WHITE)
	if _resolved_theme == "zx":
		return ZX_TIER_COLORS.get(tier_name, WHITE)
	var light: bool = not _resolved_dark
	match tier_name:
		"common":
			return Color("#6c6f69") if light else Color("#939597")
		"uncommon":
			return Color("#36482e") if light else Color("#9cc49a")
		"rare":
			return Color("#416392") if light else Color("#8fb4e0")
		"epic":
			return Color("#7a4fa8") if light else Color("#c4a0ec")
		"legendary":
			return Color("#a85a36") if light else Color("#c8b273")
	return WHITE


static func is_retro() -> bool:
	return EXACT_PALETTE


static func alpha(color: Color, a: float) -> Color:
	## Retro themes keep exact palette values with no alpha blending/shading.
	if EXACT_PALETTE:
		return Color(color.r, color.g, color.b, 1.0)
	return Color(color, a)


static func resolve_theme_key(theme_setting: String, system_dark: bool) -> String:
	match theme_setting:
		"light":
			return "light"
		"dark":
			return "dark"
		"c64":
			return "c64"
		"zx":
			return "zx"
		_:
			return "dark" if system_dark else "light"


static func resolve_is_dark(theme_setting: String, system_dark: bool) -> bool:
	var key: String = resolve_theme_key(theme_setting, system_dark)
	return key == "dark" or key == "c64"


static func system_is_dark() -> bool:
	if DisplayServer.has_method("is_dark_mode_supported") and DisplayServer.is_dark_mode_supported():
		return DisplayServer.is_dark_mode()
	return false


static func apply_settings(settings: Dictionary) -> bool:
	return apply_theme(str(settings.get("theme", DEFAULT_THEME)))


static func apply_theme(theme_setting: String) -> bool:
	var setting: String = theme_setting if THEME_MODES.has(theme_setting) else DEFAULT_THEME
	_theme_setting = setting
	var theme_key: String = resolve_theme_key(setting, system_is_dark())
	if _palette_applied and theme_key == _resolved_theme:
		return false
	_resolved_theme = theme_key
	_resolved_dark = theme_key == "dark" or theme_key == "c64"
	EXACT_PALETTE = RETRO_THEME_KEYS.has(theme_key)
	_palette_applied = true
	_apply_palette(theme_key)
	return true


static func is_dark() -> bool:
	return _resolved_dark


static func theme_setting() -> String:
	return _theme_setting


static func resolved_theme() -> String:
	return _resolved_theme


static func _apply_palette(theme_key: String) -> void:
	var theme: Dictionary = DARK_THEME
	if theme_key == "light":
		theme = LIGHT_THEME
	elif theme_key == "c64":
		theme = C64_THEME
	elif theme_key == "zx":
		theme = ZX_THEME
	INK = theme["ink"]
	NEUTRAL_BODY = theme["neutral_body"]
	NEUTRAL_DARK = theme["neutral_dark"]
	NEUTRAL_MID = theme["neutral_mid"]
	SKIN = theme["skin"]
	HAIR = theme["hair"]
	BACKGROUND = theme["background"]
	PANEL = theme["panel"]
	PANEL_LIGHT = theme["panel_light"]
	BORDER = theme["border"]
	WHITE = theme["white"]
	ACCENT = theme["accent"]
	GOLD = theme["gold"]
	ON_INK = theme["on_ink"]
	HIGHLIGHT_BG = theme["highlight_bg"]
	TERMINAL_BG = theme["terminal_bg"]
	TERMINAL_LANE_BG = theme["terminal_lane_bg"]
	TERMINAL_SLOT_BG = theme["terminal_slot_bg"]
	WARNING = theme["warning"]
	WARNING_BG = theme["warning_bg"]


static func redraw_tree(node: Node) -> void:
	if node is CanvasItem:
		(node as CanvasItem).queue_redraw()
	for child in node.get_children():
		redraw_tree(child)
