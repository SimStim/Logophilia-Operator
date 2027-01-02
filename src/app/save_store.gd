extends RefCounted
## Local versioned save store (saveVersion 3 keys level records
## by canonical contentHash and stores sound/music volume percentages).
## Stores settings + per-level-content solved/vaulted flags and clean/hinted
## best scores. Records for removed levels remain in the save as inert orphan
## entries (not displayed, not challengeable); renumbering/retitling/re-tiering
## a level preserves its progress because contentHash excludes id/title/tier.
## No mid-level state, no network/sync fields (paid online sync lives only in
## the isolated paid module). Writes atomically via .tmp and keeps a .bak
## backup; corrupt files fall back to the backup or a clean save.

const AudioSettings = preload("res://src/app/audio_settings.gd")
const FontScale = preload("res://src/app/font_scale.gd")
const I18n = preload("res://src/app/i18n.gd")
const MusicEqPresets = preload("res://src/app/music_eq_presets.gd")

const SAVE_VERSION: int = 3
const DEFAULT_PATH: String = "user://save.json"
const SETTING_KEYS: Array[String] = ["autoPlay", "weatherEffects", "autoResolve"]
const VOLUME_SETTING_KEYS: Array[String] = ["soundVolume", "musicVolume"]
const LEGACY_VOLUME_BOOL_KEYS: Dictionary = {"soundVolume": "sound", "musicVolume": "music"}
const FONT_SCALE_SETTING_KEY: String = "fontScale"
const THEME_SETTING_KEY: String = "theme"
const THEME_VALUES: Array[String] = ["system", "light", "dark", "c64", "zx"]
const DEFAULT_THEME: String = "system"
const LANGUAGE_SETTING_KEY: String = I18n.LANGUAGE_SETTING_KEY
const DEFAULT_LANGUAGE: String = I18n.DEFAULT_LANGUAGE
const MUSIC_EQ_ENABLED_SETTING_KEY: String = "musicEqEnabled"
const MUSIC_EQ_PRESET_SETTING_KEY: String = "musicEqPreset"

var path: String = DEFAULT_PATH
var timestamp_provider: Callable = Callable()

var data: Dictionary = {}
var warnings: Array[String] = []
var loaded: bool = false
var last_save_ok: bool = true


func _init(save_path: String = DEFAULT_PATH, clock: Callable = Callable()) -> void:
	path = save_path
	if clock.is_valid():
		timestamp_provider = clock


func load_save() -> Dictionary:
	warnings.clear()
	var main_res: Dictionary = _read_file(path)
	var source: Dictionary = main_res
	if not bool(main_res.get("ok", false)):
		if FileAccess.file_exists(path):
			warnings.append("save file unreadable at %s: %s" % [path, str(main_res.get("error", "parse error"))])
		var backup_res: Dictionary = _read_file(path + ".bak")
		if bool(backup_res.get("ok", false)):
			source = backup_res
			warnings.append("loaded backup save " + path + ".bak")
		else:
			data = _clean_data()
			loaded = true
			warnings.append("starting with a clean save")
			return data.duplicate(true)
	data = _migrate(source["data"])
	loaded = true
	return data.duplicate(true)


func ensure_loaded() -> void:
	if not loaded:
		load_save()


func _clean_data() -> Dictionary:
	return {
		"saveVersion": SAVE_VERSION,
		"settings": {
			"soundVolume": AudioSettings.DEFAULT_SOUND_VOLUME,
			"musicVolume": AudioSettings.DEFAULT_MUSIC_VOLUME,
			"autoPlay": true,
			"weatherEffects": true,
			"autoResolve": true,
			"fontScale": FontScale.DEFAULT_VALUE,
			"theme": DEFAULT_THEME,
			"language": DEFAULT_LANGUAGE,
			"musicEqEnabled": false,
			"musicEqPreset": MusicEqPresets.DEFAULT_PRESET,
		},
		"levels": {},
		"musicPlayCounts": {},
		"achievementFlags": {},
	}


