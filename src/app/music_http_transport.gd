extends Node
## Small HTTPRequest wrapper used by MusicApi. JSON gets are capped; file
## downloads stream through HTTPRequest.download_file into a caller-supplied
## temporary path. HTTPRequest runs on Godot's worker thread
## (use_threads=true), so network I/O and file streaming never block the main
## thread; methods stay async and return plain result dictionaries.

const MAX_JSON_BYTES: int = 4 * 1024 * 1024

var timeout_seconds: float = 30.0
var _http: HTTPRequest = null


func _ensure_http() -> HTTPRequest:
	if _http != null and is_instance_valid(_http):
		return _http
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.timeout = timeout_seconds
	add_child(_http)
	return _http


func get_json(url: String, headers: PackedStringArray) -> Dictionary:
	var http: HTTPRequest = _ensure_http()
	http.download_file = ""
	http.body_size_limit = MAX_JSON_BYTES
	http.timeout = timeout_seconds
	http.use_threads = true
	var err: int = http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		return {
			"transport_ok": false,
			"status": 0,
			"headers": PackedStringArray(),
			"body": "",
			"error": "request_error_%d" % err,
		}
	var completed: Array = await http.request_completed
	var result: int = int(completed[0])
	if result != HTTPRequest.RESULT_SUCCESS:
		return {
			"transport_ok": false,
			"status": 0,
			"headers": PackedStringArray(),
			"body": "",
			"error": "http_result_%d" % result,
		}
	var response_headers: PackedStringArray = completed[2]
	var body_bytes: PackedByteArray = completed[3]
	return {
		"transport_ok": true,
		"status": int(completed[1]),
		"headers": response_headers,
		"body": body_bytes.get_string_from_utf8(),
		"error": "",
	}


func download(url: String, headers: PackedStringArray, destination: String) -> Dictionary:
	var http: HTTPRequest = _ensure_http()
	var abs_dest: String = ProjectSettings.globalize_path(destination)
	var abs_dir: String = abs_dest.get_base_dir()
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	if FileAccess.file_exists(abs_dest):
		DirAccess.remove_absolute(abs_dest)
	http.download_file = abs_dest
	http.body_size_limit = -1
	http.timeout = timeout_seconds
	http.use_threads = true
	var err: int = http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_delete_file(abs_dest)
		return {
			"transport_ok": false,
			"status": 0,
			"headers": PackedStringArray(),
			"error": "request_error_%d" % err,
		}
	var completed: Array = await http.request_completed
	var result: int = int(completed[0])
	if result != HTTPRequest.RESULT_SUCCESS:
		_delete_file(abs_dest)
		return {
			"transport_ok": false,
			"status": 0,
			"headers": PackedStringArray(),
			"error": "http_result_%d" % result,
		}
	var response_headers: PackedStringArray = completed[2]
	return {
		"transport_ok": true,
		"status": int(completed[1]),
		"headers": response_headers,
		"error": "",
	}


func _delete_file(abs_path: String) -> void:
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
