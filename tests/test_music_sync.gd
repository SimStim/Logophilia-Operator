extends RefCounted
## Remote OST sync tests: API greeting/key renewal, strict manifest validation,
## checksum/Content-Type handling, cooldown/cache semantics, and the
## first-track reset + immediate playback behavior.

const SaveStore = preload("res://src/app/save_store.gd")
const MusicApi = preload("res://src/app/music_api.gd")
const MusicKeyStore = preload("res://src/app/music_key_store.gd")
const MusicSyncStore = preload("res://src/app/music_sync_store.gd")
const MusicSync = preload("res://src/app/music_sync.gd")
const AudioService = preload("res://src/app/audio_service.gd")
const TestWav = preload("res://tests/test_wav.gd")


class FakeTransport extends RefCounted:
	var json_responses: Array = []
	var json_requests: Array = []
	var download_response_headers: PackedStringArray = PackedStringArray(["Content-Type: application/octet-stream"])
	var download_bytes: Dictionary = {}
	var download_status: int = 200
	var download_requests: Array = []

	func get_json(url: String, headers: PackedStringArray) -> Dictionary:
		json_requests.append({"url": url, "headers": headers})
		if json_responses.is_empty():
			return {"transport_ok": false, "status": 0, "headers": PackedStringArray(), "body": "", "error": "no response"}
		var response: Dictionary = json_responses.pop_front()
		if response.has("transport_ok") and not bool(response.get("transport_ok", true)):
			return response
		return {
			"transport_ok": true,
			"status": int(response.get("status", 200)),
			"headers": response.get("headers", PackedStringArray()),
			"body": str(response.get("body", "")),
			"error": "",
		}

	func download(url: String, headers: PackedStringArray, destination: String) -> Dictionary:
		download_requests.append({"url": url, "headers": headers})
		var abs_dest: String = ProjectSettings.globalize_path(destination)
		var data: PackedByteArray = download_bytes.get("body", PackedByteArray())
		var f: FileAccess = FileAccess.open(abs_dest, FileAccess.WRITE)
		if f != null:
			f.store_buffer(data)
			f.close()
		return {
			"transport_ok": true,
			"status": download_status,
			"headers": download_response_headers,
			"error": "",
		}


class FakeClient extends RefCounted:
	var greeting_calls: int = 0
	var greeting_result: String = MusicApi.GREETING_SUCCESS
	var announcement_calls: int = 0
	var announcement_result: Dictionary = {"ok": true, "entries": []}
	var manifest_calls: int = 0
	var manifest_result: Dictionary = {"ok": true, "entries": []}
	var files: Dictionary = {}
	var downloads: Array = []
	var events: Array = []
	var fail_download: Dictionary = {}
	var on_download: Callable = Callable()

	func probe_greeting() -> String:
		greeting_calls += 1
		events.append("greeting")
		return greeting_result

	func fetch_announcement() -> Dictionary:
		announcement_calls += 1
		events.append("announcement")
		return announcement_result.duplicate(true)

	func fetch_manifest() -> Dictionary:
		manifest_calls += 1
		events.append("manifest")
		return manifest_result.duplicate(true)

	func download(file_name: String, destination: String) -> Dictionary:
		events.append("download:" + file_name)
		downloads.append(file_name)
		if on_download.is_valid():
			on_download.call(file_name)
		if fail_download.has(file_name):
			return (fail_download[file_name] as Dictionary).duplicate(true)
		var body: PackedByteArray = files.get(file_name, PackedByteArray())
		var abs_dest: String = ProjectSettings.globalize_path(destination)
		var f: FileAccess = FileAccess.open(abs_dest, FileAccess.WRITE)
		if f != null:
			f.store_buffer(body)
			f.close()
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(body)
		return {
			"ok": true,
			"sha256": ctx.finish().hex_encode(),
			"size": body.size(),
			"error_kind": "",
			"message": "",
		}


class FakeAudio extends RefCounted:
	var events: Array = []
	var save_store: RefCounted = null
	var tracks: Array = []
	var played: Array = []
	var counts_at_play: Array = []
	var playlist_sets: Array = []

	func set_music_tracks(paths: Array) -> void:
		playlist_sets.append(paths.duplicate())
		tracks = paths.duplicate()
		events.append("set_tracks:%d" % tracks.size())

	func add_music_track(path: String) -> int:
		if not tracks.has(path):
			tracks.append(path)
		events.append("add:" + path.get_file())
		return tracks.find(path)

	func play_track_immediately(_path: String, track_id: String = "") -> bool:
		played.append(track_id)
		counts_at_play.append(save_store.get_music_play_counts() if save_store != null else {})
		events.append("play:" + track_id)
		if save_store != null:
			save_store.record_music_play(track_id)
		return true


