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
const ProofBuilder = preload("res://tools/proof_builder.gd")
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


static func _stored_losing_early_doom_data(capped: bool = false) -> Dictionary:
	var data: Dictionary = Helpers.early_doom_data()
	data["solver"] = {
		"solvedWithRulesVersion": 2,
		"winnable": true,
		"witness": ["B", "C", "A"],
		"solutionCount": "1",
		"solutionCountCapped": capped,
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
		"solutionFormat": "losing_indices_v1",
		"solutions": [[0], [1, 0]],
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

	# --- Losing-condition format (losing_indices_v1) ---
	var ld_data: Dictionary = _stored_losing_early_doom_data(false)
	var ld_val: Dictionary = Validator.validate_dict(ld_data, {}, _no_hash_opts())
	t.check(bool(ld_val["ok"]), "losing-condition stored level validates: " + str(ld_val["errors"]))
	if bool(ld_val["ok"]):
		var ld = ld_val["level"]
		t.check(StoredSolutions.has_stored(ld), "losing-format level detected by runtime")
		t.check(StoredSolutions.is_losing_format(ld), "losing-format flag detected")
		var ld_init = Core.initial_state(ld)
		var ld_tracker: Dictionary = StoredSolutions.new_tracker(ld)
		t.check(StoredSolutions.tracker_is_winnable(ld_tracker), "losing tracker root is winnable")
		var ld_hint: Dictionary = StoredSolutions.next_winning_action(ld, ld_init, ld_tracker)
		t.check(bool(ld_hint.get("ok", false)), "losing-format Frank hint initial ok")
		t.eq(str(ld_hint.get("vehicle_id", "")), "B", "losing-format hint avoids losing condition A")
		var ld_bad = Core.apply_action(ld, ld_init, "A", {"solution_tracker": ld_tracker})
		t.check(ld_bad.ok, "losing-format bad move accepted")
		t.eq(ld_bad.outcome, GameState.OUTCOME_DOOMED_LOSS, "losing-format tracker detects early doom on A")
		t.check(not StoredSolutions.tracker_is_winnable(ld_tracker), "losing tracker terminal leaf is not winnable")
		# B is still an internal prefix of losing condition [1, 0]: winnable,
		# but the hint must avoid A and choose C.
		ld_tracker = StoredSolutions.new_tracker(ld)
		var ld_b = Core.apply_action(ld, ld_init, "B", {
			"solution_tracker": ld_tracker,
			"auto_finish": false,
		})
		t.check(ld_b.ok, "losing-format winning move B accepted")
		t.check(StoredSolutions.tracker_is_winnable(ld_tracker), "losing tracker internal node is winnable")
		var ld_any_hint: Dictionary = StoredSolutions.next_winning_action(ld, ld_b.state_after, ld_tracker)
		t.check(bool(ld_any_hint.get("ok", false)), "losing tracker internal-node hint returns a legal move")
		t.eq(str(ld_any_hint.get("vehicle_id", "")), "C", "losing tracker hint skips losing continuation A")
		# Off-trie history (B then C) is safe forever.
		var ld_bc = Core.apply_action(ld, ld_b.state_after, "C", {
			"solution_tracker": ld_tracker,
			"auto_finish": false,
		})
		t.check(ld_bc.ok and StoredSolutions.tracker_is_winnable(ld_tracker), "losing tracker off-trie becomes safe")
		var ld_any_hint2: Dictionary = StoredSolutions.next_winning_action(ld, ld_bc.state_after, ld_tracker)
		t.check(bool(ld_any_hint2.get("ok", false)), "losing tracker off-trie hint returns final legal move")
		var ld_st = ld_init
		ld_tracker = StoredSolutions.new_tracker(ld)
		for ld_vid in ["B", "C", "A"]:
			var ld_res = Core.apply_action(ld, ld_st, ld_vid, {
				"solution_tracker": ld_tracker,
				"auto_finish": false,
			})
			t.check(ld_res.ok and ld_res.outcome != GameState.OUTCOME_DOOMED_LOSS, "losing-format winning path %s ok" % ld_vid)
			ld_st = ld_res.state_after
		t.check(ld_st.is_won(), "losing-format winning path reaches WON")
		# Stateless Core calls fall back to the exact solver for losing format.
		var ld_raw_bad = Core.apply_action(ld, ld_init, "A", {"early_doom": false})
		t.eq(Core.evaluate_outcome(ld, ld_raw_bad.state_after), GameState.OUTCOME_DOOMED_LOSS, "losing-format stateless outcome detects doom")
		var ld_dead_hint: Dictionary = StoredSolutions.next_winning_action(ld, ld_raw_bad.state_after)
		t.check(not bool(ld_dead_hint.get("ok", true)), "losing-format stateless hint absent on doomed state")
		t.eq(str(ld_dead_hint.get("reason", "")), "not_winnable", "losing-format stateless hint reason")

		# Internal trie node (prefix of a longer losing condition) is winnable;
		# only reaching a terminal leaf is doom.
		var internal_data: Dictionary = _stored_losing_early_doom_data(false)
		internal_data["solver"]["solutions"] = [[1, 0, 2]]
		var internal_lv = Helpers.parse_level(internal_data)
		if internal_lv != null:
			var it: Dictionary = StoredSolutions.new_tracker(internal_lv)
			StoredSolutions.advance_tracker(it, 1)
			t.check(StoredSolutions.tracker_is_winnable(it), "losing tracker internal node remains winnable")
			StoredSolutions.advance_tracker(it, 0)
			t.check(StoredSolutions.tracker_is_winnable(it), "losing tracker deeper internal node remains winnable")
			StoredSolutions.advance_tracker(it, 2)
			t.check(not StoredSolutions.tracker_is_winnable(it), "losing tracker terminal leaf becomes losing")

	# Capped solutionCount is valid with a complete losing-condition cut.
	var ld_capped_data: Dictionary = _stored_losing_early_doom_data(true)
	var ldc_val: Dictionary = Validator.validate_dict(ld_capped_data, {}, _no_hash_opts())
	t.check(bool(ldc_val["ok"]), "capped non-allWinnable losing-format level validates: " + str(ldc_val["errors"]))

	# Losing-format rejection paths.
	var ld_winning_cond: Dictionary = _stored_losing_early_doom_data(false)
	ld_winning_cond["solver"]["solutions"] = [[1, 2, 0]]
	var lwc_val: Dictionary = Validator.validate_dict(ld_winning_cond, {}, _no_hash_opts())
	t.check(not bool(lwc_val["ok"]), "rejects winning sequence stored as losing condition")

	var ld_dup: Dictionary = _stored_losing_early_doom_data(false)
	ld_dup["solver"]["solutions"] = [[0], [0]]
	var ldup_val: Dictionary = Validator.validate_dict(ld_dup, {}, _no_hash_opts())
	t.check(not bool(ldup_val["ok"]), "rejects duplicate losing condition")

	var ld_extension: Dictionary = _stored_losing_early_doom_data(false)
	ld_extension["solver"]["solutions"] = [[0], [0, 1]]
	var lext_val: Dictionary = Validator.validate_dict(ld_extension, {}, _no_hash_opts())
	t.check(not bool(lext_val["ok"]), "rejects losing condition extending another")

	var ld_all_nonempty: Dictionary = _stored_losing_early_doom_data(false)
	ld_all_nonempty["solver"]["allWinnable"] = true
	var lan_val: Dictionary = Validator.validate_dict(ld_all_nonempty, {}, _no_hash_opts())
	t.check(not bool(lan_val["ok"]), "rejects allWinnable with non-empty losing conditions")

	# --- Proof builder: selects the smaller complete cut ---
	var pb_lv = Helpers.parse_level(Helpers.early_doom_data())
	if pb_lv != null:
		var pb_init = Rules.initial_state(pb_lv)
		var pb_res: Dictionary = ProofBuilder.build_solver_block(pb_lv, pb_init, 1000)
		t.check(bool(pb_res.get("ok", false)), "proof builder succeeds on early-doom fixture")
		t.eq(str(pb_res.get("solutionFormat", "")), "vehicle_indices_v1", "proof builder chooses winning cut when smaller on early-doom")
		t.eq(pb_res["solver"]["solutions"], [[1, 2, 0]], "proof builder stores winning sequence list")
		t.check(bool(pb_res["solver"]["allWinnable"]) == false, "proof builder marks non-allWinnable")
		var pb_data: Dictionary = Helpers.early_doom_data()
		pb_data["solver"] = pb_res["solver"]
		var pb_val: Dictionary = Validator.validate_dict(pb_data, {}, _no_hash_opts())
		t.check(bool(pb_val["ok"]), "proof-builder generated metadata validates: " + str(pb_val["errors"]))
	# Tiny 2-vehicle level with one losing opening move and one winning order:
	# losing cut [[0]] is smaller than winning cut [[1, 0]].
	var small_lv = Helpers.simple_level(
		[
			{"id": "a", "color": "color-1", "capacity": 1},
			{"id": "b", "color": "color-2", "capacity": 1},
		],
		[["color-2", "color-1"]],
		[0],
		1,
		1
	)
	if small_lv != null:
		var small_init = Rules.initial_state(small_lv)
		var small_res: Dictionary = ProofBuilder.build_solver_block(small_lv, small_init, 1000)
		t.check(bool(small_res.get("ok", false)), "proof builder succeeds on tiny trap level")
		t.eq(str(small_res.get("solutionFormat", "")), "losing_indices_v1", "proof builder chooses losing cut when smaller")
		t.eq(small_res["solver"]["solutions"], [[0]], "proof builder stores minimal losing condition")
		var small_val_data: Dictionary = {
			"schemaVersion": 2,
			"rulesVersion": 2,
			"id": "small-losing-proof",
			"title": "Small Losing Proof",
			"tier": "common",
			"colors": ["color-1", "color-2"],
			"garage": {"width": 230, "height": 200},
			"feed": {"pattern": [0], "queues": [["color-2", "color-1"]]},
			"waitingSlots": 1,
			"parkingBays": 1,
			"vehicles": [
				{"id": "a", "type": "test", "color": "color-1", "capacity": 1, "exitPaths": [], "pose": {"x": 50, "y": 100, "angle": 270, "length": 60, "width": 30}},
				{"id": "b", "type": "test", "color": "color-2", "capacity": 1, "exitPaths": [], "pose": {"x": 105, "y": 100, "angle": 270, "length": 60, "width": 30}},
			],
			"solver": small_res["solver"],
		}
		var slv_val: Dictionary = Validator.validate_dict(Helpers.fill_exit_paths(small_val_data), {}, _no_hash_opts())
		t.check(bool(slv_val["ok"]), "proof-builder losing metadata validates: " + str(slv_val["errors"]))
	var pb_ex = Helpers.load_example()
	if pb_ex != null:
		var pb_ex_init = Rules.initial_state(pb_ex)
		var pb_ex_res: Dictionary = ProofBuilder.build_solver_block(pb_ex, pb_ex_init, 1000)
		t.check(bool(pb_ex_res.get("ok", false)), "proof builder succeeds on allWinnable example")
		t.check(bool(pb_ex_res["allWinnable"]), "proof builder detects allWinnable")
		t.eq(str(pb_ex_res["solutionFormat"]), "losing_indices_v1", "allWinnable uses empty losing format")
		t.eq((pb_ex_res["solver"]["solutions"] as Array).size(), 0, "allWinnable stores empty solutions")
		t.eq(pb_ex_res["solver"]["witness"], ["v0", "v1", "v2", "v3"], "allWinnable witness retained")
		var pb_ex_rejected: Dictionary = ProofBuilder.build_solver_block(pb_ex, pb_ex_init, 1000, null, null, false)
		t.check(not bool(pb_ex_rejected.get("ok", true)), "proof builder rejects allWinnable when disallowed")
		t.eq(str(pb_ex_rejected.get("reason", "")), "all_winnable", "allWinnable rejection reason")
		t.check(bool(pb_ex_rejected.get("allWinnable", false)), "allWinnable rejection flagged")
