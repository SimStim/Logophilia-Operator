extends SceneTree
## Fresh GDScript oracle for M1 Rust/GDScript differential verification.
## Usage:
##   godot --headless --path . --script res://tools/levelgen_rs/diff_oracle.gd -- \
##       --out <report.json> [--cap <N>] [--state-digest] <level.json>...

const LevelDef = preload("res://src/core/level_def.gd")
const VehicleTypes = preload("res://src/core/vehicle_types.gd")
const Rules = preload("res://src/core/rules.gd")
const Solver = preload("res://src/core/solver.gd")
const Geometry = preload("res://src/core/geometry.gd")
const ProofBuilder = preload("res://tools/proof_builder.gd")

const TYPES_PATH: String = "res://data/vehicle_types.json"
const DIGEST_MOD: int = 1000000007


func _hash_bytes(h: int, bytes: PackedByteArray) -> int:
	var out: int = h
	for b in bytes:
		out = (out * 131 + int(b)) % DIGEST_MOD
	return out


func _digest_sequences(seqs: Array) -> int:
	var h: int = 0
	for seq in seqs:
		var s: Array = seq
		h = (h * 131 + s.size() + 1) % DIGEST_MOD
		for raw_idx in s:
			h = (h * 131 + int(raw_idx) + 1) % DIGEST_MOD
	h = (h * 131 + seqs.size()) % DIGEST_MOD
	return h


func _state_graph_digest(level, initial) -> Dictionary:
	var seen: Dictionary = {}
	var states: Array = []
	var initial_key: String = Rules.canonical_key(level, initial)
	seen[initial_key] = true
	states.append(initial)
	var head: int = 0
	while head < states.size():
		var current = states[head]
		head += 1
		for idx in Rules.legal_vehicle_indices_structural(level, current):
			var child = Rules.dispatch_fast(level, current, idx)
			if child == null:
				continue
			var key: String = Rules.canonical_key(level, child)
			if seen.has(key):
				continue
			seen[key] = true
			states.append(child)
	var h: int = 0
	for state in states:
		var key2: String = Rules.canonical_key(level, state)
		h = _hash_bytes(h, key2.to_utf8_buffer())
		h = (h * 131 + 10) % DIGEST_MOD
		for idx2 in Rules.legal_vehicle_indices_structural(level, state):
			var child2 = Rules.dispatch_fast(level, state, idx2)
			if child2 == null:
				continue
			var ckey: String = Rules.canonical_key(level, child2)
			h = _hash_bytes(h, ckey.to_utf8_buffer())
			h = (h * 131 + 11) % DIGEST_MOD
	h = (h * 131 + states.size()) % DIGEST_MOD
	return {"state_count": states.size(), "digest": h}


func _level_report(level, cap_solutions: int, with_state_digest: bool) -> Dictionary:
	var initial = Rules.initial_state(level)
	var initial_key: String = Rules.canonical_key(level, initial)
	var cache = Solver.new_cache()
	var solve = Solver.solve(level, initial, {"solution_cap": cap_solutions, "cache": cache})
	var proof_res: Dictionary = ProofBuilder.build_solver_block(
		level, initial, cap_solutions, cache, solve.metrics, true
	)
	var solver_block: Dictionary = proof_res.get("solver", {})
	var solutions: Array = solver_block.get("solutions", [])

	var blockers: Array = []
	for i in range(level.vehicles.size()):
		blockers.append(Geometry.forward_blocker_ids(level, i))
	var peel: Dictionary = Geometry.peel(level)

	var nwa: Dictionary = solve.next_winning_action
	var proof_json: Dictionary = {
		"ok": bool(proof_res.get("ok", false)),
		"reason": str(proof_res.get("reason", "")),
		"all_winnable": bool(proof_res.get("allWinnable", false)),
		"solution_format": str(proof_res.get("solutionFormat", "")),
		"solution_count": str(proof_res.get("solutionCount", "")),
		"solution_count_capped": bool(proof_res.get("solutionCountCapped", false)),
		"stored_kind": str(proof_res.get("storedKind", "")),
		"stored_count": int(proof_res.get("storedCount", 0)),
		"solutions_count": solutions.size(),
		"solutions_digest": _digest_sequences(solutions),
	}
	var report: Dictionary = {
		"winnable": bool(solve.winnable),
		"witness": solve.witness,
		"next_winning_action": {
			"ok": bool(nwa.get("ok", false)),
			"vehicle_id": str(nwa.get("vehicle_id", "")),
			"reason": str(nwa.get("reason", "")),
		},
		"metrics": solve.metrics,
		"solution_count": str(solve.solution_count),
		"solution_count_capped": bool(solve.solution_count_capped),
		"proof": proof_json,
		"geometry": {
			"blockers": blockers,
			"peel_ok": bool(peel.get("ok", false)),
			"peel_remaining": peel.get("remaining_indices", []),
		},
		"initial_key": initial_key,
	}
	if with_state_digest:
		report["state_digest"] = _state_graph_digest(level, initial)
	return report


func _initialize() -> void:
	var args: Array = OS.get_cmdline_user_args()
	var out_path: String = ""
	var cap_solutions: int = 5000
	var with_state_digest: bool = false
	var files: Array[String] = []
	var i: int = 0
	while i < args.size():
		var arg: String = str(args[i])
		if arg == "--out":
			i += 1
			if i < args.size():
				out_path = str(args[i])
		elif arg == "--cap":
			i += 1
			if i < args.size():
				cap_solutions = int(str(args[i]))
		elif arg == "--state-digest":
			with_state_digest = true
		else:
			files.append(arg)
		i += 1
	if out_path == "" or files.is_empty():
		printerr("Usage: diff_oracle.gd -- --out <report.json> [--cap N] [--state-digest] <level.json>...")
		quit(2)
		return
	var types_res: Dictionary = VehicleTypes.load_file(TYPES_PATH)
	var caps: Dictionary = types_res.get("capacities", {})
	var levels: Dictionary = {}
	for path in files:
		var parsed: Dictionary = LevelDef.from_file(path, caps)
		if not bool(parsed.get("ok", false)):
			printerr("parse failed: %s errors=%s" % [path, str(parsed.get("errors", []))])
			quit(1)
			return
		var level = parsed["level"]
		var base: String = path.get_file()
		levels[base] = _level_report(level, cap_solutions, with_state_digest)
	var doc: Dictionary = {"levels": levels}
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		printerr("cannot write report: " + out_path)
		quit(1)
		return
	f.store_string(JSON.stringify(doc, "  "))
	f.close()
	quit(0)
