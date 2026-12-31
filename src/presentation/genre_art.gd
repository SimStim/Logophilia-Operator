extends RefCounted
## Raster genre illustrations and manuscript sprites for the home-screen
## instructions view. Source masters live in art-src/images/genres/; imported
## copies live in assets/genres/. Genre-to-colour wiring uses generic logical
## colour IDs whose visible hues come from Palette.COLOR_VISUALS.

const Palette = preload("res://src/themes/default_palette.gd")
const UiText = preload("res://src/app/ui_text.gd")

const GENRES: Array[String] = ["romance", "adventure", "thriller", "children", "sf", "literary"]
const GENRE_TITLE_KEYS: Array[String] = [
	UiText.GENRE_ROMANCE,
	UiText.GENRE_ADVENTURE,
	UiText.GENRE_THRILLER,
	UiText.GENRE_CHILDREN,
	UiText.GENRE_SCIENCE_FICTION,
	UiText.GENRE_LITERARY,
]
## Genre -> logical colour ID wiring:
## romance=red(color-1), adventure=blue(color-2), children=green(color-3),
## thriller=yellow(color-4), literary=teal(color-5), science fiction=purple(color-6).
const GENRE_COLOR_IDS: Dictionary = {
	"romance": "color-1",
	"adventure": "color-2",
	"thriller": "color-4",
	"children": "color-3",
	"sf": "color-6",
	"literary": "color-5",
}
const GENRE_TEXTURES: Dictionary = {
	"romance": preload("res://assets/genres/romance.webp"),
	"adventure": preload("res://assets/genres/adventure.webp"),
	"thriller": preload("res://assets/genres/thriller.webp"),
	"children": preload("res://assets/genres/children.webp"),
	"sf": preload("res://assets/genres/sf.webp"),
	"literary": preload("res://assets/genres/literary.webp"),
}

static var _manuscript_cache: Dictionary = {}


static func genre_texture_for(genre_key: String) -> Texture2D:
	if GENRE_TEXTURES.has(genre_key):
		return GENRE_TEXTURES[genre_key] as Texture2D
	return null


static func color_id_for_genre(genre_key: String) -> String:
	return str(GENRE_COLOR_IDS.get(genre_key, ""))


static func manuscript_texture_for(genre_key: String) -> Texture2D:
	var color_id: String = color_id_for_genre(genre_key)
	if color_id == "":
		return null
	var visual: String = Palette.visual_name(color_id)
	if visual == "":
		return null
	if _manuscript_cache.has(visual):
		return _manuscript_cache[visual] as Texture2D
	var path: String = "res://assets/genres/manuscript_%s.webp" % visual
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_manuscript_cache[visual] = tex
	return tex
