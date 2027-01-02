extends Node
## Presentation audio: synthesized SFX cues + playlist of music tracks.
## All SFX are generated at full scale in memory as AudioStreamWAV. Music comes
## exclusively from the remote OST cache (user://music, downloaded by
## MusicSync); no music files are bundled with the game. Picks randomly among
## the least-played tracks (counts persisted in SaveStore), and pauses briefly
## between tracks. Audio never gates gameplay or input.

const AudioSettings = preload("res://src/app/audio_settings.gd")
const MusicEqPresets = preload("res://src/app/music_eq_presets.gd")
const MusicMetadata = preload("res://src/app/music_metadata.gd")

signal music_started(track_title: String)
signal music_tracks_changed
signal music_playback_changed

const SAMPLE_RATE: int = 22050
const SFX_PLAYERS: int = 3
const MUSIC_GAP_SECONDS: float = 3.0
const MUSIC_BUS_NAME: String = "Music"
const EQUALIZER_EFFECT_NAME: String = "SoundtrackerEQ10"
const SPECTRUM_EFFECT_NAME: String = "SoundtrackerSpectrum"
const SPECTRUM_FFT_SIZE: int = 2 # FftSize enum index: 256, 512, 1024, 2048, 4096
const SPECTRUM_BUFFER_LENGTH: float = 0.2
const EQ_ENABLED_SETTING_KEY: String = "musicEqEnabled"
const EQ_PRESET_SETTING_KEY: String = "musicEqPreset"

var sound_volume: int = AudioSettings.DEFAULT_SOUND_VOLUME
var music_volume: int = AudioSettings.DEFAULT_MUSIC_VOLUME
var music_gap_seconds: float = MUSIC_GAP_SECONDS
var last_cue: String = ""
var cues_played: int = 0
var _sfx_streams: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _music_player: AudioStreamPlayer = null
var _music_track_index: int = -1
var _music_between_tracks: bool = false
var _music_gap_remaining: float = 0.0
var _music_zero_stopped: bool = false
var _music_configured: bool = false
var _music_start_grace: float = 0.0
var _music_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _save_store: RefCounted = null
var _local_music_counts: Dictionary = {}
var _music_tracks: Array[String] = []
var _music_bus_index: int = -1
var _music_eq_effect_index: int = -1
var _music_spectrum_effect_index: int = -1
var _music_eq: AudioEffectEQ10 = null
var _music_spectrum: AudioEffectSpectrumAnalyzer = null
var _music_paused: bool = false
var _music_pause_position: float = 0.0
var _eq_enabled: bool = false
var _eq_preset: String = MusicEqPresets.DEFAULT_PRESET
var _metadata_cache: Dictionary = {}


func _ready() -> void:
	for i in range(SFX_PLAYERS):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_players.append(p)
	_setup_music_bus()
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = MUSIC_BUS_NAME
	_music_player.volume_db = 0.0
	_music_player.finished.connect(_on_music_finished)
	add_child(_music_player)
	_music_rng.randomize()
	set_process(true)
	_apply_sfx_volume()
	_apply_eq_state()


func _setup_music_bus() -> void:
	_music_bus_index = AudioServer.get_bus_index(MUSIC_BUS_NAME)
	if _music_bus_index < 0:
		AudioServer.add_bus()
		_music_bus_index = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(_music_bus_index, MUSIC_BUS_NAME)
		AudioServer.set_bus_send(_music_bus_index, "Master")
	for i in range(AudioServer.get_bus_effect_count(_music_bus_index)):
		var effect: AudioEffect = AudioServer.get_bus_effect(_music_bus_index, i)
		if effect is AudioEffectEQ10:
			_music_eq = effect as AudioEffectEQ10
			_music_eq_effect_index = i
		elif effect is AudioEffectSpectrumAnalyzer:
			_music_spectrum = effect as AudioEffectSpectrumAnalyzer
			_music_spectrum_effect_index = i
	if _music_eq == null:
		var eq := AudioEffectEQ10.new()
		eq.resource_name = EQUALIZER_EFFECT_NAME
		AudioServer.add_bus_effect(_music_bus_index, eq)
		_music_eq_effect_index = AudioServer.get_bus_effect_count(_music_bus_index) - 1
		_music_eq = eq
	if _music_spectrum == null:
		var analyzer := AudioEffectSpectrumAnalyzer.new()
		analyzer.resource_name = SPECTRUM_EFFECT_NAME
		analyzer.fft_size = SPECTRUM_FFT_SIZE
		analyzer.buffer_length = SPECTRUM_BUFFER_LENGTH
		AudioServer.add_bus_effect(_music_bus_index, analyzer)
		_music_spectrum_effect_index = AudioServer.get_bus_effect_count(_music_bus_index) - 1
		_music_spectrum = analyzer
	else:
		_music_spectrum.fft_size = SPECTRUM_FFT_SIZE
		_music_spectrum.buffer_length = SPECTRUM_BUFFER_LENGTH


