extends RefCounted
## Cumulative tier leaderboard service and Play Games leaderboard backend tests.

const LeaderboardService = preload("res://src/app/leaderboard_service.gd")
const PlayGamesBackend = preload("res://src/app/play_games_backend.gd")


class FakePlayGamesPlugin extends RefCounted:
	signal userAuthenticated(is_authenticated: bool)

	var submitted: Array = []
	var sign_in_calls: int = 0

	func signIn() -> void:
		sign_in_calls += 1

	func submitScore(leaderboard_id: String, score: int) -> void:
		submitted.append({"id": leaderboard_id, "score": score})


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

	func submit_score(tier: String, score: int) -> void:
		calls.append({"tier": tier, "score": score})


static func run(t) -> void:
	t.begin("leaderboards")
	_test_id_map(t)
	_test_cumulative_scores(t)
	_test_submission_triggers(t)
	_test_play_games_backend(t)


static func _catalog() -> FakeCatalog:
	return FakeCatalog.new([
		{"id": "common-1", "tier": "common"},
		{"id": "common-2", "tier": "common"},
		{"id": "uncommon-1", "tier": "uncommon"},
		{"id": "rare-1", "tier": "rare"},
		{"id": "epic-1", "tier": "epic"},
		{"id": "legendary-1", "tier": "legendary"},
	])


static func _test_id_map(t) -> void:
	var backend = PlayGamesBackend.new()
	t.eq(backend.leaderboard_ids.size(), 5, "Play Games leaderboard ID map has five tiers")
	for tier in LeaderboardService.TIERS:
		t.check(str(backend.leaderboard_ids.get(tier, "")) != "", "leaderboard %s has Play Games ID" % tier)


static func _test_cumulative_scores(t) -> void:
	var catalog := _catalog()
	var progression := FakeProgression.new()
	progression.scores = {
		"common-1": 1200,
		"common-2": 800,
		"uncommon-1": 1500,
		"legendary-1": 7356,
		# Not in the active catalog: removed/renumbered-away record must not count.
		"removed-level": 9999,
	}
	var service = LeaderboardService.new(catalog, progression, FakeLeaderboardBackend.new())
	t.eq(service.cumulative_score("common"), 2000, "Common cumulative score sums active tier levels")
	t.eq(service.cumulative_score("uncommon"), 1500, "Uncommon cumulative score")
	t.eq(service.cumulative_score("rare"), 0, "unsolved tier score is zero")
	t.eq(service.cumulative_score("legendary"), 7356, "Legendary cumulative score")
	t.eq(service.cumulative_score("unknown"), 0, "unknown tier returns zero")
	var all: Dictionary = service.cumulative_scores()
	t.eq(all.keys().size(), 5, "cumulative_scores returns all five tiers")
	t.eq(service.tier_for_level("epic-1"), "epic", "tier_for_level resolves catalog tier")
	t.eq(service.tier_for_level("missing"), "", "tier_for_level rejects unknown level")


static func _test_submission_triggers(t) -> void:
	var catalog := _catalog()
	var progression := FakeProgression.new()
	var backend := FakeLeaderboardBackend.new()
	var service = LeaderboardService.new(catalog, progression, backend)
	service.sync_to_backend()
	t.eq(backend.calls.size(), 0, "fresh save submits no zero scores")

	progression.scores = {"common-1": 1200}
	service.on_level_won("common-1")
	t.eq(backend.calls.size(), 1, "level win submits winning tier")
	t.eq(backend.calls[0].tier, "common", "win submits Common leaderboard")
	t.eq(backend.calls[0].score, 1200, "win submits cumulative tier total")
	service.on_level_won("common-1")
	t.eq(backend.calls.size(), 1, "unchanged cumulative total is not resubmitted")

	progression.scores["common-2"] = 900
	service.on_level_won("common-2")
	t.eq(backend.calls.size(), 2, "higher cumulative total is submitted")
	t.eq(backend.calls[1].score, 2100, "submission updates cumulative total")
	progression.scores["legendary-1"] = 4000
	service.on_level_won("legendary-1")
	t.eq(backend.calls.size(), 3, "other tier submits independently")
	t.eq(backend.calls[2].tier, "legendary", "Legendary leaderboard used for legendary win")
	service.on_level_won("missing")
	t.eq(backend.calls.size(), 3, "unknown level does not submit")

	progression.scores["uncommon-1"] = 1500
	progression.scores["rare-1"] = 1700
	progression.scores["epic-1"] = 1900
	service.sync_to_backend()
	t.eq(backend.calls.size(), 8, "startup sync resubmits all non-zero tier totals")
	var tiers: Array = []
	for call in backend.calls.slice(3):
		tiers.append(call.tier)
	t.check(tiers == LeaderboardService.TIERS, "startup sync submits tiers in canonical order")


static func _test_play_games_backend(t) -> void:
	var backend = PlayGamesBackend.new()
	var plugin := FakePlayGamesPlugin.new()
	backend._attach_plugin(plugin)
	t.eq(plugin.sign_in_calls, 1, "backend requests Play Games sign-in")
	backend.submit_score("common", 2100)
	backend.submit_score("common", 1500)
	backend.submit_score("rare", 700)
	t.eq(plugin.submitted.size(), 0, "scores wait for authentication")
	plugin.userAuthenticated.emit(true)
	t.eq(plugin.submitted.size(), 2, "sign-in flushes queued leaderboard scores")
	var by_tier: Dictionary = {}
	for item in plugin.submitted:
		t.check(item.id != "", "submitted score has mapped leaderboard ID")
		by_tier[item.id] = int(item.score)
	t.eq(int(by_tier.get(str(backend.leaderboard_ids["common"]), 0)), 2100, "pending Common score keeps best")
	t.eq(int(by_tier.get(str(backend.leaderboard_ids["rare"]), 0)), 700, "pending Rare score mapped")
	backend.submit_score("legendary", 9000)
	t.eq(plugin.submitted.size(), 3, "score after sign-in sent immediately")
	t.eq(plugin.submitted[2].id, str(backend.leaderboard_ids["legendary"]), "immediate score uses mapped leaderboard ID")
