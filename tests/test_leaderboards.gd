extends RefCounted
## Free/Paid cumulative tier leaderboard service and Play Games backend tests.

const LeaderboardService = preload("res://src/app/leaderboard_service.gd")
const PlayGamesBackend = preload("res://src/app/play_games_backend.gd")
const FREE_LEVELS_PATH: String = "res://data/achievement_sets/free_levels.json"


class FakePlayGamesPlugin extends RefCounted:
	signal userAuthenticated(is_authenticated: bool)
	signal topScoresLoaded(leaderboard_id: String, json_data: String)
	signal scoreLoaded(leaderboard_id: String, json_data: String)
	signal currentPlayerLoaded(player_json: String)

	var submitted: Array = []
	var shown_ids: Array[String] = []
	var top_score_requests: Array = []
	var player_score_requests: Array = []
	var current_player_requests: int = 0
	var sign_in_calls: int = 0
	var is_authenticated_calls: int = 0

	func signIn() -> void:
		sign_in_calls += 1

	func isAuthenticated() -> void:
		is_authenticated_calls += 1

	func loadCurrentPlayer(_force_reload: bool) -> void:
		current_player_requests += 1

	func loadTopScores(leaderboard_id: String, time_span: int, collection: int, max_results: int, force_reload: bool) -> void:
		top_score_requests.append({
			"id": leaderboard_id,
			"time_span": time_span,
			"collection": collection,
			"max_results": max_results,
			"force_reload": force_reload,
		})

	func loadPlayerScore(leaderboard_id: String, time_span: int, collection: int) -> void:
		player_score_requests.append({"id": leaderboard_id, "time_span": time_span, "collection": collection})

	func submitScore(leaderboard_id: String, score: int) -> void:
		submitted.append({"id": leaderboard_id, "score": score})

	func showLeaderboard(leaderboard_id: String) -> void:
		shown_ids.append(leaderboard_id)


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

	func level_index(level_id: String) -> int:
		for i in range(entries.size()):
			if str((entries[i] as Dictionary).get("id", "")) == level_id:
				return i
		return -1


class FakeProgression extends RefCounted:
	var scores: Dictionary = {}

	func best_score(level_id: String) -> int:
		return int(scores.get(level_id, 0))


class FakeLeaderboardBackend extends RefCounted:
	var calls: Array = []
	var shown: Array[String] = []

	func submit_score(key: String, score: int) -> void:
		calls.append({"key": key, "score": score})

	func show_leaderboard(key: String) -> bool:
		shown.append(key)
		return true


static func _free_hashes() -> Array[String]:
	var out: Array[String] = []
	var root: Variant = JSON.parse_string(FileAccess.get_file_as_string(FREE_LEVELS_PATH))
	var raw_levels: Array = []
	if typeof(root) == TYPE_DICTIONARY:
		var levels_v: Variant = (root as Dictionary).get("levels", [])
		if typeof(levels_v) == TYPE_ARRAY:
			raw_levels = levels_v
	for raw in raw_levels:
		if typeof(raw) == TYPE_DICTIONARY:
			var h: String = str((raw as Dictionary).get("contentHash", ""))
			if h != "":
				out.append(h)
		elif typeof(raw) == TYPE_STRING and str(raw) != "":
			out.append(str(raw))
	return out


static func _paid_hash(label: String) -> String:
	return ("paid-fixture-" + label).sha256_text()


static func _free_entries() -> Array:
	var hashes: Array[String] = _free_hashes()
	return [
		{"id": "common-1", "tier": "common", "contentHash": hashes[0]},
		{"id": "common-2", "tier": "common", "contentHash": hashes[1]},
		{"id": "uncommon-1", "tier": "uncommon", "contentHash": hashes[2]},
		{"id": "rare-1", "tier": "rare", "contentHash": hashes[3]},
		{"id": "epic-1", "tier": "epic", "contentHash": hashes[4]},
		{"id": "legendary-1", "tier": "legendary", "contentHash": hashes[5]},
	]


