extends RefCounted
## Stored-solution runtime tests: vehicle_indices_v1 validator replay,
## solution-set early doom, Frank hint lookup, allWinnable fast path and demo
## witness stepping without recomputing the exact solver.

const LevelDef = preload("res://src/core/level_def.gd")
const GameState = preload("res://src/core/game_state.gd")
const Rules = preload("res://src/core/rules.gd")
const Core = preload("res://src/core/core.gd")
const Validator = preload("res://src/core/validator.gd")
const StoredSolutions = preload("res://src/core/stored_solutions.gd")
const Helpers = preload("res://tests/helpers.gd")


static func _stored_early_doom_data() -> Dictionary:
	var data: Dictionary = Helpers.early_doom_data()
	data["solver"] = {
		"solvedWithRulesVersion": 2,
		"winnable": true,
		"witness": ["B", "C", "A"],
		"solutionCount": "1",
		"solutionCountCapped": false,
		"metrics": {
			"legalFirstMoves": 2,
			"winningFirstMoves": 1,
			"losingFirstMoves": 1,
			"reachableStates": 7,
			"winningStates": 4,
			"losingStates": 3,
			"decisionStates": 3,
			"forcedStates": 3,
			"trapStates": 2,
			"autoFinishStates": 1,
			"maxSolutionDepth": 3,
		},
		"allWinnable": false,
		"solutionFormat": "vehicle_indices_v1",
		"solutions": [[1, 2, 0]],
	}
	return data


static func _stored_example_data(all_winnable: bool, capped: bool) -> Dictionary:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Helpers.EXAMPLE_PATH))
	var data: Dictionary = raw.duplicate(true)
	var meta: Dictionary = data["solver"]
	meta["solutionFormat"] = "vehicle_indices_v1"
	meta["allWinnable"] = all_winnable
	meta["solutions"] = [] if capped else [[0, 1, 2, 3]]
	meta["solutionCountCapped"] = capped
	if capped:
		meta["solutionCount"] = "2"
	data["solver"] = meta
	return data


static func _no_hash_opts() -> Dictionary:
	return {
		"verify_hash": false,
		"require_hash": false,
		"enforce_content_bounds": false,
	}


