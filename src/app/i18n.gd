extends RefCounted
## Lightweight in-app localization. Stable semantic keys live in
## data/i18n/ui_strings.json and map to explicit en/de/es/pt values; UI code
## references them through constants in src/app/ui_text.gd. The selected
## language is persisted via SaveStore ("language") and mirrored to
## TranslationServer so the Frank quip loader follows the same locale.

const PATH: String = "res://data/i18n/ui_strings.json"
const LICENSES_PATH: String = "res://data/i18n/licenses.json"
const LANGUAGES: Array[String] = ["en", "de", "es", "pt"]
const DEFAULT_LANGUAGE: String = "en"
const LANGUAGE_SETTING_KEY: String = "language"

static var _language: String = DEFAULT_LANGUAGE
static var _strings: Dictionary = {}
static var _license_texts: Dictionary = {}
static var _flags: Dictionary = {"en": "usa", "de": "germany", "es": "bolivia", "pt": "brazil"}
static var _loaded: bool = false


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(PATH):
		return
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(PATH)) != OK:
		return
	if typeof(parser.data) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parser.data
	var raw_strings: Variant = data.get("strings", {})
	if typeof(raw_strings) == TYPE_DICTIONARY:
		_strings = (raw_strings as Dictionary).duplicate(true)
	var raw_flags: Variant = data.get("flags", {})
	if typeof(raw_flags) == TYPE_DICTIONARY:
		for lang in LANGUAGES:
			if (raw_flags as Dictionary).has(lang):
				_flags[lang] = str((raw_flags as Dictionary)[lang])
	if FileAccess.file_exists(LICENSES_PATH):
		var license_parser := JSON.new()
		if license_parser.parse(FileAccess.get_file_as_string(LICENSES_PATH)) == OK \
				and typeof(license_parser.data) == TYPE_DICTIONARY:
			var license_data: Dictionary = license_parser.data
			for kind in ["godot", "other"]:
				var raw_text: Variant = license_data.get(kind, null)
				if typeof(raw_text) == TYPE_DICTIONARY:
					_license_texts[kind] = (raw_text as Dictionary).duplicate(true)


static func is_supported_language(language: String) -> bool:
	return LANGUAGES.has(language)


static func normalize_language(language: String) -> String:
	return language if LANGUAGES.has(language) else DEFAULT_LANGUAGE


static func apply_language(language: String) -> bool:
	var next_language: String = normalize_language(language)
	var changed: bool = next_language != _language
	_language = next_language
	if TranslationServer.get_locale() != next_language:
		TranslationServer.set_locale(next_language)
	return changed


static func current_language() -> String:
	return _language


static func next_language() -> String:
	var index: int = LANGUAGES.find(_language)
	if index < 0:
		return LANGUAGES[0]
	return LANGUAGES[(index + 1) % LANGUAGES.size()]


static func flag_name(language: String = "") -> String:
	_ensure_loaded()
	var lang: String = _language if language == "" else normalize_language(language)
	return str(_flags.get(lang, "usa"))


static func language_label(language: String = "") -> String:
	var lang: String = _language if language == "" else normalize_language(language)
	match lang:
		"de":
			return "Deutsch"
		"es":
			return "Español"
		"pt":
			return "Português (Brasil)"
		_:
			return "English"


static func t(key: String) -> String:
	_ensure_loaded()
	var entry: Variant = _strings.get(key, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return key
	var table: Dictionary = entry
	var value: String = str(table.get(_language, ""))
	if value == "":
		value = str(table.get(DEFAULT_LANGUAGE, ""))
	return value if value != "" else key


static func has_key(key: String) -> bool:
	_ensure_loaded()
	return _strings.has(key)


static func all_keys() -> Array[String]:
	_ensure_loaded()
	var keys: Array[String] = []
	for key in _strings.keys():
		keys.append(str(key))
	keys.sort()
	return keys


static func has_translation(key: String, language: String) -> bool:
	_ensure_loaded()
	if not LANGUAGES.has(language):
		return false
	var entry: Variant = _strings.get(key, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return false
	return str((entry as Dictionary).get(language, "")) != ""


static func license_text(kind: String) -> String:
	_ensure_loaded()
	var entry: Variant = _license_texts.get(kind, null)
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	var table: Dictionary = entry
	var localized: String = str(table.get(_language, ""))
	if localized != "":
		return localized
	return str(table.get(DEFAULT_LANGUAGE, ""))
