extends RefCounted
## Winamp-inspired equalizer presets for the Soundtracker page.
## Curves are mapped to Godot's AudioEffectEQ10 bands (31 Hz .. 16 kHz).
## Preset labels reference UiText keys in data/i18n/ui_strings.json.

const PRESET_ORDER: Array[String] = ["rock", "pop", "jazz", "techno"]
const DEFAULT_PRESET: String = "rock"
const BANDS_HZ: Array[float] = [31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0]

const LABEL_KEYS: Dictionary = {
	"rock": "soundtrack.preset.rock",
	"pop": "soundtrack.preset.pop",
	"jazz": "soundtrack.preset.jazz",
	"techno": "soundtrack.preset.techno",
}

## Cut-only curves: each preset is shifted down in dB by its original maximum
## boost so no band ever applies positive gain (prevents clipping/distortion on
## already post-processed, near-full-scale tracks). Relative band differences
## are preserved exactly from the original Winamp-style curves.
const GAINS_DB: Dictionary = {
	"rock": [-2.0, -4.0, -10.4, -11.9, -9.3, -4.4, -1.2, 0.0, 0.0, 0.0],
	"pop": [-6.3, -2.0, -0.4, 0.0, -1.6, -5.9, -6.6, -6.6, -6.3, -6.3],
	# Custom Winamp-style Jazz curve based on the original Winamp "Live" curve:
	# gentle sub-bass roll-off with warm mids and restrained highs (suited to
	# post-processed tracks that already carry extra bass/treble).
	"jazz": [-6.9, -3.6, -1.2, -0.4, 0.0, 0.0, -1.2, -2.0, -2.0, -2.4],
	"techno": [-1.2, -2.4, -6.0, -9.6, -9.3, -6.0, -1.2, 0.0, 0.0, -0.4],
}


static func has_preset(preset_key: String) -> bool:
	return PRESET_ORDER.has(preset_key)


static func normalize_preset(preset_key: String, fallback: String = DEFAULT_PRESET) -> String:
	return preset_key if has_preset(preset_key) else fallback


static func label_key(preset_key: String) -> String:
	return str(LABEL_KEYS.get(preset_key, LABEL_KEYS[DEFAULT_PRESET]))


static func gains_for_preset(preset_key: String) -> Array[float]:
	var key: String = normalize_preset(preset_key)
	var raw: Array = GAINS_DB.get(key, GAINS_DB[DEFAULT_PRESET])
	var out: Array[float] = []
	for i in range(BANDS_HZ.size()):
		var value: float = float(raw[i]) if i < raw.size() else 0.0
		out.append(value)
	return out


static func flat_gains() -> Array[float]:
	var out: Array[float] = []
	for _band in BANDS_HZ:
		out.append(0.0)
	return out