static func run(t) -> void:
	t.begin("stored_solutions")
	var caps: Dictionary = Helpers.load_capacities()

	# --- Validator: stored format replay + shape checks ---
	var ed_data: Dictionary = _stored_early_doom_data()
	var ed_val: Dictionary = Validator.validate_dict(ed_data, {}, _no_hash_opts())
	t.check(bool(ed_val["ok"]), "stored non-allWinnable level validates: " + str(ed_val["errors"]))
	if bool(ed_val["ok"]):
		var ed_level = ed_val["level"]
		t.check(StoredSolutions.has_stored(ed_level), "stored level detected by runtime")
		t.check(not StoredSolutions.is_all_winnable(ed_level), "stored early-doom level not allWinnable")

		var ed = ed_level
		var initial = Core.initial_state(ed)
		var tracker: Dictionary = StoredSolutions.new_tracker(ed)
		var hint: Dictionary = StoredSolutions.next_winning_action(ed, initial, tracker)
		t.check(bool(hint.get("ok", false)), "stored Frank hint initial ok")
		t.eq(str(hint.get("vehicle_id", "")), "B", "stored Frank hint picks winning sequence first move B")
		var bad = Core.apply_action(ed, initial, "A", {"solution_tracker": tracker})
		t.check(bad.ok, "bad stored move accepted")
		t.eq(bad.outcome, GameState.OUTCOME_DOOMED_LOSS, "stored tracker detects early doom on A")
		t.check(not StoredSolutions.tracker_is_winnable(tracker), "stored tracker node drops to null after losing move")
		var bad_no_tracker = Core.apply_action(ed, initial, "A")
		t.eq(bad_no_tracker.outcome, GameState.OUTCOME_DOOMED_LOSS, "stored stateless fallback detects early doom on A")

		# Winning path with tracker reaches win and emits no doom.
		tracker = StoredSolutions.new_tracker(ed)
		var st = initial
		t.eq(StoredSolutions.next_witness_step(ed, st), "B", "stored demo witness starts B")
		for expected_vid in ["B", "C", "A"]:
			var res = Core.apply_action(ed, st, expected_vid, {
				"solution_tracker": tracker,
				"auto_finish": false,
			})
			t.check(res.ok, "stored winning path dispatch %s ok" % expected_vid)
			st = res.state_after
		t.check(st.is_won(), "stored winning path reaches WON")
		t.eq(st.outcome, GameState.OUTCOME_WIN, "stored winning path outcome WIN")

		# State-map fallback for direct Core calls without tracker.
		var raw_bad = Core.apply_action(ed, initial, "A", {"early_doom": false})
		t.eq(raw_bad.outcome, GameState.OUTCOME_ONGOING, "raw bad move ongoing without shortcuts")
		t.eq(Core.evaluate_outcome(ed, raw_bad.state_after), GameState.OUTCOME_DOOMED_LOSS, "stateless Core outcome uses stored solution set")
		var dead_hint: Dictionary = StoredSolutions.next_winning_action(ed, raw_bad.state_after)
		t.check(not bool(dead_hint.get("ok", true)), "stateless stored Frank hint absent on doomed state")
		t.eq(str(dead_hint.get("reason", "")), "not_winnable", "stateless stored Frank reason not_winnable")

		# Interrupted demo witness stepping follows action_count.
		var step1 = Core.apply_action(ed, initial, "B", {"auto_finish": false, "early_doom": false})
		t.eq(StoredSolutions.next_witness_step(ed, step1.state_after), "C", "stored demo witness advances with action_count")

	# allWinnable fast path: capped omitted solutions, witness + flag suffice.
	var ex_capped: Dictionary = _stored_example_data(true, true)
	var ex_val: Dictionary = Validator.validate_dict(ex_capped, caps, {})
	t.check(bool(ex_val["ok"]), "capped allWinnable stored level validates: " + str(ex_val["errors"]))
	if bool(ex_val["ok"]):
		var ex = ex_val["level"]
		t.check(StoredSolutions.is_all_winnable(ex), "allWinnable flag parsed")
		t.check((ex.solver_metadata.get("solutions", []) as Array).is_empty(), "capped allWinnable omits solution list")
		var init_ex = Core.initial_state(ex)
		var h: Dictionary = StoredSolutions.next_winning_action(ex, init_ex, StoredSolutions.new_tracker(ex))
		t.check(bool(h.get("ok", false)), "allWinnable Frank hint returns a legal move")
		var legal_ids: Array[String] = Rules.legal_actions(ex, init_ex)
		t.check(legal_ids.has(str(h.get("vehicle_id", ""))), "allWinnable Frank hint is legal")
		var r_ok = Core.apply_action(ex, Core.initial_state(ex), str(h.get("vehicle_id", "")), {
			"solution_tracker": StoredSolutions.new_tracker(ex),
			"auto_finish": false,
		})
		t.check(r_ok.ok, "allWinnable hinted dispatch accepted")
		t.check(r_ok.outcome != GameState.OUTCOME_DOOMED_LOSS, "allWinnable never early-dooms on winning move")
		t.check(StoredSolutions.is_winnable(ex, r_ok.state_after), "allWinnable state is always winnable")

	# allWinnable may omit the solution list even when solutionCountCapped=false.
	var ex_uncapped: Dictionary = _stored_example_data(true, false)
	ex_uncapped["solver"]["solutions"] = []
	ex_uncapped["solver"]["solutionCount"] = "24"
	var eu_val: Dictionary = Validator.validate_dict(ex_uncapped, caps, {})
	t.check(bool(eu_val["ok"]), "uncapped allWinnable stored level validates without solution list: " + str(eu_val["errors"]))
	if bool(eu_val["ok"]):
		var eu = eu_val["level"]
		var eu_init = Core.initial_state(eu)
		var eu_hint: Dictionary = StoredSolutions.next_winning_action(eu, eu_init, StoredSolutions.new_tracker(eu))
		t.check(bool(eu_hint.get("ok", false)), "omitted-list allWinnable Frank hint returns a legal move")
		t.check(Rules.legal_actions(eu, eu_init).has(str(eu_hint.get("vehicle_id", ""))), "omitted-list allWinnable hint is legal")

	# --- Stored-format rejection paths ---
	var capped_non_all: Dictionary = ed_data.duplicate(true)
	capped_non_all["solver"]["solutionCountCapped"] = true
	capped_non_all["solver"]["solutions"] = []
	capped_non_all["solver"]["solutionCount"] = "2"
	var cna_val: Dictionary = Validator.validate_dict(capped_non_all, {}, _no_hash_opts())
	t.check(not bool(cna_val["ok"]), "rejects capped non-allWinnable stored level")

	var illegal_seq: Dictionary = ed_data.duplicate(true)
	illegal_seq["solver"]["solutions"] = [[1, 0, 2]]
	var ill_val: Dictionary = Validator.validate_dict(illegal_seq, {}, _no_hash_opts())
	t.check(not bool(ill_val["ok"]), "rejects illegal stored solution sequence")

	var dup_seq: Dictionary = ed_data.duplicate(true)
	dup_seq["solver"]["solutions"] = [[1, 2, 0], [1, 2, 0]]
	dup_seq["solver"]["solutionCount"] = "2"
	var dup_val: Dictionary = Validator.validate_dict(dup_seq, {}, _no_hash_opts())
	t.check(not bool(dup_val["ok"]), "rejects duplicate stored solution sequence")

	var empty_non_all: Dictionary = ed_data.duplicate(true)
	empty_non_all["solver"]["solutions"] = []
	empty_non_all["solver"]["solutionCount"] = "0"
	var ena_val: Dictionary = Validator.validate_dict(empty_non_all, {}, _no_hash_opts())
	t.check(not bool(ena_val["ok"]), "rejects non-allWinnable level without complete solution list")

	var inconsistent_all: Dictionary = ed_data.duplicate(true)
	inconsistent_all["solver"]["allWinnable"] = true
	var inc_val: Dictionary = Validator.validate_dict(inconsistent_all, {}, _no_hash_opts())
	t.check(not bool(inc_val["ok"]), "rejects allWinnable inconsistent with losing metrics")

	var bad_format: Dictionary = ed_data.duplicate(true)
	bad_format["solver"]["solutionFormat"] = "vehicle_indices_v2"
	var bf_val: Dictionary = Validator.validate_dict(bad_format, {}, _no_hash_opts())
	t.check(not bool(bf_val["ok"]), "rejects unknown stored solutionFormat")