static func _mixed_entries() -> Array:
	var entries: Array = _free_entries()
	entries.append_array([
		{"id": "paid-common-1", "tier": "common", "contentHash": _paid_hash("common-1")},
		{"id": "paid-common-2", "tier": "common", "contentHash": _paid_hash("common-2")},
		{"id": "paid-uncommon-1", "tier": "uncommon", "contentHash": _paid_hash("uncommon-1")},
		{"id": "paid-rare-1", "tier": "rare", "contentHash": _paid_hash("rare-1")},
		{"id": "paid-epic-1", "tier": "epic", "contentHash": _paid_hash("epic-1")},
		{"id": "paid-legendary-1", "tier": "legendary", "contentHash": _paid_hash("legendary-1")},
	])
	return entries


static func run(t) -> void:
	t.begin("leaderboards")
	_test_id_map(t)
	_test_free_edition(t)
	_test_mixed_edition_split(t)
	_test_submission_and_show(t)
	_test_play_games_backend(t)
	_test_play_games_ranking(t)
	_test_play_games_self_dedup(t)


static func _test_id_map(t) -> void:
	var backend = PlayGamesBackend.new()
	t.eq(backend.leaderboard_ids.size(), 10, "Play Games leaderboard ID map has ten boards")
	for board_set in LeaderboardService.BOARD_SETS:
		for tier in LeaderboardService.TIERS:
			var key: String = board_set + "_" + tier
			t.check(str(backend.leaderboard_ids.get(key, "")) != "", "leaderboard %s has Play Games ID" % key)


static func _test_free_edition(t) -> void:
	var catalog := FakeCatalog.new(_free_entries())
	var progression := FakeProgression.new()
	progression.scores = {
		"common-1": 1200,
		"common-2": 800,
		"uncommon-1": 1500,
		"legendary-1": 7356,
	}
	var backend := FakeLeaderboardBackend.new()
	var service = LeaderboardService.new(catalog, progression, backend)
	t.check(service.available_board_sets() == ["free", "paid"], "free edition exposes both Free and Paid boards")
	t.eq(service.cumulative_score("free", "common"), 2000, "Free Common sums free levels")
	t.eq(service.cumulative_score("paid", "common"), 0, "free edition has no Paid score to submit")
	t.eq(service.cumulative_score("free", "rare"), 0, "unsolved tier score is zero")
	t.eq(service.cumulative_score("free", "unknown"), 0, "unknown tier returns zero")
	t.eq(service.cumulative_score("unknown", "common"), 0, "unknown board set returns zero")
	t.eq(service.cumulative_scores("free").keys().size(), 5, "cumulative_scores returns five tiers")

	service.sync_to_backend()
	t.eq(backend.calls.size(), 3, "free sync submits only non-zero Free tiers")
	for call in backend.calls:
		var key: String = str((call as Dictionary).get("key", ""))
		t.check(key.begins_with("free_"), "free sync never submits Paid key (%s)" % key)
	t.check(service.show_leaderboard("free", "rare"), "Free leaderboard can be shown")
	t.eq(backend.shown[0], "free_rare", "show maps to Free Rare key")
	t.check(service.show_leaderboard("paid", "rare"), "free edition can view Paid leaderboard")
	t.eq(backend.shown[1], "paid_rare", "show maps to Paid Rare key")
	t.check(not service.show_leaderboard("free", "bogus"), "invalid tier cannot be shown")


