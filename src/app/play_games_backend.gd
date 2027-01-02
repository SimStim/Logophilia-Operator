extends "res://src/app/achievement_backend.gd"
## Google Play Games Services backend using the GodotPlayGameServices Android
## plugin (addons/GodotPlayGameServices). On non-Android platforms or when the
## plugin is unavailable this backend degrades to a silent no-op; local
## SaveStore unlocks/scores still work.
##
## Calls made before Play Games sign-in completes are queued and replayed once
## the plugin reports a successful authentication, so local unlocks/scores
## recorded at startup (or while offline/signed out) are not lost.

const ACHIEVEMENT_IDS_PATH: String = "res://data/achievement_ids.json"
const LEADERBOARD_IDS_PATH: String = "res://data/leaderboard_ids.json"
const TIME_SPAN_ALL_TIME: int = 2
const COLLECTION_PUBLIC: int = 0
const TOP_SCORES_MAX_RESULTS: int = 25

signal leaderboard_scores_changed(leaderboard_key: String)

var achievement_ids: Dictionary = {}
var leaderboard_ids: Dictionary = {}
var leaderboard_scores_cache: Dictionary = {}
var android_plugin: Object = null
var initialized: bool = false
var authenticated: bool = false
var _pending_achievements: Dictionary = {}
var _pending_scores: Dictionary = {}
var _pending_show_leaderboard_id: String = ""
var _pending_score_loads: Dictionary = {}
var _leaderboard_key_by_id: Dictionary = {}
var _current_player_id: String = ""
var _current_player_name: String = ""
var _current_player_requested: bool = false
var _sign_in_completed: bool = false
var _auth_check_in_flight: bool = false


func _init(achievement_ids_path: String = ACHIEVEMENT_IDS_PATH, leaderboard_ids_path: String = LEADERBOARD_IDS_PATH) -> void:
	achievement_ids = _load_ids(achievement_ids_path, "achievements")
	leaderboard_ids = _load_ids(leaderboard_ids_path, "leaderboards")
	for key in leaderboard_ids.keys():
		var id: String = str(leaderboard_ids[key])
		_leaderboard_key_by_id[id] = str(key)
		leaderboard_scores_cache[str(key)] = {"status": "idle", "entries": [], "self": {}}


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
	# Android plugin methods/signals are dynamic; call/connect directly rather
	# than relying on Object.has_method/has_signal.
	android_plugin.connect("userAuthenticated", Callable(self, "_on_user_authenticated"))
	android_plugin.connect("topScoresLoaded", Callable(self, "_on_top_scores_loaded"))
	android_plugin.connect("scoreLoaded", Callable(self, "_on_player_score_loaded"))
	android_plugin.connect("currentPlayerLoaded", Callable(self, "_on_current_player_loaded"))
	# Play Games Services v2 sign-in is required before API calls work.
	# Sign-in is asynchronous; calls are queued until userAuthenticated.
	android_plugin.signIn()


func _on_user_authenticated(is_authenticated: bool) -> void:
	authenticated = is_authenticated
	_sign_in_completed = true
	_auth_check_in_flight = false
	if authenticated:
		_flush_pending()
		if not _current_player_requested:
			_current_player_requested = true
			android_plugin.loadCurrentPlayer(true)
		if _pending_show_leaderboard_id != "":
			var show_id: String = _pending_show_leaderboard_id
			_pending_show_leaderboard_id = ""
			_show_id(show_id)
		var pending_loads: Dictionary = _pending_score_loads.duplicate()
		_pending_score_loads.clear()
		for key in pending_loads.keys():
			_load_scores_authenticated(str(key), bool(pending_loads[key]))
	else:
		_pending_show_leaderboard_id = ""
		if not _pending_score_loads.is_empty():
			# Sign-in failed/cancelled or the player is not signed in; let the
			# UI fall back to the local player row instead of prompting again.
			var failed_keys: Array = _pending_score_loads.keys()
			_pending_score_loads.clear()
			for key in failed_keys:
				_set_scores_status(str(key), "error")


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


func show_leaderboard(leaderboard_key: String) -> bool:
	if android_plugin == null:
		return false
	var id: String = str(leaderboard_ids.get(leaderboard_key, ""))
	if id == "":
		push_warning("No Play Games leaderboard ID configured for %s" % leaderboard_key)
		return false
	if not authenticated:
		_pending_show_leaderboard_id = id
		_request_auth_status_check()
		return true
	return _show_id(id)


