extends RefCounted
## Exact deterministic solver: winnability, witness extraction, next-winning
## action (Call Frank), capped/exact solution counting and metrics.
##
## All functions are static and accept an optional per-level cache Dictionary
## (see new_cache()) so runtime early-doom checks and Frank hints can share
## memoised winnability. With no cache passed, each call still computes an
## exact answer using a local cache.

const LevelDef = preload("res://src/core/level_def.gd")
const GameState = preload("res://src/core/game_state.gd")
const Rules = preload("res://src/core/rules.gd")
const SolveResult = preload("res://src/core/solve_result.gd")


static func new_cache() -> Dictionary:
	return {
		"winnable": {},
		"winning_action": {},
		"counts": {},
		"depth": {},
	}


static func _normalise_cache(cache: Variant) -> Dictionary:
	if cache == null:
		return new_cache()
	if typeof(cache) != TYPE_DICTIONARY:
		return new_cache()
	var c: Dictionary = cache
	if not c.has("winnable"):
		c["winnable"] = {}
	if not c.has("winning_action"):
		c["winning_action"] = {}
	if not c.has("counts"):
		c["counts"] = {}
	if not c.has("depth"):
		c["depth"] = {}
	return c


static func is_winnable(level: LevelDef, state: GameState, cache: Variant = null) -> bool:
	var c: Dictionary = _normalise_cache(cache)
	if state.is_won():
		return true
	var key: String = Rules.canonical_key(level, state)
	var memo: Dictionary = c["winnable"]
	if memo.has(key):
		return bool(memo[key])
	var actions: Array[int] = Rules.legal_vehicle_indices_structural(level, state)
	var result: bool = false
	for idx in actions:
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null:
			continue
		if child.is_won() or is_winnable(level, child, c):
			result = true
			break
	memo[key] = result
	return result


static func _winning_action_index(level: LevelDef, state: GameState, cache: Dictionary) -> int:
	if state.is_won():
		return -1
	var key: String = Rules.canonical_key(level, state)
	var memo: Dictionary = cache["winning_action"]
	if memo.has(key):
		return int(memo[key])
	var actions: Array[int] = Rules.legal_vehicle_indices_structural(level, state)
	var found: int = -1
	for idx in actions:
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null:
			continue
		if child.is_won() or is_winnable(level, child, cache):
			found = idx
			break
	memo[key] = found
	return found


static func next_winning_action(level: LevelDef, state: GameState, cache: Variant = null) -> Dictionary:
	## Call Frank query: returns one legal winning dispatch from the current
	## state, or {ok:false}. Read-only; never mutates GameState.
	var c: Dictionary = _normalise_cache(cache)
	if state.is_won():
		return {"ok": false, "vehicle_id": "", "vehicle_index": -1, "reason": "won"}
	if not is_winnable(level, state, c):
		return {"ok": false, "vehicle_id": "", "vehicle_index": -1, "reason": "not_winnable"}
	var idx: int = _winning_action_index(level, state, c)
	if idx < 0:
		return {"ok": false, "vehicle_id": "", "vehicle_index": -1, "reason": "no_winning_action"}
	return {
		"ok": true,
		"vehicle_id": level.vehicles[idx].id,
		"vehicle_index": idx,
		"reason": "",
	}


static func witness(level: LevelDef, state: GameState, cache: Variant = null) -> Array[String]:
	var c: Dictionary = _normalise_cache(cache)
	var out: Array[String] = []
	if not is_winnable(level, state, c):
		return out
	var current: GameState = state
	while not current.is_won():
		var idx: int = _winning_action_index(level, current, c)
		if idx < 0:
			# Should be unreachable when is_winnable returned true.
			return []
		out.append(level.vehicles[idx].id)
		current = Rules.dispatch_fast(level, current, idx)
		if current == null:
			return []
	return out


static func _add_decimal(a: String, b: String) -> String:
	var i: int = a.length() - 1
	var j: int = b.length() - 1
	var carry: int = 0
	var reversed_digits: Array[String] = []
	while i >= 0 or j >= 0 or carry > 0:
		var da: int = 0
		if i >= 0:
			da = a.unicode_at(i) - 48
		var db: int = 0
		if j >= 0:
			db = b.unicode_at(j) - 48
		var total: int = da + db + carry
		reversed_digits.append(str(total % 10))
		carry = 1 if total >= 10 else 0
		i -= 1
		j -= 1
	reversed_digits.reverse()
	var out: String = ""
	for digit in reversed_digits:
		out += digit
	if out == "":
		return "0"
	return out


static func _compare_decimal(a: String, b: String) -> int:
	var aa: String = a.lstrip("0")
	var bb: String = b.lstrip("0")
	if aa == "":
		aa = "0"
	if bb == "":
		bb = "0"
	if aa.length() != bb.length():
		return -1 if aa.length() < bb.length() else 1
	if aa == bb:
		return 0
	return -1 if aa < bb else 1


