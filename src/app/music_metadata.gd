extends RefCounted
## Lightweight soundtrack metadata helper.
## Reads Ogg Vorbis identification/tail headers directly (sample rate, channel
## count, duration from last granule) and computes an average bitrate from
## file size/duration, which is reliable for Audacity VBR exports. Falls back
## to loading the stream for non-Ogg files or malformed headers.

const OGG_CAPTURE_PATTERN: Array[int] = [0x4F, 0x67, 0x67, 0x53] # "OggS"


static func describe(path: String) -> Dictionary:
	var out: Dictionary = {
		"path": path,
		"title": path.get_file().get_basename(),
		"duration": 0.0,
		"sample_rate": 0,
		"channels": 0,
		"bitrate_kbps": 0,
	}
	if path == "":
		return out
	var file_size: int = 0
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file != null:
		file_size = int(file.get_length())
		if path.get_extension().to_lower() == "ogg":
			var head_bytes: PackedByteArray = file.get_buffer(mini(file_size, 8192))
			_parse_ogg_identification(head_bytes, out)
			var rate: int = int(out.get("sample_rate", 0))
			if rate > 0:
				out["duration"] = _parse_ogg_tail_duration(file, file_size, rate)
		file.close()
	var duration: float = float(out.get("duration", 0.0))
	var sample_rate: int = int(out.get("sample_rate", 0))
	if duration <= 0.0 or sample_rate <= 0:
		var stream: AudioStream = _load_stream(path)
		if stream != null:
			if duration <= 0.0:
				duration = stream.get_length()
				out["duration"] = duration
			if sample_rate <= 0:
				var rate_raw: Variant = stream.get("mix_rate")
				if typeof(rate_raw) == TYPE_INT or typeof(rate_raw) == TYPE_FLOAT:
					out["sample_rate"] = int(rate_raw)
			if int(out.get("channels", 0)) <= 0:
				var stereo_raw: Variant = stream.get("stereo")
				if typeof(stereo_raw) == TYPE_BOOL:
					out["channels"] = 2 if bool(stereo_raw) else 1
	if file_size > 0 and duration > 0.0:
		out["bitrate_kbps"] = int(round(float(file_size) * 8.0 / duration / 1000.0))
	return out


static func _load_stream(path: String) -> AudioStream:
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			return load(path) as AudioStream
		return null
	var abs_path: String = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return null
	match path.get_extension().to_lower():
		"ogg":
			return AudioStreamOggVorbis.load_from_file(abs_path)
		"mp3":
			return AudioStreamMP3.load_from_file(abs_path)
		"wav":
			return AudioStreamWAV.load_from_file(abs_path)
	return null


static func _parse_ogg_identification(data: PackedByteArray, out: Dictionary) -> bool:
	if data.size() < 27:
		return false
	for i in range(4):
		if data[i] != OGG_CAPTURE_PATTERN[i]:
			return false
	var page_segments: int = int(data[26])
	var payload: int = 27 + page_segments
	if data.size() < payload + 30:
		return false
	if int(data[payload]) != 1:
		return false
	if not (int(data[payload + 1]) == 0x76 and int(data[payload + 2]) == 0x6F
			and int(data[payload + 3]) == 0x72 and int(data[payload + 4]) == 0x62
			and int(data[payload + 5]) == 0x69 and int(data[payload + 6]) == 0x73):
		return false
	out["channels"] = int(data[payload + 11])
	out["sample_rate"] = _read_u32_le(data, payload + 12)
	return int(out["sample_rate"]) > 0


static func _parse_ogg_tail_duration(file: FileAccess, file_size: int, sample_rate: int) -> float:
	if file_size <= 0 or sample_rate <= 0:
		return 0.0
	var tail_len: int = mini(file_size, 131072)
	file.seek(file_size - tail_len)
	var tail: PackedByteArray = file.get_buffer(tail_len)
	var i: int = tail.size() - 14
	while i >= 0:
		if int(tail[i]) == OGG_CAPTURE_PATTERN[0] and int(tail[i + 1]) == OGG_CAPTURE_PATTERN[1] \
				and int(tail[i + 2]) == OGG_CAPTURE_PATTERN[2] and int(tail[i + 3]) == OGG_CAPTURE_PATTERN[3]:
			var granule: int = _read_u64_le(tail, i + 6)
			if granule > 0:
				return float(granule) / float(sample_rate)
		i -= 1
	return 0.0


static func _read_u32_le(data: PackedByteArray, offset: int) -> int:
	if offset < 0 or offset + 4 > data.size():
		return 0
	return int(data[offset]) | (int(data[offset + 1]) << 8) \
			| (int(data[offset + 2]) << 16) | (int(data[offset + 3]) << 24)


static func _read_u64_le(data: PackedByteArray, offset: int) -> int:
	if offset < 0 or offset + 8 > data.size():
		return 0
	var value: int = 0
	for i in range(8):
		value |= int(data[offset + i]) << (i * 8)
	return value
