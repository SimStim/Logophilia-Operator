extends SceneTree
## Persistent JSON-lines bridge for the PHP level generator.
##
## PHP writes one JSON request per line to stdin and reads sentinel-prefixed
## JSON responses from stdout. The bridge reuses the canonical GDScript rules,
## geometry, layout generator and exact solver, so generated levels and stored
## solution sets are verified with the same implementation as the game.
##
## Supported commands:
##   {"cmd":"ping"}
##   {"cmd":"generate","spec":{...},"seed":N,"w_candidates":[10..30],
##    "max_solutions":N,"max_reachable_states":N,"allow_all_winnable":true}
##
## "spec" has the fields accepted by LevelPipeline.build_template_data:
## colors, vehicles, feed, garage, parkingBays, and layout/options. waitingSlots
## is controlled by the generator: W=1 is used as a prefilter and then the final
## W is selected from w_candidates.

const LevelPipeline = preload("res://tools/level_pipeline.gd")
const LayoutGenerator = preload("res://tools/layout_generator.gd")
const LevelDef = preload("res://src/core/level_def.gd")
const Rules = preload("res://src/core/rules.gd")
const Solver = preload("res://src/core/solver.gd")
const Validator = preload("res://src/core/validator.gd")

const SENTINEL: String = "@@BRIDGE@@"
const REQUEST_BEGIN: String = "@@REQUEST_BEGIN@@"
const REQUEST_END: String = "@@REQUEST_END@@"
const STRUCTURAL_OPTS_NO_BOUNDS: Dictionary = {
	"check_solver": false,
	"verify_hash": false,
	"require_hash": false,
	"require_solver": false,
	"enforce_content_bounds": false,
}
const STRUCTURAL_OPTS_WITH_BOUNDS: Dictionary = {
	"check_solver": false,
	"verify_hash": false,
	"require_hash": false,
	"require_solver": false,
	"enforce_content_bounds": true,
}


func _initialize() -> void:
	print(SENTINEL + JSON.stringify({"ready": true, "version": 1}))
	while true:
		var line: String = OS.read_string_from_stdin()
		if line == "":
			break
		if line != REQUEST_BEGIN:
			continue
		var b64: String = ""
		while true:
			var chunk: String = OS.read_string_from_stdin()
			if chunk == "" or chunk == REQUEST_END:
				break
			b64 += chunk
		var req_text: String = Marshalls.base64_to_raw(b64).get_string_from_utf8()
		var response: Dictionary = _handle_line(req_text)
		print(SENTINEL + JSON.stringify(response))
	quit(0)


func _handle_line(line: String) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(line) != OK:
		return {"ok": false, "error": "json_parse: " + parser.get_error_message()}
	if typeof(parser.data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "request_not_object"}
	var req: Dictionary = parser.data
	match str(req.get("cmd", "")):
		"ping":
			return {"ok": true, "cmd": "ping"}
		"generate":
			return _cmd_generate(req)
		_:
			return {"ok": false, "error": "unknown_cmd"}