static func _sha_bytes(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()


static func _remove_tree(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
		return
	if not DirAccess.dir_exists_absolute(abs_path):
		return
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
		_remove_tree(path.path_join(entry_name))
	DirAccess.remove_absolute(abs_path)


static func _entry(name: String, body: PackedByteArray) -> Dictionary:
	return {"name": name, "size": body.size(), "sha256": _sha_bytes(body)}


static func _manifest_response(entries: Array) -> Dictionary:
	return {
		"ok": true,
		"entries": entries,
		"error_kind": "",
		"message": "",
		"http_code": 200,
	}


static func run(t) -> void:
	t.begin("music-sync")
	_test_parsing(t)
	await _test_api_key_renewal_and_downloads(t)
	_test_sync_store(t)
	await _test_sync_flow(t)
	await _test_announcement_flow(t)
	await _test_sync_failures_and_gates(t)
	await _test_cached_audio_playback(t)


static func _test_parsing(t) -> void:
	var g: Dictionary = MusicApi.parse_greeting_body("{\"message\":\"Welcome\",\"status\":\"success\",\"usha\":\"k2\",\"extra\":42}")
	t.eq(str(g["status"]), "success", "greeting status parsed")
	t.eq(str(g["renewed_key"]), "k2", "greeting usha parsed")
	t.eq(str(MusicApi.parse_greeting_body("{\"status\":\"success\"}")["renewed_key"]), "", "greeting without usha renews nothing")
	t.eq(str(MusicApi.parse_greeting_body("{\"status\":\"success\",\"usha\":\"   \"}")["renewed_key"]), "", "blank usha ignored")
	t.eq(str(MusicApi.parse_greeting_body("{\"status\":\"success\",\"usha\":null}")["renewed_key"]), "", "null usha ignored")
	t.eq(str(MusicApi.parse_greeting_body("{\"status\":\"success\",\"usha\":{\"key\":\"k2\"}}")["renewed_key"]), "", "non-string usha ignored")
	t.eq(str(MusicApi.parse_greeting_body("not json")["status"]), "", "malformed greeting yields null fields")
	var sha: String = "a".repeat(64)
	var valid_body: String = "{\"message\":\"Here\",\"freeloot\":[{\"name\":\"a.ogg\",\"size\":12,\"sha256\":\"%s\",\"extra\":true}],\"status\":\"success\"}" % sha
	var parsed: Dictionary = MusicApi.parse_manifest_body(valid_body)
	t.check(bool(parsed["ok"]), "valid manifest accepted")
	t.eq((parsed["entries"] as Array).size(), 1, "manifest entry parsed")
	t.eq(str((parsed["entries"] as Array)[0]["name"]), "a.ogg", "manifest name preserved")
	t.eq(int((parsed["entries"] as Array)[0]["size"]), 12, "manifest size preserved")
	var empty: Dictionary = MusicApi.parse_manifest_body("{\"status\":\"success\",\"freeloot\":[]}")
	t.check(bool(empty["ok"]) and (empty["entries"] as Array).is_empty(), "empty success manifest valid")
	t.check(not bool(MusicApi.parse_manifest_body("{\"status\":\"error\",\"freeloot\":[]}")["ok"]), "error manifest rejected")
	t.check(not bool(MusicApi.parse_manifest_body("{\"status\":\"success\"}")["ok"]), "manifest without freeloot rejected")
	t.check(not bool(MusicApi.parse_manifest_body("not json")["ok"]), "malformed manifest body rejected")
	var bad_names: Array[String] = ["", "   ", ".hidden", "a/b.ogg", "a\\b.ogg"]
	for bad_name in bad_names:
		var body: String = JSON.stringify({
			"status": "success",
			"freeloot": [{"name": bad_name, "size": 1, "sha256": sha}],
		})
		t.check(not bool(MusicApi.parse_manifest_body(body)["ok"]), "bad manifest name rejected: " + bad_name)
	t.check(not bool(MusicApi.parse_manifest_body("{\"status\":\"success\",\"freeloot\":[{\"name\":\"a.ogg\",\"size\":-1,\"sha256\":\"%s\"}]}" % sha)["ok"]), "negative manifest size rejected")
	t.check(not bool(MusicApi.parse_manifest_body("{\"status\":\"success\",\"freeloot\":[{\"name\":\"a.ogg\",\"size\":1,\"sha256\":\"%s\"}]}" % sha.to_upper())["ok"]), "uppercase manifest sha256 rejected")
	t.check(not bool(MusicApi.parse_manifest_body("{\"status\":\"success\",\"freeloot\":[{\"name\":\"a.ogg\",\"size\":1,\"sha256\":\"short\"}]}")["ok"]), "short manifest sha256 rejected")
	t.check(MusicApi.is_octet_stream(PackedStringArray(["Content-Type: application/octet-stream"])), "octet-stream accepted")
	t.check(MusicApi.is_octet_stream(PackedStringArray(["content-type: application/octet-stream; charset=binary"])), "octet-stream parameters accepted")
	t.check(not MusicApi.is_octet_stream(PackedStringArray(["Content-Type: application/json"])), "JSON download rejected")
	var ann_body: String = "{\"message\":\"Here is your announcement!\",\"announcement\":[{\"text\":\"Welcome\"},{\"image\":\"aGVsbG8=\"},{\"text\":\"Second: with colon\"}],\"status\":\"success\"}"
	var ann: Dictionary = MusicApi.parse_announcement_body(ann_body)
	t.check(bool(ann["ok"]), "valid announcement accepted")
	t.eq((ann["entries"] as Array).size(), 3, "announcement entries parsed")
	t.eq(str((ann["entries"] as Array)[0]["kind"]), "text", "announcement first row text")
	t.eq(str((ann["entries"] as Array)[0]["text"]), "Welcome", "announcement text preserved")
	t.eq(str((ann["entries"] as Array)[1]["kind"]), "image", "announcement second row image")
	t.eq(str((ann["entries"] as Array)[1]["image"]), "aGVsbG8=", "announcement image base64 preserved")
	t.eq(str((ann["entries"] as Array)[2]["text"]), "Second: with colon", "announcement row order preserved")
	var ann_empty: Dictionary = MusicApi.parse_announcement_body("{\"message\":\"There is no announcement.\",\"announcement\":[],\"status\":\"success\"}")
	t.check(bool(ann_empty["ok"]) and (ann_empty["entries"] as Array).is_empty(), "empty announcement success valid")
	t.check(not bool(MusicApi.parse_announcement_body("{\"status\":\"error\",\"announcement\":[]}")["ok"]), "error announcement rejected")
	t.check(not bool(MusicApi.parse_announcement_body("{\"status\":\"success\"}")["ok"]), "announcement without array rejected")
	t.check(not bool(MusicApi.parse_announcement_body("not json")["ok"]), "malformed announcement body rejected")


static func _test_api_key_renewal_and_downloads(t) -> void:
	var base: String = "user://test_music_api_%d" % OS.get_process_id()
	_remove_tree(base)
	var key_path: String = base + "/api.json"
	var transport := FakeTransport.new()
	var store := MusicKeyStore.new(key_path)
	var api := MusicApi.new()
	api.configure("compiled-key", "http://127.0.0.1:55555/", store, transport)
	transport.json_responses.append({"status": 200, "body": "{\"message\":\"Welcome\",\"status\":\"success\",\"usha\":\"renewed-key\"}"})
	var greeting_result: String = await api.probe_greeting()
	t.eq(greeting_result, MusicApi.GREETING_SUCCESS, "greeting success with usha")
	t.eq(str(transport.json_requests[0]["url"]), "http://127.0.0.1:55555/", "greeting uses GET /")
	t.eq(MusicApi.header_value(transport.json_requests[0]["headers"], "X-Api-key"), "compiled-key", "greeting uses compiled key first")
	t.eq(MusicApi.header_value(transport.json_requests[0]["headers"], "X-Client"), "eu.logophilia.operator", "greeting sends operator client marker")
	t.eq(MusicApi.header_value(transport.json_requests[0]["headers"], "X-Client-Version"), "0.0.3", "greeting sends client version")
	t.eq(api.current_api_key(), "renewed-key", "renewed key in force")
	t.eq(str(MusicKeyStore.new(key_path).load_key()), "renewed-key", "renewed key persisted immediately")
	transport.json_responses.append({"status": 200, "body": "{\"message\":\"Here is your announcement!\",\"announcement\":[{\"text\":\"Welcome\"},{\"image\":\"aGVsbG8=\"}],\"status\":\"success\"}"})
	var announcement: Dictionary = await api.fetch_announcement()
	t.check(bool(announcement["ok"]), "announcement after renewal succeeds")
	t.eq((announcement["entries"] as Array).size(), 2, "announcement rows returned in order")
	t.eq(str(transport.json_requests[1]["url"]), "http://127.0.0.1:55555/operator/announcement", "announcement endpoint used")
	t.eq(MusicApi.header_value(transport.json_requests[1]["headers"], "X-Api-key"), "renewed-key", "announcement uses renewed key")
	transport.json_responses.append({"status": 200, "body": "{\"status\":\"success\",\"freeloot\":[]}"})
	var manifest: Dictionary = await api.fetch_manifest()
	t.check(bool(manifest["ok"]), "manifest after renewal succeeds")
	t.eq(str(transport.json_requests[2]["url"]), "http://127.0.0.1:55555/operator/manifest", "manifest endpoint used")
	t.eq(MusicApi.header_value(transport.json_requests[2]["headers"], "X-Api-key"), "renewed-key", "later calls use renewed key")

	# A previously persisted key takes precedence over the compiled-in key.
	var transport2 := FakeTransport.new()
	var store2 := MusicKeyStore.new(base + "/api2.json")
	store2.store_key("persisted-key")
	var api2 := MusicApi.new()
	api2.configure("compiled-key", "http://127.0.0.1:55555", store2, transport2)
	transport2.json_responses.append({"status": 403, "body": "{\"status\":\"error\",\"message\":\"FORBIDDEN.\",\"usha\":\"rotated-key\"}"})
	t.eq(await api2.probe_greeting(), MusicApi.GREETING_AUTH_REJECTED, "refused greeting classified auth rejected")
	t.eq(str(store2.load_key()), "rotated-key", "usha adopted even on a refused greeting")
	t.eq(MusicApi.header_value(transport2.json_requests[0]["headers"], "X-Api-key"), "persisted-key", "persisted key used on greeting")

	# Blank/malformed greeting never blanks the stored key.
	var transport3 := FakeTransport.new()
	var store3 := MusicKeyStore.new(base + "/api3.json")
	var api3 := MusicApi.new()
	api3.configure("initial", "http://127.0.0.1:55555", store3, transport3)
	transport3.json_responses.append({"status": 200, "body": "{\"status\":\"success\",\"usha\":\"   \"}"})
	t.eq(await api3.probe_greeting(), MusicApi.GREETING_SUCCESS, "blank usha greeting succeeds")
	t.eq(str(store3.load_key()), "", "blank usha stores nothing")
	transport3.json_responses.append({"status": 200, "body": "not json"})
	t.eq(await api3.probe_greeting(), MusicApi.GREETING_SERVER_ERROR, "malformed greeting classified server error")
	t.eq(api3.current_api_key(), "initial", "malformed greeting keeps key")

	# Wrong key manifest fails once without retry.
	transport3.json_responses.append({"status": 403, "body": "{\"status\":\"error\",\"message\":\"FORBIDDEN: INVALID API KEY.\"}"})
	var before_count: int = transport3.json_requests.size()
	var auth_res: Dictionary = await api3.fetch_manifest()
	t.eq(str(auth_res["error_kind"]), "auth", "manifest auth failure typed")
	t.eq(str(auth_res["message"]), "HTTP 403: FORBIDDEN: INVALID API KEY.", "manifest error detail extracted")
	t.eq(transport3.json_requests.size(), before_count + 1, "auth failure does not retry")

	# Download Content-Type sniffing and checksum/size reporting.
	var base_dl: String = base + "/tmp"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base_dl))
	var transport4 := FakeTransport.new()
	var api4 := MusicApi.new()
	api4.configure("key", "http://127.0.0.1:55555", null, transport4)
	transport4.download_bytes = {"body": "{\"status\":\"error\"}".to_utf8_buffer()}
	transport4.download_response_headers = PackedStringArray(["Content-Type: application/json"])
	var bad_dest: String = base_dl + "/bad.ogg"
	var bad_res: Dictionary = await api4.download("bad.ogg", bad_dest)
	t.eq(str(bad_res["error_kind"]), "download", "JSON download body rejected")
	t.check(not FileAccess.file_exists(ProjectSettings.globalize_path(bad_dest)), "rejected download leaves no file")
	t.eq(str(transport4.download_requests[0]["url"]), "http://127.0.0.1:55555/operator/download?fileName=bad.ogg", "download endpoint and query used")
	transport4.download_bytes = {"body": "abc".to_utf8_buffer()}
	transport4.download_response_headers = PackedStringArray(["Content-Type: application/octet-stream"])
	var good_dest: String = base_dl + "/good.ogg"
	var good_res: Dictionary = await api4.download("good.ogg", good_dest)
	t.check(bool(good_res["ok"]), "valid octet-stream download accepted")
	t.eq(int(good_res["size"]), 3, "download size reported")
	t.eq(str(good_res["sha256"]), _sha_bytes("abc".to_utf8_buffer()), "download sha256 reported")
	transport4.download_status = 404
	transport4.download_bytes = {"body": "{\"message\":\"FILE NOT FOUND.\",\"status\":\"error\"}".to_utf8_buffer()}
	var missing_dest: String = base_dl + "/missing.ogg"
	var missing_res: Dictionary = await api4.download("missing.ogg", missing_dest)
	t.eq(str(missing_res["error_kind"]), "server", "404 download is a server failure")
	t.eq(int(missing_res["http_code"]), 404, "404 status reported")
	t.check(not FileAccess.file_exists(ProjectSettings.globalize_path(missing_dest)), "failed download leaves no file")
	api.free()
	api2.free()
	api3.free()
	api4.free()
	_remove_tree(base)


