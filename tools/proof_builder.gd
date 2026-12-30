extends RefCounted
## Offline solver-proof builder shared by the level generator and proof updater.
##
## For a winnable level with no losing states (`allWinnable`), the minimal
## losing cut is empty and `solutions` stays empty. Otherwise both the complete
## winning sequence set and the complete minimal losing-prefix cut are
## enumerated (each capped at `max_solutions`); the smaller complete cut is
## stored in `solver.solutions`. `solutionFormat` identifies its semantics:
##   "vehicle_indices_v1" -> complete winning full vehicle-index sequences
##   "losing_indices_v1"  -> complete minimal losing-prefix vehicle indices

const Solver = preload("res://src/core/solver.gd")

const FORMAT_WINNING_V1: String = "vehicle_indices_v1"
const FORMAT_LOSING_V1: String = "losing_indices_v1"


static func _sequences_weight(sequences: Array) -> int:
	## Compact JSON length is a good proxy for pretty-printed file size across
	## sequence sets (both include sequence/bracket overhead and integer width).
	return JSON.stringify(sequences).length()


static func _copy_sequences(sequences: Array) -> Array:
	var out: Array = []
	for raw_seq in sequences:
		var seq: Array = []
		for raw_idx in raw_seq:
			seq.append(int(raw_idx))
		out.append(seq)
	return out


static func build_solver_block(
	level,
	initial,
	max_solutions: int = 1000000,
	solver_cache: Variant = null,
	metrics: Variant = null,
	allow_all_winnable: bool = true
) -> Dictionary:
	var cache: Variant = solver_cache if solver_cache != null else Solver.new_cache()
	var m: Dictionary = metrics if typeof(metrics) == TYPE_DICTIONARY else Solver.collect_metrics(level, initial, cache)
	var all_winnable: bool = int(m.get("losingStates", 0)) == 0
	var witness_ids: Array[String] = []

	if all_winnable:
		var count_res: Dictionary = Solver.count_solutions(level, initial, max_solutions, cache)
		var solution_count: String = str(count_res["count"])
		var capped: bool = bool(count_res["capped"])
		if capped and not allow_all_winnable:
			return {
				"ok": false,
				"reason": "excessive_solutions",
				"allWinnable": true,
				"solutionCountCapped": capped,
				"winningCapped": capped,
				"losingCapped": false,
				"enumeratedSolutions": max_solutions,
				"enumeratedLosingConditions": 0,
				"metrics": m,
			}
		witness_ids = Solver.witness(level, initial, cache)
		var all_block: Dictionary = {
			"solvedWithRulesVersion": int(level.rules_version),
			"winnable": true,
			"witness": witness_ids,
			"solutionCount": solution_count,
			"solutionCountCapped": capped,
			"metrics": m,
			"allWinnable": true,
			"solutionFormat": FORMAT_LOSING_V1,
			"solutions": [],
		}
		return {
			"ok": true,
			"reason": "",
			"solver": all_block,
			"metrics": m,
			"solutionCount": solution_count,
			"solutionCountCapped": capped,
			"allWinnable": true,
			"solutionFormat": FORMAT_LOSING_V1,
			"storedKind": "losing",
			"storedCount": 0,
			"enumeratedSolutions": 0,
			"enumeratedLosingConditions": 0,
			"winningCapped": capped,
			"losingCapped": false,
		}

	var win_res: Dictionary = Solver.enumerate_winning_sequences(level, initial, max_solutions, cache)
	var lose_res: Dictionary = Solver.enumerate_losing_conditions(level, initial, max_solutions, cache)
	var win_seqs: Array = win_res["sequences"]
	var lose_seqs: Array = lose_res["conditions"]
	var win_capped: bool = bool(win_res["capped"])
	var lose_capped: bool = bool(lose_res["capped"])
	if win_capped and lose_capped:
		return {
			"ok": false,
			"reason": "excessive_solutions",
			"allWinnable": false,
			"solutionCountCapped": true,
			"winningCapped": true,
			"losingCapped": true,
			"enumeratedSolutions": win_seqs.size(),
			"enumeratedLosingConditions": lose_seqs.size(),
			"metrics": m,
		}

	var solution_count: String = ""
	var count_capped: bool = false
	if not win_capped:
		solution_count = str(win_seqs.size())
	else:
		var count_res: Dictionary = Solver.count_solutions(level, initial, max_solutions, cache)
		solution_count = str(count_res["count"])
		count_capped = bool(count_res["capped"])

	var choose_losing: bool = false
	if not win_capped and not lose_capped:
		choose_losing = _sequences_weight(lose_seqs) <= _sequences_weight(win_seqs)
	elif not lose_capped:
		choose_losing = true
	var chosen: Array = lose_seqs if choose_losing else win_seqs
	var solutions_out: Array = _copy_sequences(chosen)

	if not win_capped and not win_seqs.is_empty():
		for raw_idx in win_seqs[0]:
			witness_ids.append(level.vehicles[int(raw_idx)].id)
	else:
		witness_ids = Solver.witness(level, initial, cache)

	var format_name: String = FORMAT_LOSING_V1 if choose_losing else FORMAT_WINNING_V1
	var solver_block: Dictionary = {
		"solvedWithRulesVersion": int(level.rules_version),
		"winnable": true,
		"witness": witness_ids,
		"solutionCount": solution_count,
		"solutionCountCapped": count_capped,
		"metrics": m,
		"allWinnable": false,
		"solutionFormat": format_name,
		"solutions": solutions_out,
	}
	return {
		"ok": true,
		"reason": "",
		"solver": solver_block,
		"metrics": m,
		"solutionCount": solution_count,
		"solutionCountCapped": count_capped,
		"allWinnable": false,
		"solutionFormat": format_name,
		"storedKind": "losing" if choose_losing else "winning",
		"storedCount": solutions_out.size(),
		"enumeratedSolutions": win_seqs.size(),
		"enumeratedLosingConditions": lose_seqs.size(),
		"winningCapped": win_capped,
		"losingCapped": lose_capped,
	}
