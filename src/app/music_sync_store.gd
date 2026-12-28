extends RefCounted
## Persisted remote OST sync journal: last attempt/success timestamps and the
## last successful manifest. Kept separate from the gameplay save store.

const DEFAULT_PATH: String = "user://music_sync.json"

var path: String = DEFAULT_PATH
var data: Dictionary = {}
var loaded: bool = false


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path


func _default_data() -> Dictionary:
	return {
		"lastAttemptMillis": null,
		"lastSuccessMillis": null,
		"lastManifest": [],
	}


func load_state() -> Dictionary:
	data = _default_data()
	loaded = true
	if not FileAccess.file_exists(path):
		return data.duplicate(true)
	var text: String = FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		return data.duplicate(true)
	var parser := JSON.new()
	var parsed: Variant = parser.data if parser.parse(text) == OK else null
	if typeof(parsed) != TYPE_DICTIONARY:
		return data.duplicate(true)
	var raw: Dictionary = parsed
	for key in ["lastAttemptMillis", "lastSuccessMillis"]:
		var value: Variant = raw.get(key, null)
		if _is_integral(value):
			data[key] = int(value)
	var manifest_v: Variant = raw.get("lastManifest", [])
	if typeof(manifest_v) == TYPE_ARRAY:
		var entries: Array = []
		for item in manifest_v:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var e: Dictionary = item
			var name_v: Variant = e.get("name", null)
			var sha_v: Variant = e.get("sha256", null)
			var size_v: Variant = e.get("size", null)
			if typeof(name_v) != TYPE_STRING or str(name_v) == "":
				continue
			if typeof(sha_v) != TYPE_STRING or not _is_sha256(str(sha_v)):
				continue
			if not _is_integral(size_v) or int(size_v) < 0:
				continue
			entries.append({"name": str(name_v), "size": int(size_v), "sha256": str(sha_v)})
		data["lastManifest"] = entries
	return data.duplicate(true)


func ensure_loaded() -> void:
	if not loaded:
		load_state()


func last_attempt_millis() -> int:
	ensure_loaded()
	var value: Variant = data.get("lastAttemptMillis", null)
	if _is_integral(value):
		return int(value)
	return -1


func last_success_millis() -> int:
	ensure_loaded()
	var value: Variant = data.get("lastSuccessMillis", null)
	if _is_integral(value):
		return int(value)
	return -1


func last_manifest() -> Array:
	ensure_loaded()
	var value: Variant = data.get("lastManifest", [])
	if typeof(value) == TYPE_ARRAY:
		return (value as Array).duplicate(true)
	return []


func write_last_attempt(millis: int) -> void:
	ensure_loaded()
	data["lastAttemptMillis"] = millis
	save()


func write_last_success(millis: int) -> void:
	ensure_loaded()
	data["lastSuccessMillis"] = millis
	save()


func write_last_manifest(entries: Array) -> void:
	ensure_loaded()
	var out: Array = []
	for raw in entries:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = raw
		out.append({
			"name": str(e.get("name", "")),
			"size": int(e.get("size", 0)),
			"sha256": str(e.get("sha256", "")),
		})
	data["lastManifest"] = out
	save()


func save() -> bool:
	ensure_loaded()
	var abs_path: String = ProjectSettings.globalize_path(path)
	var abs_dir: String = abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var tmp_path: String = abs_path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t", false) + "\n")
	f.flush()
	f.close()
	if DirAccess.rename_absolute(tmp_path, abs_path) != OK:
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
		if DirAccess.rename_absolute(tmp_path, abs_path) != OK:
			return false
	return true


static func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return false
		return f == floor(f)
	return false


static func _is_sha256(value: String) -> bool:
	if value.length() != 64:
		return false
	for i in range(64):
		var c: String = value.substr(i, 1)
		if not ("0123456789abcdef".contains(c)):
			return false
	return true
