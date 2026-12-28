extends RefCounted
## Persisted, currently valid API key for the remote OST API (the compiled-in
## shared app key is only the starting point). A greeting response carrying
## "usha" overwrites and persists this key immediately, so a server-side key
## rotation survives restarts. The key lives in the app's private user data
## and is never logged.

const DEFAULT_PATH: String = "user://music_api.json"

var path: String = DEFAULT_PATH
var _loaded: bool = false
var _key: String = ""


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path


func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(path):
		return
	var text: String = FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		return
	var parser := JSON.new()
	var parsed: Variant = parser.data if parser.parse(text) == OK else null
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var value: Variant = (parsed as Dictionary).get("apiKey", "")
	if typeof(value) == TYPE_STRING and str(value).strip_edges() != "":
		_key = str(value)


func load_key() -> String:
	_ensure_loaded()
	return _key


func store_key(key: String) -> void:
	if key.strip_edges() == "":
		return
	_loaded = true
	_key = key
	var abs_path: String = ProjectSettings.globalize_path(path)
	var abs_dir: String = abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var tmp_path: String = abs_path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"apiKey": _key}, "\t", false) + "\n")
	f.flush()
	f.close()
	if DirAccess.rename_absolute(tmp_path, abs_path) != OK:
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
		DirAccess.rename_absolute(tmp_path, abs_path)
