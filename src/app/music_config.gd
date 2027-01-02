extends RefCounted
## Build-time remote OST API configuration.
## tools/generate_music_config.py writes the git-ignored
## data/remote_music_config.json with the shared Android app key and optional
## base URL; environment variables override it for local development/tests.
## The API key is never logged.

const CLIENT_MARKER: String = "eu.logophilia.operator"
const CLIENT_VERSION: String = "0.0.4"
const DEFAULT_BASE_URL: String = "https://api.logophilia.eu"
const CONFIG_PATH: String = "res://data/remote_music_config.json"


static func load_config() -> Dictionary:
	var api_key: String = ""
	var base_url: String = DEFAULT_BASE_URL
	var env_key: String = OS.get_environment("OPERATOR_API_KEY")
	if env_key.strip_edges() != "":
		api_key = env_key.strip_edges()
	var env_base: String = OS.get_environment("OPERATOR_API_BASE_URL")
	var env_base_set: bool = env_base.strip_edges() != ""
	if env_base_set:
		base_url = env_base.strip_edges()
	if FileAccess.file_exists(CONFIG_PATH):
		var text: String = FileAccess.get_file_as_string(CONFIG_PATH)
		if text.strip_edges() != "":
			var parser := JSON.new()
			var parsed: Variant = parser.data if parser.parse(text) == OK else null
			if typeof(parsed) == TYPE_DICTIONARY:
				var cfg: Dictionary = parsed
				var file_key: String = str(cfg.get("apiKey", "")).strip_edges()
				if file_key != "" and api_key == "":
					api_key = file_key
				var file_base: String = str(cfg.get("baseUrl", "")).strip_edges()
				if file_base != "" and not env_base_set:
					base_url = file_base
	while base_url.ends_with("/"):
		base_url = base_url.substr(0, base_url.length() - 1)
	if base_url == "":
		base_url = DEFAULT_BASE_URL
	return {"api_key": api_key, "base_url": base_url}