static func _test_mixed_edition_split(t) -> void:
	var catalog := FakeCatalog.new(_mixed_entries())
	var progression := FakeProgression.new()
	progression.scores = {
		"common-1": 1200,
		"common-2": 800,
		"paid-common-1": 900,
		"paid-common-2": 1100,
		"uncommon-1": 1500,
		"paid-uncommon-1": 700,
		"legendary-1": 7356,
		"paid-legendary-1": 9999,
		"removed-level": 50000,
	}
	var backend := FakeLeaderboardBackend.new()
	var service = LeaderboardService.new(catalog, progression, backend)
	t.check(service.available_board_sets() == ["free", "paid"], "Galore catalog offers Free and Paid boards")
	t.eq(service.cumulative_score("free", "common"), 2000, "Free Common excludes paid-exclusive levels")
	t.eq(service.cumulative_score("paid", "common"), 4000, "Paid Common sums all levels (free + paid-exclusive)")
	t.eq(service.cumulative_score("free", "uncommon"), 1500, "Free Uncommon")
	t.eq(service.cumulative_score("paid", "uncommon"), 2200, "Paid Uncommon sums free + paid-exclusive")
	t.eq(service.cumulative_score("paid", "rare"), 0, "Paid Rare empty")
	t.eq(service.cumulative_score("free", "legendary"), 7356, "Free Legendary")
	t.eq(service.cumulative_score("paid", "legendary"), 17355, "Paid Legendary sums free + paid-exclusive")
	t.eq(service.tier_for_level("paid-epic-1"), "epic", "tier_for_level resolves catalog tier")
	t.eq(service.tier_for_level("missing"), "", "tier_for_level rejects unknown level")


static func _test_submission_and_show(t) -> void:
	var catalog := FakeCatalog.new(_mixed_entries())
	var progression := FakeProgression.new()
	var backend := FakeLeaderboardBackend.new()
	var service = LeaderboardService.new(catalog, progression, backend)
	service.sync_to_backend()
	t.eq(backend.calls.size(), 0, "fresh save submits no zero scores")

	progression.scores = {"common-1": 1200}
	service.on_level_won("common-1")
	t.eq(backend.calls.size(), 2, "free level win submits Free and Paid boards in Galore")
	t.eq(backend.calls[0].key, "free_common", "free win maps to Free Common key")
	t.eq(backend.calls[0].score, 1200, "free win submits cumulative Free Common total")
	t.eq(backend.calls[1].key, "paid_common", "free win also updates Paid Common in Galore")
	t.eq(backend.calls[1].score, 1200, "Paid Common includes free level score")
	service.on_level_won("common-1")
	t.eq(backend.calls.size(), 2, "unchanged cumulative total is not resubmitted")

	progression.scores["common-2"] = 900
	service.on_level_won("common-2")
	t.eq(backend.calls.size(), 4, "higher Free and Paid totals are submitted")
	t.eq(backend.calls[2].score, 2100, "submission updates Free cumulative total")
	t.eq(backend.calls[3].score, 2100, "submission updates Paid cumulative total")

	progression.scores["paid-common-1"] = 1500
	service.on_level_won("paid-common-1")
	t.eq(backend.calls.size(), 5, "paid-exclusive level win submits Paid board only")
	t.eq(backend.calls[4].key, "paid_common", "paid win maps to Paid Common key")
	t.eq(backend.calls[4].score, 3600, "Paid Common sums free + paid-exclusive score")
	service.on_level_won("missing")
	t.eq(backend.calls.size(), 5, "unknown level does not submit")

	progression.scores = {
		"common-1": 1200, "common-2": 900, "uncommon-1": 1500,
		"rare-1": 1700, "epic-1": 1900, "legendary-1": 4000,
		"paid-common-1": 1500, "paid-uncommon-1": 800,
		"paid-rare-1": 1000, "paid-epic-1": 1100, "paid-legendary-1": 1200,
	}
	service.sync_to_backend()
	t.eq(backend.calls.size(), 15, "startup sync resubmits all ten non-zero boards")
	var keys: Array[String] = []
	for i in range(5, backend.calls.size()):
		keys.append(str((backend.calls[i] as Dictionary).get("key", "")))
	var expected: Array[String] = [
		"free_common", "free_uncommon", "free_rare", "free_epic", "free_legendary",
		"paid_common", "paid_uncommon", "paid_rare", "paid_epic", "paid_legendary",
	]
	t.check(keys == expected, "startup sync submits boards in canonical order")

	t.check(service.show_leaderboard("paid", "epic"), "Paid Epic leaderboard can be shown")
	t.eq(backend.shown[0], "paid_epic", "show maps to Paid Epic key")
	t.check(service.show_leaderboard("free", "common"), "Free Common leaderboard can be shown")
	t.eq(backend.shown[1], "free_common", "show maps to Free Common key")
	t.check(not service.show_leaderboard("free", "bogus"), "invalid tier cannot be shown")
	t.check(not service.show_leaderboard("bogus", "common"), "invalid set cannot be shown")


