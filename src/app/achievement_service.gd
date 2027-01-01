extends RefCounted
## App-layer achievement trigger/evaluation service.
## Presentation emits high-level events; this service updates local progress
## flags, evaluates catalog/progression conditions, unlocks locally and forwards
## unlocks to an injected platform backend (Play Games adapter).

const AchievementDefs = preload("res://src/app/achievement_defs.gd")
const ExternalLinks = preload("res://src/app/external_links.gd")
const I18n = preload("res://src/app/i18n.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")

const FREE_LEVELS_PATH: String = "res://data/achievement_sets/free_levels.json"
const FLAG_INSTRUCTIONS: String = "instruction_pages_seen"
const FLAG_LICENSES: String = "licenses_read_to_end"
const FLAG_LANGUAGES: String = "languages_seen"
const FLAG_RETRO_THEMES: String = "retro_themes_seen"
const FLAG_ANNOUNCEMENT_LINK: String = "announcement_link_seen"
const FLAG_UNLOCKED: String = "unlocked_keys"
const REQUIRED_GENRE_COLORS: Array[String] = ["color-1", "color-2", "color-3", "color-4", "color-5", "color-6"]
const SQUEAKY_CLEAN_DISTINCT_LEVELS: int = 10

signal achievement_unlocked(key: String)

var save_store: RefCounted = null
var catalog: RefCounted = null
var progression: RefCounted = null
var backend: RefCounted = null
var is_paid: bool = false
var flags: Dictionary = {}
var unlocked: Dictionary = {}
var _free_hashes_cache: Array[String] = []
var _free_hashes_loaded: bool = false
var _evaluating_platinum: bool = false


func _init(p_save_store: RefCounted, p_catalog: RefCounted, p_progression: RefCounted, p_backend: RefCounted = null, p_paid_override: Variant = null) -> void:
	save_store = p_save_store
	catalog = p_catalog
	progression = p_progression
	backend = p_backend
	if typeof(p_paid_override) == TYPE_BOOL:
		is_paid = bool(p_paid_override)
	else:
		is_paid = AppIdentity.is_paid()
	if save_store != null:
		flags = save_store.get_achievement_flags()
	_load_unlocked_keys()
	_seed_initial_flags()


func _load_unlocked_keys() -> void:
	unlocked = {}
	var keys: Array = _flags_array(FLAG_UNLOCKED)
	for raw in keys:
		unlocked[str(raw)] = true


func _seed_initial_flags() -> void:
	var changed: bool = false
	var lang: String = I18n.current_language()
	if lang != "" and _add_seen(FLAG_LANGUAGES, lang):
		changed = true
	if save_store != null:
		var theme: String = str(save_store.get_settings().get("theme", "system"))
		if (theme == "c64" or theme == "zx") and _add_seen(FLAG_RETRO_THEMES, theme):
			changed = true
	if changed:
		_persist()


func _persist() -> void:
	if save_store != null:
		save_store.set_achievement_flags(flags)


