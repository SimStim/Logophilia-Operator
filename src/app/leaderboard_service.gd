extends RefCounted
## App-layer cumulative tier leaderboard service.
## The five Play Games leaderboards (Common, Uncommon, Rare, Epic, Legendary)
## store the sum of each active-catalog level's local headline best score in
## that tier. Removed levels are absent from the active catalog and therefore
## do not contribute to newly computed totals. Vaulting itself awards no
## score; solving vaulted/other levels and continuing play raises the total.

const TIERS: Array[String] = ["common", "uncommon", "rare", "epic", "legendary"]

var catalog: RefCounted = null
var progression: RefCounted = null
var backend: RefCounted = null
var _last_submitted: Dictionary = {}


func _init(p_catalog: RefCounted, p_progression: RefCounted, p_backend: RefCounted = null) -> void:
	catalog = p_catalog
	progression = p_progression
	backend = p_backend
	for tier in TIERS:
		_last_submitted[tier] = -1


func cumulative_score(tier: String) -> int:
	if catalog == null or progression == null or not TIERS.has(tier):
		return 0
	var total: int = 0
	var count: int = int(catalog.count())
	for i in range(count):
		var entry: Dictionary = catalog.level_entry_at(i)
		if entry.is_empty() or str(entry.get("tier", "")) != tier:
			continue
		var level_id: String = str(entry.get("id", ""))
		if level_id == "":
			continue
		total += max(0, int(progression.best_score(level_id)))
	return total


func cumulative_scores() -> Dictionary:
	var out: Dictionary = {}
	for tier in TIERS:
		out[tier] = cumulative_score(tier)
	return out


func tier_for_level(level_id: String) -> String:
	if catalog == null:
		return ""
	var idx: int = int(catalog.level_index(level_id))
	if idx < 0:
		return ""
	var entry: Dictionary = catalog.level_entry_at(idx)
	var tier: String = str(entry.get("tier", ""))
	return tier if TIERS.has(tier) else ""


func on_level_won(level_id: String) -> void:
	var tier: String = tier_for_level(level_id)
	if tier == "":
		return
	submit_tier(tier)


func submit_tier(tier: String) -> bool:
	if not TIERS.has(tier) or backend == null or not backend.has_method("submit_score"):
		return false
	var score: int = cumulative_score(tier)
	if score <= 0:
		return false
	if score <= int(_last_submitted.get(tier, -1)):
		return false
	_last_submitted[tier] = score
	backend.submit_score(tier, score)
	return true


func sync_to_backend() -> void:
	for tier in TIERS:
		_last_submitted[tier] = -1
		submit_tier(tier)