static func _test_play_games_backend(t) -> void:
	var backend = PlayGamesBackend.new()
	var plugin := FakePlayGamesPlugin.new()
	backend._attach_plugin(plugin)
	t.eq(plugin.sign_in_calls, 1, "backend requests Play Games sign-in")
	backend.submit_score("free_common", 2100)
	backend.submit_score("free_common", 1500)
	backend.submit_score("paid_rare", 700)
	t.check(backend.show_leaderboard("paid_legendary"), "show leaderboard queues before auth")
	t.eq(plugin.sign_in_calls, 1, "queued leaderboard view does not re-prompt sign-in")
	t.eq(plugin.submitted.size(), 0, "scores wait for authentication")
	t.eq(plugin.shown_ids.size(), 0, "leaderboard view waits for authentication")
	plugin.userAuthenticated.emit(true)
	t.eq(plugin.submitted.size(), 2, "sign-in flushes queued leaderboard scores")
	var by_key: Dictionary = {}
	for item in plugin.submitted:
		var id: String = str((item as Dictionary).get("id", ""))
		t.check(id != "", "submitted score has mapped leaderboard ID")
		by_key[id] = int((item as Dictionary).get("score", 0))
	t.eq(int(by_key.get(str(backend.leaderboard_ids["free_common"]), 0)), 2100, "pending Free Common score keeps best")
	t.eq(int(by_key.get(str(backend.leaderboard_ids["paid_rare"]), 0)), 700, "pending Paid Rare score mapped")
	t.eq(plugin.shown_ids.size(), 1, "sign-in opens queued leaderboard")
	t.eq(plugin.shown_ids[0], str(backend.leaderboard_ids["paid_legendary"]), "queued show uses mapped leaderboard ID")
	backend.submit_score("paid_legendary", 9000)
	t.eq(plugin.submitted.size(), 3, "score after sign-in sent immediately")
	t.eq(plugin.submitted[2].id, str(backend.leaderboard_ids["paid_legendary"]), "immediate score uses mapped leaderboard ID")
	t.check(backend.show_leaderboard("free_epic"), "show after sign-in works immediately")
	t.eq(plugin.shown_ids.size(), 2, "immediate show called")
	t.eq(plugin.shown_ids[1], str(backend.leaderboard_ids["free_epic"]), "immediate show uses mapped leaderboard ID")