func _process(delta: float) -> void:
	if not _music_configured or _music_player == null or music_volume <= 0:
		return
	if _music_paused:
		return
	if _music_between_tracks:
		_music_gap_remaining = maxf(0.0, _music_gap_remaining - delta)
		if _music_gap_remaining <= 0.0:
			_start_next_music_track()
		return
	if _music_track_index < 0:
		if not _music_tracks.is_empty():
			_start_next_music_track()
		return
	if _music_zero_stopped:
		return
	if _music_player.playing:
		_music_start_grace = 0.0
		return
	if _music_start_grace > 0.0:
		_music_start_grace = maxf(0.0, _music_start_grace - delta)
		if _music_start_grace > 0.0 or _music_player.playing:
			return
	# Defensive: stream ended without a finished signal.
	_begin_music_gap()


func _on_music_finished() -> void:
	if music_volume <= 0 or _music_paused:
		return
	_begin_music_gap()


func _begin_music_gap() -> void:
	if _music_between_tracks:
		return
	_music_between_tracks = true
	_music_gap_remaining = maxf(0.0, music_gap_seconds)


func configure(sound_percent: int, music_percent: int, p_save_store: RefCounted = null) -> void:
	sound_volume = AudioSettings.normalize_volume(sound_percent, AudioSettings.DEFAULT_SOUND_VOLUME)
	music_volume = AudioSettings.normalize_volume(music_percent, AudioSettings.DEFAULT_MUSIC_VOLUME)
	if p_save_store != null:
		_save_store = p_save_store
		var settings: Dictionary = p_save_store.get_settings() if p_save_store.has_method("get_settings") else {}
		_eq_enabled = bool(settings.get(EQ_ENABLED_SETTING_KEY, false))
		_eq_preset = MusicEqPresets.normalize_preset(str(settings.get(EQ_PRESET_SETTING_KEY, MusicEqPresets.DEFAULT_PRESET)))
	_music_configured = true
	_apply_sfx_volume()
	_apply_eq_state()
	_apply_music_state()


func set_sound_volume(percent: int) -> void:
	sound_volume = AudioSettings.normalize_volume(percent, AudioSettings.DEFAULT_SOUND_VOLUME)
	_apply_sfx_volume()


func set_music_volume(percent: int) -> void:
	music_volume = AudioSettings.normalize_volume(percent, AudioSettings.DEFAULT_MUSIC_VOLUME)
	_apply_music_state()


func _apply_sfx_volume() -> void:
	var db: float = AudioSettings.percent_to_db(sound_volume)
	for player in _sfx_players:
		player.volume_db = db


func _apply_music_state() -> void:
	if _music_player == null:
		return
	if music_volume <= 0:
		_music_paused = false
		_music_player.stream_paused = false
		if _music_player.playing:
			_music_player.stop()
		if _music_track_index >= 0 and not _music_between_tracks and _music_player.stream != null:
			_music_zero_stopped = true
		return
	_music_player.volume_db = AudioSettings.percent_to_db(music_volume)
	if not _music_configured:
		return
	if _music_paused:
		_music_player.stream_paused = true
		return
	if _music_between_tracks:
		return
	if _music_zero_stopped and _music_player.stream != null:
		_music_zero_stopped = false
		_music_player.play()
		_music_start_grace = 0.5
		music_started.emit(current_music_track_title())
		return
	if _music_track_index < 0:
		_start_next_music_track()
	elif _music_player.stream != null and not _music_player.playing and _music_start_grace <= 0.0:
		_music_player.play()
		_music_start_grace = 0.5
		music_started.emit(current_music_track_title())


