extends RefCounted
## Achievement catalog, progress flags, trigger conditions and meta-Platinum tests.

const AchievementDefs = preload("res://src/app/achievement_defs.gd")
const AchievementService = preload("res://src/app/achievement_service.gd")
const SaveStore = preload("res://src/app/save_store.gd")
const I18n = preload("res://src/app/i18n.gd")
const PlayGamesBackend = preload("res://src/app/play_games_backend.gd")


class FakePlayGamesPlugin extends RefCounted:
	signal userAuthenticated(is_authenticated: bool)
	signal topScoresLoaded(leaderboard_id: String, json_data: String)
	signal scoreLoaded(leaderboard_id: String, json_data: String)
	signal currentPlayerLoaded(player_json: String)

	var unlocked_ids: Array[String] = []
	var sign_in_calls: int = 0

	func signIn() -> void:
		sign_in_calls += 1

	func loadCurrentPlayer(_force_reload: bool) -> void:
		pass

	func unlockAchievement(achievement_id: String) -> void:
		unlocked_ids.append(achievement_id)


class FakeCatalog extends RefCounted:
	var entries: Array = []
	var by_id: Dictionary = {}

	func _init(p_entries: Array) -> void:
		entries = p_entries
		for entry in entries:
			by_id[str(entry["id"])] = entry

	func count() -> int:
		return entries.size()

	func level_entry_at(index: int) -> Dictionary:
		if index < 0 or index >= entries.size():
			return {}
		return (entries[index] as Dictionary).duplicate(true)

	func level_hash(level_id: String) -> String:
		if not by_id.has(level_id):
			return ""
		return str((by_id[level_id] as Dictionary).get("contentHash", ""))


class FakeProgression extends RefCounted:
	var catalog: RefCounted = null
	var save_store: RefCounted = null

	func _init(p_catalog: RefCounted, p_save_store: RefCounted) -> void:
		catalog = p_catalog
		save_store = p_save_store

	func is_solved(level_id: String) -> bool:
		var h: String = catalog.level_hash(level_id)
		return bool(save_store.get_level(h).get("solved", false))

	func solved_clean(level_id: String) -> bool:
		var h: String = catalog.level_hash(level_id)
		return bool(save_store.get_level(h).get("solvedClean", false))

	func is_vaulted(level_id: String) -> bool:
		var h: String = catalog.level_hash(level_id)
		var rec: Dictionary = save_store.get_level(h)
		return bool(rec.get("vaulted", false)) and not bool(rec.get("solved", false))


class FakeLevel extends RefCounted:
	var id: String = ""
	var tier: String = "common"
	var colors: Array = ["color-1"]
	var solver_metadata: Dictionary = {"metrics": {"losingStates": 0}}


class FakeBackend extends RefCounted:
	var calls: Array[String] = []

	func unlock(key: String) -> void:
		calls.append(key)