func request_leaderboard_scores(leaderboard_key: String, force_reload: bool = false) -> bool:
	var key: String = str(leaderboard_key)
	var id: String = str(leaderboard_ids.get(key, ""))
	if id == "":
		push_warning("No Play Games leaderboard ID configured for %s" % key)
		return false
	if android_plugin == null:
		_set_scores_status(key, "unavailable")
		return false
	if not authenticated:
		_pending_score_loads[key] = force_reload
		_set_scores_status(key, "loading")
		_request_auth_status_check()
		return true
	_load_scores_authenticated(key, force_reload)
	return true


func _request_auth_status_check() -> void:
	## Never trigger another interactive Play Games sign-in prompt from a
	## leaderboard request. Startup already requests sign-in once; if that did
	## not complete, only perform a silent isAuthenticated() check and let the
	## leaderboard fall back to the local row when the player is signed out.
	if android_plugin == null or authenticated or _auth_check_in_flight or not _sign_in_completed:
		return
	if android_plugin.has_method("isAuthenticated"):
		_auth_check_in_flight = true
		android_plugin.isAuthenticated()
	else:
		_pending_show_leaderboard_id = ""
		if not _pending_score_loads.is_empty():
			var failed_keys: Array = _pending_score_loads.keys()
			_pending_score_loads.clear()
			for key in failed_keys:
				_set_scores_status(str(key), "error")


func get_leaderboard_scores(leaderboard_key: String) -> Dictionary:
	var key: String = str(leaderboard_key)
	var state: Dictionary = leaderboard_scores_cache.get(key, {"status": "idle", "entries": [], "self": {}})
	var raw_entries: Variant = state.get("entries", [])
	var entries: Array = []
	if typeof(raw_entries) == TYPE_ARRAY:
		for raw in raw_entries:
			if typeof(raw) == TYPE_DICTIONARY:
				var entry: Dictionary = (raw as Dictionary).duplicate(true)
				entry["is_self"] = _entry_matches_current_player(entry, state.get("self", {}))
				entries.append(entry)
	var self_score: Dictionary = {}
	var raw_self: Variant = state.get("self", {})
	if typeof(raw_self) == TYPE_DICTIONARY and not (raw_self as Dictionary).is_empty():
		self_score = (raw_self as Dictionary).duplicate(true)
		self_score["is_self"] = true
	if not self_score.is_empty():
		var self_in_entries: bool = false
		for entry2 in entries:
			if bool((entry2 as Dictionary).get("is_self", false)):
				self_in_entries = true
				break
		if not self_in_entries:
			self_score["pinned_self"] = true
			entries.push_front(self_score)
	return {
		"status": str(state.get("status", "idle")),
		"entries": entries,
		"self": self_score,
		"current_player_id": _current_player_id,
		"current_player_name": _current_player_name,
	}


func _entry_matches_current_player(entry: Dictionary, self_raw: Variant) -> bool:
	var self_score: Dictionary = self_raw if typeof(self_raw) == TYPE_DICTIONARY else {}
	var entry_player_id: String = str(entry.get("player_id", "")).strip_edges()
	var entry_name: String = str(entry.get("name", "")).strip_edges()
	var known_ids: Array[String] = []
	for candidate_id in [str(_current_player_id).strip_edges(), str(self_score.get("player_id", "")).strip_edges()]:
		if candidate_id != "" and not known_ids.has(candidate_id):
			known_ids.append(candidate_id)
	if entry_player_id != "" and known_ids.has(entry_player_id):
		return true
	var known_names: Array[String] = []
	for candidate_name in [str(_current_player_name).strip_edges(), str(self_score.get("name", "")).strip_edges()]:
		if candidate_name != "" and not known_names.has(candidate_name):
			known_names.append(candidate_name)
	if entry_name != "" and known_names.has(entry_name):
		return true
	if not self_score.is_empty():
		var entry_rank: int = int(entry.get("rank", 0))
		var self_rank: int = int(self_score.get("rank", 0))
		var entry_value: int = int(entry.get("score", 0))
		var self_value: int = int(self_score.get("score", 0))
		if entry_value > 0 and entry_value == self_value and entry_rank > 0 and entry_rank == self_rank:
			return true
	return false


