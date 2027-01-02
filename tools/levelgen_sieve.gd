extends SceneTree
## M3 authoritative GDScript sieve for Rust-staged level candidates.
##
## Reads <staging>/manifest.json plus raw candidate gameplay JSON written by
## tools/levelgen_rs, runs canonical GDScript parse/structural validation,
## exact Solver, ProofBuilder, contentHash, metrics and current score/tier,
## compares Rust manifest diagnostics against fresh GDScript recomputation,
## and atomically accepts only fully verified levels into data/levels/all/
## (or --out-dir). Also audits the manifest's deterministic sample of
## Rust-rejected candidates to monitor false-negative pruning.
##
## Usage:
##   godot --headless --path . --script res://tools/levelgen_sieve.gd -- \
##       --staging <dir> [--out-dir <dir>] [--report <path>] \
##       [--max-solutions N] [--audit-limit N] [--dry-run] [--no-tier-budget]
##
## The report defaults to <staging>/sieve_report.json.

const LevelDef = preload("res://src/core/level_def.gd")
const VehicleTypes = preload("res://src/core/vehicle_types.gd")
const Validator = preload("res://src/core/validator.gd")
const Rules = preload("res://src/core/rules.gd")
const Solver = preload("res://src/core/solver.gd")
const ContentBounds = preload("res://src/core/content_bounds.gd")
const ProofBuilder = preload("res://tools/proof_builder.gd")
const LevelPipeline = preload("res://tools/level_pipeline.gd")
const Scoring = preload("res://src/app/scoring.gd")

const TYPES_PATH: String = "res://data/vehicle_types.json"
const LEVEL_CONFIG_PATH: String = "res://tools/level_config.json"
const STRUCTURAL_OPTS: Dictionary = {
	"check_solver": false,
	"verify_hash": false,
	"require_hash": false,
	"require_solver": false,
}
const STANDARD_METRIC_KEYS: Array[String] = [
	"legalFirstMoves", "winningFirstMoves", "losingFirstMoves",
	"reachableStates", "winningStates", "losingStates",
	"decisionStates", "forcedStates", "trapStates",
	"autoFinishStates", "maxSolutionDepth",
]
const TOOL_METRIC_KEYS: Array[String] = [
	"choiceStates", "criticalStates", "riskyStates",
	"minTrapDepth", "minAutoFinishDepth", "earlyAutoFinishStates",
]
const LAYOUT_QUALITY_KEYS: Array[String] = [
	"distinctAngles", "nonCardinalAngles", "initialUnblocked",
	"blockedVehicles", "maxBlockers", "maxBlockerDepth",
	"minDispatchesBeforeAllUnblocked",
]
const EARLY_AUTO_FINISH_DEPTH: int = 2
const UNCOMMON_MAX_SCORE: int = 1999
const RARE_MAX_SCORE: int = 2999
const EPIC_MAX_SCORE: int = 3999

var _tmp_counter: int = 0


func _usage() -> void:
	printerr(
		"Usage: levelgen_sieve.gd -- --staging <dir> [--out-dir <dir>] [--report <path>] " +
		"[--max-solutions N] [--audit-limit N] [--dry-run] [--no-tier-budget]"
	)


func _parse_args(raw_args: PackedStringArray) -> Dictionary:
	var opts: Dictionary = {
		"ok": true,
		"staging": "",
		"out_dir": "",
		"report": "",
		"max_solutions": 1000000,
		"audit_limit": 0,
		"dry_run": false,
		"enforce_tier_budget": true,
	}
	var i: int = 0
	while i < raw_args.size():
		var arg: String = str(raw_args[i])
		if arg == "--help" or arg == "-h":
			opts["ok"] = false
			return opts
		if arg == "--dry-run":
			opts["dry_run"] = true
			i += 1
			continue
		if arg == "--no-tier-budget":
			opts["enforce_tier_budget"] = false
			i += 1
			continue
		if arg.begins_with("--"):
			var key: String = ""
			var value: String = ""
			var eq: int = arg.find("=")
			if eq >= 0:
				key = arg.substr(2, eq - 2)
				value = arg.substr(eq + 1)
			else:
				key = arg.substr(2)
				if i + 1 >= raw_args.size():
					printerr("missing value for --" + key)
					opts["ok"] = false
					return opts
				i += 1
				value = str(raw_args[i])
			match key:
				"staging":
					opts["staging"] = value
				"out-dir":
					opts["out_dir"] = value
				"report":
					opts["report"] = value
				"max-solutions":
					var ms: int = int(value)
					if ms <= 0:
						printerr("--max-solutions must be positive")
						opts["ok"] = false
						return opts
					opts["max_solutions"] = ms
				"audit-limit":
					var al: int = int(value)
					if al < 0:
						printerr("--audit-limit must be >= 0")
						opts["ok"] = false
						return opts
					opts["audit_limit"] = al
				_:
					printerr("unknown option: --" + key)
					opts["ok"] = false
					return opts
			i += 1
			continue
		if str(opts["staging"]) == "":
			opts["staging"] = arg
		else:
			printerr("unexpected argument: " + arg)
			opts["ok"] = false
			return opts
		i += 1
	if str(opts["staging"]) == "":
		printerr("--staging is required")
		opts["ok"] = false
	return opts


static func _fs_path(raw: String) -> String:
	if raw.begins_with("res://") or raw.begins_with("user://"):
		return ProjectSettings.globalize_path(raw)
	if raw.begins_with("/"):
		return raw
	return ProjectSettings.globalize_path("res://" + raw)