static func _cleanup(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = abs_path + str(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


static func _make_catalog() -> FakeCatalog:
	var entries: Array = []
	for i in range(1, 11):
		entries.append({
			"id": "common-%02d" % i,
			"tier": "common",
			"contentHash": ("common-hash-%02d" % i).sha256_text(),
		})
	entries.append({"id": "uncommon-01", "tier": "uncommon", "contentHash": "uncommon-01".sha256_text()})
	entries.append({"id": "rare-01", "tier": "rare", "contentHash": "rare-01".sha256_text()})
	entries.append({"id": "epic-01", "tier": "epic", "contentHash": "epic-01".sha256_text()})
	entries.append({"id": "legendary-01", "tier": "legendary", "contentHash": "legendary-01".sha256_text()})
	return FakeCatalog.new(entries)


static func _mark(store: RefCounted, catalog: RefCounted, level_id: String, solved: bool, clean: bool, vaulted: bool = false) -> void:
	var h: String = catalog.level_hash(level_id)
	var rec: Dictionary = store.get_level(h)
	rec["solved"] = solved
	rec["solvedClean"] = clean
	rec["vaulted"] = vaulted
	store.data["levels"][h] = rec
	store.save()


static func _level(tier: String = "common", colors: Array = ["color-1"], losing: int = 0) -> FakeLevel:
	var l := FakeLevel.new()
	l.tier = tier
	l.colors = colors
	l.solver_metadata = {"metrics": {"losingStates": losing}}
	return l


static func run(t) -> void:
	t.begin("achievements")
	_test_catalog(t)
	_test_save_flags(t)
	_test_free_flow(t)
	_test_paid_flow(t)
	_test_backfill(t)
	_test_unlock_sequence(t)
	_test_play_games_backend(t)


static func _test_catalog(t) -> void:
	t.eq(AchievementDefs.CATALOG.size(), 32, "catalog has 32 achievements")
	var total: int = 0
	for key in AchievementDefs.CATALOG.keys():
		var pts: int = AchievementDefs.points(str(key))
		t.check(pts >= 5 and pts <= 200 and pts % 5 == 0, "points are 5..200 multiple of 5: %s" % str(key))
		total += pts
	t.eq(total, 1280, "catalog points total 1280")
	t.eq(AchievementDefs.points("ach_completionist_free"), 100, "Completionist points match Legendary completion")
	t.eq(AchievementDefs.points("ach_completionist_galore"), 100, "Galore Completionist points match Legendary completion")
	t.eq(AchievementDefs.points("ach_platinum_free"), 120, "Operator Platinum awards 120 points")
	t.eq(AchievementDefs.points("ach_platinum_galore"), 140, "Galore Platinum awards 140 points")
	for lang in I18n.LANGUAGES:
		for key in AchievementDefs.all_keys():
			var lname: String = AchievementDefs.localized_name(str(key), str(lang))
			var ldesc: String = AchievementDefs.localized_description(str(key), str(lang))
			t.check(lname != "", "localized name present: %s/%s" % [str(key), str(lang)])
			t.check(ldesc != "", "localized description present: %s/%s" % [str(key), str(lang)])
	for lang2 in ["de", "es", "pt"]:
		var table: Dictionary = AchievementDefs.TRANSLATIONS.get(lang2, {})
		t.eq(table.size(), AchievementDefs.CATALOG.size(), "TRANSLATIONS covers catalog for %s" % lang2)
		for key2 in AchievementDefs.all_keys():
			var entry: Dictionary = table.get(key2, {})
			t.check(str(entry.get("name", "")) != "", "explicit %s name for %s" % [lang2, str(key2)])
			t.check(str(entry.get("description", "")) != "", "explicit %s description for %s" % [lang2, str(key2)])
	t.eq(AchievementDefs.localized_name("ach_meet_frank", "de"), "Frank treffen", "German achievement name")
	t.eq(AchievementDefs.localized_description("ach_meet_frank", "es"), "Visita la pantalla de inicio.", "Spanish achievement description")
	t.eq(AchievementDefs.localized_name("ach_meet_frank", "pt"), "Conheça Frank", "Portuguese achievement name")
	t.eq(AchievementDefs.localized_name("ach_meet_frank", "fr"), "Meet Frank", "unsupported language falls back to English")
	t.eq(AchievementDefs.platinum_prerequisites(false).size(), 29, "free platinum has 29 prerequisites")
	t.eq(AchievementDefs.platinum_prerequisites(true).size(), 29, "Galore platinum has 29 prerequisites")
	t.check(AchievementDefs.is_available("ach_seven_lives_remaining", false), "Seven Lives available in free")
	t.check(not AchievementDefs.is_available("ach_seven_lives_remaining", true), "Seven Lives unavailable in Galore")
	t.check(AchievementDefs.is_available("ach_completionist_galore", true), "Galore Completionist available in Galore")
	t.check(not AchievementDefs.is_available("ach_completionist_galore", false), "Galore Completionist unavailable in free")
	t.check(AchievementDefs.is_available("ach_completionist_free", true), "Completionist available in Galore")
	t.check(not AchievementDefs.is_available("ach_platinum_free", true), "Operator Platinum unavailable in Galore")
	t.check(not AchievementDefs.is_available("ach_platinum_galore", false), "Galore Platinum unavailable in free")
	# Free-set marker exists and matches the shipped free level content hashes.
	var marker_text: String = FileAccess.get_file_as_string("res://data/achievement_sets/free_levels.json")
	var marker: Variant = JSON.parse_string(marker_text)
	t.check(typeof(marker) == TYPE_DICTIONARY, "free level marker is a JSON object")
	var marker_levels: Array = (marker as Dictionary).get("levels", []) if typeof(marker) == TYPE_DICTIONARY else []
	var free_pack_data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/packs/free.json"))
	var expected_free_count: int = ((free_pack_data as Dictionary).get("levels", []) as Array).size() if typeof(free_pack_data) == TYPE_DICTIONARY else -1
	t.check(expected_free_count > 0, "free pack has levels")
	t.eq(marker_levels.size(), expected_free_count, "free level marker matches free pack entry count")
	var marker_ok: bool = not marker_levels.is_empty()
	for raw in marker_levels:
		if typeof(raw) != TYPE_DICTIONARY:
			marker_ok = false
			break
		var lid: String = str((raw as Dictionary).get("id", ""))
		var path: String = "res://data/levels/free/%s.json" % lid
		if not FileAccess.file_exists(path):
			marker_ok = false
			break
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if str(data.get("contentHash", "")) != str((raw as Dictionary).get("contentHash", "")):
			marker_ok = false
			break
	t.check(marker_ok, "free level marker hashes match free level files")


static func _test_save_flags(t) -> void:
	var base: String = "user://test_ach_save_%d" % OS.get_process_id()
	var path: String = base + ".json"
	_cleanup(path)
	var store = SaveStore.new(path)
	store.load_save()
	t.eq(store.get_achievement_flags(), {}, "fresh save has empty achievement flags")
	t.check(store.set_achievement_flags({"languages_seen": ["en", "de"], "announcement_link_seen": true}), "achievement flags save")
	var store2 = SaveStore.new(path)
	store2.load_save()
	var flags: Dictionary = store2.get_achievement_flags()
	t.eq(flags.get("languages_seen", []), ["en", "de"], "achievement flags persist across reload")
	t.eq(bool(flags.get("announcement_link_seen", false)), true, "announcement flag persists")
	_cleanup(path)


static func _test_free_flow(t) -> void:
	var base: String = "user://test_ach_free_%d" % OS.get_process_id()
	var path: String = base + ".json"
	_cleanup(path)
	var store = SaveStore.new(path)
	store.load_save()
	var catalog = _make_catalog()
	var progression = FakeProgression.new(catalog, store)
	var backend := FakeBackend.new()
	I18n.apply_language("en")
	var service = AchievementService.new(store, catalog, progression, backend, false)

	service.on_home_shown()
	t.check(service.is_unlocked("ach_meet_frank"), "home shown unlocks Meet Frank")
	t.check(backend.calls.has("ach_meet_frank"), "backend notified of unlock")
	var call_count: int = backend.calls.size()
	service.on_home_shown()
	t.eq(backend.calls.size(), call_count, "unlock is idempotent")

	# Clean rarity/tier and per-run conditions.
	var common1: FakeLevel = _level("common", ["color-1", "color-2", "color-3", "color-4", "color-5", "color-6"], 5)
	_mark(store, catalog, "common-01", true, true)
	service.on_level_won(common1, false, 0, false)
	t.check(service.is_unlocked("ach_tier_common_first"), "clean first Common unlocks tier first")
	t.check(service.is_unlocked("ach_smartass"), "clean losing-state level unlocks Smartass")
	t.check(service.is_unlocked("ach_all_six_genres"), "clean six-genre level unlocks Polymath")
	t.check(not service.is_unlocked("ach_tier_common_all"), "tier all waits for every tier level")

	# Hinted win does not count as clean or unlock clean-only first for new tier.
	var uncommon_hinted: FakeLevel = _level("uncommon", ["color-1"], 0)
	_mark(store, catalog, "uncommon-01", true, false)
	service.on_level_won(uncommon_hinted, true, 1, false)
	t.check(not service.is_unlocked("ach_tier_uncommon_first"), "hinted solve does not unlock tier first")
	# Later clean win in that tier does unlock it even with no available levels left.
	_mark(store, catalog, "uncommon-01", true, true)
	service.on_level_won(uncommon_hinted, false, 0, false)
	t.check(service.is_unlocked("ach_tier_uncommon_first"), "clean solve unlocks tier first")

	# Vault achievements.
	service.on_level_vaulted("common-02")
	t.check(service.is_unlocked("ach_first_vault"), "first vault unlocks Into the Vault")
	_mark(store, catalog, "common-02", true, true, false)
	service.on_level_won(_level(), false, 0, true)
	t.check(service.is_unlocked("ach_vaulted_solved"), "solving previously vaulted level unlocks Born Again")

	# Hints/song skip/languages/audio/licenses/themes/instructions/external links/track.
	service.on_hint_granted()
	t.check(service.is_unlocked("ach_better_call_frank"), "successful hint unlocks Better Call Frank")
	service.on_next_song_skipped()
	t.check(service.is_unlocked("ach_first_song_skip"), "next song unlocks Musical Preference")
	service.on_language_changed("en", "de")
	t.check(service.is_unlocked("ach_cosmopolitan"), "language change unlocks Cosmopolitan")
	t.check(not service.is_unlocked("ach_polyglot"), "Polyglot waits for all languages")
	service.on_language_changed("de", "es")
	service.on_language_changed("es", "pt")
	t.check(service.is_unlocked("ach_polyglot"), "all I18n languages unlock Polyglot")
	I18n.apply_language("en")
	service.on_sfx_muted()
	t.check(service.is_unlocked("ach_introvert"), "SFX muted unlocks Introvert")
	service.on_license_read_to_end("godot")
	t.check(not service.is_unlocked("ach_researcher"), "Researcher waits for both license pages")
	service.on_license_read_to_end("other")
	t.check(service.is_unlocked("ach_researcher"), "both license pages unlock Researcher")
	service.on_external_link("https://example.com/a", "license")
	t.check(service.is_unlocked("ach_curiosity_killed_the_cat"), "external link unlocks Curiosity Killed the Cat")
	t.check(not service.is_unlocked("ach_seven_lives_remaining"), "license link does not unlock Seven Lives")
	service.on_external_link("https://example.com/announcement", "announcement")
	t.check(service.is_unlocked("ach_seven_lives_remaining"), "announcement link unlocks Seven Lives Remaining in free")
	service.on_external_link("not a url", "announcement")
	service.on_theme_selected("c64")
	t.check(service.is_unlocked("ach_old_school"), "C=64 theme unlocks Old School")
	t.check(not service.is_unlocked("ach_both_eras"), "Older School waits for both retro themes")
	service.on_theme_selected("zx")
	t.check(service.is_unlocked("ach_both_eras"), "both retro themes unlock Older School")
	service.on_instructions_page_seen(0)
	service.on_instructions_page_seen(1)
	t.check(not service.is_unlocked("ach_good_student"), "Good Student waits for all pages")
	service.on_instructions_page_seen(2)
	t.check(service.is_unlocked("ach_good_student"), "all instruction pages unlock Good Student")
	service.on_track_downloaded("track.ogg")
	t.check(service.is_unlocked("ach_soundtrack_downloaded"), "first downloaded track unlocks The Ultimate Soundtracker")

	# Clean all remaining levels: per-tier All Clear, Squeaky Clean, Completionist, Operator Platinum.
	for raw in catalog.entries:
		var lid: String = str((raw as Dictionary)["id"])
		_mark(store, catalog, lid, true, true)
	service.on_level_won(_level("legendary"), false, 0, false)
	for tier in ["common", "uncommon", "rare", "epic", "legendary"]:
		t.check(service.is_unlocked(str(AchievementDefs.TIER_ALL_KEYS[tier])), "all clean tier %s unlocks All Clear" % tier)
	t.check(service.is_unlocked("ach_squeaky_clean"), "10 clean levels unlocks Squeaky Clean")
	t.check(service.is_unlocked("ach_completionist_free"), "all clean levels unlocks Completionist")
	t.check(service.is_unlocked("ach_platinum_free"), "all free prerequisites unlocks Operator Platinum")
	t.check(not service.is_unlocked("ach_completionist_galore"), "free service cannot unlock Galore Completionist")
	t.check(not service.is_unlocked("ach_platinum_galore"), "free service cannot unlock Galore Platinum")
	var prereq_ok: bool = true
	for key in AchievementDefs.platinum_prerequisites(false):
		if not service.is_unlocked(key):
			prereq_ok = false
			break
	t.check(prereq_ok, "all 29 free platinum prerequisites unlocked")
	# Backend receives exactly one call per unlocked key.
	var call_counts: Dictionary = {}
	for key in backend.calls:
		call_counts[key] = int(call_counts.get(key, 0)) + 1
	var unique_calls: bool = true
	for key in call_counts.keys():
		if int(call_counts[key]) != 1:
			unique_calls = false
			break
	t.check(unique_calls, "backend notified once per unlocked achievement")
	_cleanup(path)


static func _test_paid_flow(t) -> void:
	var base: String = "user://test_ach_paid_%d" % OS.get_process_id()
	var path: String = base + ".json"
	_cleanup(path)
	var store = SaveStore.new(path)
	store.load_save()
	var catalog = _make_catalog()
	var progression = FakeProgression.new(catalog, store)
	var backend := FakeBackend.new()
	I18n.apply_language("en")
	var service = AchievementService.new(store, catalog, progression, backend, true)

	service.on_external_link("https://example.com/announcement", "announcement")
	t.check(service.is_unlocked("ach_curiosity_killed_the_cat"), "Galore link unlocks Curiosity")
	t.check(not service.is_unlocked("ach_seven_lives_remaining"), "Galore cannot unlock Seven Lives Remaining")
	t.check(not service.unlock("ach_seven_lives_remaining"), "direct Seven Lives unlock rejected in Galore")
	t.check(not service.unlock("ach_platinum_free"), "direct Operator Platinum unlock rejected in Galore")

	# Completionists require clean solves.
	for raw in catalog.entries:
		var lid: String = str((raw as Dictionary)["id"])
		_mark(store, catalog, lid, true, false)
	service.on_level_won(_level("rare"), true, 1, false)
	t.check(not service.is_unlocked("ach_completionist_galore"), "hinted-only Galore completion does not unlock Galore Completionist")
	# Clean the active Galore catalog.
	for raw in catalog.entries:
		var lid2: String = str((raw as Dictionary)["id"])
		_mark(store, catalog, lid2, true, true)
	service.on_level_won(_level("rare"), false, 0, false)
	t.check(service.is_unlocked("ach_completionist_galore"), "all clean Galore levels unlock Galore Completionist")
	# Completionist in Galore uses the canonical free-level marker hashes.
	var marker: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/achievement_sets/free_levels.json"))
	var marker_entries: Array = marker.get("levels", [])
	for raw_m in marker_entries:
		var h: String = str((raw_m as Dictionary).get("contentHash", ""))
		var rec: Dictionary = store.get_level(h)
		rec["solved"] = true
		rec["solvedClean"] = true
		store.data["levels"][h] = rec
	store.save()
	service.on_level_won(_level("rare"), false, 0, false)
	t.check(service.is_unlocked("ach_completionist_free"), "Galore can unlock Completionist via free-set hashes")

	# Pre-unlock remaining shared keys, then trigger clean completion -> Galore Platinum.
	for key in AchievementDefs.shared_keys():
		if key == "ach_completionist_free":
			continue
		if not service.is_unlocked(key):
			service.unlock(key)
	service.unlock("ach_completionist_galore")
	t.check(service.is_unlocked("ach_platinum_galore"), "all Galore prerequisites unlocks Galore Platinum")
	_cleanup(path)


static func _test_backfill(t) -> void:
	var base: String = "user://test_ach_backfill_%d" % OS.get_process_id()
	var path: String = base + ".json"
	_cleanup(path)
	var store = SaveStore.new(path)
	store.load_save()
	var catalog = _make_catalog()
	var progression = FakeProgression.new(catalog, store)
	_mark(store, catalog, "common-01", true, true)
	for i in range(2, 11):
		_mark(store, catalog, "common-%02d" % i, true, true)
	store.set_setting("theme", "c64")
	store.set_achievement_flags({"instruction_pages_seen": [0, 1, 2], "licenses_read_to_end": ["godot", "other"], "languages_seen": I18n.LANGUAGES.duplicate(), "retro_themes_seen": ["c64"]})
	I18n.apply_language("en")
	var service = AchievementService.new(store, catalog, progression, null, false)
	service.backfill()
	t.check(service.is_unlocked("ach_tier_common_first"), "backfill tier first")
	t.check(service.is_unlocked("ach_tier_common_all"), "backfill tier all clean")
	t.check(service.is_unlocked("ach_squeaky_clean"), "backfill Squeaky Clean")
	t.check(service.is_unlocked("ach_good_student"), "backfill Good Student from flags")
	t.check(service.is_unlocked("ach_researcher"), "backfill Researcher from flags")
	t.check(service.is_unlocked("ach_polyglot"), "backfill Polyglot from flags")
	t.check(service.is_unlocked("ach_old_school"), "backfill Old School from saved theme/flag")
	t.check(not service.is_unlocked("ach_both_eras"), "backfill Older School waits for zx")
	_cleanup(path)


static func _test_unlock_sequence(t) -> void:
	var base: String = "user://test_ach_sequence_%d" % OS.get_process_id()
	var path: String = base + ".json"
	_cleanup(path)
	var store = SaveStore.new(path)
	store.load_save()
	var catalog = _make_catalog()
	var progression = FakeProgression.new(catalog, store)
	var service = AchievementService.new(store, catalog, progression, null, false)
	service.unlock("ach_meet_frank")
	service.unlock("ach_smartass")
	service.unlock("ach_cosmopolitan")
	t.check(service.unlock_sequence() == ["ach_meet_frank", "ach_smartass", "ach_cosmopolitan"], "unlock sequence preserves chronological unlock order")
	var store2 = SaveStore.new(path)
	store2.load_save()
	var service2 = AchievementService.new(store2, catalog, FakeProgression.new(catalog, store2), null, false)
	t.check(service2.unlock_sequence() == ["ach_meet_frank", "ach_smartass", "ach_cosmopolitan"], "unlock sequence persists across reload")
	_cleanup(path)


static func _test_play_games_backend(t) -> void:
	var backend = PlayGamesBackend.new()
	t.eq(backend.achievement_ids.size(), AchievementDefs.CATALOG.size(), "Play Games ID map covers the catalog")
	var ids_match: bool = true
	for key in AchievementDefs.CATALOG.keys():
		if str(backend.achievement_ids.get(str(key), "")) == "":
			ids_match = false
			break
	t.check(ids_match, "every catalog key has a Play Games achievement ID")

	backend.unlock("ach_meet_frank")
	t.check(not backend.authenticated, "backend starts unauthenticated")
	var plugin := FakePlayGamesPlugin.new()
	backend._attach_plugin(plugin)
	t.eq(plugin.sign_in_calls, 1, "attaching plugin requests Play Games sign-in")
	# Unlocks before sign-in completes are queued, not sent yet.
	backend.unlock("ach_meet_frank")
	backend.unlock("ach_smartass")
	t.eq(plugin.unlocked_ids.size(), 0, "unlocks wait for authentication")
	plugin.userAuthenticated.emit(false)
	t.eq(plugin.unlocked_ids.size(), 0, "failed sign-in keeps unlocks queued")
	plugin.userAuthenticated.emit(true)
	t.eq(plugin.unlocked_ids.size(), 2, "successful sign-in flushes queued unlocks")
	t.check(plugin.unlocked_ids.has(str(backend.achievement_ids["ach_meet_frank"])), "queued Meet Frank mapped to Play Games ID")
	t.check(plugin.unlocked_ids.has(str(backend.achievement_ids["ach_smartass"])), "queued Smartass mapped to Play Games ID")
	backend.unlock("ach_meet_frank")
	t.eq(plugin.unlocked_ids.size(), 3, "unlocks after sign-in sent immediately")
	t.eq(plugin.unlocked_ids[2], str(backend.achievement_ids["ach_meet_frank"]), "immediate unlock uses mapped ID")