static func _test_play_games_ranking(t) -> void:
	var backend = PlayGamesBackend.new()
	var plugin := FakePlayGamesPlugin.new()
	backend._attach_plugin(plugin)
	t.check(backend.request_leaderboard_scores("free_common", true), "ranking request queues before sign-in")
	t.eq(plugin.sign_in_calls, 1, "ranking request before auth does not re-prompt sign-in")
	plugin.userAuthenticated.emit(true)
	t.eq(plugin.current_player_requests, 1, "authentication loads current player")
	t.eq(plugin.top_score_requests.size(), 1, "authentication loads queued top scores")
	t.eq(plugin.player_score_requests.size(), 1, "authentication loads queued player score")
	var req: Dictionary = plugin.top_score_requests[0]
	t.eq(int(req.get("time_span", -1)), 2, "top scores request all-time span")
	t.eq(int(req.get("collection", -1)), 0, "top scores request public collection")
	t.eq(int(req.get("max_results", 0)), 25, "top scores request 25 entries")
	t.check(bool(req.get("force_reload", false)), "queued ranking request preserves force reload")

	var common_id: String = str(backend.leaderboard_ids["free_common"])
	plugin.currentPlayerLoaded.emit(JSON.stringify({"playerId": "me", "displayName": "Tester"}))
	var top_json: String = JSON.stringify({
		"leaderboard": {"leaderboardId": common_id, "displayName": "Common (Free)"},
		"scores": [
			{
				"rank": 1, "displayRank": "1", "rawScore": 5000, "displayScore": "5,000",
				"scoreHolderDisplayName": "Rival", "scoreHolder": {"playerId": "other", "displayName": "Rival"},
			},
			{
				"rank": 2, "displayRank": "2", "rawScore": 4000, "displayScore": "4,000",
				"scoreHolderDisplayName": "Tester", "scoreHolder": {"playerId": "me", "displayName": "Tester"},
			},
		],
	})
	plugin.topScoresLoaded.emit(common_id, top_json)
	plugin.scoreLoaded.emit(common_id, JSON.stringify({
		"rank": 2, "displayRank": "2", "rawScore": 4000, "displayScore": "4,000",
		"scoreHolderDisplayName": "Tester", "scoreHolder": {"playerId": "me", "displayName": "Tester"},
	}))
	var state: Dictionary = backend.get_leaderboard_scores("free_common")
	t.eq(str(state.get("status", "")), "ready", "ranking state becomes ready after load")
	t.eq((state.get("entries", []) as Array).size(), 2, "both ranking entries returned")
	t.check(bool(((state.get("entries", []) as Array)[1] as Dictionary).get("is_self", false)), "current player row marked self")
	t.check(not bool(((state.get("entries", []) as Array)[0] as Dictionary).get("is_self", true)), "other player row not self")

	# When the top list omits the player, own score is pinned on top.
	plugin.topScoresLoaded.emit(common_id, JSON.stringify({
		"leaderboard": {"leaderboardId": common_id, "displayName": "Common (Free)"},
		"scores": [
			{
				"rank": 1, "displayRank": "1", "rawScore": 5000, "displayScore": "5,000",
				"scoreHolderDisplayName": "Rival", "scoreHolder": {"playerId": "other", "displayName": "Rival"},
			},
		],
	}))
	state = backend.get_leaderboard_scores("free_common")
	var entries: Array = state.get("entries", [])
	t.eq(entries.size(), 2, "pinned self row added when top list omits player")
	t.check(bool((entries[0] as Dictionary).get("is_self", false)), "pinned self row sits on top")
	t.check(bool((entries[0] as Dictionary).get("pinned_self", false)), "pinned self row flagged")
	t.eq(str((entries[0] as Dictionary).get("name", "")), "Tester", "pinned self row uses player display name")
	t.eq(int((entries[0] as Dictionary).get("score", 0)), 4000, "pinned self row uses Play Games score")

	# Immediate reload after auth calls plugin directly.
	backend.request_leaderboard_scores("free_common", false)
	t.eq(plugin.top_score_requests.size(), 2, "authenticated reload requests top scores immediately")
	t.eq(plugin.player_score_requests.size(), 2, "authenticated reload requests player score immediately")

	# After a failed/cancelled startup sign-in, leaderboard requests only make a
	# silent isAuthenticated() check and never trigger another sign-in prompt.
	var failed_backend = PlayGamesBackend.new()
	var failed_plugin := FakePlayGamesPlugin.new()
	failed_backend._attach_plugin(failed_plugin)
	failed_plugin.userAuthenticated.emit(false)
	failed_backend.request_leaderboard_scores("free_common", true)
	t.eq(failed_plugin.sign_in_calls, 1, "leaderboard request after failed sign-in does not prompt again")
	t.eq(failed_plugin.is_authenticated_calls, 1, "leaderboard request after failed sign-in performs silent auth check")
	failed_plugin.userAuthenticated.emit(false)
	t.eq(str(failed_backend.get_leaderboard_scores("free_common").get("status", "")), "error", "silent auth failure marks ranking error for local fallback")
	failed_backend.request_leaderboard_scores("free_common", true)
	t.eq(failed_plugin.sign_in_calls, 1, "subsequent leaderboard tier change still does not prompt sign-in")
	t.eq(failed_plugin.is_authenticated_calls, 2, "subsequent tier change uses another silent auth check")
	failed_plugin.userAuthenticated.emit(false)
	t.eq(str(failed_backend.get_leaderboard_scores("free_common").get("status", "")), "error", "signed-out ranking keeps local fallback status")
	t.eq(failed_plugin.top_score_requests.size(), 0, "signed-out ranking never requests Play Games scores")

	var no_plugin = PlayGamesBackend.new()
	t.check(not no_plugin.request_leaderboard_scores("free_common"), "desktop/no-plugin ranking request returns false")
	t.eq(str(no_plugin.get_leaderboard_scores("free_common").get("status", "")), "unavailable", "no-plugin ranking marks unavailable")