static func _test_sync_store(t) -> void:
	var base: String = "user://test_music_state_%d" % OS.get_process_id()
	_remove_tree(base)
	var path: String = base + "/sync.json"
	var store := MusicSyncStore.new(path)
	store.ensure_loaded()
	t.eq(store.last_attempt_millis(), -1, "fresh sync store has no attempt timestamp")
	t.eq(store.last_success_millis(), -1, "fresh sync store has no success timestamp")
	store.write_last_attempt(1000)
	store.write_last_success(2000)
	var entries: Array = [{"name": "a.ogg", "size": 4, "sha256": "b".repeat(64)}]
	store.write_last_manifest(entries)
	var reloaded := MusicSyncStore.new(path)
	var data: Dictionary = reloaded.load_state()
	t.eq(int(data["lastAttemptMillis"]), 1000, "attempt timestamp persists")
	t.eq(int(data["lastSuccessMillis"]), 2000, "success timestamp persists")
	t.eq(reloaded.last_manifest().size(), 1, "manifest persists")
	t.eq(str((reloaded.last_manifest()[0] as Dictionary)["name"]), "a.ogg", "manifest entry name persists")
	_remove_tree(base)


static func _test_sync_flow(t) -> void:
	var base: String = "user://test_music_flow_%d" % OS.get_process_id()
	_remove_tree(base)
	var cache_dir: String = base + "/music"
	var temp_dir: String = base + "/tmp"
	var save_path: String = base + "/save.json"
	var clock_now: Array = [100000]
	var clock := func() -> int: return int(clock_now[0])
	var store := SaveStore.new(save_path)
	store.load_save()
	store.record_music_play("old-track")
	store.record_music_play("old-track")
	store.record_music_play("aa-first")
	t.eq(int(store.get_music_play_counts()["old-track"]), 2, "pre-sync old play count seeded")
	# Pre-existing obsolete cached track survives a failed attempt, removed on success.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache_dir))
	var old_cache_path: String = cache_dir.path_join("obsolete.ogg")
	var old_body: PackedByteArray = "obsolete".to_utf8_buffer()
	var old_f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(old_cache_path), FileAccess.WRITE)
	old_f.store_buffer(old_body)
	old_f.close()

	var first_body: PackedByteArray = "first".to_utf8_buffer()
	var second_body: PackedByteArray = "second-track".to_utf8_buffer()
	var third_body: PackedByteArray = "third-track-long".to_utf8_buffer()
	var entries: Array = [
		_entry("cc-third.ogg", third_body),
		_entry("aa-first.ogg", first_body),
		_entry("bb-second.ogg", second_body),
	]
	var events: Array = []
	var client := FakeClient.new()
	client.events = events
	client.files = {
		"aa-first.ogg": first_body,
		"bb-second.ogg": second_body,
		"cc-third.ogg": third_body,
	}
	client.manifest_result = _manifest_response(entries)
	var audio := FakeAudio.new()
	audio.events = events
	audio.save_store = store
	var gate_calls: Array = [0]
	var gate := func() -> bool:
		gate_calls[0] = int(gate_calls[0]) + 1
		return true
	var sync := MusicSync.new()
	Engine.get_main_loop().root.add_child(sync)
	sync.setup(store, audio, {
		"cache_dir": cache_dir,
		"temp_dir": temp_dir,
		"state_path": base + "/sync.json",
		"key_path": base + "/key.json",
		"client": client,
		"network_gate": gate,
		"clock": clock,
		"cooldown_seconds": 300.0,
	})
	events.clear()
	var outcome: Dictionary = await sync.trigger_now()
	t.eq(str(outcome["kind"]), "success", "sync flow succeeds")
	t.eq(int(outcome["downloaded"]), 3, "three files downloaded")
	t.eq(int(outcome["removed"]), 1, "obsolete cached track removed")
	t.eq(client.greeting_calls, 1, "greeting probed before manifest")
	t.eq(client.announcement_calls, 1, "announcement checked after greeting")
	t.eq(client.manifest_calls, 1, "manifest fetched once")
	t.eq(client.downloads, ["aa-first.ogg", "bb-second.ogg", "cc-third.ogg"], "files downloaded smallest first")
	t.eq(events[0], "greeting", "greeting first event")
	t.eq(events[1], "announcement", "announcement after greeting")
	t.eq(events[2], "manifest", "manifest after announcement")
	var first_play_index: int = events.find("play:aa-first")
	var second_download_index: int = events.find("download:bb-second.ogg")
	t.check(first_play_index > 0, "first downloaded track starts playing")
	t.check(second_download_index > first_play_index, "first track plays before remaining downloads")
	t.eq(audio.played, ["aa-first"], "first downloaded track chosen for immediate playback")
	t.eq((audio.counts_at_play[0] as Dictionary).size(), 0, "all play counters reset to zero before first track playback")
	t.eq(store.get_music_play_counts(), {"aa-first": 1}, "first fetched track gets play count 1 after reset")
	for file_name in ["aa-first.ogg", "bb-second.ogg", "cc-third.ogg"]:
		var p: String = cache_dir.path_join(file_name)
		t.check(FileAccess.file_exists(ProjectSettings.globalize_path(p)), "committed cache file present: " + file_name)
		t.check(FileAccess.file_exists(ProjectSettings.globalize_path(p + ".hash")), "sidecar present: " + file_name)
	t.check(not FileAccess.file_exists(ProjectSettings.globalize_path(old_cache_path)), "obsolete cache file deleted after success")
	t.check(not FileAccess.file_exists(ProjectSettings.globalize_path(old_cache_path + ".hash")), "obsolete sidecar deleted")
	t.check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(temp_dir)), "temp dir wiped after attempt")
	var last_set: Array = audio.playlist_sets[audio.playlist_sets.size() - 1]
	t.eq(last_set.size(), 3, "success sets playlist to manifest tracks")
	t.eq(int(sync.state_store.last_success_millis()), 100000, "success timestamp stored")
	t.eq(int(sync.state_store.last_attempt_millis()), 100000, "attempt timestamp stored")
	t.eq(sync.state_store.last_manifest().size(), 3, "last successful manifest stored")

	# Cooldown: greeting still probes on triggers (independent of sync cooldown),
	# but the manifest is not fetched during the cooldown window.
	clock_now[0] = 100500
	var skipped: Dictionary = await sync.trigger_now()
	t.eq(str(skipped["kind"]), "skipped", "second trigger skipped")
	t.eq(str(skipped.get("reason", "")), "cooling_down", "cooldown skip reason")
	t.eq(client.greeting_calls, 2, "greeting still probes during cooldown")
	t.eq(client.manifest_calls, 1, "cooldown skip does not fetch manifest")

	# After cooldown, matching manifest downloads nothing and does not reset/restart.
	clock_now[0] = 400001
	events.clear()
	audio.played.clear()
	audio.playlist_sets.clear()
	var up_to_date: Dictionary = await sync.trigger_now()
	t.eq(str(up_to_date["kind"]), "success", "post-cooldown sync succeeds")
	t.eq(int(up_to_date["downloaded"]), 0, "unchanged cache downloads nothing")
	t.eq(client.greeting_calls, 3, "greeting runs again after cooldown")
	t.check(audio.played.is_empty(), "unchanged cache does not restart playback")
	t.eq(store.get_music_play_counts(), {"aa-first": 1}, "unchanged cache does not reset counters")

	# Empty success manifest removes cached tracks and leaves the playlist empty.
	clock_now[0] = 700001
	client.manifest_result = _manifest_response([])
	var empty_outcome: Dictionary = await sync.trigger_now()
	t.eq(str(empty_outcome["kind"]), "success", "empty manifest succeeds")
	t.eq(int(empty_outcome["removed"]), 3, "empty manifest removes all cached tracks")
	t.eq((audio.playlist_sets[audio.playlist_sets.size() - 1] as Array).size(), 0, "empty manifest sets empty remote playlist")
	_remove_tree(base)
	sync.free()


