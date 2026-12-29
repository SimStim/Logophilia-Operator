extends RefCounted
## Active level catalog from data/packs manifests (Milestone 4).
## The artifact/edition chooses which manifests exist; the highest-priority
## present manifest is active (free-only artifacts have only the free pack,
## paid artifacts also ship the paid pack). No paid path is referenced here.

const LevelPack = preload("res://src/app/level_pack.gd")
const VehicleTypes = preload("res://src/core/vehicle_types.gd")
const LevelDef = preload("res://src/core/level_def.gd")

const TYPES_PATH: String = "res://data/vehicle_types.json"
const LEVELS_DIR: String = "res://data/levels"

var ok: bool = false
var errors: Array[String] = []
var pack_id: String = ""
var pack_title: String = ""
var levels: Array = []  # ordered [{id,title,tier,path,index,colors,vehicleCount}]
var _by_id: Dictionary = {}


func _init(pack_id_override: String = "", packs_dir: String = "res://data/packs", levels_dir: String = LEVELS_DIR) -> void:
	load_catalog(pack_id_override, packs_dir, levels_dir)


func load_catalog(pack_id_override: String, packs_dir: String, levels_dir: String) -> void:
	ok = false
	errors.clear()
	levels.clear()
	_by_id.clear()
	var all_res: Dictionary = LevelPack.load_all(packs_dir)
	if not bool(all_res.get("ok", false)):
		for err in all_res.get("errors", []):
			errors.append(str(err))
		return
	var packs: Array = all_res.get("packs", [])
	if packs.is_empty():
		errors.append("no level pack manifests found in " + packs_dir)
		return
	var chosen: Dictionary = {}
	if pack_id_override != "":
		for p in packs:
			if str(p.get("id", "")) == pack_id_override:
				chosen = p
				break
		if chosen.is_empty():
			errors.append("requested pack '%s' not found" % pack_id_override)
			return
	else:
		var best_priority: int = -999999
		for p2 in packs:
			var prio: int = int(p2.get("priority", 0))
			if chosen.is_empty() or prio > best_priority:
				chosen = p2
				best_priority = prio
	pack_id = str(chosen.get("id", ""))
	pack_title = str(chosen.get("title", ""))
	var active_levels_dir: String = levels_dir
	var manifest_levels_dir: String = str(chosen.get("levelsDir", ""))
	if manifest_levels_dir != "":
		active_levels_dir = manifest_levels_dir

	var types_res: Dictionary = VehicleTypes.load_file(TYPES_PATH)
	var capacities: Dictionary = types_res.get("capacities", {}) if bool(types_res.get("ok", false)) else {}
	var seen_ids: Dictionary = {}
	var ordered_ids: Array = chosen.get("levels", [])
	for i in range(ordered_ids.size()):
		var lid: String = str(ordered_ids[i])
		if seen_ids.has(lid):
			errors.append("duplicate level id '%s' in pack '%s'" % [lid, pack_id])
			continue
		seen_ids[lid] = true
		var path: String = active_levels_dir.path_join(lid + ".json")
		if not FileAccess.file_exists(path):
			errors.append("pack '%s' references missing level file: %s" % [pack_id, path])
			continue
		var meta_res: Dictionary = _read_catalog_metadata(path, lid, capacities)
		if not bool(meta_res.get("ok", false)):
			errors.append("pack '%s' level '%s' parse failed: %s" % [pack_id, lid, str(meta_res.get("error", ""))])
			continue
		var meta: Dictionary = meta_res["metadata"]
		var entry: Dictionary = {
			"id": lid,
			"title": str(meta["title"]),
			"tier": str(meta["tier"]),
			"path": path,
			"index": levels.size(),
			"contentHash": str(meta["contentHash"]),
			"colors": (meta["colors"] as Array).duplicate(),
			"vehicleCount": int(meta["vehicleCount"]),
			"touristCount": int(meta["touristCount"]),
		}
		levels.append(entry)
		_by_id[lid] = entry
	ok = errors.is_empty() and not levels.is_empty()
	if levels.is_empty() and errors.is_empty():
		errors.append("active pack has no levels")


