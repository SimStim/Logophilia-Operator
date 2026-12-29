extends RefCounted
## Offline pipeline/verification tests: generator budget/target rejection,
## proof writing, corrupt/missing witness or hash rejection, pack coverage.

const LevelPipeline = preload("res://tools/level_pipeline.gd")
const Validator = preload("res://src/core/validator.gd")
const LevelPack = preload("res://src/app/level_pack.gd")
const ContentBounds = preload("res://src/core/content_bounds.gd")
const BoardingModel = preload("res://src/core/boarding_model.gd")

const TEST_SPEC: Dictionary = {
	"id": "pipeline-test",
	"title": "Pipeline Test",
	"tier": "uncommon",
	"colors": ["red", "blue"],
	"vehicles": [
		{"type": "car", "color": "red"},
		{"type": "car", "color": "blue"},
		{"type": "car", "color": "red"},
		{"type": "car", "color": "blue"},
		{"type": "car", "color": "red"},
		{"type": "car", "color": "blue"},
		{"type": "car", "color": "red"},
		{"type": "car", "color": "blue"},
	],
	"feed": {"strategy": "round_robin", "queues": 1, "split": "chunks", "pattern": [0]},
	"waitingSlots": [12, 18],
	"parkingBays": 4,
	"garage": {"width": 1000, "height": 700},
	"layout": {"max_attempts": 40, "placement_attempts": 220},
	"seed": 11,
	"max_seeds": 1,
	"target": {
		"maxInitialUnblocked": 4,
		"minDistinctAngles": 5,
		"minDispatchesBeforeAllUnblocked": 4,
		"maxReachableStates": 500,
		"maxLosingStates": 0,
		"maxTrapStates": 0,
		"maxSolutions": 2000,
		"minSolutions": 1,
	},
}


static func _cleanup(path: String) -> void:
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)


static func _settle_model_effects(m, pending: Array) -> void:
	while not pending.is_empty():
		var eff: Dictionary = pending.pop_front()
		match str(eff.get("type", "")):
			"feed_to_wa":
				var fx: Array = m.tourist_reached_wa(int(eff.get("slot", -1)), str(eff.get("color", "")), int(eff.get("feed_index", -1)))
				for raw in fx:
					pending.append(raw)
			"wa_to_bus":
				var fx2: Array = m.tourist_reached_bus(str(eff.get("bus_id", "")))
				for raw2 in fx2:
					pending.append(raw2)