func _default_level_record() -> Dictionary:
	return {
		"solved": false,
		"solvedClean": false,
		"vaulted": false,
		"bestScore": null,
		"bestCleanScore": null,
		"bestHintedScore": null,
		"rulesVersion": null,
		"scoreVersion": null,
		"updatedAt": "",
	}


func _migrate(raw: Dictionary) -> Dictionary:
	var out: Dictionary = _clean_data()
	var version_raw: Variant = raw.get("saveVersion", 0)
	var version: int = _to_int(version_raw, 0)
	if version > SAVE_VERSION:
		warnings.append("saveVersion %d is newer than supported %d; loading known fields" % [version, SAVE_VERSION])
	out["saveVersion"] = SAVE_VERSION

	var raw_settings: Variant = raw.get("settings", {})
	if typeof(raw_settings) == TYPE_DICTIONARY:
		var s: Dictionary = raw_settings
		for key in SETTING_KEYS:
			if s.has(key):
				out["settings"][key] = bool(s[key])
		# Volumes are 0..100 in 10% steps; fresh defaults are sound 10%, music 30%.
		# Migrate legacy bool sound/music settings (true -> 100, false -> 0) when
		# volumes are absent; older 25% steps snap to the nearest 10% step.
		for volume_key in VOLUME_SETTING_KEYS:
			var legacy_key: String = str(LEGACY_VOLUME_BOOL_KEYS.get(volume_key, ""))
			var fallback_volume: int = AudioSettings.default_volume_for_key(volume_key)
			if legacy_key != "" and s.has(legacy_key):
				fallback_volume = 100 if bool(s[legacy_key]) else 0
			if s.has(volume_key):
				out["settings"][volume_key] = AudioSettings.normalize_volume(s[volume_key], fallback_volume)
			else:
				out["settings"][volume_key] = fallback_volume
		if s.has(FONT_SCALE_SETTING_KEY):
			out["settings"][FONT_SCALE_SETTING_KEY] = FontScale.nearest_value(
				s[FONT_SCALE_SETTING_KEY], FontScale.DEFAULT_VALUE
			)
		else:
			out["settings"][FONT_SCALE_SETTING_KEY] = FontScale.DEFAULT_VALUE
		var raw_theme: Variant = s.get(THEME_SETTING_KEY, DEFAULT_THEME)
		if typeof(raw_theme) == TYPE_STRING and THEME_VALUES.has(str(raw_theme)):
			out["settings"][THEME_SETTING_KEY] = str(raw_theme)
		else:
			out["settings"][THEME_SETTING_KEY] = DEFAULT_THEME
		var raw_language: Variant = s.get(LANGUAGE_SETTING_KEY, DEFAULT_LANGUAGE)
		if typeof(raw_language) == TYPE_STRING and I18n.is_supported_language(str(raw_language)):
			out["settings"][LANGUAGE_SETTING_KEY] = str(raw_language)
		else:
			out["settings"][LANGUAGE_SETTING_KEY] = DEFAULT_LANGUAGE
		if s.has(MUSIC_EQ_ENABLED_SETTING_KEY):
			out["settings"][MUSIC_EQ_ENABLED_SETTING_KEY] = bool(s[MUSIC_EQ_ENABLED_SETTING_KEY])
		else:
			out["settings"][MUSIC_EQ_ENABLED_SETTING_KEY] = false
		var raw_eq_preset: Variant = s.get(MUSIC_EQ_PRESET_SETTING_KEY, MusicEqPresets.DEFAULT_PRESET)
		if typeof(raw_eq_preset) == TYPE_STRING and MusicEqPresets.has_preset(str(raw_eq_preset)):
			out["settings"][MUSIC_EQ_PRESET_SETTING_KEY] = str(raw_eq_preset)
		else:
			out["settings"][MUSIC_EQ_PRESET_SETTING_KEY] = MusicEqPresets.DEFAULT_PRESET

	# Keys are canonical gameplay content hashes. Legacy saveVersion 1 keys
	# (level ids) are preserved untouched as inert orphan records: the game
	# only looks up hashes for levels in the active catalog, so they are not
	# displayed or challengeable but remain present in the save.
	var raw_levels: Variant = raw.get("levels", {})
	if typeof(raw_levels) == TYPE_DICTIONARY:
		var levels_in: Dictionary = raw_levels
		for raw_key in levels_in.keys():
			if typeof(raw_key) != TYPE_STRING or str(raw_key) == "":
				warnings.append("ignored invalid level key in save")
				continue
			var raw_rec: Variant = levels_in[raw_key]
			if typeof(raw_rec) != TYPE_DICTIONARY:
				warnings.append("ignored invalid record for level key '%s'" % str(raw_key))
				continue
			out["levels"][str(raw_key)] = _normalise_record(raw_rec)

	var raw_music_counts: Variant = raw.get("musicPlayCounts", {})
	if typeof(raw_music_counts) == TYPE_DICTIONARY:
		var music_counts_in: Dictionary = raw_music_counts
		for raw_track_id in music_counts_in.keys():
			if typeof(raw_track_id) != TYPE_STRING or str(raw_track_id) == "":
				continue
			var raw_count: Variant = music_counts_in[raw_track_id]
			if _is_integral(raw_count):
				out["musicPlayCounts"][str(raw_track_id)] = max(0, int(raw_count))
	var raw_achievement_flags: Variant = raw.get("achievementFlags", {})
	if typeof(raw_achievement_flags) == TYPE_DICTIONARY:
		out["achievementFlags"] = _normalise_json_value((raw_achievement_flags as Dictionary).duplicate(true))
	return out