static func _read_catalog_metadata(path: String, lid: String, capacities: Dictionary) -> Dictionary:
	## Startup-fast metadata read: parse the level JSON once and take only the
	## catalog/explorer fields, skipping the huge solver witness/solution block
	## and its recursive int normalisation. Falls back to the full LevelDef
	## parser when a stored contentHash is missing/malformed.
	var text: String = FileAccess.get_file_as_string(path)
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {"ok": false, "error": "JSON parse error at line %d: %s" % [parser.get_error_line(), parser.get_error_message()]}
	if typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "level JSON root must be an object"}
	var data: Dictionary = parser.data
	var id_v: Variant = data.get("id", null)
	if typeof(id_v) != TYPE_STRING or str(id_v) != lid:
		return {"ok": false, "error": "level id mismatch: manifest '%s' vs file '%s'" % [lid, str(id_v)]}
	var title_v: Variant = data.get("title", null)
	if typeof(title_v) != TYPE_STRING or str(title_v) == "":
		return {"ok": false, "error": "level.title must not be empty"}
	var tier_v: Variant = data.get("tier", null)
	if typeof(tier_v) != TYPE_STRING or not LevelDef.VALID_TIERS.has(str(tier_v)):
		return {"ok": false, "error": "unknown tier '%s'" % str(tier_v)}
	var colors_v: Variant = data.get("colors", null)
	if typeof(colors_v) != TYPE_ARRAY:
		return {"ok": false, "error": "level.colors must be an array of strings"}
	var colors: Array = []
	for raw_color in colors_v:
		if typeof(raw_color) != TYPE_STRING:
			return {"ok": false, "error": "level.colors must contain only strings"}
		colors.append(str(raw_color))
	if colors.is_empty():
		return {"ok": false, "error": "level.colors must not be empty"}
	var vehicles_v: Variant = data.get("vehicles", null)
	if typeof(vehicles_v) != TYPE_ARRAY or (vehicles_v as Array).is_empty():
		return {"ok": false, "error": "level.vehicles must be a non-empty array"}
	var feed_v: Variant = data.get("feed", null)
	if typeof(feed_v) != TYPE_DICTIONARY:
		return {"ok": false, "error": "level.feed must be an object"}
	var queues_v: Variant = (feed_v as Dictionary).get("queues", null)
	if typeof(queues_v) != TYPE_ARRAY:
		return {"ok": false, "error": "feed.queues must be an array"}
	var tourists: int = 0
	for raw_queue in queues_v:
		if typeof(raw_queue) != TYPE_ARRAY:
			return {"ok": false, "error": "each feed queue must be an array"}
		tourists += (raw_queue as Array).size()
	var stored_hash: String = str(data.get("contentHash", ""))
	if _is_sha256_hex(stored_hash):
		return {
			"ok": true,
			"error": "",
			"metadata": {
				"title": str(title_v),
				"tier": str(tier_v),
				"colors": colors,
				"vehicleCount": (vehicles_v as Array).size(),
				"touristCount": tourists,
				"contentHash": stored_hash,
			},
		}
	# Fallback for generated/temporary levels without a stored hash.
	var parsed: Dictionary = LevelDef.from_dict(data, capacities)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": str(parsed.get("errors", []))}
	var lv = parsed["level"]
	if lv.id != lid:
		return {"ok": false, "error": "level id mismatch: manifest '%s' vs file '%s'" % [lid, lv.id]}
	return {
		"ok": true,
		"error": "",
		"metadata": {
			"title": lv.title,
			"tier": lv.tier,
			"colors": lv.colors.duplicate(),
			"vehicleCount": lv.vehicles.size(),
			"touristCount": lv.feed_stream.size(),
			"contentHash": lv.content_hash(),
		},
	}


static func _is_sha256_hex(value: String) -> bool:
	if value.length() != 64:
		return false
	for i in range(64):
		var c: String = value.substr(i, 1)
		if not ("0123456789abcdef".contains(c)):
			return false
	return true


func count() -> int:
	return levels.size()


func has_level(level_id: String) -> bool:
	return _by_id.has(level_id)


func level_index(level_id: String) -> int:
	if not _by_id.has(level_id):
		return -1
	return int((_by_id[level_id] as Dictionary)["index"])


func level_entry(level_id: String) -> Dictionary:
	if not _by_id.has(level_id):
		return {}
	return (_by_id[level_id] as Dictionary).duplicate(true)


func level_entry_at(index: int) -> Dictionary:
	if index < 0 or index >= levels.size():
		return {}
	return (levels[index] as Dictionary).duplicate(true)


func level_path(level_id: String) -> String:
	if not _by_id.has(level_id):
		return ""
	return str((_by_id[level_id] as Dictionary)["path"])


func level_hash(level_id: String) -> String:
	## Canonical gameplay content hash used as the save/leaderboard identity.
	if not _by_id.has(level_id):
		return ""
	return str((_by_id[level_id] as Dictionary).get("contentHash", ""))
