extends Node
## Remote OST synchronization for Operator.
## Follows the Hermes sync procedure: greeting first (with usha key renewal),
## strict manifest validation, smallest-first downloads verified by size and
## SHA-256, per-file atomic commit, obsolete-content cleanup only after a fully
## successful attempt, unmetered-network gate re-checked before every file,
## single-flight and finish-timestamp cooldown, offline-tolerant cache.
## Game-specific behavior: right after the first musical track is committed,
## all existing play counters are reset to zero, that track starts playing
## immediately, and the remaining tracks continue downloading.

const MusicApi = preload("res://src/app/music_api.gd")
const MusicConfig = preload("res://src/app/music_config.gd")
const MusicKeyStore = preload("res://src/app/music_key_store.gd")
const MusicSyncStore = preload("res://src/app/music_sync_store.gd")
const NetworkGate = preload("res://src/app/network_gate.gd")
const AppIdentity = preload("res://src/app/app_identity.gd")

signal announcement_received(entries: Array)
signal announcement_checked(entries: Array)
signal track_downloaded(file_name: String)

const SIDECAR_SUFFIX: String = ".hash"
const COOLDOWN_DEBUG_SECONDS: float = 30.0
const COOLDOWN_RELEASE_SECONDS: float = 300.0
const AUDIO_EXTENSIONS: Array[String] = ["ogg", "mp3", "wav"]

var save_store: RefCounted = null
var audio_service: Object = null
var state_store: RefCounted = null
var key_store: RefCounted = null
var client: Object = null
var network_gate: Callable = Callable()
var use_default_gate: bool = true
var clock: Callable = Callable()
var cooldown_seconds: float = COOLDOWN_RELEASE_SECONDS
var cache_dir: String = "user://music"
var temp_dir: String = "user://music.tmp"
var running: bool = false
var open_triggered: bool = false
var announcements_enabled: bool = not AppIdentity.is_paid()
var last_outcome: Dictionary = {}


func setup(p_save_store: RefCounted, p_audio_service: Object, options: Dictionary = {}) -> void:
	save_store = p_save_store
	audio_service = p_audio_service
	cache_dir = str(options.get("cache_dir", "user://music"))
	temp_dir = str(options.get("temp_dir", cache_dir + ".tmp"))
	var state: Variant = options.get("state_store", null)
	if state != null:
		state_store = state
	else:
		state_store = MusicSyncStore.new(str(options.get("state_path", MusicSyncStore.DEFAULT_PATH)))
	var keys: Variant = options.get("key_store", null)
	if keys != null:
		key_store = keys
	else:
		key_store = MusicKeyStore.new(str(options.get("key_path", MusicKeyStore.DEFAULT_PATH)))
	if options.has("clock"):
		clock = options["clock"]
	if options.has("network_gate"):
		network_gate = options["network_gate"]
		use_default_gate = false
	else:
		use_default_gate = true
		network_gate = Callable()
	if options.has("cooldown_seconds"):
		cooldown_seconds = float(options["cooldown_seconds"])
	else:
		cooldown_seconds = COOLDOWN_DEBUG_SECONDS if OS.is_debug_build() else COOLDOWN_RELEASE_SECONDS
	var injected_client: Variant = options.get("client", null)
	if injected_client != null:
		client = injected_client
	elif client == null:
		var cfg: Dictionary = MusicConfig.load_config()
		var api_key: String = str(options.get("api_key", cfg.get("api_key", "")))
		var base_url: String = str(options.get("base_url", cfg.get("base_url", MusicConfig.DEFAULT_BASE_URL)))
		var api: Node = MusicApi.new()
		add_child(api)
		api.configure(api_key, base_url, key_store, options.get("transport", null))
		client = api
	_prepare_playlist_from_cache()


func trigger_open() -> void:
	if open_triggered:
		return
	open_triggered = true
	call_deferred("_deferred_trigger")


func _deferred_trigger() -> void:
	# Let the first frames render (and the boot splash finish) before any
	# music sync work starts; syncing is independent of gameplay.
	if is_inside_tree():
		await get_tree().process_frame
		if not is_inside_tree():
			return
		await get_tree().process_frame
		if not is_inside_tree():
			return
	await trigger_now()


