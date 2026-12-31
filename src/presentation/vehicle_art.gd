extends RefCounted
## Raster vehicle sprite library (derived/cropped from art-src/images/cars).
## Logical colour IDs are generic; Palette.COLOR_VISUALS maps them to the
## visible hue asset suffix. Source sprites are authored front-facing up;
## VehicleView rotates them +90° so the front points along local +x. Sprites
## are fitted inside the vehicle footprint box preserving image aspect ratio.

const Palette = preload("res://src/themes/default_palette.gd")

## Vehicle types map to the five available designs in ascending capacity order:
## car(4)=2CV, minibus(8)=SUV, coaster(12)=Cybertruck, long_bus(16)=Ford Tourneo,
## double_decker(24)=Truck.
const TYPE_TO_DESIGN: Dictionary = {
	"car": "2cv",
	"minibus": "suv",
	"coaster": "cybertruck",
	"long_bus": "ford_tourneo",
	"double_decker": "truck",
}
const DEFAULT_DESIGN: String = "truck"
const DEFAULT_COLOR: String = "color-1"

static var _texture_cache: Dictionary = {}


static func design_for_vehicle_type(vehicle_type: String) -> String:
	return str(TYPE_TO_DESIGN.get(vehicle_type, DEFAULT_DESIGN))


static func _cache_key(vehicle_type: String, color_id: String) -> String:
	var design: String = design_for_vehicle_type(vehicle_type)
	var visual: String = Palette.visual_name(color_id)
	if visual == "":
		visual = Palette.visual_name(DEFAULT_COLOR)
	return design + "|" + visual


static func texture_path_for(vehicle_type: String, color_id: String) -> String:
	var design: String = design_for_vehicle_type(vehicle_type)
	var visual: String = Palette.visual_name(color_id)
	if visual == "":
		visual = Palette.visual_name(DEFAULT_COLOR)
	return "res://assets/cars/%s_%s.webp" % [design, visual]


static func has_texture_for(vehicle_type: String, color_id: String) -> bool:
	return _texture_cache.get(_cache_key(vehicle_type, color_id), null) != null


static func store_texture_for(vehicle_type: String, color_id: String, tex: Texture2D) -> void:
	_texture_cache[_cache_key(vehicle_type, color_id)] = tex


static func texture_for(vehicle_type: String, color_id: String) -> Texture2D:
	var cache_key: String = _cache_key(vehicle_type, color_id)
	if _texture_cache.has(cache_key):
		return _texture_cache[cache_key] as Texture2D
	var path: String = texture_path_for(vehicle_type, color_id)
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_texture_cache[cache_key] = tex
	return tex


static func rotated_draw_size(tex_size: Vector2) -> Vector2:
	## Source art is portrait/front-up; after +90° rotation the length runs
	## along local +x and the width along local +y.
	return Vector2(tex_size.y, tex_size.x)


static func fit_size(tex_size: Vector2, box_size: Vector2) -> Vector2:
	## Aspect-preserving fit of the rotated sprite inside the footprint box.
	var rotated: Vector2 = rotated_draw_size(tex_size)
	if rotated.x <= 0.0 or rotated.y <= 0.0:
		return Vector2.ZERO
	var fit_scale: float = minf(box_size.x / rotated.x, box_size.y / rotated.y)
	return rotated * maxf(0.0, fit_scale)


static func fit_rect(tex_size: Vector2, box: Rect2) -> Rect2:
	var draw_size: Vector2 = fit_size(tex_size, box.size)
	var offset: Vector2 = (box.size - draw_size) * 0.5
	return Rect2(box.position + offset, draw_size)