func _normalise_record(raw: Dictionary) -> Dictionary:
	var rec: Dictionary = _default_level_record()
	rec["solved"] = bool(raw.get("solved", false))
	rec["solvedClean"] = bool(raw.get("solvedClean", false))
	rec["vaulted"] = bool(raw.get("vaulted", false))
	for key in ["bestScore", "bestCleanScore", "bestHintedScore"]:
		var value: Variant = raw.get(key, null)
		if value == null:
			rec[key] = null
		elif _is_integral(value):
			rec[key] = int(value)
		else:
			rec[key] = null
		# best scores cannot be negative
		if rec[key] != null and int(rec[key]) < 0:
			rec[key] = 0
	for key2 in ["rulesVersion", "scoreVersion"]:
		var value2: Variant = raw.get(key2, null)
		if value2 != null and _is_integral(value2):
			rec[key2] = int(value2)
		else:
			rec[key2] = null
	var updated: Variant = raw.get("updatedAt", "")
	rec["updatedAt"] = str(updated) if typeof(updated) == TYPE_STRING else ""
	return rec


func _read_file(read_path: String) -> Dictionary:
	if not FileAccess.file_exists(read_path):
		return {"ok": false, "data": {}, "error": "file not found"}
	var text: String = FileAccess.get_file_as_string(read_path)
	if text == "":
		return {"ok": false, "data": {}, "error": "empty file"}
	var parser := JSON.new()
	var err: int = parser.parse(text)
	if err != OK:
		return {
			"ok": false,
			"data": {},
			"error": "JSON parse error at line %d: %s" % [parser.get_error_line(), parser.get_error_message()],
		}
	if typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "data": {}, "error": "root must be an object"}
	return {"ok": true, "data": _normalise_json_value(parser.data), "error": ""}


func save() -> bool:
	ensure_loaded()
	var target: String = path
	var tmp: String = path + ".tmp"
	var bak: String = path + ".bak"
	var abs_target: String = ProjectSettings.globalize_path(target)
	var abs_dir: String = abs_target.get_base_dir()
	if not DirAccess.dir_exists_absolute(abs_dir):
		var mk_err: int = DirAccess.make_dir_recursive_absolute(abs_dir)
		if mk_err != OK:
			last_save_ok = false
			return false

	if FileAccess.file_exists(target):
		var old_text: String = FileAccess.get_file_as_string(target)
		if old_text != "":
			var bf: FileAccess = FileAccess.open(bak, FileAccess.WRITE)
			if bf != null:
				bf.store_string(old_text)
				bf.flush()
				bf.close()

	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_save_ok = false
		return false
	f.store_string(JSON.stringify(data, "\t", false) + "\n")
	f.flush()
	f.close()

	var abs_tmp: String = ProjectSettings.globalize_path(tmp)
	var err: int = DirAccess.rename_absolute(abs_tmp, abs_target)
	if err != OK:
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(abs_target)
		err = DirAccess.rename_absolute(abs_tmp, abs_target)
		if err != OK:
			last_save_ok = false
			return false
	last_save_ok = true
	return true


