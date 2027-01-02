extends RefCounted
## Scoring tests: final scoring (scoreVersion 3), hint/clean score ranking,
## Frank quip table rotation and score-version save resets.

const Scoring = preload("res://src/app/scoring.gd")
const SaveStore = preload("res://src/app/save_store.gd")
const FrankQuips = preload("res://src/app/frank_quips.gd")


static func _remove(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = abs_path + str(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


static func run(t) -> void:
	t.begin("scoring")
	t.eq(Scoring.SCORE_VERSION, 3, "scoreVersion 3")
	t.eq(Scoring.base_score_from_metrics({}), 1000, "empty metrics use base floor")
	t.eq(Scoring.base_score_from_metrics({"winningStates": 0, "losingStates": 0}), 1000, "zero metrics use base floor")
	var ui_metrics: Dictionary = {
		"legalFirstMoves": 3, "winningFirstMoves": 3, "losingFirstMoves": 0,
		"reachableStates": 85, "winningStates": 42, "losingStates": 43,
		"decisionStates": 41, "forcedStates": 19, "trapStates": 27,
		"autoFinishStates": 1, "maxSolutionDepth": 6,
	}
	t.eq(Scoring.base_score_from_metrics(ui_metrics), 4712, "composite score combines trap/critical/search/layout")
	var epic_metrics: Dictionary = {
		"legalFirstMoves": 3, "winningFirstMoves": 3, "losingFirstMoves": 0,
		"reachableStates": 1541, "winningStates": 150, "losingStates": 1391,
		"decisionStates": 149, "forcedStates": 113, "trapStates": 76,
		"autoFinishStates": 33, "maxSolutionDepth": 12,
	}
	t.eq(Scoring.base_score_from_metrics(epic_metrics), 4547, "dense trap/critical level scores in epic range")
	var trap_heavy: Dictionary = {
		"legalFirstMoves": 2, "winningFirstMoves": 1, "losingFirstMoves": 1,
		"reachableStates": 2000, "winningStates": 500, "losingStates": 1500,
		"decisionStates": 200, "forcedStates": 120, "trapStates": 100,
		"autoFinishStates": 10, "maxSolutionDepth": 12,
	}
	t.eq(Scoring.base_score_from_metrics(trap_heavy), 5547, "early trap + high critical density raises score")
	var trivial_metrics: Dictionary = {
		"legalFirstMoves": 4, "winningFirstMoves": 4, "losingFirstMoves": 0,
		"reachableStates": 100, "winningStates": 100, "losingStates": 0,
		"decisionStates": 90, "forcedStates": 10, "trapStates": 0,
		"autoFinishStates": 80, "maxSolutionDepth": 8,
	}
	t.eq(Scoring.base_score_from_metrics(trivial_metrics), 100, "auto-finish trivial level floors at minimum score")
	var huge_metrics: Dictionary = {
		"legalFirstMoves": 1000000000, "winningFirstMoves": 1, "losingFirstMoves": 999999999,
		"reachableStates": 1000000001, "winningStates": 1, "losingStates": 1000000000,
		"decisionStates": 1000000000, "forcedStates": 1000000000, "trapStates": 1000000000,
		"autoFinishStates": 0, "maxSolutionDepth": 1000,
	}
	t.eq(Scoring.base_score_from_metrics(huge_metrics), 9100, "huge search/trap metrics stay on bounded scale")

	var fast: Dictionary = Scoring.compute_values(7356, 0, 0)
	t.eq(int(fast["baseScore"]), 7356, "compute base")
	t.eq(int(fast["timeLoss"]), 0, "no time loss at zero elapsed")
	t.eq(int(fast["cleanScore"]), 7356, "clean equals base at zero elapsed")
	t.eq(int(fast["finalScore"]), 7356, "clean final")
	t.check(not bool(fast["assisted"]), "zero calls not assisted")

	var one_hint: Dictionary = Scoring.compute_values(7356, 0, 1)
	t.eq(int(one_hint["hintCalls"]), 1, "one hint call")
	t.eq(int(one_hint["hintPenalty"]), 735, "10% of clean score floored (7356 -> 735)")
	t.eq(int(one_hint["hintTotalPenalty"]), 735, "single hint total penalty")
	t.eq(int(one_hint["finalScore"]), 6621, "one hint final score")
	t.check(bool(one_hint["assisted"]), "hint marks assisted")

	var many_hints: Dictionary = Scoring.compute_values(7356, 0, 6)
	t.eq(int(many_hints["hintPenalty"]), 735, "hint step stays fixed at 10% of clean score")
	t.eq(int(many_hints["finalScore"]), 7356 - 6 * 735, "linear hint penalty per call")
	var capped_hints: Dictionary = Scoring.compute_values(7356, 0, 20)
	t.eq(int(capped_hints["finalScore"]), 0, "hint final score floors at zero")

	var slow: Dictionary = Scoring.compute_values(2000, 5000 * 1000, 0)
	t.eq(int(slow["elapsedSeconds"]), 5000, "elapsed whole seconds floor")
	t.eq(int(slow["timeLoss"]), 200, "time loss capped at 10% of base score")
	t.eq(int(slow["cleanScore"]), 1800, "clean score after capped time loss")

	var partial_ms: Dictionary = Scoring.compute_values(2000, 1999, 0)
	t.eq(int(partial_ms["elapsedSeconds"]), 1, "elapsed floors milliseconds to seconds")
	t.eq(int(partial_ms["cleanScore"]), 1999, "1 second deduction")
	var timed_hint: Dictionary = Scoring.compute_values(2000, 3000, 2)
	t.eq(int(timed_hint["cleanScore"]), 1997, "clean after 3s wait")
	t.eq(int(timed_hint["hintPenalty"]), 199, "hint penalty uses clean score (floor 199.7)")
	t.eq(int(timed_hint["finalScore"]), 1997 - 2 * 199, "final combines time loss and hint penalty")

	# Frank quip table: non-empty, rotating, localized fallback, reset.
	var quips = FrankQuips.new()
	t.check(quips.count() >= 5, "Frank quip table has multiple entries")
	var q1: String = quips.next_quip()
	var q2: String = quips.next_quip()
	t.check(q1 != "" and q2 != "", "Frank quips non-empty")
	t.check(q1 != q2, "Frank quips rotate")
	quips.reset_rotation()
	t.eq(quips.next_quip(), q1, "Frank quip rotation can reset")
	t.eq(quips.billboard_text(), "Better Call Frank", "Frank billboard text loaded")
	quips._billboard = {}
	t.eq(quips.billboard_text(), "Better Call Frank", "Frank billboard text fallback")
	var missing = FrankQuips.new("res://data/i18n/does-not-exist.json")
	t.eq(missing.count(), 0, "missing quip file yields no quips without crashing")
	t.eq(missing.billboard_text(), "Better Call Frank", "missing quip file still has billboard fallback")
	t.eq(quips.count(), 7, "Frank quip table has current seven quips")
	t.eq(quips.key_at(2), "frank_quip_03", "current quip keys include 01/02/03")
	t.eq(quips.key_at(6), "frank_quip_08", "current quip keys include 08 and omit 07")
	var quips_de = FrankQuips.new(FrankQuips.DEFAULT_PATH, "de")
	t.eq(quips_de.quip_at(0), "Ich bin gerade etwas beschäftigt.", "German Frank quip translation loaded")
	t.eq(quips_de.quip_at(2), "Du Glückspilz hast mich zwischen zwei Möhren erwischt.", "German current between-carrots quip translation loaded")
	t.eq(quips_de.billboard_text("de"), "Besser ruf Frank an", "German billboard translation loaded")
	var quips_es = FrankQuips.new(FrankQuips.DEFAULT_PATH, "es")
	t.eq(quips_es.quip_at(0), "Estoy algo ocupado.", "Spanish Frank quip translation loaded")
	t.eq(quips_es.quip_at(5), "Averígualo tú, becario.", "Spanish current intern quip translation loaded")
	t.eq(quips_es.billboard_text("es"), "Mejor llama a Frank", "Spanish billboard translation loaded")

	# Clean scores rank above hinted scores even if a hinted run scores higher raw.
	var base: String = "user://test_scoring_rank_%d" % OS.get_process_id()
	var path: String = base + ".json"
	_remove(path)
	var store = SaveStore.new(path)
	store.load_save()
	var hinted_only: Dictionary = store.record_win("rank-level", 3000, 2, 2, true)
	t.eq(int(hinted_only["bestHintedScore"]), 3000, "hinted best stored")
	t.eq(int(hinted_only["bestScore"]), 3000, "hinted-only headline best is hinted score")
	var clean_after: Dictionary = store.record_win("rank-level", 2000, 2, 2, false)
	t.eq(int(clean_after["bestCleanScore"]), 2000, "clean best stored")
	t.eq(int(clean_after["bestHintedScore"]), 3000, "hinted best preserved")
	t.eq(int(clean_after["bestScore"]), 2000, "headline best prefers clean over raw higher hinted")
	var hinted_lower: Dictionary = store.record_win("rank-level", 1500, 2, 2, true)
	t.eq(int(hinted_lower["bestScore"]), 2000, "lower hinted score keeps clean headline")
	# scoreVersion change resets incomparable bests.
	var versioned: Dictionary = store.record_win("rank-level", 1000, 2, 3, false)
	t.eq(int(versioned["bestScore"]), 1000, "scoreVersion change resets bestScore")
	t.eq(int(versioned["bestCleanScore"]), 1000, "scoreVersion change resets clean best")
	t.check(versioned["bestHintedScore"] == null, "scoreVersion change clears hinted best")
	_remove(path)