static func _count_recursive(level: LevelDef, state: GameState, cache: Dictionary, cap: int, counts_memo: Dictionary) -> Dictionary:
	## Returns {"count": decimal string, "capped": bool}.
	if state.is_won():
		return {"count": "1", "capped": false}
	var key: String = Rules.canonical_key(level, state)
	if counts_memo.has(key):
		return counts_memo[key]
	var actions: Array[int] = Rules.legal_vehicle_indices_structural(level, state)
	if actions.is_empty():
		var zero: Dictionary = {"count": "0", "capped": false}
		counts_memo[key] = zero
		return zero
	var total: String = "0"
	var is_capped: bool = false
	var cap_string: String = str(cap)
	for idx in actions:
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null:
			continue
		var child_res: Dictionary = _count_recursive(level, child, cache, cap, counts_memo)
		if bool(child_res["capped"]):
			is_capped = true
		total = _add_decimal(total, str(child_res["count"]))
		if cap > 0:
			if _compare_decimal(total, cap_string) >= 0:
				total = cap_string
				is_capped = true
				break
	var result: Dictionary = {"count": total, "capped": is_capped}
	counts_memo[key] = result
	return result


static func count_solutions(level: LevelDef, state: GameState = null, cap: int = 1000000, cache: Variant = null) -> Dictionary:
	## Exact count as a decimal string; with cap > 0 stops when the count reaches
	## cap and reports solutionCountCapped = true with count == cap.
	var c: Dictionary = _normalise_cache(cache)
	var initial: GameState = state if state != null else Rules.initial_state(level)
	var bucket_key: String = "cap_" + str(cap) if cap > 0 else "uncapped"
	var counts_by_bucket: Dictionary = c["counts"]
	var memo: Dictionary = {}
	if counts_by_bucket.has(bucket_key):
		memo = counts_by_bucket[bucket_key]
	else:
		counts_by_bucket[bucket_key] = memo
	var result: Dictionary = _count_recursive(level, initial, c, cap, memo)
	return {"count": str(result["count"]), "capped": bool(result["capped"])}


static func enumerate_winning_sequences(level: LevelDef, state: GameState = null, cap: int = 1000000, cache: Variant = null) -> Dictionary:
	## Complete winning vehicle-index sequences up to cap+1 entries. When cap > 0
	## and more sequences exist, capped=true and enumeration stops early.
	var c: Dictionary = _normalise_cache(cache)
	var initial: GameState = state if state != null else Rules.initial_state(level)
	var out: Array = []
	var path: Array[int] = []
	var limit: int = cap + 1 if cap > 0 else 0
	_enum_winning_rec(level, initial, path, out, limit, c)
	var capped: bool = cap > 0 and out.size() > cap
	if capped and out.size() > cap + 1:
		out.resize(cap + 1)
	return {"sequences": out, "capped": capped}


static func _enum_winning_rec(level: LevelDef, state: GameState, path: Array[int], out: Array, limit: int, cache: Dictionary) -> bool:
	if limit > 0 and out.size() >= limit:
		return false
	if state.is_won():
		out.append(path.duplicate())
		return limit <= 0 or out.size() < limit
	for idx in Rules.legal_vehicle_indices_structural(level, state):
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null:
			continue
		if not child.is_won() and not is_winnable(level, child, cache):
			continue
		path.append(idx)
		var keep_going: bool = _enum_winning_rec(level, child, path, out, limit, cache)
		path.pop_back()
		if not keep_going:
			return false
	return true


static func enumerate_losing_conditions(level: LevelDef, state: GameState = null, cap: int = 1000000, cache: Variant = null) -> Dictionary:
	## Complete minimal losing-prefix cut up to cap+1 entries: every returned
	## vehicle-index prefix is legal, does not end in WIN, leaves an unwinnable
	## state, and all shorter prefixes leave winnable states. Conditions are an
	## antichain; any run that does not extend one is winning.
	var c: Dictionary = _normalise_cache(cache)
	var initial: GameState = state if state != null else Rules.initial_state(level)
	var out: Array = []
	var path: Array[int] = []
	var limit: int = cap + 1 if cap > 0 else 0
	var has_losing_memo: Dictionary = {}
	if is_winnable(level, initial, c):
		_enum_losing_rec(level, initial, path, out, limit, c, has_losing_memo)
	var capped: bool = cap > 0 and out.size() > cap
	if capped and out.size() > cap + 1:
		out.resize(cap + 1)
	return {"conditions": out, "capped": capped}


static func _has_losing_descendant(level: LevelDef, state: GameState, cache: Dictionary, memo: Dictionary) -> bool:
	var key: String = Rules.canonical_key(level, state)
	if memo.has(key):
		return bool(memo[key])
	memo[key] = false
	var result: bool = false
	for idx in Rules.legal_vehicle_indices_structural(level, state):
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null or child.is_won():
			continue
		if not is_winnable(level, child, cache):
			result = true
			break
		if _has_losing_descendant(level, child, cache, memo):
			result = true
			break
	memo[key] = result
	return result