func get_settings() -> Dictionary:
	ensure_loaded()
	return (data["settings"] as Dictionary).duplicate(true)


func set_setting(key: String, value: Variant) -> bool:
	ensure_loaded()
	var s: Dictionary = data["settings"]
	if key == THEME_SETTING_KEY:
		var theme_value: String = str(value)
		if not THEME_VALUES.has(theme_value):
			return false
		if str(s.get(THEME_SETTING_KEY, DEFAULT_THEME)) == theme_value:
			return true
		s[THEME_SETTING_KEY] = theme_value
		return save()
	if VOLUME_SETTING_KEYS.has(key):
		if not AudioSettings.is_valid_volume(value):
			return false
		var volume_value: int = int(value)
		if int(s.get(key, AudioSettings.default_volume_for_key(key))) == volume_value:
			return true
		s[key] = volume_value
		return save()
	if key == FONT_SCALE_SETTING_KEY:
		if not FontScale.is_valid_value(value):
			return false
		var scale_value: float = float(value)
		if is_equal_approx(float(s.get(key, FontScale.DEFAULT_VALUE)), scale_value):
			return true
		s[key] = scale_value
		return save()
	if key == LANGUAGE_SETTING_KEY:
		var language_value: String = str(value)
		if not I18n.is_supported_language(language_value):
			return false
		if str(s.get(LANGUAGE_SETTING_KEY, DEFAULT_LANGUAGE)) == language_value:
			return true
		s[LANGUAGE_SETTING_KEY] = language_value
		return save()
	if key == MUSIC_EQ_ENABLED_SETTING_KEY:
		var eq_enabled: bool = bool(value)
		if bool(s.get(MUSIC_EQ_ENABLED_SETTING_KEY, false)) == eq_enabled:
			return true
		s[MUSIC_EQ_ENABLED_SETTING_KEY] = eq_enabled
		return save()
	if key == MUSIC_EQ_PRESET_SETTING_KEY:
		var preset_value: String = str(value)
		if not MusicEqPresets.has_preset(preset_value):
			return false
		if str(s.get(MUSIC_EQ_PRESET_SETTING_KEY, MusicEqPresets.DEFAULT_PRESET)) == preset_value:
			return true
		s[MUSIC_EQ_PRESET_SETTING_KEY] = preset_value
		return save()
	if not SETTING_KEYS.has(key):
		return false
	var bool_value: bool = bool(value)
	if bool(s.get(key, true)) == bool_value:
		return true
	s[key] = bool_value
	return save()


func get_music_play_counts() -> Dictionary:
	ensure_loaded()
	var counts: Variant = data.get("musicPlayCounts", {})
	if typeof(counts) == TYPE_DICTIONARY:
		return (counts as Dictionary).duplicate(true)
	return {}


func record_music_play(track_id: String) -> int:
	ensure_loaded()
	if track_id == "":
		return 0
	var counts: Dictionary = data.get("musicPlayCounts", {})
	var next_count: int = max(0, int(counts.get(track_id, 0))) + 1
	counts[track_id] = next_count
	data["musicPlayCounts"] = counts
	save()
	return next_count


func reset_music_play_counts() -> void:
	ensure_loaded()
	data["musicPlayCounts"] = {}
	save()


func get_achievement_flags() -> Dictionary:
	ensure_loaded()
	var raw: Variant = data.get("achievementFlags", {})
	if typeof(raw) == TYPE_DICTIONARY:
		return (raw as Dictionary).duplicate(true)
	return {}


