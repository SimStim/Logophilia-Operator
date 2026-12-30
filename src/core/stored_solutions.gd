extends RefCounted
## Runtime lookup over offline-stored solver metadata.
##
## `solver.solutions` holds one complete cut of the action tree, identified by
## `solutionFormat`:
##   - "vehicle_indices_v1": complete winning full vehicle-index sequences;
##   - "losing_indices_v1": complete minimal losing-prefix vehicle indices
##     (empty when allWinnable; any path extending none is winning).
## Runtime Frank hints, demo playback and early-doom checks consume this data
## without invoking the exact solver. Legacy levels without stored metadata
## keep their old fallback paths in Core/LevelScreen.

const LevelDef = preload("res://src/core/level_def.gd")
const GameState = preload("res://src/core/game_state.gd")
const Rules = preload("res://src/core/rules.gd")
const Solver = preload("res://src/core/solver.gd")

const FORMAT_VEHICLE_INDICES_V1: String = "vehicle_indices_v1"
const FORMAT_LOSING_INDICES_V1: String = "losing_indices_v1"


static func is_winning_format(level) -> bool:
	if level == null:
		return false
	return str(level.solver_metadata.get("solutionFormat", "")) == FORMAT_VEHICLE_INDICES_V1


static func is_losing_format(level) -> bool:
	if level == null:
		return false
	return str(level.solver_metadata.get("solutionFormat", "")) == FORMAT_LOSING_INDICES_V1


static func has_stored(level) -> bool:
	if level == null:
		return false
	var meta: Dictionary = level.solver_metadata
	if meta.is_empty():
		return false
	return is_winning_format(level) or is_losing_format(level)


static func is_all_winnable(level) -> bool:
	if level == null:
		return false
	return bool(level.solver_metadata.get("allWinnable", false))


static func _ensure_trie(level) -> Dictionary:
	## Action-prefix trie over the complete solution set: each node maps the
	## next vehicle index to a child node. Built lazily once per parsed level.
	var cache: Dictionary = level.solution_runtime_cache
	if cache.has("trie"):
		return cache["trie"]
	var root: Dictionary = {}
	var raw_solutions: Variant = level.solver_metadata.get("solutions", [])
	if typeof(raw_solutions) == TYPE_ARRAY:
		for raw_seq in raw_solutions:
			if typeof(raw_seq) != TYPE_ARRAY:
				continue
			var node: Dictionary = root
			for raw_idx in raw_seq:
				var idx: int = int(raw_idx)
				var child: Variant = node.get(idx, null)
				if typeof(child) != TYPE_DICTIONARY:
					child = {}
					node[idx] = child
				node = child
	cache["trie"] = root
	level.solution_runtime_cache = cache
	return root


static func new_tracker(level) -> Dictionary:
	## Per-run runtime tracker. LevelScreen resets this on every restart and
	## passes it through Core.apply_action options. It advances along the
	## player's actual action sequence, so no state replay is needed at load.
	var tracker: Dictionary = {"stored": false, "all_winnable": false, "losing": false, "node": null}
	if not has_stored(level):
		return tracker
	tracker["stored"] = true
	if is_all_winnable(level):
		tracker["all_winnable"] = true
		return tracker
	tracker["losing"] = is_losing_format(level)
	tracker["node"] = _ensure_trie(level)
	return tracker


static func advance_tracker(tracker: Variant, vehicle_index: int) -> void:
	if typeof(tracker) != TYPE_DICTIONARY:
		return
	var t: Dictionary = tracker
	if not bool(t.get("stored", false)) or bool(t.get("all_winnable", false)):
		return
	var node: Variant = t.get("node", null)
	if not bool(t.get("losing", false)):
		if typeof(node) != TYPE_DICTIONARY:
			t["node"] = null
			return
		t["node"] = (node as Dictionary).get(vehicle_index, null)
		return
	# Losing-condition trie: reaching an empty leaf is doom; a missing edge
	# means this action history is outside every losing condition (safe).
	if typeof(node) != TYPE_DICTIONARY:
		return
	var node_dict: Dictionary = node
	if node_dict.is_empty():
		return
	var next_v: Variant = node_dict.get(vehicle_index, null)
	if typeof(next_v) == TYPE_DICTIONARY:
		t["node"] = next_v
	else:
		t["node"] = null


static func tracker_is_winnable(tracker: Variant) -> bool:
	if typeof(tracker) != TYPE_DICTIONARY:
		return false
	var t: Dictionary = tracker
	if not bool(t.get("stored", false)):
		return false
	if bool(t.get("all_winnable", false)):
		return true
	var node: Variant = t.get("node", null)
	if bool(t.get("losing", false)):
		if typeof(node) != TYPE_DICTIONARY:
			return true
		return not (node as Dictionary).is_empty()
	return typeof(node) == TYPE_DICTIONARY