static func _display_path(abs_path: String) -> String:
	var root: String = ProjectSettings.globalize_path("res://")
	if abs_path.begins_with(root):
		return "res://" + abs_path.substr(root.length())
	return abs_path


static func _is_integral(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return false
		return f == floor(f)
	return false


static func _normalise_json_value(value: Variant) -> Variant:
	if typeof(value) == TYPE_FLOAT and _is_integral(value):
		return int(value)
	if typeof(value) == TYPE_ARRAY:
		var arr: Array = []
		for item in value:
			arr.append(_normalise_json_value(item))
		return arr
	if typeof(value) == TYPE_DICTIONARY:
		var out: Dictionary = {}
		for k in (value as Dictionary).keys():
			out[k] = _normalise_json_value(value[k])
		return out
	return value


static func _join_errors(errors: Variant) -> String:
	if typeof(errors) != TYPE_ARRAY:
		return str(errors)
	var parts: PackedStringArray = PackedStringArray()
	for raw in errors:
		parts.append(str(raw))
	return "; ".join(parts)


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "not found: " + path, "data": null}
	var text: String = FileAccess.get_file_as_string(path)
	var parser := JSON.new()
	var err: int = parser.parse(text)
	if err != OK:
		return {
			"ok": false,
			"error": "JSON parse error at line %d: %s" % [parser.get_error_line(), parser.get_error_message()],
			"data": null,
		}
	return {"ok": true, "error": "", "data": _normalise_json_value(parser.data)}


func _write_text_atomic(path: String, text: String, refuse_overwrite: bool = true) -> bool:
	var dir: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var mk: int = DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return false
	_tmp_counter += 1
	var tmp: String = path + ".tmp." + str(OS.get_process_id()) + "." + str(_tmp_counter)
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	if FileAccess.file_exists(path):
		if refuse_overwrite:
			DirAccess.remove_absolute(tmp)
			return false
		DirAccess.remove_absolute(path)
	var err: int = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true


static func _load_level_config() -> Dictionary:
	var fallback: Dictionary = {
		"all_dir": _fs_path("data/levels/all"),
		"free_dir": _fs_path("data/levels/free"),
		"paid_dir": _fs_path("data/levels/paid"),
	}
	var cfg_path: String = _fs_path(LEVEL_CONFIG_PATH)
	if not FileAccess.file_exists(cfg_path):
		return fallback
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(cfg_path)) != OK:
		return fallback
	if typeof(parser.data) != TYPE_DICTIONARY:
		return fallback
	var cfg: Dictionary = _normalise_json_value(parser.data)
	return {
		"all_dir": _fs_path(str(cfg.get("allDir", "data/levels/all"))),
		"free_dir": _fs_path(str(cfg.get("freeDir", "data/levels/free"))),
		"paid_dir": _fs_path(str(cfg.get("paidDir", "data/levels/paid"))),
	}


static func _list_json_files(dir: String) -> Array:
	var out: Array = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var d: DirAccess = DirAccess.open(dir)
	if d == null:
		return out
	d.list_dir_begin()
	var fname: String = d.get_next()
	while fname != "":
		if not d.current_is_dir() and fname.ends_with(".json"):
			out.append(fname)
		fname = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


static func _parse_level_number(file_name: String) -> int:
	if not file_name.begins_with("level-") or not file_name.ends_with(".json"):
		return -1
	var mid: String = file_name.substr(6, file_name.length() - 11)
	if mid.is_empty():
		return -1
	for i in range(mid.length()):
		var code: int = mid.unicode_at(i)
		if code < 48 or code > 57:
			return -1
	return int(mid)


static func _next_level_number(out_dir: String) -> int:
	var max_num: int = 0
	for fname in _list_json_files(out_dir):
		var n: int = _parse_level_number(str(fname))
		if n > max_num:
			max_num = n
	return max_num + 1


static func _scan_existing_hashes(dirs: Array) -> Dictionary:
	var hashes: Dictionary = {}
	var seen_dirs: Dictionary = {}
	for raw_dir in dirs:
		var dir: String = _fs_path(str(raw_dir))
		if seen_dirs.has(dir):
			continue
		seen_dirs[dir] = true
		for raw_name in _list_json_files(dir):
			var name: String = str(raw_name)
			var loaded: Dictionary = _load_json_file_simple(dir.path_join(name))
			if not bool(loaded["ok"]):
				continue
			if typeof(loaded["data"]) != TYPE_DICTIONARY:
				continue
			var data: Dictionary = loaded["data"]
			var h: Variant = data.get("contentHash", "")
			if typeof(h) == TYPE_STRING and str(h) != "":
				hashes[str(h)] = name
	return hashes


static func _load_json_file_simple(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "data": null}
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		return {"ok": false, "data": null}
	return {"ok": true, "data": _normalise_json_value(parser.data)}


static func _tier_for_level(losing_states: int, base_score: int) -> String:
	if losing_states == 0:
		return "common"
	if base_score <= UNCOMMON_MAX_SCORE:
		return "uncommon"
	if base_score <= RARE_MAX_SCORE:
		return "rare"
	if base_score <= EPIC_MAX_SCORE:
		return "epic"
	return "legendary"