func set_achievement_flags(flags: Dictionary) -> bool:
	ensure_loaded()
	var normalized: Variant = _normalise_json_value(flags.duplicate(true))
	if typeof(normalized) != TYPE_DICTIONARY:
		return false
	var current: Variant = data.get("achievementFlags", {})
	if typeof(current) == TYPE_DICTIONARY and current == normalized:
		return true
	data["achievementFlags"] = normalized
	return save()


func get_level(level_hash: String) -> Dictionary:
	ensure_loaded()
	var levels: Dictionary = data["levels"]
	if not levels.has(level_hash):
		return _default_level_record()
	return (levels[level_hash] as Dictionary).duplicate(true)


func has_level_record(level_hash: String) -> bool:
	ensure_loaded()
	return (data["levels"] as Dictionary).has(level_hash)


func record_win(level_hash: String, score: int, rules_version: int, score_version: int, assisted: bool = false) -> Dictionary:
	ensure_loaded()
	var levels: Dictionary = data["levels"]
	var rec: Dictionary = _default_level_record()
	if levels.has(level_hash):
		rec = _normalise_record(levels[level_hash])

	# Score bests are only comparable within the same rules/score version.
	var old_rules: Variant = rec.get("rulesVersion", null)
	var old_score: Variant = rec.get("scoreVersion", null)
	if (old_rules != null and int(old_rules) != rules_version) or (old_score != null and int(old_score) != score_version):
		rec["bestScore"] = null
		rec["bestCleanScore"] = null
		rec["bestHintedScore"] = null

	var safe_score: int = max(0, score)
	rec["solved"] = true
	if not assisted:
		rec["solvedClean"] = true
	rec["vaulted"] = false
	if assisted:
		rec["bestHintedScore"] = _max_score(rec.get("bestHintedScore", null), safe_score)
	else:
		rec["bestCleanScore"] = _max_score(rec.get("bestCleanScore", null), safe_score)
	# Clean scores always rank above hinted scores. Keep the separate clean and
	# hinted bests, and let the headline best prefer any clean best.
	var clean_best: Variant = rec.get("bestCleanScore", null)
	var hinted_best: Variant = rec.get("bestHintedScore", null)
	if clean_best != null:
		rec["bestScore"] = int(clean_best)
	elif hinted_best != null:
		rec["bestScore"] = int(hinted_best)
	else:
		rec["bestScore"] = safe_score
	rec["rulesVersion"] = rules_version
	rec["scoreVersion"] = score_version
	rec["updatedAt"] = _now_iso()
	levels[level_hash] = rec
	save()
	return rec.duplicate(true)


func set_vaulted(level_hash: String, vaulted: bool) -> Dictionary:
	ensure_loaded()
	var levels: Dictionary = data["levels"]
	var rec: Dictionary = _default_level_record()
	if levels.has(level_hash):
		rec = _normalise_record(levels[level_hash])
	if vaulted and bool(rec.get("solved", false)):
		# Vaulting is only for unsolved levels; solved levels remain solved.
		return rec.duplicate(true)
	rec["vaulted"] = vaulted
	rec["updatedAt"] = _now_iso()
	levels[level_hash] = rec
	save()
	return rec.duplicate(true)


func _max_score(existing: Variant, candidate: int) -> int:
	if existing == null or not _is_integral(existing):
		return candidate
	return max(int(existing), candidate)


func _now_iso() -> String:
	if timestamp_provider.is_valid():
		return str(timestamp_provider.call())
	return Time.get_datetime_string_from_system(true) + "Z"


static func _to_int(value: Variant, fallback: int) -> int:
	if _is_integral(value):
		return int(value)
	return fallback


static func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return false
		return f == floor(f)
	return false


static func _normalise_json_value(value: Variant) -> Variant:
	if typeof(value) == TYPE_FLOAT and _is_integral(value):
		return int(value)
	if typeof(value) == TYPE_ARRAY:
		var arr: Array = []
		for item in value:
			arr.append(_normalise_json_value(item))
		return arr
	if typeof(value) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		for k in (value as Dictionary).keys():
			out[k] = _normalise_json_value(value[k])
		return out
	return value