func _load_scores_authenticated(key: String, force_reload: bool) -> void:
	var id: String = str(leaderboard_ids.get(key, ""))
	if id == "" or android_plugin == null:
		return
	_set_scores_status(key, "loading")
	android_plugin.loadTopScores(id, TIME_SPAN_ALL_TIME, COLLECTION_PUBLIC, TOP_SCORES_MAX_RESULTS, force_reload)
	android_plugin.loadPlayerScore(id, TIME_SPAN_ALL_TIME, COLLECTION_PUBLIC)


func _set_scores_status(key: String, status: String) -> void:
	var state: Dictionary = _state_for_key(key)
	state["status"] = status
	leaderboard_scores_cache[key] = state
	leaderboard_scores_changed.emit(key)


func _state_for_key(key: String) -> Dictionary:
	var raw: Variant = leaderboard_scores_cache.get(key, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return {"status": "idle", "entries": [], "self": {}}
	var state: Dictionary = (raw as Dictionary).duplicate(true)
	if not state.has("status"):
		state["status"] = "idle"
	if not state.has("entries"):
		state["entries"] = []
	if not state.has("self"):
		state["self"] = {}
	return state


func _on_top_scores_loaded(leaderboard_id: String, json_data: String) -> void:
	var key: String = str(_leaderboard_key_by_id.get(leaderboard_id, ""))
	if key == "":
		return
	var state: Dictionary = _state_for_key(key)
	var entries: Array = []
	var parsed: Variant = JSON.parse_string(json_data) if json_data != "" else null
	if typeof(parsed) == TYPE_DICTIONARY:
		var raw_scores: Variant = (parsed as Dictionary).get("scores", [])
		if typeof(raw_scores) == TYPE_ARRAY:
			for raw in raw_scores:
				if typeof(raw) == TYPE_DICTIONARY:
					entries.append(_normalize_score(raw as Dictionary))
	state["entries"] = entries
	state["status"] = "ready"
	leaderboard_scores_cache[key] = state
	leaderboard_scores_changed.emit(key)


func _on_player_score_loaded(leaderboard_id: String, json_data: String) -> void:
	var key: String = str(_leaderboard_key_by_id.get(leaderboard_id, ""))
	if key == "":
		return
	var state: Dictionary = _state_for_key(key)
	var parsed: Variant = JSON.parse_string(json_data) if json_data != "" else null
	if typeof(parsed) == TYPE_DICTIONARY:
		state["self"] = _normalize_score(parsed as Dictionary)
	else:
		state["self"] = {}
	if str(state.get("status", "idle")) != "loading":
		state["status"] = "ready"
	leaderboard_scores_cache[key] = state
	leaderboard_scores_changed.emit(key)


func _on_current_player_loaded(json_data: String) -> void:
	var parsed: Variant = JSON.parse_string(json_data) if json_data != "" else null
	if typeof(parsed) == TYPE_DICTIONARY:
		var data: Dictionary = parsed
		_current_player_id = str(data.get("playerId", ""))
		_current_player_name = str(data.get("displayName", ""))
	for key in leaderboard_scores_cache.keys():
		leaderboard_scores_changed.emit(str(key))


func _normalize_score(raw: Dictionary) -> Dictionary:
	var holder_raw: Variant = raw.get("scoreHolder", {})
	var holder: Dictionary = holder_raw if typeof(holder_raw) == TYPE_DICTIONARY else {}
	var player_id: String = str(holder.get("playerId", ""))
	var display_name: String = str(raw.get("scoreHolderDisplayName", ""))
	if display_name == "":
		display_name = str(holder.get("displayName", ""))
	if display_name == "" and player_id != "" and player_id == _current_player_id:
		display_name = _current_player_name
	var rank: int = int(raw.get("rank", 0))
	var display_rank: String = str(raw.get("displayRank", ""))
	if display_rank == "" and rank > 0:
		display_rank = str(rank)
	var raw_score: int = int(raw.get("rawScore", 0))
	var display_score: String = str(raw.get("displayScore", ""))
	if display_score == "":
		display_score = str(raw_score)
	return {
		"rank": rank,
		"display_rank": display_rank,
		"score": raw_score,
		"display_score": display_score,
		"name": display_name,
		"player_id": player_id,
	}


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
	android_plugin.unlockAchievement(id)


func _submit_id(id: String, score: int) -> void:
	if android_plugin == null:
		return
	android_plugin.submitScore(id, score)


func _show_id(id: String) -> bool:
	if android_plugin == null:
		return false
	android_plugin.showLeaderboard(id)
	return true
