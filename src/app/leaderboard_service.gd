extends RefCounted
## App-layer cumulative tier leaderboard service.
##
## Ten Play Games leaderboards: five Free boards (sum of each active-level
## local headline best score whose content hash is in the canonical free-level
## marker) and five Paid boards (same, for active catalog levels outside that
## marker, i.e. the paid-exclusive levels in Galore). The marker is the same
## data/achievement_sets/free_levels.json file used by achievements.
##
## Free build: all catalog levels are in the marker, so only Free boards get
## scores. Galore: Free boards cover the 100 shared free levels (competitive
## with free players on equal footing), Paid boards cover the paid-exclusive
## levels. Vaulting awards no score itself; solving levels and continuing play
## raises the cumulative totals.

const FREE_LEVELS_PATH: String = "res://data/achievement_sets/free_levels.json"
const BOARD_SETS: Array[String] = ["free", "paid"]
const TIERS: Array[String] = ["common", "uncommon", "rare", "epic", "legendary"]

signal scores_changed(board_set: String, tier: String)

var catalog: RefCounted = null
var progression: RefCounted = null
var backend: RefCounted = null
var _free_levels_path: String = FREE_LEVELS_PATH
var _free_hashes: Dictionary = {}
var _free_hashes_loaded: bool = false
var _paid_catalog_checked: bool = false
var _paid_catalog: bool = false
var _last_submitted: Dictionary = {}


func _init(p_catalog: RefCounted, p_progression: RefCounted, p_backend: RefCounted = null, p_free_levels_path: String = FREE_LEVELS_PATH) -> void:
	catalog = p_catalog
	progression = p_progression
	backend = p_backend
	_free_levels_path = p_free_levels_path
	_load_free_hashes()
	for board_set in BOARD_SETS:
		for tier in TIERS:
			_last_submitted[leaderboard_key(board_set, tier)] = -1
	if backend != null and backend.has_signal("leaderboard_scores_changed"):
		var callback := Callable(self, "_on_backend_scores_changed")
		if not backend.is_connected("leaderboard_scores_changed", callback):
			backend.connect("leaderboard_scores_changed", callback)


func _load_free_hashes() -> void:
	if _free_hashes_loaded:
		return
	_free_hashes_loaded = true
	_free_hashes = {}
	if _free_levels_path == "" or not FileAccess.file_exists(_free_levels_path):
		return
	var text: String = FileAccess.get_file_as_string(_free_levels_path)
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return
	var root: Variant = parser.data
	var raw_levels: Array = []
	if typeof(root) == TYPE_ARRAY:
		raw_levels = root
	elif typeof(root) == TYPE_DICTIONARY:
		var levels_v: Variant = (root as Dictionary).get("levels", [])
		if typeof(levels_v) == TYPE_ARRAY:
			raw_levels = levels_v
	for raw in raw_levels:
		var h: String = ""
		if typeof(raw) == TYPE_STRING:
			h = str(raw)
		elif typeof(raw) == TYPE_DICTIONARY:
			h = str((raw as Dictionary).get("contentHash", ""))
		if h != "":
			_free_hashes[h] = true


func _entry_hash(entry: Dictionary) -> String:
	var h: String = str(entry.get("contentHash", ""))
	if h == "" and catalog != null and catalog.has_method("level_hash"):
		h = str(catalog.level_hash(str(entry.get("id", ""))))
	return h


func _entry_is_free(entry: Dictionary) -> bool:
	## If the canonical marker is unavailable, degrade to treating every level
	## as free rather than accidentally creating paid scores in the free build.
	if _free_hashes.is_empty():
		return true
	return _free_hashes.has(_entry_hash(entry))


func leaderboard_key(board_set: String, tier: String) -> String:
	return board_set + "_" + tier


func available_board_sets() -> Array[String]:
	## Both editions always see/expose both Free and Paid leaderboards; the free
	## edition can view Paid rankings but has no paid-exclusive levels to score.
	return ["free", "paid"]


func _catalog_has_paid_exclusive_levels() -> bool:
	if _paid_catalog_checked:
		return _paid_catalog
	_paid_catalog_checked = true
	_paid_catalog = false
	if catalog == null:
		return _paid_catalog
	var count: int = int(catalog.count())
	for i in range(count):
		var entry: Dictionary = catalog.level_entry_at(i)
		if entry.is_empty():
			continue
		if not _entry_is_free(entry):
			_paid_catalog = true
			break
	return _paid_catalog


