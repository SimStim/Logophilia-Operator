extends RefCounted
## Raster editor artwork for the home-screen instructions view. Source masters
## live in art-src/images/editors/; imported copies live in assets/editors/.

const UiText = preload("res://src/app/ui_text.gd")
const VehicleArt = preload("res://src/presentation/vehicle_art.gd")
const VehicleTypes = preload("res://src/core/vehicle_types.gd")

const VEHICLE_TYPES_PATH: String = "res://data/vehicle_types.json"
const EDITOR_VEHICLE_COLOR: String = "color-1"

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
## Seniority order matches EDITORS chief -> intern; the largest vehicle goes
## to the most senior editor.
const EDITOR_VEHICLE_TYPES: Dictionary = {
	"chief": "double_decker",
	"senior": "long_bus",
	"editor": "coaster",
	"junior": "minibus",
	"intern": "car",
}
## Frozen vehicle footprints (length x width) used to retain true relative
## vehicle sizes on the Specialists page.
const VEHICLE_FOOTPRINTS: Dictionary = {
	"car": Vector2i(170, 75),
	"minibus": Vector2i(210, 85),
	"coaster": Vector2i(250, 95),
	"long_bus": Vector2i(290, 100),
	"double_decker": Vector2i(330, 110),
}
const MAX_VEHICLE_LENGTH: float = 330.0

static var _vehicle_capacities: Dictionary = {}


static func texture_for(key: String) -> Texture2D:
	if TEXTURES.has(key):
		return TEXTURES[key] as Texture2D
	return null


static func vehicle_type_for(key: String) -> String:
	return str(EDITOR_VEHICLE_TYPES.get(key, ""))


static func vehicle_texture_for(key: String) -> Texture2D:
	var vehicle_type: String = vehicle_type_for(key)
	if vehicle_type == "":
		return null
	return VehicleArt.texture_for(vehicle_type, EDITOR_VEHICLE_COLOR)


static func vehicle_capacity_for(key: String) -> int:
	var vehicle_type: String = vehicle_type_for(key)
	if vehicle_type == "":
		return 0
	if _vehicle_capacities.is_empty():
		var types_res: Dictionary = VehicleTypes.load_file(VEHICLE_TYPES_PATH)
		if bool(types_res.get("ok", false)):
			_vehicle_capacities = types_res.get("capacities", {})
	return int(_vehicle_capacities.get(vehicle_type, 0))


static func vehicle_footprint_for(key: String) -> Vector2i:
	return VEHICLE_FOOTPRINTS.get(vehicle_type_for(key), Vector2i.ZERO)


static func vehicle_display_size_for(key: String, max_height: float) -> Vector2:
	## Relative vehicle size is based on frozen footprint length; the biggest
	## editor vehicle (chief's double-decker) fills max_height and smaller cars
	## keep their aspect and relative scaling inside that shared column box.
	var tex: Texture2D = vehicle_texture_for(key)
	var footprint: Vector2i = vehicle_footprint_for(key)
	if tex == null or footprint == Vector2i.ZERO:
		return Vector2.ZERO
	var height: float = max_height * float(footprint.x) / MAX_VEHICLE_LENGTH
	var tex_size: Vector2 = tex.get_size()
	var width: float = height * tex_size.x / maxf(1.0, tex_size.y)
	return Vector2(width, height)


static func vehicle_column_box_size(max_height: float) -> Vector2:
	var box_w: float = 0.0
	var box_h: float = 0.0
	for key in EDITORS:
		var size: Vector2 = vehicle_display_size_for(key, max_height)
		box_w = maxf(box_w, size.x)
		box_h = maxf(box_h, size.y)
	return Vector2(box_w, box_h)
