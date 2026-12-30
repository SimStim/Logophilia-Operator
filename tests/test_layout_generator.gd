extends RefCounted
## Procedural oriented-layout generator tests (arbitrary angles, blockers,
## peeling, determinism, validation compatibility).

const LevelDef = preload("res://src/core/level_def.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Validator = preload("res://src/core/validator.gd")
const LayoutGenerator = preload("res://tools/layout_generator.gd")
const Helpers = preload("res://tests/helpers.gd")

const STRUCTURAL_ONLY: Dictionary = {
	"check_solver": false,
	"enforce_content_bounds": false,
	"verify_hash": false,
	"require_hash": false,
	"require_solver": false,
}


static func _template_data(n: int) -> Dictionary:
	var vehicles: Array = []
	var colors: Array = ["color-1", "color-2"]
	for i in range(n):
		vehicles.append({
			"id": "v%d" % i,
			"type": "test",
			"color": "color-1" if i % 2 == 0 else "color-2",
			"capacity": 1,
			"exitPaths": [],
			"pose": {
				"x": 0, "y": 0, "angle": 0,
				"length": 70 + 10 * (i % 2),
				"width": 34,
			},
		})
	var color1_count: int = 0
	var color2_count: int = 0
	for i2 in range(n):
		if i2 % 2 == 0:
			color1_count += 1
		else:
			color2_count += 1
	var tourists: Array = []
	while color1_count > 0 or color2_count > 0:
		if color1_count > 0:
			tourists.append("color-1")
			color1_count -= 1
		if color2_count > 0:
			tourists.append("color-2")
			color2_count -= 1
	return {
		"schemaVersion": 2,
		"rulesVersion": 2,
		"id": "generated-test",
		"title": "Generated Test",
		"tier": "uncommon",
		"colors": colors,
		"garage": {"width": 900, "height": 600},
		"feed": {"pattern": [0], "queues": [tourists]},
		"waitingSlots": 2,
		"parkingBays": max(1, min(4, n - 1)),
		"vehicles": vehicles,
	}


static func run(t) -> void:
	t.begin("layout-generator")
	var non_cardinal_seen: bool = false
	for seed in range(1, 7):
		var n: int = 4 + (seed % 3)  # 4..6 vehicles
		var template: Dictionary = _template_data(n)
		var generated: Dictionary = LayoutGenerator.generate_for_level_data(template, seed, {
			"max_attempts": 200,
			"placement_attempts": 60,
			"require_some_blocked": true,
		})
		t.check(bool(generated.get("ok", false)), "seed %d generated layout (%s)" % [seed, str(generated.get("reason", ""))])
		if not bool(generated.get("ok", false)):
			continue
		var data: Dictionary = generated["data"]
		var parsed: Dictionary = LevelDef.from_dict(data)
		t.check(bool(parsed.get("ok", false)), "seed %d generated data parses: %s" % [seed, str(parsed.get("errors", []))])
		if not bool(parsed.get("ok", false)):
			continue
		var level = parsed["level"]
		var structural: Dictionary = Validator.validate_dict(data, {}, STRUCTURAL_ONLY)
		t.check(bool(structural.get("ok", false)), "seed %d generated data validates: %s" % [seed, str(structural.get("errors", []))])
		t.check(Geometry.peel(level)["ok"], "seed %d generated layout peels" % seed)
		t.check(Helpers.every_nonempty_subset_has_unblocked(level), "seed %d generated layout every subset peels" % seed)
		var any_blocked: bool = false
		for i in range(level.vehicles.size()):
			var v = level.vehicles[i]
			if not v.exit_paths.is_empty():
				any_blocked = true
			t.arr_eq(Geometry.forward_blocker_ids(level, i), v.exit_paths, "seed %d vehicle %d blockers match stored" % [seed, i])
			t.arr_eq(Helpers.brute_forward_blocker_ids_float(level, i), v.exit_paths, "seed %d vehicle %d blockers match float oracle" % [seed, i])
			if v.pose_angle % 90 != 0:
				non_cardinal_seen = true
		t.check(any_blocked, "seed %d layout has at least one blocked vehicle" % seed)
		# Determinism: same seed/specs -> identical poses and exit paths.
		var repeat: Dictionary = LayoutGenerator.generate_for_level_data(template, seed, {
			"max_attempts": 200,
			"placement_attempts": 60,
			"require_some_blocked": true,
		})
		t.check(bool(repeat.get("ok", false)), "seed %d repeat generation succeeds" % seed)
		if bool(repeat.get("ok", false)):
			t.eq(JSON.stringify(repeat["data"]["vehicles"]), JSON.stringify(data["vehicles"]), "seed %d generation is deterministic" % seed)
	t.check(non_cardinal_seen, "generator produced non-cardinal arbitrary angles")

	# Optional min_clearance keeps footprint edges at least that far apart.
	var clearance_specs: Array = [
		{"id": "a", "length": 170, "width": 75},
		{"id": "b", "length": 170, "width": 75},
		{"id": "c", "length": 170, "width": 75},
	]
	var clearance_layout: Dictionary = LayoutGenerator.generate_poses(
		clearance_specs, 900, 600, 7,
		{"max_attempts": 200, "placement_attempts": 220, "require_some_blocked": false, "min_clearance": 28}
	)
	t.check(bool(clearance_layout.get("ok", false)), "layout with min_clearance succeeds")
	if bool(clearance_layout.get("ok", false)):
		var clearance_data: Dictionary = _template_data(3)
		for vi in range(3):
			(clearance_data["vehicles"][vi]["pose"] as Dictionary)["length"] = 170
			(clearance_data["vehicles"][vi]["pose"] as Dictionary)["width"] = 75
			(clearance_data["vehicles"][vi]["pose"] as Dictionary)["x"] = int(clearance_layout["poses"][vi]["x"])
			(clearance_data["vehicles"][vi]["pose"] as Dictionary)["y"] = int(clearance_layout["poses"][vi]["y"])
			(clearance_data["vehicles"][vi]["pose"] as Dictionary)["angle"] = int(clearance_layout["poses"][vi]["angle"])
		var clearance_parsed: Dictionary = LevelDef.from_dict(clearance_data)
		t.check(bool(clearance_parsed.get("ok", false)), "min_clearance layout parses")
		if bool(clearance_parsed.get("ok", false)):
			var cl = clearance_parsed["level"]
			var min_gap: float = INF
			for i in range(cl.vehicles.size()):
				var ci: Array = _corners_float(cl.vehicles[i])
				for j in range(i + 1, cl.vehicles.size()):
					var cj: Array = _corners_float(cl.vehicles[j])
					min_gap = minf(min_gap, _polygon_gap(ci, cj))
			t.check(min_gap >= 27.0, "min_clearance gap honored (got %.2f)" % min_gap)

	var bad: Dictionary = LayoutGenerator.generate_poses([
		{"id": "a", "length": 100, "width": 50},
	], 10, 10, 1, {"max_attempts": 5, "placement_attempts": 5})
	t.check(not bool(bad.get("ok", true)), "generator fails cleanly when no placement fits")
	var bad2: Dictionary = LayoutGenerator.generate_poses([], 100, 100, 1)
	t.check(not bool(bad2.get("ok", true)), "generator rejects empty specs")


static func _corners_float(v) -> Array:
	var rad: float = deg_to_rad(float(v.pose_angle))
	var u := Vector2(cos(rad), sin(rad))
	var perp := Vector2(-u.y, u.x)
	var center := Vector2(float(v.pose_x), float(v.pose_y))
	var hl: float = float(v.length) * 0.5
	var hw: float = float(v.width) * 0.5
	return [
		center + u * hl + perp * hw,
		center + u * hl - perp * hw,
		center - u * hl - perp * hw,
		center - u * hl + perp * hw,
	]


static func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var denom: float = ab.length_squared()
	if denom <= 0.000001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / denom, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _polygon_gap(a: Array, b: Array) -> float:
	var best: float = INF
	for i in range(a.size()):
		var a0: Vector2 = a[i]
		var a1: Vector2 = a[(i + 1) % a.size()]
		for j in range(b.size()):
			var b0: Vector2 = b[j]
			var b1: Vector2 = b[(j + 1) % b.size()]
			best = minf(best, _point_segment_distance(a0, b0, b1))
			best = minf(best, _point_segment_distance(a1, b0, b1))
			best = minf(best, _point_segment_distance(b0, a0, a1))
			best = minf(best, _point_segment_distance(b1, a0, a1))
	return best