static func _compute_tool_metrics(level, initial, cache: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"choiceStates": 0,
		"criticalStates": 0,
		"riskyStates": 0,
		"minTrapDepth": -1,
		"minAutoFinishDepth": -1,
		"earlyAutoFinishStates": 0,
	}
	var seen: Dictionary = {}
	seen[Rules.canonical_key(level, initial)] = true
	var states: Array = [initial]
	var depths: Array[int] = [0]
	var head: int = 0
	while head < states.size():
		var current = states[head]
		var depth: int = depths[head]
		head += 1
		var won: bool = current.is_won()
		var winnable: bool = won or Solver.is_winnable(level, current, cache)
		if not winnable:
			var mtd: int = int(out["minTrapDepth"])
			if mtd < 0 or depth < mtd:
				out["minTrapDepth"] = depth
		if not won and Rules.can_auto_finish(level, current):
			var mad: int = int(out["minAutoFinishDepth"])
			if mad < 0 or depth < mad:
				out["minAutoFinishDepth"] = depth
			if depth <= EARLY_AUTO_FINISH_DEPTH:
				out["earlyAutoFinishStates"] = int(out["earlyAutoFinishStates"]) + 1
		var legal: Array[int] = Rules.legal_vehicle_indices_structural(level, current)
		var winning_count: int = 0
		var losing_count: int = 0
		for idx in legal:
			var child = Rules.dispatch_fast(level, current, idx)
			if child == null:
				continue
			var child_winnable: bool = child.is_won() or Solver.is_winnable(level, child, cache)
			if child_winnable:
				winning_count += 1
			else:
				losing_count += 1
			var key: String = Rules.canonical_key(level, child)
			if not seen.has(key):
				seen[key] = true
				states.append(child)
				depths.append(depth + 1)
		if winnable and not won and not legal.is_empty():
			if legal.size() >= 2:
				out["choiceStates"] = int(out["choiceStates"]) + 1
			if winning_count == 1 and losing_count > 0:
				out["criticalStates"] = int(out["criticalStates"]) + 1
			if winning_count >= 2 and losing_count > 0:
				out["riskyStates"] = int(out["riskyStates"]) + 1
	return out


static func _compare_int_map(prefix: String, rust_raw: Variant, gds: Dictionary, keys: Array[String], out: Array) -> void:
	if typeof(rust_raw) != TYPE_DICTIONARY:
		out.append(prefix + ": missing in Rust manifest")
		return
	var rust: Dictionary = rust_raw
	for raw_key in keys:
		var key: String = str(raw_key)
		if not rust.has(key):
			out.append("%s.%s missing in Rust manifest" % [prefix, key])
			continue
		var rv: Variant = rust[key]
		if not _is_integral(rv):
			out.append("%s.%s non-integer rust=%s" % [prefix, key, str(rv)])
			continue
		if not gds.has(key):
			out.append("%s.%s missing in GDScript result" % [prefix, key])
			continue
		var r_int: int = int(rv)
		var g_int: int = int(gds[key])
		if r_int != g_int:
			out.append("%s.%s rust=%d gds=%d" % [prefix, key, r_int, g_int])


static func _parse_reason_budget(reason: String) -> int:
	var marker: String = "budget="
	var idx: int = reason.find(marker)
	if idx < 0:
		return -1
	var rest: String = reason.substr(idx + marker.length())
	var end: int = rest.find(" ")
	if end >= 0:
		rest = rest.substr(0, end)
	if rest.is_empty():
		return -1
	for i in range(rest.length()):
		var code: int = rest.unicode_at(i)
		if code < 48 or code > 57:
			return -1
	return int(rest)