func music_track_count() -> int:
	return _music_tracks.size()


func music_track_id_at(index: int) -> String:
	if index < 0 or index >= _music_tracks.size():
		return ""
	return _music_tracks[index].get_file().get_basename()


func music_track_path_at(index: int) -> String:
	if index < 0 or index >= _music_tracks.size():
		return ""
	return _music_tracks[index]


func music_track_title_at(index: int) -> String:
	return music_track_path_at(index).get_file().get_basename()


func current_music_track_title() -> String:
	return music_track_title_at(_music_track_index)


func current_playing_music_title() -> String:
	## Title of the actively playing track, or "" while muted/in a gap/stopped.
	if _music_player == null or not _music_player.playing:
		return ""
	if _music_between_tracks or music_volume <= 0 or _music_zero_stopped:
		return ""
	if _music_paused or _music_player.stream_paused:
		return ""
	return current_music_track_title()


func is_music_paused() -> bool:
	return _music_paused


func is_music_playing() -> bool:
	if _music_player == null or not _music_player.playing:
		return false
	if _music_paused or _music_player.stream_paused:
		return false
	if _music_between_tracks or _music_zero_stopped or music_volume <= 0:
		return false
	return true


func music_playback_position() -> float:
	if _music_player == null or _music_player.stream == null:
		return 0.0
	if _music_paused:
		return maxf(0.0, _music_pause_position)
	return maxf(0.0, _music_player.get_playback_position())


func music_stream_length() -> float:
	if _music_player != null and _music_player.stream != null:
		return maxf(0.0, _music_player.stream.get_length())
	var meta: Dictionary = music_track_metadata(_music_track_index)
	return float(meta.get("duration", 0.0))


func music_track_metadata(index: int) -> Dictionary:
	var path: String = music_track_path_at(index)
	if path == "":
		return {}
	if not _metadata_cache.has(path):
		_metadata_cache[path] = MusicMetadata.describe(path)
	var info: Dictionary = (_metadata_cache[path] as Dictionary).duplicate(true)
	info["title"] = music_track_title_at(index)
	if index == _music_track_index and _music_player != null and _music_player.stream != null:
		var live_length: float = _music_player.stream.get_length()
		if live_length > 0.0:
			info["duration"] = live_length
	return info


func invalidate_music_metadata(path: String = "") -> void:
	if path == "":
		_metadata_cache.clear()
	else:
		_metadata_cache.erase(path)


func eq_presets() -> Array[String]:
	return MusicEqPresets.PRESET_ORDER.duplicate()


func eq_bands_hz() -> Array[float]:
	return MusicEqPresets.BANDS_HZ.duplicate()


func eq_enabled() -> bool:
	return _eq_enabled


func eq_preset() -> String:
	return _eq_preset


func eq_display_gains_db() -> Array[float]:
	return MusicEqPresets.gains_for_preset(_eq_preset)


func eq_applied_gains_db() -> Array[float]:
	if not _eq_enabled:
		return MusicEqPresets.flat_gains()
	return MusicEqPresets.gains_for_preset(_eq_preset)


func set_eq_enabled(enabled: bool) -> bool:
	if _eq_enabled == enabled:
		return true
	_eq_enabled = enabled
	_apply_eq_state()
	_persist_eq_setting(EQ_ENABLED_SETTING_KEY, enabled)
	music_playback_changed.emit()
	return true


func toggle_eq_enabled() -> bool:
	return set_eq_enabled(not _eq_enabled)


func select_eq_preset(preset_key: String) -> bool:
	if not MusicEqPresets.has_preset(preset_key):
		return false
	_eq_preset = preset_key
	_eq_enabled = true
	_apply_eq_state()
	_persist_eq_setting(EQ_PRESET_SETTING_KEY, preset_key)
	_persist_eq_setting(EQ_ENABLED_SETTING_KEY, true)
	music_playback_changed.emit()
	return true