static func _ensure_winning_state_keys(level) -> Dictionary:
	## Stateless fallback for direct Core calls without a run tracker:
	## replay stored solutions once with shared-prefix reuse and collect the
	## canonical keys of every winning prefix state.
	var cache: Dictionary = level.solution_runtime_cache
	if cache.has("winning_state_keys"):
		return cache["winning_state_keys"]
	var winning: Dictionary = {}
	var initial: GameState = Rules.initial_state(level)
	winning[Rules.canonical_key(level, initial)] = true
	var raw_solutions: Variant = level.solver_metadata.get("solutions", [])
	if typeof(raw_solutions) == TYPE_ARRAY:
		var prefix_states: Array = [initial]
		var prev_seq: Array = []
		for raw_seq in raw_solutions:
			if typeof(raw_seq) != TYPE_ARRAY:
				continue
			var seq: Array = raw_seq
			var common: int = 0
			var min_len: int = min(prev_seq.size(), seq.size())
			while common < min_len and int(prev_seq[common]) == int(seq[common]):
				common += 1
			while prefix_states.size() > common + 1:
				prefix_states.pop_back()
			var seq_valid: bool = true
			for step in range(common, seq.size()):
				var current: GameState = prefix_states[prefix_states.size() - 1]
				var child: GameState = Rules.dispatch_fast(level, current, int(seq[step]))
				if child == null:
					seq_valid = false
					break
				prefix_states.append(child)
				winning[Rules.canonical_key(level, child)] = true
			if not seq_valid:
				prefix_states = [initial]
				prev_seq = []
			else:
				prev_seq = seq
	cache["winning_state_keys"] = winning
	level.solution_runtime_cache = cache
	return winning


static func is_winnable(level, state: GameState, tracker: Variant = null) -> bool:
	if state.is_won():
		return true
	if not has_stored(level):
		return false
	if is_all_winnable(level):
		return true
	if typeof(tracker) == TYPE_DICTIONARY:
		var t: Dictionary = tracker
		if bool(t.get("stored", false)):
			return tracker_is_winnable(t)
	if is_losing_format(level):
		# State snapshots do not carry dispatch order; exact fallback for
		# stateless Core calls without a run tracker.
		return Solver.is_winnable(level, state)
	var keys: Dictionary = _ensure_winning_state_keys(level)
	return keys.has(Rules.canonical_key(level, state))


static func _ok_action(level, vehicle_index: int) -> Dictionary:
	return {
		"ok": true,
		"vehicle_id": level.vehicles[vehicle_index].id,
		"vehicle_index": vehicle_index,
		"reason": "",
	}


static func _fail_action(reason: String) -> Dictionary:
	return {"ok": false, "vehicle_id": "", "vehicle_index": -1, "reason": reason}


static func next_winning_action(level, state: GameState, tracker: Variant = null) -> Dictionary:
	## Call Frank query backed by stored solutions. Read-only; returns one
	## legal winning dispatch, or {ok:false}. For allWinnable levels any legal
	## move is winning, so pick the first legal one deterministically.
	if state.is_won():
		return _fail_action("won")
	if not has_stored(level):
		return _fail_action("not_winnable")
	if is_all_winnable(level):
		var legal_all: Array[int] = Rules.legal_vehicle_indices_structural(level, state)
		if legal_all.is_empty():
			return _fail_action("not_winnable")
		# Any legal move wins; pick a deterministic pseudo-random legal move
		# from the state key (no RNG in the pure rules core).
		var pick: int = abs(Rules.canonical_key(level, state).hash()) % legal_all.size()
		return _ok_action(level, legal_all[pick])
	if is_losing_format(level):
		var legal_lose: Array[int] = Rules.legal_vehicle_indices_structural(level, state)
		if legal_lose.is_empty():
			return _fail_action("not_winnable")
		if typeof(tracker) == TYPE_DICTIONARY:
			var tl: Dictionary = tracker
			if bool(tl.get("stored", false)):
				var node_l: Variant = tl.get("node", null)
				if typeof(node_l) == TYPE_DICTIONARY and (node_l as Dictionary).is_empty():
					return _fail_action("not_winnable")
				for idx_l in legal_lose:
					if typeof(node_l) == TYPE_DICTIONARY:
						var child_l: Variant = (node_l as Dictionary).get(idx_l, null)
						if typeof(child_l) == TYPE_DICTIONARY and (child_l as Dictionary).is_empty():
							continue
					return _ok_action(level, idx_l)
				return _fail_action("no_winning_action")
		# Stateless fallback without action history: use exact solver.
		return Solver.next_winning_action(level, state)
	if typeof(tracker) == TYPE_DICTIONARY:
		var t: Dictionary = tracker
		if bool(t.get("stored", false)):
			var node_v: Variant = t.get("node", null)
			if typeof(node_v) != TYPE_DICTIONARY:
				return _fail_action("not_winnable")
			var node: Dictionary = node_v
			for idx in Rules.legal_vehicle_indices_structural(level, state):
				if node.has(idx):
					return _ok_action(level, idx)
			return _fail_action("no_winning_action")
	var keys: Dictionary = _ensure_winning_state_keys(level)
	if not keys.has(Rules.canonical_key(level, state)):
		return _fail_action("not_winnable")
	for idx2 in Rules.legal_vehicle_indices_structural(level, state):
		var child: GameState = Rules.dispatch_fast(level, state, idx2)
		if child == null:
			continue
		if child.is_won() or keys.has(Rules.canonical_key(level, child)):
			return _ok_action(level, idx2)
	return _fail_action("no_winning_action")


static func next_witness_step(level, state: GameState) -> String:
	## Demo playback: stored witness is a full dispatch order from the initial
	## state. Demo mode disables auto-resolution and dispatches one bus per
	## action, so state.action_count is the witness cursor.
	if not has_stored(level):
		return ""
	var raw_witness: Variant = level.solver_metadata.get("witness", [])
	if typeof(raw_witness) != TYPE_ARRAY:
		return ""
	var witness: Array = raw_witness
	var step: int = int(state.action_count)
	if step < 0 or step >= witness.size():
		return ""
	var raw_id: Variant = witness[step]
	if typeof(raw_id) != TYPE_STRING:
		return ""
	return str(raw_id)