func _verify_candidate(
	data: Dictionary,
	entry: Dictionary,
	capacities: Dictionary,
	max_solutions: int,
	enforce_tier_budget: bool,
	existing_hashes: Dictionary
) -> Dictionary:
	if data.has("solver") or data.has("contentHash") or data.has("solutions"):
		return {
			"ok": false,
			"stage": "contract",
			"reason": "candidate must not contain trusted solver/contentHash/proof artefacts",
			"disagreements": [],
		}
	var target_tier: String = str(entry.get("target_tier", ""))
	if not LevelDef.VALID_TIERS.has(target_tier):
		return {
			"ok": false,
			"stage": "manifest",
			"reason": "invalid target_tier '%s'" % target_tier,
			"disagreements": [],
		}
	var work: Dictionary = data.duplicate(true)
	work["tier"] = target_tier
	var parsed: Dictionary = LevelDef.from_dict(work, capacities)
	if not bool(parsed["ok"]):
		return {
			"ok": false,
			"stage": "parse",
			"reason": _join_errors(parsed["errors"]),
			"disagreements": [],
		}
	var level = parsed["level"]
	var structural: Dictionary = Validator.validate_level(level, STRUCTURAL_OPTS)
	if not bool(structural["ok"]):
		return {
			"ok": false,
			"stage": "structural",
			"reason": _join_errors(structural["errors"]),
			"disagreements": [],
		}
	var content_hash: String = level.content_hash()
	if existing_hashes.has(content_hash):
		return {
			"ok": false,
			"stage": "duplicate_hash",
			"reason": "duplicate contentHash (%s)" % str(existing_hashes[content_hash]),
			"disagreements": [],
			"content_hash": content_hash,
		}
	var initial = Rules.initial_state(level)
	var cache: Dictionary = Solver.new_cache()
	var winnable: bool = Solver.is_winnable(level, initial, cache)
	if not winnable:
		return {
			"ok": false,
			"stage": "unwinnable",
			"reason": "level is not winnable",
			"disagreements": [],
			"content_hash": content_hash,
		}
	var metrics: Dictionary = Solver.collect_metrics(level, initial, cache)
	var tool_metrics: Dictionary = _compute_tool_metrics(level, initial, cache)
	var layout_quality: Dictionary = LevelPipeline.layout_quality(level)
	var losing_states: int = int(metrics.get("losingStates", 0))
	var base_score: int = int(Scoring.base_score_from_metrics(metrics))
	var final_tier: String = _tier_for_level(losing_states, base_score)
	var reachable: int = int(metrics.get("reachableStates", 0))
	if enforce_tier_budget:
		var max_reachable: int = ContentBounds.max_reachable_states(final_tier)
		if reachable > max_reachable:
			return {
				"ok": false,
				"stage": "over_tier_budget",
				"reason": "reachableStates %d exceeds %s-tier solver budget %d (target_tier=%s)" % [
					reachable, final_tier, max_reachable, target_tier
				],
				"disagreements": [],
				"metrics": metrics,
				"final_tier": final_tier,
				"base_score": base_score,
				"content_hash": content_hash,
			}
	var disagreements: Array = []
	if entry.has("winnable"):
		if bool(entry.get("winnable", false)) != true:
			disagreements.append("winnable rust=%s gds=true" % str(entry.get("winnable")))
	else:
		disagreements.append("winnable missing in Rust manifest")
	_compare_int_map("metrics", entry.get("metrics", null), metrics, STANDARD_METRIC_KEYS, disagreements)
	_compare_int_map("tool_metrics", entry.get("tool_metrics", null), tool_metrics, TOOL_METRIC_KEYS, disagreements)
	_compare_int_map("layout_quality", entry.get("layout_quality", null), layout_quality, LAYOUT_QUALITY_KEYS, disagreements)
	var rust_cap: int = int(entry.get("solution_cap", max_solutions))
	if rust_cap <= 0:
		rust_cap = max_solutions
	if entry.has("solution_count"):
		var count_res: Dictionary = Solver.count_solutions(level, initial, rust_cap, cache)
		var gd_count: String = str(count_res["count"])
		var rust_count: String = str(entry.get("solution_count", ""))
		if gd_count != rust_count:
			disagreements.append("solution_count rust=%s gds=%s (cap=%d)" % [rust_count, gd_count, rust_cap])
		if entry.has("solution_count_capped"):
			var rust_capped: bool = bool(entry.get("solution_count_capped", false))
			var gd_capped: bool = bool(count_res["capped"])
			if rust_capped != gd_capped:
				disagreements.append("solution_count_capped rust=%s gds=%s (cap=%d)" % [
					str(rust_capped), str(gd_capped), rust_cap
				])
	else:
		disagreements.append("solution_count missing in Rust manifest")
	if not disagreements.is_empty():
		return {
			"ok": false,
			"stage": "rust_disagreement",
			"reason": _join_errors(disagreements),
			"disagreements": disagreements,
			"metrics": metrics,
			"tool_metrics": tool_metrics,
			"layout_quality": layout_quality,
			"final_tier": final_tier,
			"base_score": base_score,
			"content_hash": content_hash,
		}
	var proof: Dictionary = ProofBuilder.build_solver_block(level, initial, max_solutions, cache, metrics, true)
	if not bool(proof.get("ok", false)):
		return {
			"ok": false,
			"stage": "proof",
			"reason": str(proof.get("reason", "proof_failed")),
			"disagreements": [],
			"metrics": metrics,
			"final_tier": final_tier,
			"base_score": base_score,
			"content_hash": content_hash,
		}
	var final_data: Dictionary = data.duplicate(true)
	final_data["tier"] = final_tier
	final_data["id"] = "level-candidate"
	final_data["title"] = "Level Candidate"
	final_data["contentHash"] = content_hash
	final_data["solver"] = proof["solver"]
	var full: Dictionary = Validator.validate_dict(final_data, capacities, {})
	if not bool(full["ok"]):
		return {
			"ok": false,
			"stage": "validator",
			"reason": _join_errors(full["errors"]),
			"disagreements": [],
			"metrics": metrics,
			"final_tier": final_tier,
			"base_score": base_score,
			"content_hash": content_hash,
		}
	return {
		"ok": true,
		"stage": "accepted",
		"reason": "",
		"disagreements": [],
		"level": level,
		"metrics": metrics,
		"tool_metrics": tool_metrics,
		"layout_quality": layout_quality,
		"base_score": base_score,
		"final_tier": final_tier,
		"content_hash": content_hash,
		"proof": proof,
		"final_data": final_data,
		"solution_count": str(proof["solutionCount"]),
		"solution_count_capped": bool(proof["solutionCountCapped"]),
		"solution_format": str(proof["solutionFormat"]),
		"stored_kind": str(proof["storedKind"]),
		"stored_count": int(proof["storedCount"]),
	}


