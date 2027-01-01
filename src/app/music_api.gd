extends Node
## Logophilia API client for the Operator endpoints:
## GET / (greeting + key renewal), GET /operator/manifest,
## GET /operator/download, GET /operator/announcement.
## Every request carries the X-Client marker, X-Client-Version and the current
## API key. Greeting responses are always checked for "usha" and a renewed key
## is persisted immediately. Keys are never logged.

const MusicConfig = preload("res://src/app/music_config.gd")
const MusicHttpTransport = preload("res://src/app/music_http_transport.gd")

const GREETING_SUCCESS: String = "success"
const GREETING_AUTH_REJECTED: String = "auth_rejected"
const GREETING_SERVER_ERROR: String = "server_error"
const GREETING_UNREACHABLE: String = "unreachable"

const MANIFEST_PATH: String = "/operator/manifest"
const DOWNLOAD_PATH: String = "/operator/download"
const ANNOUNCEMENT_PATH: String = "/operator/announcement"

var base_url: String = MusicConfig.DEFAULT_BASE_URL
var key_store: RefCounted = null
var transport: Object = null
var current_key: String = ""


func configure(
		api_key: String,
		p_base_url: String = MusicConfig.DEFAULT_BASE_URL,
		p_key_store: RefCounted = null,
		p_transport: Object = null
	) -> void:
	base_url = p_base_url.strip_edges()
	if base_url == "":
		base_url = MusicConfig.DEFAULT_BASE_URL
	while base_url.ends_with("/"):
		base_url = base_url.substr(0, base_url.length() - 1)
	key_store = p_key_store
	current_key = api_key
	if key_store != null and key_store.has_method("load_key"):
		var stored: String = str(key_store.load_key())
		if stored.strip_edges() != "":
			current_key = stored
	if p_transport != null:
		transport = p_transport
	elif transport == null or (transport is Object and not is_instance_valid(transport)):
		var created: Node = MusicHttpTransport.new()
		add_child(created)
		transport = created


func current_api_key() -> String:
	return current_key


func _headers() -> PackedStringArray:
	return PackedStringArray([
		"X-Api-key: " + current_key,
		"X-Client: " + MusicConfig.CLIENT_MARKER,
		"X-Client-Version: " + MusicConfig.CLIENT_VERSION,
	])


func _url(path: String) -> String:
	if path.begins_with("/"):
		return base_url + path
	return base_url + "/" + path


static func _parse_json_silent(text: String) -> Variant:
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return null
	return parser.data