func _persist_eq_setting(key: String, value: Variant) -> void:
	if _save_store != null and _save_store.has_method("set_setting"):
		_save_store.set_setting(key, value)


func _apply_eq_state() -> void:
	if _music_eq == null:
		return
	var gains: Array[float] = eq_applied_gains_db()
	var band_count: int = _music_eq.get_band_count()
	for i in range(band_count):
		var value: float = gains[i] if i < gains.size() else 0.0
		_music_eq.set_band_gain_db(i, value)
	if _music_bus_index >= 0 and _music_eq_effect_index >= 0:
		AudioServer.set_bus_effect_enabled(_music_bus_index, _music_eq_effect_index, _eq_enabled)


func spectrum_band_magnitudes(count: int = 18, min_hz: float = 40.0, max_hz: float = 16000.0) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var bands: int = maxi(1, count)
	out.resize(bands)
	out.fill(0.0)
	if _music_bus_index < 0 or _music_spectrum_effect_index < 0 or _music_player == null:
		return out
	if not _music_player.playing or _music_paused or _music_player.stream_paused:
		return out
	if _music_between_tracks or _music_zero_stopped or music_volume <= 0:
		return out
	var raw_instance: Variant = AudioServer.get_bus_effect_instance(_music_bus_index, _music_spectrum_effect_index)
	if not (raw_instance is AudioEffectSpectrumAnalyzerInstance):
		return out
	var analyzer: AudioEffectSpectrumAnalyzerInstance = raw_instance as AudioEffectSpectrumAnalyzerInstance
	var lo_hz: float = maxf(1.0, min_hz)
	var hi_hz: float = maxf(lo_hz + 1.0, max_hz)
	var ratio: float = hi_hz / lo_hz
	for i in range(bands):
		var f0: float = lo_hz * pow(ratio, float(i) / float(bands))
		var f1: float = lo_hz * pow(ratio, float(i + 1) / float(bands))
		var mag: Vector2 = analyzer.get_magnitude_for_frequency_range(
			f0, f1, AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_AVERAGE
		)
		var raw: float = (mag.x + mag.y) * 0.5
		out[i] = clampf(pow(maxf(raw, 0.0), 0.28) * 1.15, 0.0, 1.0)
	return out


func play_music_track_index(index: int, record_play: bool = false) -> bool:
	if _music_player == null or index < 0 or index >= _music_tracks.size():
		return false
	var stream: AudioStream = _load_music_stream(music_track_path_at(index))
	if stream == null:
		return false
	_make_non_looping(stream)
	_music_track_index = index
	_music_between_tracks = false
	_music_gap_remaining = 0.0
	_music_zero_stopped = false
	_music_paused = false
	_music_pause_position = 0.0
	_music_player.stream_paused = false
	if _music_player.playing:
		_music_player.stop()
	_music_player.stream = stream
	_music_player.volume_db = AudioSettings.percent_to_db(music_volume)
	if music_volume > 0:
		_music_player.play()
		_music_start_grace = 0.5
		if record_play:
			_record_music_play(music_track_id_at(index))
		music_started.emit(music_track_title_at(index))
	music_playback_changed.emit()
	return true


func toggle_music_pause() -> bool:
	if _music_player == null or _music_player.stream == null:
		return false
	if _music_paused:
		_music_paused = false
		_music_player.stream_paused = false
		if not _music_player.playing and music_volume > 0:
			_music_player.play()
			_music_player.seek(_music_pause_position)
			_music_start_grace = 0.5
		music_playback_changed.emit()
		return true
	if not _music_player.playing or _music_between_tracks:
		return false
	_music_pause_position = _music_player.get_playback_position()
	_music_paused = true
	_music_player.stream_paused = true
	music_playback_changed.emit()
	return true