func _audit_rejected_sample(
	sample: Dictionary,
	staging_abs: String,
	capacities: Dictionary,
	max_solutions: int
) -> Dictionary:
	var rust_stage: String = str(sample.get("stage", ""))
	var rust_reason: String = str(sample.get("reason", ""))
	var out: Dictionary = {
		"job_id": str(sample.get("job_id", "")),
		"spec_id": str(sample.get("spec_id", "")),
		"seed": sample.get("seed", 0),
		"target_tier": str(sample.get("target_tier", "")),
		"rust_stage": rust_stage,
		"rust_reason": rust_reason,
		"candidate_file": str(sample.get("candidate_file", "")),
		"gds_structural_ok": false,
		"gds_structural_errors": [],
		"gds_winnable": false,
		"gds_reachable": -1,
		"gds_over_tier_budget": false,
		"gds_base_score": 0,
		"gds_final_tier": "",
		"disposition": "audit_error",
		"details": "",
		"disagreements": [],
	}
	var rel: String = str(out["candidate_file"])
	if rel.is_empty():
		out["details"] = "missing candidate_file"
		return out
	var loaded: Dictionary = _read_json(staging_abs.path_join(rel))
	if not bool(loaded["ok"]):
		out["details"] = str(loaded["error"])
		return out
	if typeof(loaded["data"]) != TYPE_DICTIONARY:
		out["details"] = "candidate JSON root is not an object"
		return out
	var data: Dictionary = loaded["data"]
	if data.has("solver") or data.has("contentHash") or data.has("solutions"):
		out["details"] = "rejected sample contains trusted build artefacts"
		return out
	var target_tier: String = str(out["target_tier"])
	if not LevelDef.VALID_TIERS.has(target_tier):
		target_tier = "common"
	var work: Dictionary = data.duplicate(true)
	work["tier"] = target_tier
	var parsed: Dictionary = LevelDef.from_dict(work, capacities)
	if not bool(parsed["ok"]):
		out["gds_structural_errors"] = parsed["errors"]
		var parse_confirmed: bool = rust_stage == "structural" or rust_stage == "parse"
		out["disposition"] = "confirmed_invalid" if parse_confirmed else "unexpected_invalid"
		if not parse_confirmed:
			out["disagreements"].append(
				"rejected sample parse failed but Rust stage=%s reason=%s: %s" % [
					rust_stage, rust_reason, _join_errors(parsed["errors"])
				]
			)
		return out
	var level = parsed["level"]
	var structural: Dictionary = Validator.validate_level(level, STRUCTURAL_OPTS)
	if not bool(structural["ok"]):
		out["gds_structural_errors"] = structural["errors"]
		var structural_confirmed: bool = rust_stage == "structural" or rust_stage == "parse"
		out["disposition"] = "confirmed_invalid" if structural_confirmed else "unexpected_invalid"
		if not structural_confirmed:
			out["disagreements"].append(
				"rejected sample structural failed but Rust stage=%s reason=%s: %s" % [
					rust_stage, rust_reason, _join_errors(structural["errors"])
				]
			)
		return out
	out["gds_structural_ok"] = true
	var initial = Rules.initial_state(level)
	var cache: Dictionary = Solver.new_cache()
	var winnable: bool = Solver.is_winnable(level, initial, cache)
	out["gds_winnable"] = winnable
	var tier_budget: int = ContentBounds.max_reachable_states(target_tier)
	var reach_res: Dictionary = LevelPipeline.count_reachable_capped(level, initial, tier_budget)
	var reachable: int = int(reach_res.get("reachable", -1))
	var over_tier: bool = not bool(reach_res.get("ok", false))
	out["gds_reachable"] = reachable
	out["gds_over_tier_budget"] = over_tier
	var rust_budget: int = _parse_reason_budget(rust_reason)
	if winnable and not over_tier:
		var metrics: Dictionary = Solver.collect_metrics(level, initial, cache)
		var tool_metrics: Dictionary = _compute_tool_metrics(level, initial, cache)
		var layout_quality: Dictionary = LevelPipeline.layout_quality(level)
		var base_score: int = int(Scoring.base_score_from_metrics(metrics))
		out["gds_base_score"] = base_score
		out["gds_final_tier"] = _tier_for_level(int(metrics.get("losingStates", 0)), base_score)
		var dis: Array = []
		if sample.has("metrics"):
			_compare_int_map("metrics", sample.get("metrics"), metrics, STANDARD_METRIC_KEYS, dis)
		if sample.has("tool_metrics"):
			_compare_int_map("tool_metrics", sample.get("tool_metrics"), tool_metrics, TOOL_METRIC_KEYS, dis)
		if sample.has("layout_quality"):
			_compare_int_map("layout_quality", sample.get("layout_quality"), layout_quality, LAYOUT_QUALITY_KEYS, dis)
		if sample.has("solution_count"):
			var cap: int = int(sample.get("solution_cap", max_solutions))
			if cap <= 0:
				cap = max_solutions
			var count_res: Dictionary = Solver.count_solutions(level, initial, cap, cache)
			if str(count_res["count"]) != str(sample.get("solution_count", "")):
				dis.append("solution_count rust=%s gds=%s (cap=%d)" % [
					str(sample.get("solution_count", "")), str(count_res["count"]), cap
				])
			if sample.has("solution_count_capped") and bool(count_res["capped"]) != bool(sample.get("solution_count_capped", false)):
				dis.append("solution_count_capped rust=%s gds=%s" % [
					str(sample.get("solution_count_capped")), str(count_res["capped"])
				])
		out["disagreements"] = dis
		if rust_stage == "target":
			out["disposition"] = "target_pruned_valid" if dis.is_empty() else "rust_metric_disagreement"
		elif rust_stage == "unwinnable":
			out["disposition"] = "unexpected_valid_false_negative"
			out["disagreements"].append("rejected unwinnable sample is structurally valid and winnable in GDScript")
		elif rust_stage == "over_budget":
			if rust_budget > 0 and reachable > rust_budget:
				out["disposition"] = "rust_target_budget_pruned"
			else:
				out["disposition"] = "unexpected_valid_false_negative"
				out["disagreements"].append(
					"rejected over_budget sample reachable=%d <= rust_budget=%d and valid in GDScript" % [reachable, rust_budget]
				)
		elif rust_stage == "structural":
			out["disposition"] = "unexpected_valid_false_negative"
			out["disagreements"].append("rejected structural sample is structurally valid in GDScript")
		else:
			out["disposition"] = "audited_valid"
		return out
	if not winnable:
		if rust_stage == "unwinnable":
			out["disposition"] = "confirmed_unwinnable"
		else:
			out["disposition"] = "unexpected_unwinnable"
			out["disagreements"].append("rejected sample is unwinnable in GDScript too (Rust stage=%s)" % rust_stage)
		return out
	# winnable but over the target-tier reachable cap
	if rust_stage == "over_budget":
		out["disposition"] = "confirmed_over_budget"
	elif rust_stage == "target":
		out["disposition"] = "target_pruned_over_tier_budget"
	else:
		out["disposition"] = "confirmed_over_budget"
	return out


