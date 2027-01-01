extends "res://src/app/achievement_backend.gd"
## Google Play Games Services achievement backend using the
## GodotPlayGameServices Android plugin (addons/GodotPlayGameServices).
## On non-Android platforms or when the plugin is unavailable this backend
## degrades to a silent no-op; local SaveStore unlocks still work.
##
## Unlock calls made before Play Games sign-in completes are queued and
## replayed once the plugin reports a successful authentication, so local
## unlocks recorded at startup (or while offline/signed out) are not lost.

const AchievementDefs = preload("res://src/app/achievement_defs.gd")
const IDS_PATH: String = "res://data/achievement_ids.json"

var ids: Dictionary = {}
var android_plugin: Object = null
var initialized: bool = false
var authenticated: bool = false
var _pending_ids: Dictionary = {}


func _init(ids_path: String = IDS_PATH) -> void:
	ids = _load_ids(ids_path)


func _load_ids(ids_path: String) -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(ids_path):
		return out
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(ids_path)) != OK:
		return out
	var root: Variant = parser.data
	if typeof(root) != TYPE_DICTIONARY:
		return out
	var raw: Variant = root
	if (root as Dictionary).has("achievements") and typeof((root as Dictionary)["achievements"]) == TYPE_DICTIONARY:
		raw = (root as Dictionary)["achievements"]
	for key in (raw as Dictionary).keys():
		var id: String = str((raw as Dictionary)[key]).strip_edges()
		if id != "":
			out[str(key)] = id
	return out


func initialize(tree: SceneTree) -> void:
	if initialized:
		return
	initialized = true
	if OS.get_name() != "Android" or tree == null:
		return
	var autoload: Node = tree.root.get_node_or_null("GodotPlayGameServices")
	if autoload == null:
		push_warning("GodotPlayGameServices autoload not found; achievements disabled")
		return
	if autoload.has_method("initialize"):
		autoload.initialize()
	var plugin: Variant = autoload.get("android_plugin")
	if plugin == null or not (plugin is Object):
		push_warning("GodotPlayGameServices Android plugin unavailable; achievements disabled")
		return
	_attach_plugin(plugin as Object)


func _attach_plugin(plugin: Object) -> void:
	android_plugin = plugin
	if android_plugin.has_signal("userAuthenticated"):
		var callback := Callable(self, "_on_user_authenticated")
		if not android_plugin.is_connected("userAuthenticated", callback):
			android_plugin.connect("userAuthenticated", callback)
	# Play Games Services v2 sign-in is required before achievement calls work.
	# Sign-in is asynchronous; unlock() queues calls until userAuthenticated.
	if android_plugin.has_method("signIn"):
		android_plugin.signIn()
	elif android_plugin.has_method("isAuthenticated"):
		android_plugin.isAuthenticated()


func _on_user_authenticated(is_authenticated: bool) -> void:
	authenticated = is_authenticated
	if authenticated:
		_flush_pending()


func unlock(achievement_key: String) -> void:
	if android_plugin == null:
		return
	var id: String = str(ids.get(achievement_key, ""))
	if id == "":
		push_warning("No Play Games achievement ID configured for %s" % achievement_key)
		return
	if not authenticated:
		_pending_ids[id] = true
		return
	_unlock_id(id)


func _flush_pending() -> void:
	if android_plugin == null or _pending_ids.is_empty():
		return
	var pending: Array = _pending_ids.keys()
	_pending_ids.clear()
	for id in pending:
		_unlock_id(str(id))


func _unlock_id(id: String) -> void:
	if android_plugin == null:
		return
	if android_plugin.has_method("unlockAchievement"):
		android_plugin.unlockAchievement(id)
