extends RefCounted
## Soundtracker tests: Winamp-style EQ presets, Music bus effects, metadata
## parsing, manual transport without play-count mutations, and pause state.

const SaveStore = preload("res://src/app/save_store.gd")
const AudioService = preload("res://src/app/audio_service.gd")
const MusicEqPresets = preload("res://src/app/music_eq_presets.gd")
const MusicMetadata = preload("res://src/app/music_metadata.gd")
const TestWav = preload("res://tests/test_wav.gd")


static func _cleanup(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = abs_path + str(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


static func run(t) -> void:
	t.begin("soundtrack")
	_test_presets(t)
	_test_save_settings(t)
	_test_metadata(t)
	await _test_audio_controls(t)


static func _test_presets(t) -> void:
	t.eq(MusicEqPresets.PRESET_ORDER.size(), 4, "four EQ presets configured")
	t.eq(MusicEqPresets.PRESET_ORDER, ["rock", "pop", "jazz", "techno"], "preset order")
	t.eq(MusicEqPresets.DEFAULT_PRESET, "rock", "default preset is Rock")
	t.eq(MusicEqPresets.BANDS_HZ.size(), 10, "ten Godot EQ bands")
	t.check(MusicEqPresets.has_preset("jazz"), "Jazz preset exists")
	t.check(not MusicEqPresets.has_preset("flat"), "no Flat preset (EQ off is flat)")
	t.eq(MusicEqPresets.normalize_preset("nope"), "rock", "unknown preset falls back")
	for key in MusicEqPresets.PRESET_ORDER:
		var gains: Array[float] = MusicEqPresets.gains_for_preset(key)
		t.eq(gains.size(), 10, "%s has 10 band gains" % key)
		t.check(MusicEqPresets.label_key(key).begins_with("soundtrack.preset."), "%s label key" % key)
		var max_gain: float = -999.0
		for value in gains:
			max_gain = maxf(max_gain, float(value))
			t.check(float(value) <= 0.0, "%s band is cut-only/zero" % key)
		t.check(is_zero_approx(max_gain), "%s peak band normalized to 0 dB" % key)
	var jazz: Array[float] = MusicEqPresets.gains_for_preset("jazz")
	t.check(jazz[0] < 0.0 and is_zero_approx(jazz[4]), "Jazz tames sub-bass and keeps mids as peak reference")
	var flat: Array[float] = MusicEqPresets.flat_gains()
	var flat_ok: bool = true
	for value in flat:
		if not is_zero_approx(float(value)):
			flat_ok = false
	t.check(flat_ok, "flat gains all zero")


static func _test_save_settings(t) -> void:
	var path: String = "user://test_soundtrack_save_%d.json" % OS.get_process_id()
	_cleanup(path)
	var store = SaveStore.new(path)
	store.load_save()
	var settings: Dictionary = store.get_settings()
	t.eq(bool(settings.get("musicEqEnabled", true)), false, "default EQ disabled")
	t.eq(str(settings.get("musicEqPreset", "")), "rock", "default EQ preset Rock")
	t.check(store.set_setting("musicEqEnabled", true), "EQ enabled setting saves")
	t.check(store.set_setting("musicEqPreset", "jazz"), "EQ preset setting saves")
	t.check(not store.set_setting("musicEqPreset", "bogus"), "invalid EQ preset rejected")
	var loaded = SaveStore.new(path)
	loaded.load_save()
	var loaded_settings: Dictionary = loaded.get_settings()
	t.eq(bool(loaded_settings.get("musicEqEnabled", false)), true, "EQ enabled persists")
	t.eq(str(loaded_settings.get("musicEqPreset", "")), "jazz", "EQ preset persists")
	_cleanup(path)


static func _test_metadata(t) -> void:
	var ogg_path: String = "user://test_soundtrack_synth_%d.ogg" % OS.get_process_id()
	var abs_path: String = ProjectSettings.globalize_path(ogg_path)
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
	var bytes: PackedByteArray = PackedByteArray()
	# Minimal Ogg Vorbis identification page: stereo, 44100 Hz.
	bytes.append_array("OggS".to_ascii_buffer())
	bytes.append(0) # version
	bytes.append(2) # header type
	for i in range(8):
		bytes.append(0) # granule
	for i in range(8):
		bytes.append(0) # serial + sequence
	for i in range(4):
		bytes.append(0) # checksum
	bytes.append(1) # page segments
	bytes.append(30) # segment length
	bytes.append(1) # packet type identification
	bytes.append_array("vorbis".to_ascii_buffer())
	for i in range(4):
		bytes.append(0) # vorbis version
	bytes.append(2) # channels
	bytes.append(0x44) # 44100 = 0xAC44 little-endian
	bytes.append(0xAC)
	bytes.append(0)
	bytes.append(0)
	for i in range(12):
		bytes.append(0) # bitrate max/nominal/min
	bytes.append(0)
	bytes.append(1) # framing
	# Tail page with granule = 2 seconds * 44100 samples.
	bytes.append_array("OggS".to_ascii_buffer())
	bytes.append(0)
	bytes.append(4)
	var granule: int = 88200
	for i in range(8):
		bytes.append((granule >> (i * 8)) & 0xFF)
	for i in range(8):
		bytes.append(0)
	for i in range(4):
		bytes.append(0)
	bytes.append(0) # zero segments
	f.store_buffer(bytes)
	f.close()
	var info: Dictionary = MusicMetadata.describe(ogg_path)
	t.eq(int(info.get("sample_rate", 0)), 44100, "Ogg header sample rate parsed")
	t.eq(int(info.get("channels", 0)), 2, "Ogg header stereo channels parsed")
	t.check(absf(float(info.get("duration", 0.0)) - 2.0) < 0.01, "Ogg tail granule duration parsed")
	t.eq(str(info.get("title", "")), "test_soundtrack_synth_%d" % OS.get_process_id(), "metadata title from basename")
	_cleanup(ogg_path)


static func _test_audio_controls(t) -> void:
	var base: String = "user://test_soundtrack_audio_%d" % OS.get_process_id()
	var save_path: String = base + ".json"
	_cleanup(save_path)
	var paths: Array = []
	for i in range(3):
		var p: String = "%s_%d.wav" % [base, i]
		_cleanup(p)
		var f: FileAccess = FileAccess.open(ProjectSettings.globalize_path(p), FileAccess.WRITE)
		f.store_buffer(TestWav.tone_bytes(1.2, 330.0 + float(i) * 80.0))
		f.close()
		paths.append(p)
	var store = SaveStore.new(save_path)
	store.load_save()
	var audio: Node = AudioService.new()
	var root: Node = Engine.get_main_loop().root
	root.add_child(audio)
	await Engine.get_main_loop().process_frame
	audio.set_music_tracks(paths)
	audio.configure(100, 100, store)
	await Engine.get_main_loop().process_frame
	await Engine.get_main_loop().process_frame
	t.check(AudioServer.get_bus_index("Music") >= 0, "dedicated Music bus exists")
	t.check(audio._music_eq != null, "Music bus owns EQ10 effect")
	t.check(audio._music_spectrum != null, "Music bus owns spectrum analyzer effect")
	t.eq(audio._music_player.bus, "Music", "music player routed to Music bus")
	t.check(not audio.eq_enabled(), "EQ defaults off")
	var applied: Array[float] = audio.eq_applied_gains_db()
	t.check(is_zero_approx(applied[0]) and is_zero_approx(applied[5]), "off EQ applies flat gains")
	t.check(is_zero_approx(audio._music_eq.get_band_gain_db(0)), "EQ effect flat when disabled")
	t.check(audio.select_eq_preset("jazz"), "select Jazz preset")
	t.check(audio.eq_enabled(), "selecting preset enables EQ")
	t.eq(audio.eq_preset(), "jazz", "Jazz preset selected")
	t.check(absf(audio._music_eq.get_band_gain_db(0) - (-6.9)) < 0.01, "Jazz low band applied cut-only to EQ10")
	t.check(absf(audio._music_eq.get_band_gain_db(4) - 0.0) < 0.01, "Jazz mid peak band applied to EQ10")
	t.eq(str(store.get_settings().get("musicEqPreset", "")), "jazz", "preset selection persisted")
	t.check(audio.toggle_eq_enabled(), "toggle EQ off")
	t.check(not audio.eq_enabled(), "EQ disabled")
	t.check(is_zero_approx(audio._music_eq.get_band_gain_db(0)), "off EQ returns flat")
	t.eq(audio.eq_preset(), "jazz", "off keeps selected preset")
	t.check(audio.toggle_eq_enabled(), "toggle EQ on again")
	t.check(absf(audio._music_eq.get_band_gain_db(0) - (-6.9)) < 0.01, "re-enabled preset restores gains")

	var meta: Dictionary = audio.music_track_metadata(0)
	t.check(float(meta.get("duration", 0.0)) > 0.5, "WAV metadata duration available")
	t.check(int(meta.get("sample_rate", 0)) > 0, "WAV metadata sample rate available")
	t.check(int(meta.get("bitrate_kbps", 0)) > 0, "WAV metadata average bitrate available")
	var spectrum: PackedFloat32Array = audio.spectrum_band_magnitudes(12)
	t.eq(spectrum.size(), 12, "spectrum magnitude request returns requested band count")

	var counts_before: Dictionary = store.get_music_play_counts()
	t.check(audio.play_music_track_index(1, false), "manual track selection succeeds")
	t.eq(audio.current_music_track_index(), 1, "selected track index active")
	t.check(audio.next_playlist_music_track(), "playlist next succeeds")
	t.eq(audio.current_music_track_index(), 2, "playlist next advances sequentially")
	t.check(audio.previous_music_track(), "playlist previous succeeds")
	t.eq(audio.current_music_track_index(), 1, "playlist previous steps back")
	t.check(audio.restart_current_music_track(), "restart current track succeeds")
	t.check(audio.music_playback_position() < 0.5, "restart places playback near start")
	t.check(audio.toggle_music_pause(), "pause toggle succeeds")
	t.check(audio.is_music_paused(), "pause state set")
	t.check(audio._music_player.stream_paused, "player stream paused")
	audio._process(2.0)
	t.check(not audio.is_between_music_tracks(), "paused music does not start gap")
	t.eq(audio.current_music_track_index(), 1, "paused music does not advance")
	t.check(audio.toggle_music_pause(), "resume toggle succeeds")
	t.check(not audio.is_music_paused(), "pause state cleared")
	var counts_after: Dictionary = store.get_music_play_counts()
	t.eq(counts_after, counts_before, "manual Soundtracker transport does not change play counts")

	audio.free()
	_cleanup(save_path)
	for p2 in paths:
		_cleanup(str(p2))