static func _rejection_bucket(stage: String, reason: String) -> String:
	if stage == "structural" or stage == "parse" or stage == "validator":
		return stage
	if stage == "proof":
		return "proof:" + reason
	if stage == "rust_disagreement":
		return "rust_disagreement"
	if stage == "duplicate_hash":
		return "duplicate_hash"
	if stage == "over_tier_budget":
		return "over_tier_budget"
	if stage == "unwinnable":
		return "unwinnable"
	if stage == "write_failed":
		return "write_failed"
	if stage == "contract" or stage == "manifest":
		return stage
	return stage


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var opts: Dictionary = _parse_args(args)
	if not bool(opts.get("ok", false)):
		_usage()
		quit(1)
		return
	var types_res: Dictionary = VehicleTypes.load_file(TYPES_PATH)
	if not bool(types_res["ok"]):
		printerr("vehicle type table error: " + str(types_res.get("errors", [])))
		quit(1)
		return
	var capacities: Dictionary = types_res["capacities"]
	var config: Dictionary = _load_level_config()
	var staging_abs: String = _fs_path(str(opts["staging"]))
	var out_dir_abs: String = _fs_path(str(opts["out_dir"])) if str(opts["out_dir"]) != "" else str(config["all_dir"])
	var report_abs: String = ""
	if str(opts["report"]) != "":
		report_abs = _fs_path(str(opts["report"]))
	else:
		report_abs = staging_abs.path_join("sieve_report.json")
	var max_solutions: int = int(opts["max_solutions"])
	var audit_limit: int = int(opts["audit_limit"])
	var dry_run: bool = bool(opts["dry_run"])
	var enforce_tier_budget: bool = bool(opts["enforce_tier_budget"])

	var manifest_loaded: Dictionary = _read_json(staging_abs.path_join("manifest.json"))
	if not bool(manifest_loaded["ok"]):
		printerr("manifest error: " + str(manifest_loaded["error"]))
		quit(1)
		return
	if typeof(manifest_loaded["data"]) != TYPE_DICTIONARY:
		printerr("manifest root must be an object")
		quit(1)
		return
	var manifest: Dictionary = manifest_loaded["data"]
	if not manifest.has("candidates") or typeof(manifest["candidates"]) != TYPE_ARRAY:
		printerr("manifest missing candidates array")
		quit(1)
		return
	var candidates: Array = manifest["candidates"]

	var hash_dirs: Array = [out_dir_abs, config["all_dir"], config["free_dir"], config["paid_dir"]]
	var existing_hashes: Dictionary = _scan_existing_hashes(hash_dirs)
	var next_number: int = _next_level_number(out_dir_abs)
	if not dry_run and not DirAccess.dir_exists_absolute(out_dir_abs):
		var mk_err: int = DirAccess.make_dir_recursive_absolute(out_dir_abs)
		if mk_err != OK:
			printerr("cannot create out dir: " + out_dir_abs)
			quit(1)
			return

	var accepted_entries: Array = []
	var rejected_entries: Array = []
	var disagreement_entries: Array = []
	var rejection_reasons: Dictionary = {}
	var accepted_by_tier: Dictionary = {}
	var accepted_by_target_tier: Dictionary = {}
	var disagreement_categories: Dictionary = {}
	var tier_mismatches: int = 0
	var disagreement_candidates: int = 0
	var write_failures: int = 0

	for raw_entry in candidates:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			rejected_entries.append({
				"job_id": "", "spec_id": "", "seed": 0, "target_tier": "",
				"candidate_file": "", "stage": "manifest", "reason": "candidate entry is not an object",
			})
			rejection_reasons["manifest"] = int(rejection_reasons.get("manifest", 0)) + 1
			continue
		var entry: Dictionary = raw_entry
		var job_id: String = str(entry.get("job_id", ""))
		var spec_id: String = str(entry.get("spec_id", ""))
		var seed_value: Variant = entry.get("seed", 0)
		var target_tier: String = str(entry.get("target_tier", ""))
		var rel_file: String = str(entry.get("candidate_file", ""))
		var reject_base: Dictionary = {
			"job_id": job_id,
			"spec_id": spec_id,
			"seed": seed_value,
			"target_tier": target_tier,
			"candidate_file": rel_file,
		}
		if rel_file.is_empty():
			reject_base["stage"] = "manifest"
			reject_base["reason"] = "missing candidate_file"
			rejected_entries.append(reject_base)
			rejection_reasons["manifest"] = int(rejection_reasons.get("manifest", 0)) + 1
			continue
		var loaded: Dictionary = _read_json(staging_abs.path_join(rel_file))
		if not bool(loaded["ok"]) or typeof(loaded["data"]) != TYPE_DICTIONARY:
			reject_base["stage"] = "parse_file"
			reject_base["reason"] = str(loaded.get("error", "candidate root is not an object"))
			rejected_entries.append(reject_base)
			rejection_reasons["parse_file"] = int(rejection_reasons.get("parse_file", 0)) + 1
			continue
		var data: Dictionary = loaded["data"]
		var verify: Dictionary = _verify_candidate(
			data, entry, capacities, max_solutions, enforce_tier_budget, existing_hashes
		)
		if not bool(verify.get("ok", false)):
			var stage: String = str(verify.get("stage", "rejected"))
			var reason: String = str(verify.get("reason", ""))
			reject_base["stage"] = stage
			reject_base["reason"] = reason
			if verify.has("final_tier"):
				reject_base["final_tier"] = str(verify["final_tier"])
			if verify.has("base_score"):
				reject_base["base_score"] = int(verify["base_score"])
			rejected_entries.append(reject_base)
			var bucket: String = _rejection_bucket(stage, reason)
			rejection_reasons[bucket] = int(rejection_reasons.get(bucket, 0)) + 1
			var dis_list: Array = verify.get("disagreements", [])
			if not dis_list.is_empty():
				disagreement_candidates += 1
				for detail in dis_list:
					var dstr: String = str(detail)
					var category: String = dstr.get_slice(" ", 0)
					disagreement_categories[category] = int(disagreement_categories.get(category, 0)) + 1
					disagreement_entries.append({
						"source": "selected_candidate",
						"job_id": job_id,
						"spec_id": spec_id,
						"seed": seed_value,
						"candidate_file": rel_file,
						"kind": "candidate_verification",
						"detail": dstr,
					})
			continue
		var final_tier: String = str(verify["final_tier"])
		if final_tier != target_tier:
			tier_mismatches += 1
		var new_id: String = "level-%04d" % next_number
		var output_path: String = out_dir_abs.path_join(new_id + ".json")
		while FileAccess.file_exists(output_path):
			next_number += 1
			new_id = "level-%04d" % next_number
			output_path = out_dir_abs.path_join(new_id + ".json")
		var final_data: Dictionary = (verify["final_data"] as Dictionary).duplicate(true)
		final_data["id"] = new_id
		final_data["title"] = "Level %04d" % next_number
		var written: bool = false
		if not dry_run:
			var text: String = JSON.stringify(final_data, "  ", false) + "\n"
			if not _write_text_atomic(output_path, text):
				reject_base["stage"] = "write_failed"
				reject_base["reason"] = "failed to write " + _display_path(output_path)
				rejected_entries.append(reject_base)
				rejection_reasons["write_failed"] = int(rejection_reasons.get("write_failed", 0)) + 1
				write_failures += 1
				continue
			written = true
		var content_hash: String = str(verify["content_hash"])
		existing_hashes[content_hash] = new_id + ".json"
		next_number += 1
		var tier: String = final_tier
		accepted_by_tier[tier] = int(accepted_by_tier.get(tier, 0)) + 1
		accepted_by_target_tier[target_tier] = int(accepted_by_target_tier.get(target_tier, 0)) + 1
		accepted_entries.append({
			"job_id": job_id,
			"spec_id": spec_id,
			"seed": seed_value,
			"target_tier": target_tier,
			"final_tier": final_tier,
			"target_tier_mismatch": final_tier != target_tier,
			"base_score": int(verify["base_score"]),
			"score_version": int(Scoring.SCORE_VERSION),
			"level_id": new_id,
			"output_file": _display_path(output_path),
			"written": written,
			"content_hash": content_hash,
			"solution_count": str(verify["solution_count"]),
			"solution_count_capped": bool(verify["solution_count_capped"]),
			"solution_format": str(verify["solution_format"]),
			"stored_kind": str(verify["stored_kind"]),
			"stored_count": int(verify["stored_count"]),
			"metrics": verify["metrics"],
			"tool_metrics": verify["tool_metrics"],
			"layout_quality": verify["layout_quality"],
		})
		print("ACCEPT %s job=%s tier=%s(base=%d) hash=%s solutions=%s stored=%s:%d" % [
			new_id, job_id, final_tier, int(verify["base_score"]), content_hash,
			str(verify["solution_count"]), str(verify["stored_kind"]), int(verify["stored_count"]),
		])

	# Audit deterministic Rust-rejected samples staged by M2.
	var audit_entries: Array = []
	var audit_counts: Dictionary = {
		"rejectedSamplesConfirmedInvalid": 0,
		"rejectedSamplesConfirmedUnwinnable": 0,
		"rejectedSamplesConfirmedOverBudget": 0,
		"rejectedSamplesTargetPrunedValid": 0,
		"rejectedSamplesRustTargetBudgetPruned": 0,
		"rejectedSamplesUnexpectedValid": 0,
		"rejectedSamplesUnexpectedDisagreement": 0,
		"rejectedSamplesAuditErrors": 0,
	}
	var rejected_samples: Array = []
	if manifest.has("rejected_samples") and typeof(manifest["rejected_samples"]) == TYPE_ARRAY:
		rejected_samples = manifest["rejected_samples"]
	var audit_count: int = 0
	for raw_sample in rejected_samples:
		if audit_limit > 0 and audit_count >= audit_limit:
			break
		if typeof(raw_sample) != TYPE_DICTIONARY:
			continue
		var sample: Dictionary = raw_sample
		var audit: Dictionary = _audit_rejected_sample(
			sample, staging_abs, capacities, max_solutions
		)
		audit_entries.append(audit)
		audit_count += 1
		var disposition: String = str(audit.get("disposition", "audit_error"))
		match disposition:
			"confirmed_invalid":
				audit_counts["rejectedSamplesConfirmedInvalid"] = int(audit_counts["rejectedSamplesConfirmedInvalid"]) + 1
			"confirmed_unwinnable":
				audit_counts["rejectedSamplesConfirmedUnwinnable"] = int(audit_counts["rejectedSamplesConfirmedUnwinnable"]) + 1
			"confirmed_over_budget":
				audit_counts["rejectedSamplesConfirmedOverBudget"] = int(audit_counts["rejectedSamplesConfirmedOverBudget"]) + 1
			"target_pruned_valid", "target_pruned_over_tier_budget":
				audit_counts["rejectedSamplesTargetPrunedValid"] = int(audit_counts["rejectedSamplesTargetPrunedValid"]) + 1
			"rust_target_budget_pruned":
				audit_counts["rejectedSamplesRustTargetBudgetPruned"] = int(audit_counts["rejectedSamplesRustTargetBudgetPruned"]) + 1
			"unexpected_valid_false_negative":
				audit_counts["rejectedSamplesUnexpectedValid"] = int(audit_counts["rejectedSamplesUnexpectedValid"]) + 1
				audit_counts["rejectedSamplesUnexpectedDisagreement"] = int(audit_counts["rejectedSamplesUnexpectedDisagreement"]) + 1
			"unexpected_invalid", "unexpected_unwinnable", "rust_metric_disagreement":
				audit_counts["rejectedSamplesUnexpectedDisagreement"] = int(audit_counts["rejectedSamplesUnexpectedDisagreement"]) + 1
			_:
				audit_counts["rejectedSamplesAuditErrors"] = int(audit_counts["rejectedSamplesAuditErrors"]) + 1
		var audit_dis: Array = audit.get("disagreements", [])
		if disposition in ["unexpected_valid_false_negative", "unexpected_invalid", "unexpected_unwinnable", "rust_metric_disagreement"] or not audit_dis.is_empty():
			if not audit_dis.is_empty():
				for detail in audit_dis:
					var dstr: String = str(detail)
					var category: String = "audit:" + dstr.get_slice(" ", 0)
					disagreement_categories[category] = int(disagreement_categories.get(category, 0)) + 1
					disagreement_entries.append({
						"source": "rejected_audit",
						"job_id": str(audit.get("job_id", "")),
						"spec_id": str(audit.get("spec_id", "")),
						"seed": audit.get("seed", 0),
						"candidate_file": str(audit.get("candidate_file", "")),
						"kind": disposition,
						"detail": dstr,
					})
			else:
				disagreement_categories["audit:" + disposition] = int(disagreement_categories.get("audit:" + disposition, 0)) + 1
				disagreement_entries.append({
					"source": "rejected_audit",
					"job_id": str(audit.get("job_id", "")),
					"spec_id": str(audit.get("spec_id", "")),
					"seed": audit.get("seed", 0),
					"candidate_file": str(audit.get("candidate_file", "")),
					"kind": disposition,
					"detail": disposition,
				})
		print("AUDIT %s stage=%s disposition=%s structural=%s winnable=%s reachable=%d" % [
			str(audit.get("job_id", "")), str(audit.get("rust_stage", "")), disposition,
			str(audit.get("gds_structural_ok", false)), str(audit.get("gds_winnable", false)),
			int(audit.get("gds_reachable", -1)),
		])

	for raw_rej in rejected_entries:
		var rej: Dictionary = raw_rej
		print("REJECT job=%s stage=%s reason=%s" % [
			str(rej.get("job_id", "")), str(rej.get("stage", "")), str(rej.get("reason", ""))
		])

	var summary: Dictionary = {
		"candidates": candidates.size(),
		"accepted": accepted_entries.size(),
		"rejected": rejected_entries.size(),
		"acceptedByTier": accepted_by_tier,
		"acceptedByTargetTier": accepted_by_target_tier,
		"rejectionReasons": rejection_reasons,
		"tierMismatches": tier_mismatches,
		"rustDisagreementCandidates": disagreement_candidates,
		"rustDisagreements": disagreement_entries.size(),
		"rustDisagreementCategories": disagreement_categories,
		"rejectedSamplesAudited": audit_entries.size(),
		"dryRun": dry_run,
	}
	for k in audit_counts.keys():
		summary[k] = audit_counts[k]

	var report: Dictionary = {
		"schemaVersion": 1,
		"sieve": "levelgen_sieve.gd",
		"rulesVersion": 2,
		"scoreVersion": int(Scoring.SCORE_VERSION),
		"maxSolutions": max_solutions,
		"tierBudgetEnforced": enforce_tier_budget,
		"summary": summary,
		"accepted": accepted_entries,
		"rejected": rejected_entries,
		"rust_disagreements": disagreement_entries,
		"rejected_audit": audit_entries,
	}
	var report_text: String = JSON.stringify(_normalise_json_value(report), "  ", false) + "\n"
	if not _write_text_atomic(report_abs, report_text, false):
		printerr("cannot write report: " + report_abs)
		quit(1)
		return
	print("SIEVE candidates=%d accepted=%d rejected=%d rust_disagreements=%d audited_rejected=%d wrote_report=%s" % [
		int(summary["candidates"]), int(summary["accepted"]), int(summary["rejected"]),
		int(summary["rustDisagreements"]), int(summary["rejectedSamplesAudited"]), _display_path(report_abs)
	])
	if int(summary["rustDisagreements"]) > 0:
		quit(1)
		return
	if write_failures > 0:
		quit(1)
		return
	quit(0)