func trigger_now() -> Dictionary:
	if running:
		last_outcome = _skip("already_running")
		return last_outcome
	if not _gate_ok():
		last_outcome = _skip("no_network")
		announcement_checked.emit([])
		return last_outcome
	running = true
	var greeting_result: String = ""
	if client != null and client.has_method("probe_greeting"):
		greeting_result = str(await client.probe_greeting())
	# API request order: greeting/key renewal -> announcement check (free
	# edition, before any music manifest/download work) -> music sync.
	var entries: Array = []
	if announcements_enabled and greeting_result == MusicApi.GREETING_SUCCESS \
			and client != null and client.has_method("fetch_announcement"):
		entries = await _check_announcement()
	if not entries.is_empty():
		announcement_received.emit(entries.duplicate(true))
	announcement_checked.emit(entries.duplicate(true))
	var outcome: Dictionary = await _attempt_locked()
	running = false
	last_outcome = outcome
	return outcome


func _check_announcement() -> Array:
	var res: Variant = await client.fetch_announcement()
	if typeof(res) != TYPE_DICTIONARY:
		return []
	var info: Dictionary = res
	if not bool(info.get("ok", false)):
		return []
	var entries_v: Variant = info.get("entries", [])
	if typeof(entries_v) != TYPE_ARRAY:
		return []
	return (entries_v as Array).duplicate(true)


func _attempt_locked() -> Dictionary:
	if not _gate_ok():
		return _skip("no_network")
	var now: int = _now_ms()
	state_store.ensure_loaded()
	var last: int = state_store.last_attempt_millis()
	var cooldown_ms: int = int(round(cooldown_seconds * 1000.0))
	if last >= 0 and now - last < cooldown_ms:
		return _skip("cooling_down", {"remaining_ms": cooldown_ms - (now - last)})
	if client == null:
		return _finish_attempt({"kind": "failure", "error_kind": "transport", "message": "No API client"})
	var outcome: Dictionary = await _synchronize()
	return _finish_attempt(outcome)


func _finish_attempt(outcome: Dictionary) -> Dictionary:
	var finished: int = _now_ms()
	if str(outcome.get("kind", "")) == "success":
		state_store.write_last_success(finished)
	state_store.write_last_attempt(finished)
	_wipe_dir(temp_dir)
	return outcome


func _skip(reason: String, extra: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"kind": "skipped", "reason": reason}
	for key in extra.keys():
		out[key] = extra[key]
	return out


func _gate_ok() -> bool:
	if use_default_gate or not network_gate.is_valid():
		return NetworkGate.is_unmetered_validated()
	return bool(network_gate.call())


func _now_ms() -> int:
	if clock.is_valid():
		return int(clock.call())
	return int(round(Time.get_unix_time_from_system() * 1000.0))


func _synchronize() -> Dictionary:
	_ensure_dir(cache_dir)
	_ensure_dir(temp_dir)
	var manifest_res: Variant = await client.fetch_manifest()
	if typeof(manifest_res) != TYPE_DICTIONARY or not bool((manifest_res as Dictionary).get("ok", false)):
		return {
			"kind": "failure",
			"error_kind": _error_kind(manifest_res),
			"message": _error_message(manifest_res),
		}
	var entries: Array = _unique_entries((manifest_res as Dictionary).get("entries", []))
	var plan: Dictionary = _plan(entries)
	var required: Array = plan.get("required", [])
	required.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: int = int(a.get("size", 0))
		var sb: int = int(b.get("size", 0))
		if sa != sb:
			return sa < sb
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	var first_fetched: bool = false
	var committed: int = 0
	for raw_entry in required:
		var entry: Dictionary = raw_entry
		var file_name: String = str(entry.get("name", ""))
		if not _gate_ok():
			return {
				"kind": "failure",
				"error_kind": "network",
				"message": "No longer on a validated unmetered network - synchronization stopped",
			}
		var tmp_path: String = temp_dir.path_join(file_name)
		var download_res: Variant = await client.download(file_name, tmp_path)
		if typeof(download_res) != TYPE_DICTIONARY or not bool((download_res as Dictionary).get("ok", false)):
			return {
				"kind": "failure",
				"error_kind": _error_kind(download_res),
				"message": _error_message(download_res),
			}
		var download: Dictionary = download_res
		var expected_sha: String = str(entry.get("sha256", ""))
		var actual_sha: String = str(download.get("sha256", ""))
		if actual_sha != expected_sha:
			return {
				"kind": "failure",
				"error_kind": "checksum",
				"message": "Checksum mismatch for \"%s\": downloaded %s, manifest says %s" % [file_name, actual_sha, expected_sha],
			}
		var expected_size: int = int(entry.get("size", 0))
		var actual_size: int = int(download.get("size", -1))
		if actual_size != expected_size:
			return {
				"kind": "failure",
				"error_kind": "size",
				"message": "Size mismatch for \"%s\": downloaded %d bytes, manifest says %d" % [file_name, actual_size, expected_size],
			}
		if not _gate_ok():
			return {
				"kind": "failure",
				"error_kind": "network",
				"message": "No longer on a validated unmetered network - synchronization stopped",
			}
		var target_path: String = cache_dir.path_join(file_name)
		_commit_file(tmp_path, target_path, expected_sha)
		committed += 1
		if not first_fetched:
			first_fetched = true
			_on_first_file_committed(file_name, target_path)
		else:
			_add_audio_track(target_path)
	var removed: int = _cleanup_cache(entries)
	var playlist: Array = _manifest_playlist_paths(entries)
	if audio_service != null and audio_service.has_method("set_music_tracks"):
		audio_service.set_music_tracks(playlist)
	state_store.write_last_manifest(entries)
	return {
		"kind": "success",
		"added": int(plan.get("added", 0)),
		"updated": int(plan.get("updated", 0)),
		"removed": removed,
		"downloaded": committed,
	}