func _flags_array(flag_key: String) -> Array:
	var raw: Variant = flags.get(flag_key, [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	return (raw as Array).duplicate(true)


func _add_seen(flag_key: String, value: Variant) -> bool:
	var current: Array = _flags_array(flag_key)
	if current.has(value):
		return false
	current.append(value)
	flags[flag_key] = current
	return true


func _has_all_values(flag_key: String, values: Array) -> bool:
	var current: Array = _flags_array(flag_key)
	for value in values:
		if not current.has(value):
			return false
	return true


func unlocked_keys() -> Array[String]:
	var out: Array[String] = []
	for key in unlocked.keys():
		out.append(str(key))
	return out


func unlock_sequence() -> Array[String]:
	## Keys in chronological unlock order (oldest -> newest). Persisted in the
	## unlocked_keys flag array; the achievements view reverses this for
	## latest-first ordering.
	var out: Array[String] = []
	var seen: Dictionary = {}
	for raw in _flags_array(FLAG_UNLOCKED):
		var key: String = str(raw)
		if key != "" and not seen.has(key):
			seen[key] = true
			out.append(key)
	for key2 in unlocked.keys():
		var key_str: String = str(key2)
		if key_str != "" and not seen.has(key_str):
			seen[key_str] = true
			out.append(key_str)
	return out


func is_unlocked(key: String) -> bool:
	return unlocked.has(key)


func unlock(key: String) -> bool:
	if not AchievementDefs.has_key(key):
		return false
	if not AchievementDefs.is_available(key, is_paid):
		return false
	if unlocked.has(key):
		return false
	unlocked[key] = true
	var current: Array = _flags_array(FLAG_UNLOCKED)
	if not current.has(key):
		current.append(key)
	flags[FLAG_UNLOCKED] = current
	_persist()
	if backend != null and backend.has_method("unlock"):
		backend.unlock(key)
	if not AchievementDefs.is_platinum(key):
		_evaluate_platinum()
	achievement_unlocked.emit(key)
	return true


func sync_to_backend() -> void:
	if backend == null or not backend.has_method("unlock"):
		return
	for key in unlocked.keys():
		backend.unlock(str(key))


func _evaluate_platinum() -> void:
	if _evaluating_platinum:
		return
	_evaluating_platinum = true
	var key: String = AchievementDefs.PLATINUM_GALORE if is_paid else AchievementDefs.PLATINUM_FREE
	if AchievementDefs.is_available(key, is_paid) and not unlocked.has(key):
		var prerequisites: Array[String] = AchievementDefs.platinum_prerequisites(is_paid)
		var all_done: bool = true
		for req in prerequisites:
			if not unlocked.has(req):
				all_done = false
				break
		if all_done:
			unlock(key)
	_evaluating_platinum = false


func _catalog_entries() -> Array:
	var out: Array = []
	if catalog == null:
		return out
	var count: int = int(catalog.count())
	for i in range(count):
		var entry: Dictionary = catalog.level_entry_at(i)
		if not entry.is_empty():
			out.append(entry)
	return out


func _tier_has_clean(tier: String) -> bool:
	for raw in _catalog_entries():
		var entry: Dictionary = raw
		if str(entry.get("tier", "")) != tier:
			continue
		var lid: String = str(entry.get("id", ""))
		if progression != null and progression.solved_clean(lid):
			return true
	return false


func _tier_all_clean(tier: String) -> bool:
	var found: bool = false
	for raw in _catalog_entries():
		var entry: Dictionary = raw
		if str(entry.get("tier", "")) != tier:
			continue
		found = true
		var lid: String = str(entry.get("id", ""))
		if progression == null or not progression.solved_clean(lid):
			return false
	return found


func _all_catalog_clean() -> bool:
	var entries: Array = _catalog_entries()
	if entries.is_empty():
		return false
	for raw in entries:
		var lid: String = str((raw as Dictionary).get("id", ""))
		if progression == null or not progression.solved_clean(lid):
			return false
	return true


func _all_catalog_solved_any() -> bool:
	var entries: Array = _catalog_entries()
	if entries.is_empty():
		return false
	for raw in entries:
		var lid: String = str((raw as Dictionary).get("id", ""))
		if progression == null or not progression.is_solved(lid):
			return false
	return true


func _squeaky_clean_count() -> int:
	var count: int = 0
	for raw in _catalog_entries():
		var lid: String = str((raw as Dictionary).get("id", ""))
		if progression != null and progression.solved_clean(lid):
			count += 1
	return count


func _load_free_hashes() -> Array[String]:
	if _free_hashes_loaded:
		return _free_hashes_cache
	_free_hashes_loaded = true
	_free_hashes_cache = []
	if not FileAccess.file_exists(FREE_LEVELS_PATH):
		return _free_hashes_cache
	var text: String = FileAccess.get_file_as_string(FREE_LEVELS_PATH)
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return _free_hashes_cache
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
		if h.length() == 64 and not _free_hashes_cache.has(h):
			_free_hashes_cache.append(h)
	return _free_hashes_cache


func _free_set_clean_solved() -> bool:
	if not is_paid:
		return _all_catalog_clean()
	var hashes: Array[String] = _load_free_hashes()
	if hashes.is_empty() or save_store == null:
		return false
	for h in hashes:
		var rec: Dictionary = save_store.get_level(h)
		if not bool(rec.get("solvedClean", false)):
			return false
	return true


func _level_losing_states(level: RefCounted) -> int:
	if level == null:
		return 0
	var solver: Variant = level.get("solver_metadata")
	if typeof(solver) != TYPE_DICTIONARY:
		return 0
	var metrics_v: Variant = (solver as Dictionary).get("metrics", {})
	if typeof(metrics_v) != TYPE_DICTIONARY:
		return 0
	return int((metrics_v as Dictionary).get("losingStates", 0))


func _has_all_six_colors(colors: Variant) -> bool:
	if typeof(colors) != TYPE_ARRAY:
		return false
	var arr: Array = colors
	for c in REQUIRED_GENRE_COLORS:
		if not arr.has(c):
			return false
	return true


func on_home_shown() -> void:
	unlock("ach_meet_frank")


func _evaluate_tier_achievements() -> void:
	for tier in AchievementDefs.TIERS:
		if _tier_has_clean(tier):
			unlock(str(AchievementDefs.TIER_FIRST_KEYS[tier]))
		if _tier_all_clean(tier):
			unlock(str(AchievementDefs.TIER_ALL_KEYS[tier]))


func on_level_won(level: RefCounted, assisted: bool, hint_calls: int, was_vaulted: bool) -> void:
	if level == null or progression == null:
		return
	var clean: bool = (not assisted) and hint_calls == 0
	_evaluate_tier_achievements()
	if was_vaulted:
		unlock("ach_vaulted_solved")
	if clean:
		if _level_losing_states(level) > 0:
			unlock("ach_smartass")
		var colors_v: Variant = level.get("colors")
		if _has_all_six_colors(colors_v):
			unlock("ach_all_six_genres")
	if _squeaky_clean_count() >= SQUEAKY_CLEAN_DISTINCT_LEVELS:
		unlock("ach_squeaky_clean")
	if _free_set_clean_solved():
		unlock("ach_completionist_free")
	if is_paid and _all_catalog_clean():
		unlock("ach_completionist_galore")
	_evaluate_platinum()


func on_level_vaulted(_level_id: String = "") -> void:
	unlock("ach_first_vault")


func on_hint_granted() -> void:
	unlock("ach_better_call_frank")


func on_next_song_skipped() -> void:
	unlock("ach_first_song_skip")


func on_language_changed(old_language: String, new_language: String) -> void:
	if old_language == new_language:
		return
	unlock("ach_cosmopolitan")
	var changed: bool = false
	if new_language != "" and _add_seen(FLAG_LANGUAGES, new_language):
		changed = true
	if old_language != "" and _add_seen(FLAG_LANGUAGES, old_language):
		changed = true
	if changed:
		_persist()
	if _has_all_values(FLAG_LANGUAGES, I18n.LANGUAGES):
		unlock("ach_polyglot")


func on_sfx_muted() -> void:
	unlock("ach_introvert")


func on_license_read_to_end(kind: String) -> void:
	var normalized: String = "godot" if kind == "godot" else "other"
	var changed: bool = _add_seen(FLAG_LICENSES, normalized)
	if changed:
		_persist()
	if _has_all_values(FLAG_LICENSES, ["godot", "other"]):
		unlock("ach_researcher")


func on_external_link(url: String, source: String = "generic") -> void:
	if not ExternalLinks.is_http_url(url):
		return
	unlock("ach_curiosity_killed_the_cat")
	if source == "announcement" and not is_paid:
		if not bool(flags.get(FLAG_ANNOUNCEMENT_LINK, false)):
			flags[FLAG_ANNOUNCEMENT_LINK] = true
			_persist()
		unlock("ach_seven_lives_remaining")


func on_theme_selected(theme_id: String) -> void:
	if theme_id != "c64" and theme_id != "zx":
		return
	if _add_seen(FLAG_RETRO_THEMES, theme_id):
		_persist()
	unlock("ach_old_school")
	if _has_all_values(FLAG_RETRO_THEMES, ["c64", "zx"]):
		unlock("ach_both_eras")


func on_instructions_page_seen(page: int) -> void:
	if page < 0 or page > 2:
		return
	if _add_seen(FLAG_INSTRUCTIONS, page):
		_persist()
	if _has_all_values(FLAG_INSTRUCTIONS, [0, 1, 2]):
		unlock("ach_good_student")


func on_track_downloaded(_file_name: String = "") -> void:
	unlock("ach_soundtrack_downloaded")


func backfill() -> void:
	_evaluate_tier_achievements()
	if _squeaky_clean_count() >= SQUEAKY_CLEAN_DISTINCT_LEVELS:
		unlock("ach_squeaky_clean")
	if _free_set_clean_solved():
		unlock("ach_completionist_free")
	if is_paid and _all_catalog_clean():
		unlock("ach_completionist_galore")
	for raw in _catalog_entries():
		var lid: String = str((raw as Dictionary).get("id", ""))
		if progression != null and progression.is_vaulted(lid):
			unlock("ach_first_vault")
			break
	if _has_all_values(FLAG_INSTRUCTIONS, [0, 1, 2]):
		unlock("ach_good_student")
	if _has_all_values(FLAG_LICENSES, ["godot", "other"]):
		unlock("ach_researcher")
	if _has_all_values(FLAG_LANGUAGES, I18n.LANGUAGES):
		unlock("ach_polyglot")
	if _has_all_values(FLAG_RETRO_THEMES, ["c64", "zx"]):
		unlock("ach_both_eras")
	var themes: Array = _flags_array(FLAG_RETRO_THEMES)
	if themes.has("c64") or themes.has("zx"):
		unlock("ach_old_school")
	if not is_paid and bool(flags.get(FLAG_ANNOUNCEMENT_LINK, false)):
		unlock("ach_seven_lives_remaining")
	_evaluate_platinum()