static func _enum_losing_rec(level: LevelDef, state: GameState, path: Array[int], out: Array, limit: int, cache: Dictionary, has_losing_memo: Dictionary) -> bool:
	if limit > 0 and out.size() >= limit:
		return false
	for idx in Rules.legal_vehicle_indices_structural(level, state):
		if limit > 0 and out.size() >= limit:
			return false
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null or child.is_won():
			continue
		path.append(idx)
		if not is_winnable(level, child, cache):
			out.append(path.duplicate())
		elif _has_losing_descendant(level, child, cache, has_losing_memo):
			if not _enum_losing_rec(level, child, path, out, limit, cache, has_losing_memo):
				path.pop_back()
				return false
		path.pop_back()
	return true


static func _max_winning_depth(level: LevelDef, state: GameState, cache: Dictionary) -> int:
	if state.is_won():
		return 0
	var key: String = Rules.canonical_key(level, state)
	var memo: Dictionary = cache["depth"]
	if memo.has(key):
		return int(memo[key])
	if not is_winnable(level, state, cache):
		memo[key] = -1
		return -1
	var best: int = 0
	for idx in Rules.legal_vehicle_indices_structural(level, state):
		var child: GameState = Rules.dispatch_fast(level, state, idx)
		if child == null:
			continue
		if child.is_won() or is_winnable(level, child, cache):
			var depth: int = 1 + _max_winning_depth(level, child, cache)
			if depth > best:
				best = depth
	memo[key] = best
	return best


static func collect_metrics(level: LevelDef, state: GameState = null, cache: Variant = null) -> Dictionary:
	## Exact reachable-state metrics from `state` (default initial state).
	## Traversal follows all structurally legal single dispatches; auto-finish
	## is only a shortcut and does not alter this search graph.
	var c: Dictionary = _normalise_cache(cache)
	var initial: GameState = state if state != null else Rules.initial_state(level)

	var seen: Dictionary = {}
	var states_in_order: Array = []
	var initial_key: String = Rules.canonical_key(level, initial)
	seen[initial_key] = true
	states_in_order.append(initial)
	var head: int = 0
	while head < states_in_order.size():
		var current: GameState = states_in_order[head]
		head += 1
		for idx in Rules.legal_vehicle_indices_structural(level, current):
			var child: GameState = Rules.dispatch_fast(level, current, idx)
			if child == null:
				continue
			var child_key: String = Rules.canonical_key(level, child)
			if seen.has(child_key):
				continue
			seen[child_key] = true
			states_in_order.append(child)

	var legal_first: Array[int] = Rules.legal_vehicle_indices_structural(level, initial)
	var winning_first: int = 0
	for idx2 in legal_first:
		var child2: GameState = Rules.dispatch_fast(level, initial, idx2)
		if child2 != null and (child2.is_won() or is_winnable(level, child2, c)):
			winning_first += 1

	var metrics: Dictionary = {
		"legalFirstMoves": legal_first.size(),
		"winningFirstMoves": winning_first,
		"losingFirstMoves": legal_first.size() - winning_first,
		"reachableStates": seen.size(),
		"winningStates": 0,
		"losingStates": 0,
		"decisionStates": 0,
		"forcedStates": 0,
		"trapStates": 0,
		"autoFinishStates": 0,
		"maxSolutionDepth": max(0, _max_winning_depth(level, initial, c)),
	}

	for current2 in states_in_order:
		var won: bool = current2.is_won()
		var winnable: bool = won or is_winnable(level, current2, c)
		if winnable:
			metrics["winningStates"] += 1
		else:
			metrics["losingStates"] += 1
		if not won and Rules.can_auto_finish(level, current2):
			metrics["autoFinishStates"] += 1
		var legal_actions: Array[int] = Rules.legal_vehicle_indices_structural(level, current2)
		if winnable and not won and not legal_actions.is_empty():
			metrics["decisionStates"] += 1
			var winning_count: int = 0
			var losing_count: int = 0
			for idx3 in legal_actions:
				var child3: GameState = Rules.dispatch_fast(level, current2, idx3)
				if child3 != null and (child3.is_won() or is_winnable(level, child3, c)):
					winning_count += 1
				else:
					losing_count += 1
			if winning_count == 1:
				metrics["forcedStates"] += 1
			if losing_count > 0:
				metrics["trapStates"] += 1
	return metrics


static func solve(level: LevelDef, state: GameState = null, options: Dictionary = {}) -> SolveResult:
	var c: Dictionary = _normalise_cache(options.get("cache", null))
	var initial: GameState = state if state != null else Rules.initial_state(level)
	var result = SolveResult.new()
	result.winnable = is_winnable(level, initial, c)
	if result.winnable:
		result.witness = witness(level, initial, c)
	result.next_winning_action = next_winning_action(level, initial, c)
	var cap: int = int(options.get("solution_cap", 1000000))
	var count_result: Dictionary = count_solutions(level, initial, cap, c)
	result.solution_count = str(count_result["count"])
	result.solution_count_capped = bool(count_result["capped"])
	if bool(options.get("compute_metrics", true)):
		result.metrics = collect_metrics(level, initial, c)
	return result