func restart_current_music_track() -> bool:
	if _music_player == null or _music_tracks.is_empty():
		return false
	if _music_track_index < 0:
		return play_music_track_index(0, false)
	if _music_player.stream == null:
		return play_music_track_index(_music_track_index, false)
	_music_paused = false
	_music_pause_position = 0.0
	_music_between_tracks = false
	_music_gap_remaining = 0.0
	_music_zero_stopped = false
	_music_player.stream_paused = false
	_music_player.stop()
	_music_player.volume_db = AudioSettings.percent_to_db(music_volume)
	if music_volume > 0:
		_music_player.play()
		_music_start_grace = 0.5
		music_started.emit(current_music_track_title())
	music_playback_changed.emit()
	return true


func previous_music_track() -> bool:
	if _music_player == null or _music_tracks.is_empty():
		return false
	var index: int = 0
	if _music_track_index > 0:
		index = _music_track_index - 1
	elif _music_track_index == 0:
		index = _music_tracks.size() - 1
	return play_music_track_index(index, false)


func next_playlist_music_track() -> bool:
	if _music_player == null or _music_tracks.is_empty():
		return false
	var index: int = 0
	if _music_track_index >= 0:
		index = (_music_track_index + 1) % _music_tracks.size()
	return play_music_track_index(index, false)


func next_music_track() -> bool:
	## Immediately start the next playlist track, skipping any inter-track gap.
	if _music_player == null or music_volume <= 0 or _music_tracks.is_empty():
		return false
	_start_next_music_track()
	return _music_player.playing


func set_music_tracks(paths: Array) -> void:
	var normalized: Array[String] = []
	for raw in paths:
		var p: String = str(raw)
		if p != "" and not normalized.has(p):
			normalized.append(p)
	var playing_id: String = current_music_track_id()
	var changed: bool = normalized != _music_tracks
	_music_tracks = normalized
	if changed:
		_metadata_cache.clear()
	if _music_tracks.is_empty():
		if _music_player != null and _music_player.playing:
			_music_player.stop()
		_music_track_index = -1
		_music_between_tracks = false
		_music_zero_stopped = false
		_music_paused = false
		if _music_player != null:
			_music_player.stream_paused = false
		if changed:
			music_tracks_changed.emit()
		return
	if playing_id != "":
		for i in range(_music_tracks.size()):
			if music_track_id_at(i) == playing_id:
				_music_track_index = i
				if changed:
					music_tracks_changed.emit()
				return
	_music_track_index = -1
	_music_between_tracks = false
	_music_gap_remaining = 0.0
	_music_zero_stopped = false
	_music_paused = false
	if _music_player != null:
		_music_player.stream_paused = false
		if _music_player.playing:
			_music_player.stop()
	if changed:
		music_tracks_changed.emit()
	if _music_configured and music_volume > 0:
		_start_next_music_track()


func add_music_track(path: String) -> int:
	if path == "":
		return -1
	_metadata_cache.erase(path)
	for i in range(_music_tracks.size()):
		if _music_tracks[i] == path:
			music_tracks_changed.emit()
			return i
	_music_tracks.append(path)
	music_tracks_changed.emit()
	return _music_tracks.size() - 1


func play_track_immediately(path: String, track_id: String = "") -> bool:
	if _music_player == null:
		return false
	var stream: AudioStream = _load_music_stream(path)
	if stream == null:
		return false
	_make_non_looping(stream)
	var index: int = add_music_track(path)
	if index < 0:
		return false
	_music_track_index = index
	_music_between_tracks = false
	_music_gap_remaining = 0.0
	_music_zero_stopped = false
	_music_paused = false
	_music_pause_position = 0.0
	_music_player.stream_paused = false
	if _music_player.playing:
		_music_player.stop()
	_music_player.stream = stream
	_music_player.volume_db = AudioSettings.percent_to_db(music_volume)
	if music_volume > 0:
		_music_player.play()
		_music_start_grace = 0.5
		var play_id: String = track_id if track_id != "" else music_track_id_at(index)
		_record_music_play(play_id)
		music_started.emit(music_track_title_at(index))
	music_playback_changed.emit()
	return true


func current_music_track_index() -> int:
	return _music_track_index