func _unique_entries(raw_entries: Variant) -> Array:
	var entries: Array = []
	if typeof(raw_entries) != TYPE_ARRAY:
		return entries
	var seen: Dictionary = {}
	for raw in raw_entries:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = raw
		var name: String = str(e.get("name", ""))
		if name == "" or seen.has(name):
			continue
		seen[name] = true
		entries.append({
			"name": name,
			"size": int(e.get("size", 0)),
			"sha256": str(e.get("sha256", "")),
		})
	return entries


func _plan(entries: Array) -> Dictionary:
	var required: Array = []
	var added_count: int = 0
	for raw in entries:
		var entry: Dictionary = raw
		var file_name: String = str(entry.get("name", ""))
		var target: String = cache_dir.path_join(file_name)
		var sidecar: String = target + SIDECAR_SUFFIX
		var target_exists: bool = FileAccess.file_exists(target)
		var current: bool = false
		if target_exists:
			var known: String = _read_sidecar(sidecar)
			if known == "":
				known = _sha256_file(target)
				if known != "":
					_write_text_atomic(sidecar, known + "\n")
			current = known == str(entry.get("sha256", ""))
		if not current:
			required.append(entry)
			if not target_exists and not FileAccess.file_exists(sidecar):
				added_count += 1
	return {
		"entries": entries,
		"required": required,
		"added": added_count,
		"updated": required.size() - added_count,
	}


func _on_first_file_committed(file_name: String, target_path: String) -> void:
	if save_store != null and save_store.has_method("reset_music_play_counts"):
		save_store.reset_music_play_counts()
	track_downloaded.emit(file_name)
	if audio_service != null:
		if audio_service.has_method("add_music_track"):
			audio_service.add_music_track(target_path)
		if audio_service.has_method("play_track_immediately"):
			audio_service.play_track_immediately(target_path, file_name.get_basename())


func _add_audio_track(target_path: String) -> void:
	if audio_service != null and audio_service.has_method("add_music_track"):
		audio_service.add_music_track(target_path)


func _manifest_playlist_paths(entries: Array) -> Array:
	var paths: Array = []
	for raw in entries:
		var name: String = str((raw as Dictionary).get("name", ""))
		if name != "":
			paths.append(cache_dir.path_join(name))
	return paths


func _prepare_playlist_from_cache() -> void:
	if audio_service == null or not audio_service.has_method("set_music_tracks"):
		return
	var cached: Array = list_cached_track_paths()
	if not cached.is_empty():
		audio_service.set_music_tracks(cached)


func list_cached_track_paths() -> Array:
	var out: Array = []
	var abs_cache: String = ProjectSettings.globalize_path(cache_dir)
	if not DirAccess.dir_exists_absolute(abs_cache):
		return out
	var dir: DirAccess = DirAccess.open(abs_cache)
	if dir == null:
		return out
	var names: Array[String] = []
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while name != "":
		if not dir.current_is_dir() and not name.begins_with(".") and not name.ends_with(SIDECAR_SUFFIX):
			var ext: String = name.get_extension().to_lower()
			if AUDIO_EXTENSIONS.has(ext):
				names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	for file_name in names:
		out.append(cache_dir.path_join(file_name))
	return out