static func run(t) -> void:
	t.begin("pipeline")
	var caps: Dictionary = LevelPipeline.load_capacities()
	t.check(not caps.is_empty(), "pipeline loads frozen vehicle types")
	var specs: Array = [TEST_SPEC]
	for raw_spec in specs:
		var spec: Dictionary = raw_spec
		t.check(str(spec.get("id", "")) != "", "generator test spec has an id")
		t.check(not spec.has("geometry"), "level spec uses individual placement (no grouped geometry): %s" % str(spec.get("id", "")))

	# Over-budget candidate rejected before full solving.
	var first_spec: Dictionary = specs[0]
	var tiny_budget: Dictionary = LevelPipeline.generate_candidate(first_spec, {
		"capacities": caps,
		"max_seeds": 1,
		"max_reachable_states": 2,
	})
	t.check(not bool(tiny_budget.get("ok", true)), "over-budget candidate is rejected")
	var rej: Dictionary = tiny_budget.get("rejections", {})
	t.check(rej.has("over_budget"), "over-budget rejection recorded reason over_budget: " + str(rej))

	# Off-target candidate rejected (solution count filter).
	var off_target: Dictionary = LevelPipeline.generate_candidate(first_spec, {
		"capacities": caps,
		"max_seeds": 1,
		"target": {"maxSolutions": 0},
	})
	t.check(not bool(off_target.get("ok", true)), "off-target candidate is rejected")
	var rej2: Dictionary = off_target.get("rejections", {})
	var target_rejected: bool = false
	for key in rej2.keys():
		if str(key).find("target:") == 0:
			target_rejected = true
	t.check(target_rejected, "target rejection recorded: " + str(rej2))

	# Generate one candidate and write/verify a temporary proof file, then corrupt it.
	var cand: Dictionary = LevelPipeline.generate_candidate(first_spec, {"capacities": caps, "max_seeds": 2})
	t.check(bool(cand.get("ok", false)), "pipeline test spec candidate generates")
	if bool(cand.get("ok", false)):
		var tmp_path: String = "user://test_pipeline_%d.json" % OS.get_process_id()
		_cleanup(tmp_path)
		t.check(LevelPipeline.write_level_file(cand, tmp_path), "pipeline writes proof file")
		var valid: Dictionary = Validator.validate_file(tmp_path, caps, {})
		t.check(bool(valid.get("ok", false)), "written level validates: " + str(valid.get("errors", [])))
		var gen_lv = cand["level"]
		var gen_model = BoardingModel.new(gen_lv)
		var gen_ok: bool = true
		for raw_wid in (cand["solver"].witness as Array):
			var wid: String = str(raw_wid)
			var dres: Dictionary = gen_model.dispatch(wid)
			if not bool(dres.get("ok", false)):
				gen_ok = false
				break
			var pend: Array = (dres.get("effects", []) as Array).duplicate()
			for raw_aeff in gen_model.bus_arrived(wid):
				pend.append(raw_aeff)
			_settle_model_effects(gen_model, pend)
		t.check(gen_ok and gen_model.build_state().is_won(), "generated witness wins through runtime BoardingModel" )
		# Corrupt witness in file -> validator rejects.
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tmp_path))
		raw["contentHash"] = "deadbeef"
		var bad_hash: Dictionary = Validator.validate_dict(raw, caps, {"check_solver": false, "require_solver": false, "require_hash": true})
		t.check(not bool(bad_hash.get("ok", true)), "corrupt contentHash rejected")
		var raw2: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tmp_path))
		raw2["solver"].erase("witness")
		var bad_witness: Dictionary = Validator.validate_dict(raw2, caps, {})
		t.check(not bool(bad_witness.get("ok", true)), "missing witness rejected")
		t.check("\n".join(bad_witness.get("errors", [])).find("witness") >= 0, "missing witness error message")
		var raw3: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tmp_path))
		raw3["vehicles"][0]["pose"]["x"] = -999
		var bad_geom: Dictionary = Validator.validate_dict(raw3, caps, {"check_solver": false, "verify_hash": false, "require_hash": false, "require_solver": false})
		t.check(not bool(bad_geom.get("ok", true)), "out-of-bounds/corrupted level rejected")
		_cleanup(tmp_path)

	# Pack manifests cover every shipped level exactly once and paid supersets free.
	var packs_res: Dictionary = LevelPack.load_all()
	t.check(bool(packs_res.get("ok", false)), "pack manifests load")
	var free_pack: Dictionary = {}
	var paid_pack: Dictionary = {}
	for p in packs_res.get("packs", []):
		if str(p["id"]) == "free":
			free_pack = p
		elif str(p["id"]) == "paid":
			paid_pack = p
	var level_file_count: int = 0
	for fname in DirAccess.get_files_at("res://data/levels"):
		if fname.ends_with(".json"):
			level_file_count += 1
	t.check(level_file_count > 0, "level directory has shipped level files")
	t.check(not free_pack.is_empty() and (free_pack["levels"] as Array).size() == level_file_count, "free manifest lists every level file")
	t.check(not paid_pack.is_empty() and (paid_pack["levels"] as Array).size() == level_file_count, "paid manifest lists every level file")
	t.check(int(paid_pack.get("priority", 0)) > int(free_pack.get("priority", 0)), "paid manifest has higher active priority than free")
	if not free_pack.is_empty() and not paid_pack.is_empty():
		for lid in free_pack["levels"]:
			t.check((paid_pack["levels"] as Array).has(lid), "paid manifest superset includes %s" % str(lid))
