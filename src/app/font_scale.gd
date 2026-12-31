extends RefCounted
## Accessibility font-size scale levels (TeX-like 20% steps around 1.0).
## Shared by Fonts, SaveStore and the Settings font-size slider.

const I18n = preload("res://src/app/i18n.gd")
const UiText = preload("res://src/app/ui_text.gd")

const VALUES: Array[float] = [0.694, 0.83, 1.0, 1.2, 1.44]
const LABELS: Array[String] = [
	UiText.FONT_TINY,
	UiText.FONT_SMALL,
	UiText.FONT_NORMAL,
	UiText.FONT_LARGE,
	UiText.FONT_HUGE,
]
const DEFAULT_INDEX: int = 2
const DEFAULT_VALUE: float = 1.0
const EPSILON: float = 0.0005


static func value_for_index(index: int) -> float:
	var safe_index: int = clampi(index, 0, VALUES.size() - 1)
	return VALUES[safe_index]


static func index_for_value(value: Variant) -> int:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return -1
	var numeric: float = float(value)
	if is_nan(numeric) or is_inf(numeric):
		return -1
	for i in range(VALUES.size()):
		if absf(numeric - VALUES[i]) <= EPSILON:
			return i
	return -1


static func is_valid_value(value: Variant) -> bool:
	return index_for_value(value) >= 0


static func nearest_value(value: Variant, fallback: float = DEFAULT_VALUE) -> float:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return fallback
	var numeric: float = float(value)
	if is_nan(numeric) or is_inf(numeric):
		return fallback
	var best: float = VALUES[0]
	var best_dist: float = absf(numeric - best)
	for i in range(1, VALUES.size()):
		var dist: float = absf(numeric - VALUES[i])
		if dist < best_dist:
			best_dist = dist
			best = VALUES[i]
	return best


static func index_from_ratio(ratio: float) -> int:
	var last: int = VALUES.size() - 1
	return clampi(int(round(clampf(ratio, 0.0, 1.0) * float(last))), 0, last)


static func ratio_for_index(index: int) -> float:
	var last: int = VALUES.size() - 1
	if last <= 0:
		return 0.0
	return float(clampi(index, 0, last)) / float(last)


static func label_for_index(index: int) -> String:
	return I18n.t(LABELS[clampi(index, 0, LABELS.size() - 1)])