func _commit_file(tmp_path: String, target_path: String, sha: String) -> void:
	_ensure_dir(cache_dir)
	var abs_src: String = ProjectSettings.globalize_path(tmp_path)
	var abs_dst: String = ProjectSettings.globalize_path(target_path)
	if FileAccess.file_exists(abs_dst):
		DirAccess.remove_absolute(abs_dst)
	if DirAccess.rename_absolute(abs_src, abs_dst) != OK:
		_copy_file(abs_src, abs_dst)
		if FileAccess.file_exists(abs_src):
			DirAccess.remove_absolute(abs_src)
	_write_text_atomic(target_path + SIDECAR_SUFFIX, sha + "\n")


func _copy_file(abs_src: String, abs_dst: String) -> void:
	var src: FileAccess = FileAccess.open(abs_src, FileAccess.READ)
	if src == null:
		return
	var dst: FileAccess = FileAccess.open(abs_dst, FileAccess.WRITE)
	if dst == null:
		src.close()
		return
	while not src.eof_reached():
		var chunk: PackedByteArray = src.get_buffer(65536)
		if chunk.is_empty():
			break
		dst.store_buffer(chunk)
	dst.flush()
	dst.close()
	src.close()


func _read_sidecar(sidecar_path: String) -> String:
	if not FileAccess.file_exists(sidecar_path):
		return ""
	var abs_path: String = ProjectSettings.globalize_path(sidecar_path)
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return ""
	if f.get_length() > 1024:
		f.close()
		return ""
	var text: String = f.get_as_text().strip_edges()
	f.close()
	if not MusicApi.is_sha256(text):
		return ""
	return text


func _sha256_file(path: String) -> String:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return ""
	return FileAccess.get_sha256(abs_path).to_lower()


func _write_text_atomic(path: String, text: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	var abs_dir: String = abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var tmp_path: String = abs_path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.flush()
	f.close()
	if DirAccess.rename_absolute(tmp_path, abs_path) != OK:
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
		DirAccess.rename_absolute(tmp_path, abs_path)


func _cleanup_cache(entries: Array) -> int:
	var keep: Dictionary = {}
	for raw in entries:
		keep[str((raw as Dictionary).get("name", ""))] = true
	var abs_cache: String = ProjectSettings.globalize_path(cache_dir)
	if not DirAccess.dir_exists_absolute(abs_cache):
		return 0
	var dir: DirAccess = DirAccess.open(abs_cache)
	if dir == null:
		return 0
	var names: Array[String] = []
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while name != "":
		if not name.begins_with("."):
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	var removed: int = 0
	for entry_name in names:
		var full: String = abs_cache.path_join(entry_name)
		if DirAccess.dir_exists_absolute(full):
			_wipe_dir_abs(full)
			removed += 1
			continue
		if keep.has(entry_name):
			continue
		if entry_name.ends_with(SIDECAR_SUFFIX):
			var base: String = entry_name.substr(0, entry_name.length() - SIDECAR_SUFFIX.length())
			if keep.has(base):
				continue
			DirAccess.remove_absolute(full)
		else:
			DirAccess.remove_absolute(full)
			removed += 1
			var side: String = abs_cache.path_join(entry_name + SIDECAR_SUFFIX)
			if FileAccess.file_exists(side):
				DirAccess.remove_absolute(side)
	return removed


func _ensure_dir(path: String) -> bool:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if DirAccess.dir_exists_absolute(abs_path):
		return true
	return DirAccess.make_dir_recursive_absolute(abs_path) == OK


func _wipe_dir(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
		return
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	_wipe_dir_abs(abs_path)
	DirAccess.remove_absolute(abs_path)


func _wipe_dir_abs(abs_path: String) -> void:
	var dir: DirAccess = DirAccess.open(abs_path)
	if dir == null:
		return
	var names: Array[String] = []
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while name != "":
		if name != "." and name != "..":
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	for entry_name in names:
		var full: String = abs_path.path_join(entry_name)
		if DirAccess.dir_exists_absolute(full):
			_wipe_dir_abs(full)
			DirAccess.remove_absolute(full)
		elif FileAccess.file_exists(full):
			DirAccess.remove_absolute(full)


func _error_kind(res: Variant) -> String:
	if typeof(res) == TYPE_DICTIONARY:
		var kind: String = str((res as Dictionary).get("error_kind", ""))
		if kind != "":
			return kind
	return "sync"


func _error_message(res: Variant) -> String:
	if typeof(res) == TYPE_DICTIONARY:
		var d: Dictionary = res
		var message: String = str(d.get("message", ""))
		if message != "":
			return message
	return "synchronization failed"