static func parse_greeting_body(body: String) -> Dictionary:
	var out: Dictionary = {"status": "", "renewed_key": ""}
	var parsed: Variant = _parse_json_silent(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return out
	var obj: Dictionary = parsed
	var status_v: Variant = obj.get("status", "")
	if typeof(status_v) == TYPE_STRING:
		out["status"] = str(status_v)
	var usha_v: Variant = obj.get("usha", null)
	if typeof(usha_v) == TYPE_STRING and str(usha_v).strip_edges() != "":
		out["renewed_key"] = str(usha_v)
	return out


static func is_sha256(value: String) -> bool:
	if value.length() != 64:
		return false
	for i in range(64):
		var c: String = value.substr(i, 1)
		if not ("0123456789abcdef".contains(c)):
			return false
	return true


static func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return false
		return f == floor(f)
	return false


static func parse_manifest_body(body: String) -> Dictionary:
	var parsed: Variant = _parse_json_silent(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "entries": [], "error": "Manifest body is not a valid JSON document"}
	var raw: Dictionary = parsed
	var status_v: Variant = raw.get("status", null)
	if typeof(status_v) != TYPE_STRING or str(status_v) != "success":
		var shown: String = "missing" if status_v == null else "\"%s\"" % str(status_v)
		return {
			"ok": false,
			"entries": [],
			"error": "Manifest status is %s; a manifest is valid only with \"success\"" % shown,
		}
	var list_v: Variant = raw.get("freeloot", null)
	if typeof(list_v) != TYPE_ARRAY:
		return {"ok": false, "entries": [], "error": "Manifest has no freeloot array"}
	var out: Array = []
	var index: int = 0
	for item in list_v:
		var where: String = "freeloot[%d]" % index
		if typeof(item) != TYPE_DICTIONARY:
			return {"ok": false, "entries": [], "error": "%s is not an object" % where}
		var entry: Dictionary = item
		var name_v: Variant = entry.get("name", null)
		if typeof(name_v) != TYPE_STRING:
			return {"ok": false, "entries": [], "error": "%s has an empty name" % where}
		var name: String = str(name_v)
		if name.is_empty() or name.strip_edges().is_empty():
			return {"ok": false, "entries": [], "error": "%s has an empty name" % where}
		if name.begins_with("."):
			return {"ok": false, "entries": [], "error": "%s has a dot-prefixed name: \"%s\"" % [where, name]}
		if name.contains("/") or name.contains("\\"):
			return {"ok": false, "entries": [], "error": "%s has a path separator in its name: \"%s\"" % [where, name]}
		var size_v: Variant = entry.get("size", null)
		if not _is_integral(size_v):
			return {"ok": false, "entries": [], "error": "%s has no size" % where}
		var size: int = int(size_v)
		if size < 0:
			return {"ok": false, "entries": [], "error": "%s has a negative size" % where}
		var sha_v: Variant = entry.get("sha256", null)
		if typeof(sha_v) != TYPE_STRING:
			return {"ok": false, "entries": [], "error": "%s has no sha256" % where}
		var sha: String = str(sha_v)
		if not is_sha256(sha):
			return {"ok": false, "entries": [], "error": "%s has a malformed sha256 (want 64 lowercase hex characters)" % where}
		out.append({"name": name, "size": size, "sha256": sha})
		index += 1
	return {"ok": true, "entries": out, "error": ""}


static func parse_announcement_body(body: String) -> Dictionary:
	var parsed: Variant = _parse_json_silent(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "entries": [], "error": "Announcement body is not a valid JSON document"}
	var raw: Dictionary = parsed
	var status_v: Variant = raw.get("status", null)
	if typeof(status_v) != TYPE_STRING or str(status_v) != "success":
		var shown: String = "missing" if status_v == null else "\"%s\"" % str(status_v)
		return {
			"ok": false,
			"entries": [],
			"error": "Announcement status is %s; valid only with \"success\"" % shown,
		}
	var list_v: Variant = raw.get("announcement", null)
	if typeof(list_v) != TYPE_ARRAY:
		return {"ok": false, "entries": [], "error": "Announcement has no announcement array"}
	var out: Array = []
	for item in list_v:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item
		var text_v: Variant = entry.get("text", null)
		if typeof(text_v) == TYPE_STRING:
			var text: String = str(text_v)
			if text.strip_edges() != "":
				out.append({"kind": "text", "text": text})
			continue
		var image_v: Variant = entry.get("image", null)
		if typeof(image_v) == TYPE_STRING:
			var image: String = str(image_v)
			if image.strip_edges() != "":
				out.append({"kind": "image", "image": image})
	return {"ok": true, "entries": out, "error": ""}


static func header_value(headers: PackedStringArray, name: String) -> String:
	var wanted: String = name.to_lower()
	for raw in headers:
		var colon: int = raw.find(":")
		if colon <= 0:
			continue
		if raw.substr(0, colon).strip_edges().to_lower() == wanted:
			return raw.substr(colon + 1).strip_edges()
	return ""


static func is_octet_stream(headers: PackedStringArray) -> bool:
	var content_type: String = header_value(headers, "Content-Type").to_lower()
	var semi: int = content_type.find(";")
	if semi >= 0:
		content_type = content_type.substr(0, semi).strip_edges()
	return content_type == "application/octet-stream"


static func server_detail(body: String) -> String:
	var parsed: Variant = _parse_json_silent(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return ""
	var value: Variant = (parsed as Dictionary).get("message", "")
	if typeof(value) == TYPE_STRING:
		return str(value)
	return ""


func _adopt_renewed_key(key: String) -> void:
	if key.strip_edges() == "":
		return
	current_key = key
	if key_store != null and key_store.has_method("store_key"):
		key_store.store_key(key)


func probe_greeting() -> String:
	if transport == null:
		return GREETING_UNREACHABLE
	var response: Dictionary = await transport.get_json(_url("/"), _headers())
	if not bool(response.get("transport_ok", false)):
		return GREETING_UNREACHABLE
	var greeting: Dictionary = parse_greeting_body(str(response.get("body", "")))
	var renewed: String = str(greeting.get("renewed_key", ""))
	if renewed != "":
		_adopt_renewed_key(renewed)
	var status: int = int(response.get("status", 0))
	if status == 401 or status == 403:
		return GREETING_AUTH_REJECTED
	if status < 200 or status >= 300:
		return GREETING_SERVER_ERROR
	if str(greeting.get("status", "")) == "success":
		return GREETING_SUCCESS
	return GREETING_SERVER_ERROR


func _error_result(kind: String, http_code: int, message: String) -> Dictionary:
	return {
		"ok": false,
		"entries": [],
		"error_kind": kind,
		"message": message,
		"http_code": http_code,
	}


func fetch_manifest() -> Dictionary:
	if transport == null:
		return _error_result("transport", 0, "Network request failed (no transport)")
	var response: Dictionary = await transport.get_json(_url(MANIFEST_PATH), _headers())
	if not bool(response.get("transport_ok", false)):
		var err_detail: String = str(response.get("error", ""))
		var msg: String = "Network request failed" if err_detail == "" else "Network request failed (%s)" % err_detail
		return _error_result("transport", 0, msg)
	var status: int = int(response.get("status", 0))
	if status < 200 or status >= 300:
		var detail: String = server_detail(str(response.get("body", "")))
		var message: String = "HTTP %d" % status
		if detail != "":
			message += ": " + detail
		if status == 401 or status == 403:
			return _error_result("auth", status, message)
		return _error_result("server", status, message)
	var parsed: Dictionary = parse_manifest_body(str(response.get("body", "")))
	if not bool(parsed.get("ok", false)):
		return _error_result("manifest", status, str(parsed.get("error", "Manifest invalid")))
	return {
		"ok": true,
		"entries": parsed.get("entries", []),
		"error_kind": "",
		"message": "",
		"http_code": status,
	}


func fetch_announcement() -> Dictionary:
	if transport == null:
		return _error_result("transport", 0, "Network request failed (no transport)")
	var response: Dictionary = await transport.get_json(_url(ANNOUNCEMENT_PATH), _headers())
	if not bool(response.get("transport_ok", false)):
		var err_detail: String = str(response.get("error", ""))
		var msg: String = "Network request failed" if err_detail == "" else "Network request failed (%s)" % err_detail
		return _error_result("transport", 0, msg)
	var status: int = int(response.get("status", 0))
	if status < 200 or status >= 300:
		var detail: String = server_detail(str(response.get("body", "")))
		var message: String = "HTTP %d" % status
		if detail != "":
			message += ": " + detail
		if status == 401 or status == 403:
			return _error_result("auth", status, message)
		return _error_result("server", status, message)
	var parsed: Dictionary = parse_announcement_body(str(response.get("body", "")))
	if not bool(parsed.get("ok", false)):
		return _error_result("announcement", status, str(parsed.get("error", "Announcement invalid")))
	return {
		"ok": true,
		"entries": parsed.get("entries", []),
		"error_kind": "",
		"message": "",
		"http_code": status,
	}


func download(file_name: String, destination: String) -> Dictionary:
	if transport == null:
		return {"ok": false, "sha256": "", "size": 0, "error_kind": "transport", "message": "Network request failed (no transport)", "http_code": 0}
	var encoded_name: String = str(file_name).uri_encode()
	var response: Dictionary = await transport.download(_url(DOWNLOAD_PATH + "?fileName=" + encoded_name), _headers(), destination)
	if not bool(response.get("transport_ok", false)):
		_delete_file(destination)
		var err_detail: String = str(response.get("error", ""))
		var msg: String = "Network request failed" if err_detail == "" else "Network request failed (%s)" % err_detail
		return {"ok": false, "sha256": "", "size": 0, "error_kind": "transport", "message": msg, "http_code": 0}
	var status: int = int(response.get("status", 0))
	if status < 200 or status >= 300:
		_delete_file(destination)
		var detail: String = server_detail(str(response.get("body", "")))
		var message: String = "HTTP %d" % status
		if detail != "":
			message += ": " + detail
		var kind: String = "auth" if (status == 401 or status == 403) else "server"
		return {"ok": false, "sha256": "", "size": 0, "error_kind": kind, "message": message, "http_code": status}
	var response_headers: PackedStringArray = response.get("headers", PackedStringArray())
	if not is_octet_stream(response_headers):
		_delete_file(destination)
		return {
			"ok": false,
			"sha256": "",
			"size": 0,
			"error_kind": "download",
			"message": "Download of \"%s\" did not answer application/octet-stream" % file_name,
			"http_code": status,
		}
	var abs_dest: String = ProjectSettings.globalize_path(destination)
	if not FileAccess.file_exists(abs_dest):
		return {"ok": false, "sha256": "", "size": 0, "error_kind": "download", "message": "Downloaded file is missing", "http_code": status}
	var checksum: Dictionary = await _checksum_file_async(abs_dest)
	var size: int = int(checksum.get("size", -1))
	if size < 0:
		_delete_file(destination)
		return {"ok": false, "sha256": "", "size": 0, "error_kind": "download", "message": "Downloaded file is unreadable", "http_code": status}
	var sha: String = str(checksum.get("sha256", ""))
	if sha == "":
		_delete_file(destination)
		return {"ok": false, "sha256": "", "size": 0, "error_kind": "download", "message": "Could not checksum downloaded file", "http_code": status}
	return {
		"ok": true,
		"sha256": sha,
		"size": size,
		"error_kind": "",
		"message": "",
		"http_code": status,
	}


func _checksum_file_async(abs_path: String) -> Dictionary:
	## Hash and size check on WorkerThreadPool so large tracks never hitch the
	## main thread; awaits frames when in the scene tree. Detached test clients
	## (not in a tree) use the synchronous fallback.
	if not is_inside_tree():
		var f0: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
		if f0 == null:
			return {"size": -1, "sha256": ""}
		var sync_size: int = f0.get_length()
		f0.close()
		return {"size": sync_size, "sha256": FileAccess.get_sha256(abs_path).to_lower()}
	var result: Dictionary = {"size": -1, "sha256": ""}
	var task_id: int = WorkerThreadPool.add_task(func() -> void:
		var f: FileAccess = FileAccess.open(abs_path, FileAccess.READ)
		if f == null:
			return
		result["size"] = f.get_length()
		f.close()
		result["sha256"] = FileAccess.get_sha256(abs_path).to_lower()
	, false, "operator_music_checksum")
	while not WorkerThreadPool.is_task_completed(task_id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task_id)
	return result


func _delete_file(destination: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(destination)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