static func _test_announcement_flow(t) -> void:
	var base: String = "user://test_announcement_flow_%d" % OS.get_process_id()
	_remove_tree(base)
	var store := SaveStore.new(base + "/save.json")
	store.load_save()
	var client := FakeClient.new()
	var rows: Array = [
		{"kind": "text", "text": "Welcome"},
		{"kind": "image", "image": "aGVsbG8="},
	]
	client.announcement_result = {"ok": true, "entries": rows}
	var sync := MusicSync.new()
	Engine.get_main_loop().root.add_child(sync)
	sync.setup(store, null, {
		"cache_dir": base + "/music",
		"temp_dir": base + "/tmp",
		"state_path": base + "/sync.json",
		"key_path": base + "/key.json",
		"client": client,
		"network_gate": func() -> bool: return true,
		"clock": func() -> int: return 1000,
		"cooldown_seconds": 0.0,
	})
	var received: Array = []
	sync.announcement_received.connect(func(entries: Array) -> void:
		received.append(entries.duplicate(true))
	)
	var outcome: Dictionary = await sync.trigger_now()
	t.eq(str(outcome["kind"]), "success", "sync with announcement succeeds")
	t.eq(client.greeting_calls, 1, "greeting runs before announcement")
	t.eq(client.announcement_calls, 1, "announcement fetched once")
	t.eq(received.size(), 1, "announcement signal emitted")
	t.eq((received[0] as Array).size(), 2, "announcement rows forwarded")
	t.eq(str((received[0] as Array)[0].get("kind", "")), "text", "forwarded row keeps order")
	t.eq(str((received[0] as Array)[1].get("image", "")), "aGVsbG8=", "forwarded image payload preserved")
	t.eq(client.events[0], "greeting", "event order greeting")
	t.eq(client.events[1], "announcement", "event order announcement")
	t.eq(client.events[2], "manifest", "event order manifest")

	received.clear()
	client.announcement_result = {"ok": true, "entries": []}
	await sync.trigger_now()
	t.eq(received.size(), 0, "empty announcement emits nothing")

	client.announcement_result = {"ok": false, "entries": rows}
	await sync.trigger_now()
	t.eq(received.size(), 0, "failed announcement emits nothing")

	sync.announcements_enabled = false
	var calls_before: int = client.announcement_calls
	client.announcement_result = {"ok": true, "entries": rows}
	await sync.trigger_now()
	t.eq(client.announcement_calls, calls_before, "disabled announcement gate skips request")
	t.eq(received.size(), 0, "disabled announcement gate emits nothing")

	sync.announcements_enabled = true
	client.greeting_result = MusicApi.GREETING_UNREACHABLE
	client.greeting_calls = 0
	client.announcement_calls = 0
	client.manifest_calls = 0
	client.events.clear()
	await sync.trigger_now()
	t.eq(client.greeting_calls, 1, "unreachable greeting still attempted")
	t.eq(client.announcement_calls, 0, "announcement skipped when greeting fails")
	t.eq(client.manifest_calls, 1, "manifest still attempted after greeting failure")
	t.eq(received.size(), 0, "failed greeting emits no announcement")
	_remove_tree(base)
	sync.free()