func cumulative_score(board_set: String, tier: String) -> int:
	if catalog == null or progression == null or not BOARD_SETS.has(board_set) or not TIERS.has(tier):
		return 0
	if board_set == "paid" and not _catalog_has_paid_exclusive_levels():
		## Free edition is view-only on Paid boards (no paid-edition catalog).
		return 0
	var total: int = 0
	var count: int = int(catalog.count())
	for i in range(count):
		var entry: Dictionary = catalog.level_entry_at(i)
		if entry.is_empty() or str(entry.get("tier", "")) != tier:
			continue
		# Free boards sum the canonical free-level subset. Paid boards sum all
		# levels of the paid edition (free subset + paid-exclusive levels).
		if board_set == "free" and not _entry_is_free(entry):
			continue
		var level_id: String = str(entry.get("id", ""))
		if level_id == "":
			continue
		total += max(0, int(progression.best_score(level_id)))
	return total


func cumulative_scores(board_set: String) -> Dictionary:
	var out: Dictionary = {}
	for tier in TIERS:
		out[tier] = cumulative_score(board_set, tier)
	return out


func tier_for_level(level_id: String) -> String:
	if catalog == null:
		return ""
	var idx: int = int(catalog.level_index(level_id))
	if idx < 0:
		return ""
	var entry: Dictionary = catalog.level_entry_at(idx)
	if entry.is_empty():
		return ""
	var tier: String = str(entry.get("tier", ""))
	return tier if TIERS.has(tier) else ""


func _board_set_for_level(level_id: String) -> String:
	if catalog == null:
		return ""
	var idx: int = int(catalog.level_index(level_id))
	if idx < 0:
		return ""
	var entry: Dictionary = catalog.level_entry_at(idx)
	if entry.is_empty():
		return ""
	return "free" if _entry_is_free(entry) else "paid"


func on_level_won(level_id: String) -> void:
	var tier: String = tier_for_level(level_id)
	if tier == "":
		return
	var board_set: String = _board_set_for_level(level_id)
	if board_set == "":
		return
	if board_set == "free":
		## A free-level win changes the Free board and, in Galore, the Paid
		## board too (Paid sums all levels of the paid edition).
		submit_tier("free", tier)
		submit_tier("paid", tier)
	else:
		submit_tier("paid", tier)


func submit_tier(board_set: String, tier: String) -> bool:
	if not BOARD_SETS.has(board_set) or not TIERS.has(tier):
		return false
	if backend == null or not backend.has_method("submit_score"):
		return false
	var score: int = cumulative_score(board_set, tier)
	if score <= 0:
		return false
	var key: String = leaderboard_key(board_set, tier)
	if score <= int(_last_submitted.get(key, -1)):
		return false
	_last_submitted[key] = score
	backend.submit_score(key, score)
	return true


func sync_to_backend() -> void:
	for board_set in BOARD_SETS:
		for tier in TIERS:
			var key: String = leaderboard_key(board_set, tier)
			_last_submitted[key] = -1
			submit_tier(board_set, tier)


func show_leaderboard(board_set: String, tier: String) -> bool:
	if not BOARD_SETS.has(board_set) or not TIERS.has(tier):
		return false
	if not available_board_sets().has(board_set):
		return false
	if backend == null or not backend.has_method("show_leaderboard"):
		return false
	return bool(backend.show_leaderboard(leaderboard_key(board_set, tier)))


func request_scores(board_set: String, tier: String, force_reload: bool = false) -> bool:
	if not BOARD_SETS.has(board_set) or not TIERS.has(tier):
		return false
	if not available_board_sets().has(board_set):
		return false
	if backend == null or not backend.has_method("request_leaderboard_scores"):
		return false
	return bool(backend.request_leaderboard_scores(leaderboard_key(board_set, tier), force_reload))


func scores_state(board_set: String, tier: String) -> Dictionary:
	if not BOARD_SETS.has(board_set) or not TIERS.has(tier):
		return {"status": "idle", "entries": [], "self": {}}
	if backend == null or not backend.has_method("get_leaderboard_scores"):
		return {"status": "idle", "entries": [], "self": {}}
	var raw: Variant = backend.get_leaderboard_scores(leaderboard_key(board_set, tier))
	if typeof(raw) == TYPE_DICTIONARY:
		return raw as Dictionary
	return {"status": "idle", "entries": [], "self": {}}


func _on_backend_scores_changed(raw_key: String) -> void:
	var key: String = str(raw_key)
	var split_at: int = key.find("_")
	if split_at <= 0 or split_at >= key.length() - 1:
		return
	var board_set: String = key.substr(0, split_at)
	var tier: String = key.substr(split_at + 1)
	if BOARD_SETS.has(board_set) and TIERS.has(tier):
		scores_changed.emit(board_set, tier)