static func _test_play_games_self_dedup(t) -> void:
	# Play Games may report different player-id formats for the current player
	# profile, top-score holder and player score. The top-list self entry must
	# still be recognised by display name / rank+score so the pinned self score
	# is not added as a duplicate row.
	var backend = PlayGamesBackend.new()
	var plugin := FakePlayGamesPlugin.new()
	backend._attach_plugin(plugin)
	plugin.userAuthenticated.emit(true)
	var common_id: String = str(backend.leaderboard_ids["free_common"])
	plugin.topScoresLoaded.emit(common_id, JSON.stringify({
		"leaderboard": {"leaderboardId": common_id, "displayName": "Common (Free)"},
		"scores": [
			{
				"rank": 1, "displayRank": "1", "rawScore": 5000, "displayScore": "5,000",
				"scoreHolderDisplayName": "Rival", "scoreHolder": {"playerId": "other", "displayName": "Rival"},
			},
			{
				"rank": 2, "displayRank": "2", "rawScore": 4000, "displayScore": "4,000",
				"scoreHolderDisplayName": "Tester", "scoreHolder": {"playerId": "perapp-self", "displayName": "Tester"},
			},
		],
	}))
	plugin.currentPlayerLoaded.emit(JSON.stringify({"playerId": "global-self", "displayName": "Tester"}))
	plugin.scoreLoaded.emit(common_id, JSON.stringify({
		"rank": 2, "displayRank": "2", "rawScore": 4000, "displayScore": "4,000",
		"scoreHolderDisplayName": "Tester", "scoreHolder": {"playerId": "perapp-self", "displayName": "Tester"},
	}))
	var state: Dictionary = backend.get_leaderboard_scores("free_common")
	var entries: Array = state.get("entries", [])
	t.eq(entries.size(), 2, "mismatched Play Games player-id formats do not duplicate self row")
	var self_count: int = 0
	for raw in entries:
		if bool((raw as Dictionary).get("is_self", false)):
			self_count += 1
			t.check(not bool((raw as Dictionary).get("pinned_self", false)), "matched top-list self row is not pinned again")
			t.eq(str((raw as Dictionary).get("name", "")), "Tester", "matched self row keeps Play Games handle")
	t.eq(self_count, 1, "exactly one Play Games self row is marked")

	# Top scores arriving before the self score/current player must not create a
	# duplicate once the remaining profile data arrives.
	var late_backend = PlayGamesBackend.new()
	var late_plugin := FakePlayGamesPlugin.new()
	late_backend._attach_plugin(late_plugin)
	late_plugin.userAuthenticated.emit(true)
	late_plugin.topScoresLoaded.emit(common_id, JSON.stringify({
		"leaderboard": {"leaderboardId": common_id, "displayName": "Common (Free)"},
		"scores": [
			{
				"rank": 1, "displayRank": "1", "rawScore": 5000, "displayScore": "5,000",
				"scoreHolderDisplayName": "Tester", "scoreHolder": {"playerId": "perapp-self", "displayName": "Tester"},
			},
		],
	}))
	late_plugin.currentPlayerLoaded.emit(JSON.stringify({"playerId": "global-self", "displayName": "Tester"}))
	late_plugin.scoreLoaded.emit(common_id, JSON.stringify({
		"rank": 1, "displayRank": "1", "rawScore": 5000, "displayScore": "5,000",
		"scoreHolderDisplayName": "Tester", "scoreHolder": {"playerId": "perapp-self", "displayName": "Tester"},
	}))
	var late_state: Dictionary = late_backend.get_leaderboard_scores("free_common")
	var late_entries: Array = late_state.get("entries", [])
	t.eq(late_entries.size(), 1, "late self profile does not duplicate existing top-list self entry")
	t.check(bool((late_entries[0] as Dictionary).get("is_self", false)), "late self profile still marks top-list row as self")
