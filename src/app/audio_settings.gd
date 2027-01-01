extends RefCounted
## Discrete audio volume settings shared by SaveStore, AudioService and the
## settings UI. Values are integer percentages at 10% steps.

const VOLUME_LEVELS: Array[int] = [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
const DEFAULT_SOUND_VOLUME: int = 10
const DEFAULT_MUSIC_VOLUME: int = 30


static func default_volume_for_key(key: String) -> int:
	if key == "musicVolume":
		return DEFAULT_MUSIC_VOLUME
	return DEFAULT_SOUND_VOLUME


static func is_valid_volume(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return VOLUME_LEVELS.has(int(value))
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f) or f != floor(f):
			return false
		return VOLUME_LEVELS.has(int(f))
	return false


static func nearest_level(percent: float) -> int:
	var clamped: float = clampf(percent, 0.0, 100.0)
	var best: int = VOLUME_LEVELS[0]
	var best_dist: float = absf(float(best) - clamped)
	for level in VOLUME_LEVELS:
		var dist: float = absf(float(level) - clamped)
		if dist < best_dist:
			best_dist = dist
			best = level
	return best


static func normalize_volume(value: Variant, fallback: int = DEFAULT_SOUND_VOLUME) -> int:
	if is_valid_volume(value):
		return int(value)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if not is_nan(f) and not is_inf(f):
			return nearest_level(f)
	return fallback


static func level_from_ratio(ratio: float) -> int:
	var last: int = VOLUME_LEVELS.size() - 1
	var idx: int = clampi(int(round(clampf(ratio, 0.0, 1.0) * float(last))), 0, last)
	return VOLUME_LEVELS[idx]


static func percent_to_db(percent: int) -> float:
	if percent <= 0:
		return -80.0
	return linear_to_db(clampf(float(percent) / 100.0, 0.001, 1.0))
