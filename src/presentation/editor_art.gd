extends RefCounted
## Raster editor artwork for the home-screen instructions view. Source masters
## live in art-src/editors/; imported copies live in assets/editors/.

const UiText = preload("res://src/app/ui_text.gd")

const TEXTURES: Dictionary = {
	"intern": preload("res://assets/editors/intern.webp"),
	"junior": preload("res://assets/editors/junior.webp"),
	"editor": preload("res://assets/editors/editor.webp"),
	"senior": preload("res://assets/editors/senior.webp"),
	"chief": preload("res://assets/editors/chief.webp"),
}

const EDITORS: Array[String] = ["chief", "senior", "editor", "junior", "intern"]
const EDITOR_TITLE_KEYS: Array[String] = [
	UiText.EDITOR_CHIEF,
	UiText.EDITOR_SENIOR,
	UiText.EDITOR_EDITOR,
	UiText.EDITOR_JUNIOR,
	UiText.EDITOR_INTERN,
]


static func texture_for(key: String) -> Texture2D:
	if TEXTURES.has(key):
		return TEXTURES[key] as Texture2D
	return null