static func _test_sync_failures_and_gates(t) -> void:
	var base: String = "user://test_music_fail_%d" % OS.get_process_id()
	_remove_tree(base)
	var cache_dir: String = base + "/music"
	var temp_dir: String = base + "/tmp"
	var store := SaveStore.new(base + "/save.json")
	store.load_save()
	var clock_now: Array = [5000]
	var clock := func() -> int: return int(clock_now[0])

	# No qualifying network: skip without greeting or API traffic.
	var client0 := FakeClient.new()
	var sync0 := MusicSync.new()
	Engine.get_main_loop().root.add_child(sync0)
	sync0.setup(store, null, {
		"cache_dir": cache_dir,
		"temp_dir": temp_dir,
		"state_path": base + "/sync0.json",
		"key_path": base + "/key0.json",
		"client": client0,
		"network_gate": func() -> bool: return false,
		"clock": clock,
		"cooldown_seconds": 300.0,
	})
	var no_net: Dictionary = await sync0.trigger_now()
	t.eq(str(no_net.get("reason", "")), "no_network", "metered/unvalidated network skipped")
	t.eq(client0.greeting_calls, 0, "no greeting without qualifying network")
	t.eq(client0.manifest_calls, 0, "no manifest without qualifying network")
	t.eq(sync0.state_store.last_attempt_millis(), -1, "no-network skip writes no cooldown timestamp")
	sync0.free()

	# Greeting failure still attempts manifest (Hermes coordinator behavior).
	var client1 := FakeClient.new()
	client1.greeting_result = MusicApi.GREETING_UNREACHABLE
	var body_ok: PackedByteArray = "ok".to_utf8_buffer()
	client1.files = {"a.ogg": body_ok}
	client1.manifest_result = _manifest_response([_entry("a.ogg", body_ok)])
	var sync1 := MusicSync.new()
	Engine.get_main_loop().root.add_child(sync1)
	sync1.setup(store, null, {
		"cache_dir": cache_dir,
		"temp_dir": temp_dir,
		"state_path": base + "/sync1.json",
		"key_path": base + "/key1.json",
		"client": client1,
		"network_gate": func() -> bool: return true,
		"clock": clock,
		"cooldown_seconds": 300.0,
	})
	var greeting_fail_outcome: Dictionary = await sync1.trigger_now()
	t.eq(client1.greeting_calls, 1, "greeting attempted")
	t.eq(str(greeting_fail_outcome["kind"]), "success", "manifest still attempted after greeting failure")
	_remove_tree(base)

	# Checksum mismatch rolls back only the current temp file, keeps cache, records failure.
	var base2: String = "user://test_music_fail2_%d" % OS.get_process_id()
	_remove_tree(base2)
	var store2 := SaveStore.new(base2 + "/save.json")
	store2.load_save()
	store2.record_music_play("keep-me")
	var cache2: String = base2 + "/music"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache2))
	var keep_path: String = cache2.path_join("keep.ogg")
	var keep_body: PackedByteArray = "keep".to_utf8_buffer()
	var keep_f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(keep_path), FileAccess.WRITE)
	keep_f.store_buffer(keep_body)
	keep_f.close()
	var good_body: PackedByteArray = "good".to_utf8_buffer()
	var bad_entry: Dictionary = {"name": "bad.ogg", "size": 4, "sha256": "0".repeat(64)}
	client1.greeting_calls = 0
	client1.manifest_calls = 0
	client1.downloads.clear()
	client1.files = {"bad.ogg": good_body}
	client1.manifest_result = _manifest_response([bad_entry])
	var sync2 := MusicSync.new()
	Engine.get_main_loop().root.add_child(sync2)
	sync2.setup(store2, null, {
		"cache_dir": cache2,
		"temp_dir": base2 + "/tmp",
		"state_path": base2 + "/sync.json",
		"key_path": base2 + "/key.json",
		"client": client1,
		"network_gate": func() -> bool: return true,
		"clock": clock,
		"cooldown_seconds": 300.0,
	})
	clock_now[0] = 9000
	var checksum_outcome: Dictionary = await sync2.trigger_now()
	t.eq(str(checksum_outcome["kind"]), "failure", "checksum mismatch fails sync")
	t.eq(str(checksum_outcome["error_kind"]), "checksum", "checksum error kind")
	t.check(not FileAccess.file_exists(ProjectSettings.globalize_path(cache2.path_join("bad.ogg"))), "mismatched file not committed")
	t.check(FileAccess.file_exists(ProjectSettings.globalize_path(keep_path)), "existing cache untouched on failure")
	t.eq(int(store2.get_music_play_counts().get("keep-me", 0)), 1, "failed first file does not reset play counts")
	t.check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(base2 + "/tmp")), "temp wiped on failure")
	t.eq(int(sync2.state_store.last_attempt_millis()), 9000, "failure records cooldown timestamp")
	_remove_tree(base2)
	sync1.free()
	sync2.free()

	# Network gate lost before second file commit stops the attempt but keeps the first commit.
	var base3: String = "user://test_music_fail3_%d" % OS.get_process_id()
	_remove_tree(base3)
	var store3 := SaveStore.new(base3 + "/save.json")
	store3.load_save()
	store3.record_music_play("old")
	var body1: PackedByteArray = "one".to_utf8_buffer()
	var body2: PackedByteArray = "two".to_utf8_buffer()
	var client3 := FakeClient.new()
	client3.files = {"one.ogg": body1, "two.ogg": body2}
	client3.manifest_result = _manifest_response([_entry("one.ogg", body1), _entry("two.ogg", body2)])
	var audio3 := FakeAudio.new()
	audio3.save_store = store3
	var gate_calls3: Array = [0]
	var gate3 := func() -> bool:
		# trigger_now gate (1), attempt gate (2), before first download (3),
		# before first commit (4), before second download (5 -> false).
		gate_calls3[0] = int(gate_calls3[0]) + 1
		return int(gate_calls3[0]) <= 4
	var sync3 := MusicSync.new()
	Engine.get_main_loop().root.add_child(sync3)
	sync3.setup(store3, audio3, {
		"cache_dir": base3 + "/music",
		"temp_dir": base3 + "/tmp",
		"state_path": base3 + "/sync.json",
		"key_path": base3 + "/key.json",
		"client": client3,
		"network_gate": gate3,
		"clock": func() -> int: return 11000,
		"cooldown_seconds": 300.0,
	})
	var gate_lost_outcome: Dictionary = await sync3.trigger_now()
	t.eq(str(gate_lost_outcome["kind"]), "failure", "gate loss fails attempt")
	t.eq(str(gate_lost_outcome["error_kind"]), "network", "gate loss error kind")
	t.eq(client3.downloads, ["one.ogg"], "second download not started after gate loss")
	t.check(FileAccess.file_exists(ProjectSettings.globalize_path(base3 + "/music/one.ogg")), "first committed file kept after gate loss")
	t.eq(audio3.played, ["one"], "first file still started playing after commit")
	_remove_tree(base3)
	sync3.free()