func _cmd_generate(req: Dictionary) -> Dictionary:
	var CAPS: Dictionary = LevelPipeline.load_capacities()
	if CAPS.is_empty():
		return {"ok": false, "error": "capacities_unavailable"}
	var seed: int = int(req.get("seed", 1))
	var spec: Dictionary = (req.get("spec", {}) as Dictionary).duplicate(true)
	spec["waitingSlots"] = 1
	spec["tier"] = "common"
	spec["id"] = "candidate"
	spec["title"] = "Candidate"
	var template_res: Dictionary = LevelPipeline.build_template_data(spec, CAPS, seed)
	if not bool(template_res.get("ok", false)):
		return {
			"ok": false,
			"stage": "template",
			"reason": str(template_res.get("reason", "template_failed")),
		}
	var template: Dictionary = template_res["data"]
	var layout_opts: Dictionary = req.get("layout", {})
	if typeof(layout_opts) != TYPE_DICTIONARY:
		layout_opts = {}
	var layout_res: Dictionary = LayoutGenerator.generate_for_level_data(template, seed, layout_opts)
	if not bool(layout_res.get("ok", false)):
		return {
			"ok": false,
			"stage": "layout",
			"reason": "layout_" + str(layout_res.get("reason", "failed")),
			"attempts": int(layout_res.get("attempts", 0)),
		}
	var base_data: Dictionary = layout_res["data"]

	# Structural check at W=1 (content bounds relaxed; W=1 is only a filter).
	var structural_w1: Dictionary = Validator.validate_dict(base_data, CAPS, STRUCTURAL_OPTS_NO_BOUNDS)
	if not bool(structural_w1.get("ok", false)):
		return {
			"ok": false,
			"stage": "structural",
			"reason": "structural",
			"errors": structural_w1.get("errors", []),
		}
	var parsed_w1: Dictionary = LevelDef.from_dict(base_data, CAPS)
	if not bool(parsed_w1.get("ok", false)):
		return {"ok": false, "stage": "parse", "reason": "parse", "errors": parsed_w1.get("errors", [])}
	var lvl_w1: LevelDef = parsed_w1["level"]
	var init_w1 = Rules.initial_state(lvl_w1)
	var max_solutions: int = max(1, int(req.get("max_solutions", 5000)))
	var max_reachable: int = max(1, int(req.get("max_reachable_states", 250000)))
	var allow_all_winnable: bool = bool(req.get("allow_all_winnable", true))
	var w1_reach: Dictionary = LevelPipeline.count_reachable_capped(lvl_w1, init_w1, max_reachable)
	if not bool(w1_reach.get("ok", false)):
		return {
			"ok": false,
			"stage": "w1",
			"reason": "w1_over_budget",
			"reachable": int(w1_reach.get("reachable", -1)),
			"max": max_reachable,
		}
	if not Solver.is_winnable(lvl_w1, init_w1):
		return {"ok": false, "stage": "w1", "reason": "w1_unwinnable"}
	var w_candidates_raw: Variant = req.get("w_candidates", range(10, 31))
	var w_candidates: Array = w_candidates_raw if typeof(w_candidates_raw) == TYPE_ARRAY else range(10, 31)
	var w_failures: Array = []

	for raw_w in w_candidates:
		var w: int = int(raw_w)
		if w < 1:
			continue
		var data_w: Dictionary = base_data.duplicate(true)
		data_w["waitingSlots"] = w
		var structural_w: Dictionary = Validator.validate_dict(data_w, CAPS, STRUCTURAL_OPTS_WITH_BOUNDS)
		if not bool(structural_w.get("ok", false)):
			w_failures.append({"w": w, "reason": "structural", "errors": structural_w.get("errors", [])})
			continue
		var parsed_w: Dictionary = LevelDef.from_dict(data_w, CAPS)
		if not bool(parsed_w.get("ok", false)):
			w_failures.append({"w": w, "reason": "parse"})
			continue
		var lvl: LevelDef = parsed_w["level"]
		var init_state = Rules.initial_state(lvl)
		var reach_res: Dictionary = LevelPipeline.count_reachable_capped(lvl, init_state, max_reachable)
		if not bool(reach_res.get("ok", false)):
			w_failures.append({
				"w": w,
				"reason": "over_budget",
				"reachable": int(reach_res.get("reachable", -1)),
				"max": max_reachable,
			})
			continue
		if not Solver.is_winnable(lvl, init_state):
			w_failures.append({"w": w, "reason": "unwinnable"})
			continue
		var solver_cache = Solver.new_cache()
		var metrics: Dictionary = Solver.collect_metrics(lvl, init_state, solver_cache)
		var all_winnable: bool = int(metrics.get("losingStates", 0)) == 0
		var sequences: Array = []
		var capped: bool = false
		var solution_count_value: String = ""
		if all_winnable:
			# No losing state: any legal move wins, so the complete sequence
			# list is never stored (witness + allWinnable flag suffice). Count
			# solutions only for reporting/capped metadata without keeping them.
			var count_res: Dictionary = Solver.count_solutions(lvl, init_state, max_solutions, solver_cache)
			solution_count_value = str(count_res["count"])
			capped = bool(count_res["capped"])
			if capped and not allow_all_winnable:
				w_failures.append({
					"w": w,
					"reason": "excessive_solutions",
					"cap": max_solutions,
					"allWinnable": true,
				})
				continue
		else:
			var enum_res: Dictionary = _enumerate_winning_sequences(lvl, init_state, max_solutions)
			sequences = enum_res["sequences"]
			capped = bool(enum_res["capped"])
			if capped:
				w_failures.append({
					"w": w,
					"reason": "excessive_solutions",
					"cap": max_solutions,
					"reachable": int(metrics.get("reachableStates", 0)),
					"losing": int(metrics.get("losingStates", 0)),
					"winning": int(metrics.get("winningStates", 0)),
				})
				continue
			solution_count_value = str(sequences.size())

		var witness_ids: Array[String] = []
		if all_winnable:
			witness_ids = Solver.witness(lvl, init_state, solver_cache)
		else:
			var witness_indices: Array = []
			if not sequences.is_empty():
				witness_indices = sequences[0]
			else:
				var wit_ids: Array[String] = Solver.witness(lvl, init_state, solver_cache)
				var witness_id_to_index: Dictionary = {}
				for vi in range(lvl.vehicles.size()):
					witness_id_to_index[lvl.vehicles[vi].id] = vi
				for wid in wit_ids:
					witness_indices.append(int(witness_id_to_index.get(wid, 0)))
			for raw_idx in witness_indices:
				var idx: int = int(raw_idx)
				if idx >= 0 and idx < lvl.vehicles.size():
					witness_ids.append(lvl.vehicles[idx].id)

		var solutions_out: Array = []
		if not all_winnable:
			for raw_seq in sequences:
				var seq: Array = []
				for raw_idx2 in raw_seq:
					seq.append(int(raw_idx2))
				solutions_out.append(seq)

		var solver_block: Dictionary = {
			"solvedWithRulesVersion": int(lvl.rules_version),
			"winnable": true,
			"witness": witness_ids,
			"solutionCount": solution_count_value,
			"solutionCountCapped": capped,
			"metrics": metrics,
			"allWinnable": all_winnable,
			"solutionFormat": "vehicle_indices_v1",
			"solutions": solutions_out,
		}
		data_w["solver"] = solver_block
		data_w["contentHash"] = lvl.content_hash()
		return {
			"ok": true,
			"data": data_w,
			"seed": seed,
			"waitingSlots": w,
			"solutionCount": int(solution_count_value),
			"enumeratedSolutions": 0 if all_winnable else sequences.size(),
			"solutionCountCapped": capped,
			"allWinnable": all_winnable,
			"metrics": metrics,
		}
	return {"ok": false, "stage": "w_search", "reason": "no_w_solution", "failures": w_failures}


func _enumerate_winning_sequences(level: LevelDef, initial, cap: int) -> Dictionary:
	## Complete enumeration up to cap+1 entries. If more than cap exist,
	## capped=true and enumeration stops early; otherwise the returned list is
	## the complete set of winning vehicle-index sequences.
	var out: Array = []
	var path: Array[int] = []
	var limit: int = cap + 1
	_enum_rec(level, initial, path, out, limit)
	var capped: bool = out.size() > cap
	if capped and out.size() > cap + 1:
		out.resize(cap + 1)
	return {"sequences": out, "capped": capped}


func _enum_rec(level: LevelDef, state, path: Array[int], out: Array, limit: int) -> bool:
	if out.size() >= limit:
		return false
	if state.is_won():
		out.append(path.duplicate())
		return out.size() < limit
	var actions: Array[int] = Rules.legal_vehicle_indices_structural(level, state)
	for idx in actions:
		var child = Rules.dispatch_fast(level, state, idx)
		if child == null:
			continue
		path.append(idx)
		var keep_going: bool = _enum_rec(level, child, path, out, limit)
		path.pop_back()
		if not keep_going:
			return false
	return true