func current_music_track_id() -> String:
	return music_track_id_at(_music_track_index)


func is_between_music_tracks() -> bool:
	return _music_between_tracks


func _choose_music_track_index() -> int:
	var total: int = _music_tracks.size()
	if total <= 0:
		return -1
	var counts: Dictionary = _get_music_play_counts()
	var min_count: int = 2147483647
	var candidates: Array[int] = []
	for i in range(total):
		var count: int = int(counts.get(music_track_id_at(i), 0))
		if count < min_count:
			min_count = count
			candidates.clear()
			candidates.append(i)
		elif count == min_count:
			candidates.append(i)
	if candidates.size() > 1 and _music_track_index >= 0:
		var without_last: Array[int] = []
		for idx in candidates:
			if idx != _music_track_index:
				without_last.append(idx)
		if not without_last.is_empty():
			candidates = without_last
	return candidates[_music_rng.randi_range(0, candidates.size() - 1)]


func _get_music_play_counts() -> Dictionary:
	if _save_store != null and _save_store.has_method("get_music_play_counts"):
		return _save_store.get_music_play_counts()
	return _local_music_counts.duplicate(true)


func _record_music_play(track_id: String) -> void:
	if track_id == "":
		return
	if _save_store != null and _save_store.has_method("record_music_play"):
		_save_store.record_music_play(track_id)
	else:
		_local_music_counts[track_id] = int(_local_music_counts.get(track_id, 0)) + 1


func _load_music_stream(path: String) -> AudioStream:
	if path.begins_with("res://"):
		return load(path) as AudioStream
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