static func _test_cached_audio_playback(t) -> void:
	var base: String = "user://test_music_audio_%d" % OS.get_process_id()
	_remove_tree(base)
	var cache_dir: String = base + "/music"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache_dir))
	var cached_path: String = cache_dir.path_join("remote-track.wav")
	var second_path: String = cache_dir.path_join("second-track.wav")
	var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(cached_path), FileAccess.WRITE)
	f.store_buffer(TestWav.tone_bytes(2.0, 440.0))
	f.close()
	var f2: FileAccess = FileAccess.open(ProjectSettings.globalize_path(second_path), FileAccess.WRITE)
	f2.store_buffer(TestWav.tone_bytes(2.0, 550.0))
	f2.close()
	var store := SaveStore.new(base + "/save.json")
	store.load_save()
	var audio: Node = AudioService.new()
	var root: Node = Engine.get_main_loop().root
	root.add_child(audio)
	await Engine.get_main_loop().process_frame
	audio.set_music_tracks([cached_path])
	audio.configure(100, 100, store)
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	t.eq(audio.music_track_count(), 1, "remote cache playlist installed")
	t.eq(audio.current_music_track_id(), "remote-track", "cached remote track selected on start")
	t.check(audio._music_player.stream is AudioStreamWAV, "cached runtime WAV loaded")
	t.check(audio._music_player.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "cached remote track plays one-shot")
	t.check(audio._music_player.playing, "cached remote track playing")
	audio.play_track_immediately(cached_path)
	t.eq(audio.current_music_track_id(), "remote-track", "immediate playback keeps current track id")
	t.eq(int(store.get_music_play_counts().get("remote-track", 0)), 2, "immediate playback records play count")
	# Replacing the playlist with the same track id/path preserves playback.
	audio.set_music_tracks([cached_path, second_path])
	t.eq(audio.current_music_track_id(), "remote-track", "playlist replacement keeps current track")
	t.check(audio._music_player.playing, "playlist replacement keeps playing")
	# Empty remote playlist leaves no bundled fallback tracks.
	audio.set_music_tracks([])
	t.eq(audio.music_track_count(), 0, "empty remote playlist has no bundled fallback tracks")
	audio.free()
	_remove_tree(base)
