extends RefCounted
## Level validator: structural/geometry/corridor/peeling/initial-auto-finish
## checks plus optional content hash, witness replay and exact solver
## recomputation. Pure deterministic; returns structured errors/warnings.

const LevelDef = preload("res://src/core/level_def.gd")
const GameState = preload("res://src/core/game_state.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Rules = preload("res://src/core/rules.gd")
const Core = preload("res://src/core/core.gd")
const Solver = preload("res://src/core/solver.gd")
const ContentBounds = preload("res://src/core/content_bounds.gd")


static func validate_file(path: String, vehicle_type_capacities: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	var parsed: Dictionary = LevelDef.from_file(path, vehicle_type_capacities)
	if not bool(parsed["ok"]):
		return {"ok": false, "errors": parsed["errors"], "warnings": [], "level": null}
	var result: Dictionary = validate_level(parsed["level"], options)
	result["path"] = path
	return result


static func validate_dict(data: Dictionary, vehicle_type_capacities: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	var parsed: Dictionary = LevelDef.from_dict(data, vehicle_type_capacities)
	if not bool(parsed["ok"]):
		return {"ok": false, "errors": parsed["errors"], "warnings": [], "level": null}
	return validate_level(parsed["level"], options)


static func validate_level(level: LevelDef, options: Dictionary = {}) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var check_solver: bool = bool(options.get("check_solver", true))
	var require_solver: bool = bool(options.get("require_solver", check_solver))
	var verify_hash: bool = bool(options.get("verify_hash", true))
	var require_hash: bool = bool(options.get("require_hash", verify_hash))
	var enforce_content_bounds: bool = bool(options.get("enforce_content_bounds", true))
	var solution_cap: int = int(options.get("solution_cap", 1000000))

	# --- Setup-count and colour checks ---
	var tourist_counts: Dictionary = {}
	for q in level.queues:
		if q.is_empty():
			errors.append("feed queues must be non-empty")
	var feed_counts: Dictionary = {}
	for color in level.feed_stream:
		feed_counts[color] = int(feed_counts.get(color, 0)) + 1
		tourist_counts[color] = int(tourist_counts.get(color, 0)) + 1

	# Verify every source queue was consumed exactly once.
	if level.feed_sources.size() != level.feed_stream.size():
		errors.append("feed stream source tracking length mismatch")
	var queue_lengths: Array[int] = []
	var total_from_queues: int = 0
	for q2 in level.queues:
		queue_lengths.append(q2.size())
		total_from_queues += q2.size()
	if total_from_queues != level.feed_stream.size():
		errors.append("feed stream length %d does not equal total tourists %d" % [level.feed_stream.size(), total_from_queues])
	var source_counts: Dictionary = {}
	for raw_src in level.feed_sources:
		var src: int = int(raw_src)
		source_counts[src] = int(source_counts.get(src, 0)) + 1
	for qi in range(queue_lengths.size()):
		if int(source_counts.get(qi, 0)) != queue_lengths[qi]:
			errors.append("feed stream did not consume every tourist of queue %d exactly once" % qi)

	var total_tourists: int = level.feed_stream.size()
	if level.waiting_slots_count > total_tourists:
		errors.append("waitingSlots %d exceeds total tourists %d" % [level.waiting_slots_count, total_tourists])
	if enforce_content_bounds:
		for bound_error in ContentBounds.validate_level(level):
			errors.append(bound_error)

	var seats_by_color: Dictionary = {}
	var total_seats: int = 0
	for v in level.vehicles:
		if v.capacity <= 0:
			errors.append("vehicle '%s' capacity must be a positive integer" % v.id)
		if not level.color_to_index.has(v.color):
			errors.append("vehicle '%s' color '%s' is not listed in level.colors" % [v.id, v.color])
		total_seats += v.capacity
		seats_by_color[v.color] = int(seats_by_color.get(v.color, 0)) + v.capacity
	if total_seats != total_tourists:
		errors.append("sum of vehicle capacities %d does not equal total tourists %d" % [total_seats, total_tourists])

	var used_colors: Dictionary = {}
	for color2 in level.colors:
		used_colors[color2] = true
		var tourist_count: int = int(feed_counts.get(color2, 0))
		var seat_count: int = int(seats_by_color.get(color2, 0))
		if tourist_count == 0 and seat_count == 0:
			errors.append("color '%s' is listed but used by neither tourists nor vehicles" % color2)
		elif tourist_count == 0:
			errors.append("color '%s' has vehicles but no tourists" % color2)
		elif seat_count == 0:
			errors.append("color '%s' has tourists but no vehicles" % color2)
		elif tourist_count != seat_count:
			errors.append("color '%s' vehicle capacity %d does not equal tourist count %d" % [color2, seat_count, tourist_count])
	for color3 in feed_counts.keys():
		if not level.color_to_index.has(color3):
			errors.append("tourist color '%s' is not listed in level.colors" % color3)
	for color4 in seats_by_color.keys():
		if not level.color_to_index.has(color4):
			errors.append("vehicle color '%s' is not listed in level.colors" % color4)

	# --- Geometry, exitPaths and peeling ---
	var geometry_errors: Array[String] = Geometry.validate_layout_and_corridors(level)
	for ge in geometry_errors:
		errors.append(ge)
	var peel_result: Dictionary = Geometry.peel(level)
	if not bool(peel_result["ok"]):
		var remaining_ids: Array[String] = []
		for ridx in peel_result["remaining_indices"]:
			remaining_ids.append(level.vehicles[ridx].id)
		errors.append("peeling invariant violated: remaining vehicles after peeling: " + ", ".join(remaining_ids))
	elif level.vehicles.is_empty():
		errors.append("level must contain at least one vehicle")

	# --- Initial state must not be auto-finish and must be valid ---
	var initial: GameState = Rules.initial_state(level)
	if Rules.can_auto_finish(level, initial):
		errors.append("initial state satisfies the auto-finish condition (levels must require at least one player decision)")

	# --- Hash and solver proof checks (only when structural setup is valid) ---
	if errors.is_empty():
		if verify_hash:
			var computed_hash: String = level.content_hash()
			if level.content_hash_stored == "":
				if require_hash:
					errors.append("missing contentHash (expected %s)" % computed_hash)
			elif level.content_hash_stored != computed_hash:
				errors.append("contentHash mismatch: stored %s, computed %s" % [level.content_hash_stored, computed_hash])
		if check_solver:
			if level.solver_metadata.is_empty():
				if require_solver:
					errors.append("missing solver metadata (offline proof required)")
			else:
				_validate_solver_metadata(level, initial, solution_cap, enforce_content_bounds, errors, warnings)

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
		"level": level,
		"content_hash": level.content_hash(),
	}


static func _validate_solver_metadata(level: LevelDef, initial: GameState, solution_cap: int, enforce_budget: bool, errors: Array[String], warnings: Array[String]) -> void:
	var meta: Dictionary = level.solver_metadata
	if not meta.has("solvedWithRulesVersion") or typeof(meta["solvedWithRulesVersion"]) != TYPE_INT:
		errors.append("solver.solvedWithRulesVersion must be an integer")
	elif int(meta["solvedWithRulesVersion"]) != level.rules_version:
		errors.append(
			"solver.solvedWithRulesVersion %d does not match rulesVersion %d"
			% [int(meta["solvedWithRulesVersion"]), level.rules_version]
		)

	# Witness replay through the runtime rules, with auto-finish disabled.
	if not meta.has("witness") or typeof(meta["witness"]) != TYPE_ARRAY:
		errors.append("solver.witness must be an array of vehicle IDs")
	else:
		var replay_state: GameState = initial
		var witness_ok: bool = true
		var raw_witness: Array = meta["witness"]
		for step in range(raw_witness.size()):
			var raw_id: Variant = raw_witness[step]
			if typeof(raw_id) != TYPE_STRING:
				errors.append("solver.witness[%d] must be a string" % step)
				witness_ok = false
				break
			var action_id: String = str(raw_id)
			var res = Core.apply_action(level, replay_state, action_id, {"auto_finish": false, "early_doom": false})
			if not res.ok:
				errors.append("solver.witness rejected at step %d ('%s'): %s" % [step, action_id, res.reason])
				witness_ok = false
				break
			replay_state = res.state_after
		if witness_ok:
			if not replay_state.is_won() or replay_state.outcome != GameState.OUTCOME_WIN:
				errors.append(
					"solver.witness did not end in WIN (outcome %s, garage_mask %d, parked %d)"
					% [GameState.outcome_name(replay_state.outcome), replay_state.garage_mask, replay_state.parked.size()]
				)
			elif raw_witness.size() != level.vehicles.size():
				errors.append("solver.witness length %d does not equal vehicle count %d" % [raw_witness.size(), level.vehicles.size()])

	if not meta.has("winnable") or typeof(meta["winnable"]) != TYPE_BOOL:
		errors.append("solver.winnable must be a boolean")
	elif not bool(meta["winnable"]):
		errors.append("solver.winnable must be true for a shipped level")

	if meta.has("solutionFormat") or meta.has("allWinnable") or meta.has("solutions"):
		_validate_stored_solver_metadata(level, initial, errors, warnings)
		return

	var fresh = Solver.solve(level, initial, {"solution_cap": solution_cap})
	if not fresh.winnable:
		errors.append("level is not winnable under rulesVersion %d" % level.rules_version)
	if enforce_budget:
		var reachable: int = int(fresh.metrics.get("reachableStates", 0))
		var max_reachable: int = ContentBounds.max_reachable_states(level.tier)
		if reachable > max_reachable:
			errors.append(
				"reachableStates %d exceeds %s-tier solver budget %d (over-budget level rejected)"
				% [reachable, level.tier, max_reachable]
			)

	if meta.has("winnable") and bool(meta["winnable"]) != fresh.winnable:
		errors.append("solver.winnable stored %s differs from solver result %s" % [str(meta["winnable"]), str(fresh.winnable)])

	if not meta.has("solutionCount") or typeof(meta["solutionCount"]) != TYPE_STRING:
		errors.append("solver.solutionCount must be a decimal string")
	elif str(meta["solutionCount"]) != fresh.solution_count:
		errors.append("solver.solutionCount stored %s differs from recomputed %s" % [str(meta["solutionCount"]), fresh.solution_count])
	if not meta.has("solutionCountCapped") or typeof(meta["solutionCountCapped"]) != TYPE_BOOL:
		errors.append("solver.solutionCountCapped must be a boolean")
	elif bool(meta["solutionCountCapped"]) != fresh.solution_count_capped:
		errors.append(
			"solver.solutionCountCapped stored %s differs from recomputed %s"
			% [str(meta["solutionCountCapped"]), str(fresh.solution_count_capped)]
		)

	if not meta.has("metrics") or typeof(meta["metrics"]) != TYPE_DICTIONARY:
		errors.append("solver.metrics must be an object")
	else:
		var stored_metrics: Dictionary = meta["metrics"]
		for metric_key in fresh.metrics.keys():
			if not stored_metrics.has(metric_key):
				errors.append("solver.metrics missing '%s' (recomputed %s)" % [metric_key, str(fresh.metrics[metric_key])])
				continue
			var stored_value: Variant = stored_metrics[metric_key]
			var fresh_value: Variant = fresh.metrics[metric_key]
			if typeof(stored_value) != typeof(fresh_value) or stored_value != fresh_value:
				errors.append(
					"solver.metrics.%s stored %s differs from recomputed %s"
					% [metric_key, str(stored_value), str(fresh_value)]
				)
		if level.tier != "common":
			var losing_states: int = int(stored_metrics.get("losingStates", 0))
			if losing_states <= 0:
				warnings.append("non-common level has losingStates == 0")


static func _is_decimal_string(value: String) -> bool:
	if value.is_empty():
		return false
	for i in range(value.length()):
		var code: int = value.unicode_at(i)
		if code < 48 or code > 57:
			return false
	return true


static func _validate_winning_sequences(level: LevelDef, initial: GameState, solutions: Array, errors: Array[String]) -> void:
	## Replay every stored winning sequence through the rules core (auto-finish
	## and early doom disabled); reject malformed, illegal, incomplete or
	## duplicate sets.
	var vehicle_count: int = level.vehicles.size()
	var seen_sequences: Dictionary = {}
	for solution_index in range(solutions.size()):
		var raw_seq: Variant = solutions[solution_index]
		if typeof(raw_seq) != TYPE_ARRAY:
			errors.append("solver.solutions[%d] must be an array of vehicle indices" % solution_index)
			continue
		var seq: Array = raw_seq
		if seq.size() != vehicle_count:
			errors.append(
				"solver.solutions[%d] length %d does not equal vehicle count %d"
				% [solution_index, seq.size(), vehicle_count]
			)
			continue
		var replay_state: GameState = initial
		var replay_ok: bool = true
		var key_parts: Array[String] = []
		for step in range(seq.size()):
			var raw_idx: Variant = seq[step]
			if typeof(raw_idx) != TYPE_INT:
				errors.append("solver.solutions[%d][%d] must be an integer" % [solution_index, step])
				replay_ok = false
				break
			var idx: int = int(raw_idx)
			if idx < 0 or idx >= vehicle_count:
				errors.append("solver.solutions[%d][%d] index %d out of range" % [solution_index, step, idx])
				replay_ok = false
				break
			var child: GameState = Rules.dispatch_fast(level, replay_state, idx)
			if child == null:
				errors.append("solver.solutions[%d] illegal dispatch at step %d (index %d)" % [solution_index, step, idx])
				replay_ok = false
				break
			replay_state = child
			key_parts.append(str(idx))
		if not replay_ok:
			continue
		if not replay_state.is_won():
			errors.append("solver.solutions[%d] did not end in WIN" % solution_index)
			continue
		var seq_key: String = ",".join(key_parts)
		if seen_sequences.has(seq_key):
			errors.append("solver.solutions[%d] duplicates an earlier sequence" % solution_index)
			continue
		seen_sequences[seq_key] = true


static func _validate_losing_conditions(level: LevelDef, initial: GameState, solutions: Array, errors: Array[String]) -> void:
	## Replay each minimal losing-prefix condition: it must be legal, end in a
	## non-won state, and the whole list must be a duplicate-free antichain.
	var vehicle_count: int = level.vehicles.size()
	var terminal_keys: Dictionary = {}
	var prefix_keys: Dictionary = {}
	for condition_index in range(solutions.size()):
		var raw_seq: Variant = solutions[condition_index]
		if typeof(raw_seq) != TYPE_ARRAY:
			errors.append("solver.solutions[%d] must be an array of vehicle indices" % condition_index)
			continue
		var seq: Array = raw_seq
		if seq.is_empty() or seq.size() > vehicle_count:
			errors.append(
				"solver.solutions[%d] length %d must be between 1 and vehicle count %d"
				% [condition_index, seq.size(), vehicle_count]
			)
			continue
		var replay_state: GameState = initial
		var replay_ok: bool = true
		var key_parts: Array[String] = []
		var extends_terminal: bool = false
		var partial_key: String = ""
		for step in range(seq.size()):
			var raw_idx: Variant = seq[step]
			if typeof(raw_idx) != TYPE_INT:
				errors.append("solver.solutions[%d][%d] must be an integer" % [condition_index, step])
				replay_ok = false
				break
			var idx: int = int(raw_idx)
			if idx < 0 or idx >= vehicle_count:
				errors.append("solver.solutions[%d][%d] index %d out of range" % [condition_index, step, idx])
				replay_ok = false
				break
			var child: GameState = Rules.dispatch_fast(level, replay_state, idx)
			if child == null:
				errors.append("solver.solutions[%d] illegal dispatch at step %d (index %d)" % [condition_index, step, idx])
				replay_ok = false
				break
			replay_state = child
			key_parts.append(str(idx))
			partial_key = str(idx) if step == 0 else partial_key + "," + str(idx)
			if step < seq.size() - 1 and terminal_keys.has(partial_key):
				extends_terminal = true
		if not replay_ok:
			continue
		if replay_state.is_won():
			errors.append("solver.solutions[%d] ends in WIN (not a losing condition)" % condition_index)
			continue
		var seq_key: String = partial_key
		if terminal_keys.has(seq_key):
			errors.append("solver.solutions[%d] duplicates an earlier sequence" % condition_index)
			continue
		if extends_terminal:
			errors.append("solver.solutions[%d] extends an earlier losing condition" % condition_index)
			continue
		if prefix_keys.has(seq_key):
			errors.append("solver.solutions[%d] is a prefix of an earlier losing condition" % condition_index)
			continue
		terminal_keys[seq_key] = true
		var acc: String = ""
		for step2 in range(key_parts.size()):
			acc = key_parts[step2] if step2 == 0 else acc + "," + key_parts[step2]
			prefix_keys[acc] = true


static func _validate_stored_solver_metadata(level: LevelDef, initial: GameState, errors: Array[String], warnings: Array[String]) -> void:
	## Offline-stored solver proof: validate witness/solution replay and
	## metadata consistency without recomputing the exact solver. The single
	## `solutions` list is either the complete winning sequence set
	## (`vehicle_indices_v1`) or the complete minimal losing-prefix cut
	## (`losing_indices_v1`, empty when allWinnable).
	var meta: Dictionary = level.solver_metadata
	var format_name: String = str(meta.get("solutionFormat", ""))
	var losing_format: bool = format_name == "losing_indices_v1"
	if format_name != "vehicle_indices_v1" and not losing_format:
		errors.append("solver.solutionFormat must be 'vehicle_indices_v1' or 'losing_indices_v1'")

	if not meta.has("allWinnable") or typeof(meta["allWinnable"]) != TYPE_BOOL:
		errors.append("solver.allWinnable must be a boolean")
		return
	var all_winnable: bool = bool(meta["allWinnable"])

	var count_string: String = ""
	var count_valid: bool = false
	if not meta.has("solutionCount") or typeof(meta["solutionCount"]) != TYPE_STRING:
		errors.append("solver.solutionCount must be a decimal string")
	else:
		count_string = str(meta["solutionCount"])
		count_valid = _is_decimal_string(count_string)
		if not count_valid:
			errors.append("solver.solutionCount must be a decimal string")

	var capped: bool = false
	if not meta.has("solutionCountCapped") or typeof(meta["solutionCountCapped"]) != TYPE_BOOL:
		errors.append("solver.solutionCountCapped must be a boolean")
	else:
		capped = bool(meta["solutionCountCapped"])

	if not meta.has("solutions") or typeof(meta["solutions"]) != TYPE_ARRAY:
		errors.append("solver.solutions must be an array of vehicle-index sequences")
		return
	var solutions: Array = meta["solutions"]

	if losing_format:
		_validate_losing_conditions(level, initial, solutions, errors)
	else:
		_validate_winning_sequences(level, initial, solutions, errors)

	if capped:
		if not all_winnable and not losing_format:
			errors.append("solver.solutionCountCapped true is only valid for allWinnable or losing-format levels")
		if not losing_format and not solutions.is_empty():
			errors.append("solver.solutions must be empty when solutionCountCapped is true")
	elif not losing_format:
		if not all_winnable and solutions.is_empty():
			errors.append("non-allWinnable level requires the complete solver.solutions list")
		# allWinnable levels may omit the list even when the count was not
		# capped; only compare count against a stored list when one exists (or
		# for non-allWinnable levels, which require the complete set).
		if (not solutions.is_empty() or not all_winnable) and count_valid and count_string != str(solutions.size()):
			errors.append(
				"solver.solutionCount stored %s differs from stored solutions length %d"
				% [count_string, solutions.size()]
			)

	if losing_format:
		if all_winnable and not solutions.is_empty():
			errors.append("allWinnable level requires empty solver.solutions losing conditions")
		elif not all_winnable and solutions.is_empty():
			errors.append("non-allWinnable level requires complete solver.solutions losing conditions")

	if not meta.has("metrics") or typeof(meta["metrics"]) != TYPE_DICTIONARY:
		errors.append("solver.metrics must be an object")
		return
	var stored_metrics: Dictionary = meta["metrics"]
	var required_metrics: Array[String] = [
		"legalFirstMoves", "winningFirstMoves", "losingFirstMoves",
		"reachableStates", "winningStates", "losingStates",
		"decisionStates", "forcedStates", "trapStates",
		"autoFinishStates", "maxSolutionDepth",
	]
	var metrics_valid: bool = true
	for metric_key in required_metrics:
		if not stored_metrics.has(metric_key):
			errors.append("solver.metrics missing '%s'" % metric_key)
			metrics_valid = false
		elif typeof(stored_metrics[metric_key]) != TYPE_INT:
			errors.append("solver.metrics.%s must be an integer" % metric_key)
			metrics_valid = false
	if metrics_valid:
		var legal_first: int = int(stored_metrics["legalFirstMoves"])
		var winning_first: int = int(stored_metrics["winningFirstMoves"])
		var losing_first: int = int(stored_metrics["losingFirstMoves"])
		var reachable: int = int(stored_metrics["reachableStates"])
		var winning: int = int(stored_metrics["winningStates"])
		var losing: int = int(stored_metrics["losingStates"])
		if legal_first != winning_first + losing_first:
			errors.append("solver.metrics legalFirstMoves does not equal winningFirstMoves + losingFirstMoves")
		if winning + losing != reachable:
			errors.append("solver.metrics winningStates + losingStates does not equal reachableStates")
		if all_winnable and losing != 0:
			errors.append("solver.allWinnable true requires metrics.losingStates == 0")
		if not all_winnable and losing <= 0:
			errors.append("solver.allWinnable false requires metrics.losingStates > 0")
	if level.tier != "common" and all_winnable:
		warnings.append("non-common level has losingStates == 0")