func _make_non_looping(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false


func _start_next_music_track() -> void:
	if music_volume <= 0 or _music_player == null:
		return
	var index: int = _choose_music_track_index()
	if index < 0:
		return
	var stream: AudioStream = _load_music_stream(music_track_path_at(index))
	if stream == null:
		_music_track_index = index
		_begin_music_gap()
		return
	_make_non_looping(stream)
	_music_track_index = index
	_music_between_tracks = false
	_music_gap_remaining = 0.0
	_music_zero_stopped = false
	_music_paused = false
	_music_pause_position = 0.0
	_music_player.stream_paused = false
	_music_player.stream = stream
	_music_player.volume_db = AudioSettings.percent_to_db(music_volume)
	_music_player.play()
	_music_start_grace = 0.5
	_record_music_play(music_track_id_at(index))
	music_started.emit(music_track_title_at(index))
	music_playback_changed.emit()


func play_cue(cue_name: String, variation: int = 0) -> void:
	last_cue = cue_name
	cues_played += 1
	if sound_volume <= 0 or _sfx_players.is_empty():
		return
	var key: String = cue_name
	if cue_name == "boarding":
		key = "boarding_%d" % clampi(variation, 0, 11)
	elif cue_name == "refill":
		key = "refill"
	if not _sfx_streams.has(key):
		var stream: AudioStreamWAV = _build_cue(key)
		if stream == null:
			return
		_sfx_streams[key] = stream
	var player: AudioStreamPlayer = _sfx_players[_next_player % _sfx_players.size()]
	_next_player += 1
	player.stream = _sfx_streams[key]
	player.play()


func _build_cue(key: String) -> AudioStreamWAV:
	match key:
		"dispatch":
			return _tone(230.0, 130.0, 0.14, "square")
		"boarded":
			return _tone(700.0, 760.0, 0.05, "triangle")
		"refill":
			return _tone(880.0, 990.0, 0.028, "sine")
		"blocked":
			return _tone(120.0, 62.0, 0.11, "square")
		"parking_full":
			return _sequence([[175.0, 0.055], [118.0, 0.075]], "square")
		"departure":
			return _sequence([[660.0, 0.075], [990.0, 0.105]], "triangle")
		"win":
			return _sequence([[523.25, 0.09], [659.25, 0.09], [783.99, 0.09], [1046.5, 0.22]], "triangle")
		"fail":
			return _sequence([[246.94, 0.14], [196.0, 0.14], [123.47, 0.24]], "square")
		"vault":
			return _whoosh(0.55)
		"frank":
			return _sequence([[880.0, 0.07], [1175.0, 0.07], [146.8, 0.16]], "triangle")
		"click":
			return _tone(520.0, 500.0, 0.025, "sine")
		"settings":
			return _tone(440.0, 440.0, 0.035, "sine")
	if key.begins_with("boarding_"):
		var idx: int = int(key.substr(9))
		var semis: Array[int] = [0, 2, 4, 5, 7, 9, 11, 12, 14, 16, 17, 19]
		var freq: float = 523.25 * pow(2.0, float(semis[clampi(idx, 0, semis.size() - 1)]) / 12.0)
		return _tone(freq, freq * 1.02, 0.05, "triangle")
	return null


func _tone(freq_start: float, freq_end: float, duration: float, wave: String) -> AudioStreamWAV:
	var count: int = max(1, int(round(duration * float(SAMPLE_RATE))))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(max(1, count - 1))
		var freq: float = lerpf(freq_start, freq_end, t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var s: float = _wave_sample(wave, phase)
		var env: float = _envelope(t, duration)
		samples[i] = s * env
	return _pcm_from_samples(_normalise_full_scale(samples), false)


func _sequence(notes: Array, wave: String) -> AudioStreamWAV:
	var total: int = 0
	for note in notes:
		total += max(1, int(round(float(note[1]) * float(SAMPLE_RATE))))
	var samples := PackedFloat32Array()
	samples.resize(total)
	var offset: int = 0
	for note2 in notes:
		var n: int = max(1, int(round(float(note2[1]) * float(SAMPLE_RATE))))
		var freq: float = float(note2[0])
		var phase: float = 0.0
		for i in range(n):
			var t: float = float(i) / float(max(1, n - 1))
			phase += TAU * freq / float(SAMPLE_RATE)
			samples[offset + i] = _wave_sample(wave, phase) * _envelope(t, float(note2[1]))
		offset += n
	return _pcm_from_samples(_normalise_full_scale(samples), false)


func _whoosh(duration: float) -> AudioStreamWAV:
	var count: int = max(1, int(round(duration * float(SAMPLE_RATE))))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng: int = 987654321
	var filtered: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(max(1, count - 1))
		rng = (rng * 48271) % 2147483647
		if rng == 0:
			rng = 1
		var raw: float = float(rng % 2001) / 1000.0 - 1.0
		var tone_phase: float = TAU * lerpf(180.0, 720.0, t * t) * float(i) / float(SAMPLE_RATE)
		filtered = lerpf(filtered, raw, 0.18)
		var env: float = sin(t * PI)
		samples[i] = (filtered * 0.65 + sin(tone_phase) * 0.35) * env
	return _pcm_from_samples(_normalise_full_scale(samples), false)


func _wave_sample(wave: String, phase: float) -> float:
	match wave:
		"square":
			return 1.0 if sin(phase) >= 0.0 else -1.0
		"triangle":
			var x: float = fmod(phase / TAU, 1.0)
			return 4.0 * abs(x - 0.5) - 1.0
		_:
			return sin(phase)


func _envelope(t: float, _duration: float) -> float:
	var attack: float = clampf(t / 0.08, 0.0, 1.0)
	var release: float = clampf((1.0 - t) / 0.35, 0.0, 1.0)
	return attack * release


func _normalise_full_scale(samples: PackedFloat32Array) -> PackedFloat32Array:
	## Scale the generated waveform so its loudest sample is exactly full scale
	## (100%, 0 dB); volume settings are the only attenuation applied later.
	var peak: float = 0.0
	for sample in samples:
		peak = maxf(peak, absf(sample))
	if peak <= 0.000001:
		return samples
	var gain: float = 1.0 / peak
	var out := PackedFloat32Array()
	out.resize(samples.size())
	for i in range(samples.size()):
		out[i] = clampf(samples[i] * gain, -1.0, 1.0)
	return out


func _pcm_from_samples(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in range(samples.size()):
		var v: int = int(round(clampf(samples[i], -1.0, 1.0) * 32767.0))
		bytes.encode_s16(i * 2, v)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = samples.size()
	return stream
