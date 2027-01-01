extends "res://src/app/achievement_backend.gd"
## Google Play Games Services backend using the GodotPlayGameServices Android
## plugin (addons/GodotPlayGameServices). On non-Android platforms or when the
## plugin is unavailable this backend degrades to a silent no-op; local
## SaveStore unlocks and scores still work.
##
## Calls made before Play Games sign-in completes are queued and replayed once
## the plugin reports a successful authentication, so local unlocks/scores
## recorded at startup (or while offline/signed out) are not lost.

const ACHIEVEMENT_IDS_PATH: String = "res://data/achievement_ids.json"
const LEADERBOARD_IDS_PATH: String = "res://data/leaderboard_ids.json"

var achievement_ids: Dictionary = {}
var leaderboard_ids: Dictionary = {}
var android_plugin: Object = null
var initialized: bool = false
var authenticated: bool = false
var _pending_achievements: Dictionary = {}
var _pending_scores: Dictionary = {}


func _init(achievement_ids_path: String = ACHIEVEMENT_IDS_PATH, leaderboard_ids_path: String = LEADERBOARD_IDS_PATH) -> void:
	achievement_ids = _load_ids(achievement_ids_path, "achievements")
	leaderboard_ids = _load_ids(leaderboard_ids_path, "leaderboards")


func _load_ids(ids_path: String, section: String) -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(ids_path):
		return out
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(ids_path)) != OK:
		return out
	var root: Variant = parser.data
	if typeof(root) != TYPE_DICTIONARY:
		return out
	var raw: Variant = (root as Dictionary).get(section, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return out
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
		push_warning("GodotPlayGameServices autoload not found; achievements/leaderboards disabled")
		return
	if autoload.has_method("initialize"):
		autoload.initialize()
	var plugin: Variant = autoload.get("android_plugin")
	if plugin == null or not (plugin is Object):
		push_warning("GodotPlayGameServices Android plugin unavailable; achievements/leaderboards disabled")
		return
	_attach_plugin(plugin as Object)


func _attach_plugin(plugin: Object) -> void:
	android_plugin = plugin
	if android_plugin.has_signal("userAuthenticated"):
		var callback := Callable(self, "_on_user_authenticated")
		if not android_plugin.is_connected("userAuthenticated", callback):
			android_plugin.connect("userAuthenticated", callback)
	# Play Games Services v2 sign-in is required before API calls work.
	# Sign-in is asynchronous; calls are queued until userAuthenticated.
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
	var id: String = str(achievement_ids.get(achievement_key, ""))
	if id == "":
		push_warning("No Play Games achievement ID configured for %s" % achievement_key)
		return
	if not authenticated:
		_pending_achievements[id] = true
		return
	_unlock_id(id)


func submit_score(leaderboard_key: String, score: int) -> void:
	if android_plugin == null:
		return
	var id: String = str(leaderboard_ids.get(leaderboard_key, ""))
	if id == "":
		push_warning("No Play Games leaderboard ID configured for %s" % leaderboard_key)
		return
	var safe_score: int = max(0, score)
	if not authenticated:
		var queued: int = int(_pending_scores.get(id, 0))
		_pending_scores[id] = max(queued, safe_score)
		return
	_submit_id(id, safe_score)


func _flush_pending() -> void:
	if android_plugin == null:
		return
	var pending_unlocks: Array = _pending_achievements.keys()
	_pending_achievements.clear()
	for id in pending_unlocks:
		_unlock_id(str(id))
	var pending_scores: Array = _pending_scores.keys()
	var scores: Dictionary = _pending_scores.duplicate()
	_pending_scores.clear()
	for raw_id in pending_scores:
		_submit_id(str(raw_id), int(scores.get(raw_id, 0)))


func _unlock_id(id: String) -> void:
	if android_plugin == null:
		return
	if android_plugin.has_method("unlockAchievement"):
		android_plugin.unlockAchievement(id)


func _submit_id(id: String, score: int) -> void:
	if android_plugin == null:
		return
	if android_plugin.has_method("submitScore"):
		android_plugin.submitScore(id, score)
