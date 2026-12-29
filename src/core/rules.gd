extends RefCounted
## Pure deterministic rules core: setup, legal actions, dispatch, boarding
## cascade, auto-finish and structural outcomes. Never imports scenes, time,
## floats or randomness. The solver uses dispatch_fast (no event allocation).

const LevelDef = preload("res://src/core/level_def.gd")
const GameState = preload("res://src/core/game_state.gd")
const ParkedVehicle = preload("res://src/core/parked_vehicle.gd")
const ActionResult = preload("res://src/core/action_result.gd")
const Geometry = preload("res://src/core/geometry.gd")
const BoardingModel = preload("res://src/core/boarding_model.gd")


static func initial_state(level: LevelDef) -> GameState:
	var w: int = level.waiting_slots_count
	var waiting: Array[String] = []
	for i in range(w):
		if i < level.feed_stream.size():
			waiting.append(level.feed_stream[i])
		else:
			waiting.append("")
	var cursor: int = min(w, level.feed_stream.size())
	return GameState.new(waiting, cursor, level.all_vehicles_mask, [], GameState.OUTCOME_ONGOING, 0)


static func is_parking_full(level: LevelDef, state: GameState) -> bool:
	return state.parked.size() >= level.parking_bays


static func is_unblocked(level: LevelDef, state: GameState, vehicle_id: String) -> bool:
	var idx: int = level.vehicle_index(vehicle_id)
	if idx < 0:
		return false
	if (state.garage_mask & (1 << idx)) == 0:
		return false
	return Geometry.is_unblocked_in_mask(level, state.garage_mask, idx)


static func is_unblocked_index(level: LevelDef, state: GameState, vehicle_index: int) -> bool:
	if vehicle_index < 0 or vehicle_index >= level.vehicles.size():
		return false
	if (state.garage_mask & (1 << vehicle_index)) == 0:
		return false
	return Geometry.is_unblocked_in_mask(level, state.garage_mask, vehicle_index)


static func legal_vehicle_indices_structural(level: LevelDef, state: GameState) -> Array[int]:
	## Legality purely from garage geometry and a free parking bay. Ignores
	## state.outcome (used by the exact solver over raw rules states).
	var out: Array[int] = []
	if is_parking_full(level, state):
		return out
	for idx in range(level.vehicles.size()):
		if (state.garage_mask & (1 << idx)) == 0:
			continue
		if Geometry.is_unblocked_in_mask(level, state.garage_mask, idx):
			out.append(idx)
	return out


static func legal_vehicle_indices(level: LevelDef, state: GameState) -> Array[int]:
	var out: Array[int] = []
	if state.outcome != GameState.OUTCOME_ONGOING:
		return out
	return legal_vehicle_indices_structural(level, state)


static func legal_actions(level: LevelDef, state: GameState) -> Array[String]:
	var out: Array[String] = []
	for idx in legal_vehicle_indices(level, state):
		out.append(level.vehicles[idx].id)
	return out


static func _structural_rejection_reason(level: LevelDef, state: GameState, vehicle_index: int) -> String:
	if vehicle_index < 0 or vehicle_index >= level.vehicles.size():
		return "unknown_vehicle"
	if (state.garage_mask & (1 << vehicle_index)) == 0:
		return "not_in_garage"
	if not Geometry.is_unblocked_in_mask(level, state.garage_mask, vehicle_index):
		return "blocked"
	if is_parking_full(level, state):
		return "parking_full"
	return ""


static func rejection_reason(level: LevelDef, state: GameState, vehicle_id: String) -> String:
	if state.outcome != GameState.OUTCOME_ONGOING:
		return "not_ongoing"
	var idx: int = level.vehicle_index(vehicle_id)
	return _structural_rejection_reason(level, state, idx)


static func clear_corridor(level: LevelDef, state: GameState, vehicle_id: String) -> Dictionary:
	## Read-only query for presentation/debug: whether the single forward
	## corridor is clear; returns its heading angle (0..359). Never mutates state.
	var idx: int = level.vehicle_index(vehicle_id)
	if idx < 0 or (state.garage_mask & (1 << idx)) == 0:
		return {"ok": false, "reason": "not_in_garage"}
	var v = level.vehicles[idx]
	if Geometry.is_unblocked_in_mask(level, state.garage_mask, idx):
		return {
			"ok": true,
			"corridor_index": 0,
			"angle": int(v.pose_angle),
		}
	return {"ok": false, "reason": "blocked"}


static func blocked_feedback(level: LevelDef, state: GameState, vehicle_id: String) -> Dictionary:
	## Read-only bump-feedback query: nearest remaining blocker along the
	## vehicle's forward corridor plus exact fixed-point contact distance.
	## Presentation-only; never mutates state.
	var idx: int = level.vehicle_index(vehicle_id)
	if idx < 0:
		return {"ok": false, "reason": "unknown_vehicle", "vehicle_id": vehicle_id}
	if (state.garage_mask & (1 << idx)) == 0:
		return {"ok": false, "reason": "not_in_garage", "vehicle_id": vehicle_id}
	if Geometry.is_unblocked_in_mask(level, state.garage_mask, idx):
		return {"ok": true, "blocked": false, "vehicle_id": vehicle_id}
	var near: Dictionary = Geometry.nearest_blocker(level, state.garage_mask, idx)
	if near.is_empty():
		return {"ok": true, "blocked": true, "vehicle_id": vehicle_id}
	return {
		"ok": true,
		"blocked": true,
		"vehicle_id": vehicle_id,
		"corridor_index": 0,
		"angle": int(near["angle"]),
		"blocker_id": str(near["blocker_id"]),
		"blocker_index": int(near["blocker_index"]),
		"distance_fixed": int(near["distance_fixed"]),
	}


static func can_auto_finish(level: LevelDef, state: GameState) -> bool:
	if state.is_won():
		return false
	if state.garage_mask == 0:
		return false
	var free_bays: int = level.parking_bays - state.parked.size()
	if free_bays < 0:
		return false
	var garage_count: int = _popcount(state.garage_mask, level.vehicles.size())
	if free_bays < garage_count:
		return false
	for idx in range(level.vehicles.size()):
		if (state.garage_mask & (1 << idx)) == 0:
			continue
		if not Geometry.is_unblocked_in_mask(level, state.garage_mask, idx):
			return false
	return true


static func _popcount(mask: int, bit_count: int) -> int:
	var total: int = 0
	for i in range(bit_count):
		if (mask & (1 << i)) != 0:
			total += 1
	return total


static func _dispatch_core(level: LevelDef, state: GameState, vehicle_index: int, collect_events: bool) -> Dictionary:
	var reason: String = _structural_rejection_reason(level, state, vehicle_index)
	if reason != "":
		return {"ok": false, "reason": reason, "state": state, "events": []}
	var vid: String = level.vehicles[vehicle_index].id
	var model = BoardingModel.from_quiescent_state(level, state)
	var dispatch_res: Dictionary = model.dispatch(vid)
	if not bool(dispatch_res.get("ok", false)):
		return {"ok": false, "reason": str(dispatch_res.get("reason", "rejected")), "state": state, "events": []}
	var pending: Array = []
	for raw_eff in (dispatch_res.get("effects", []) as Array):
		pending.append(raw_eff)
	# Solver/reference transition: the dispatched bus arrives immediately and
	# all resulting events settle in deterministic FIFO order to quiescence.
	var arrival_effects: Array = model.bus_arrived(vid)
	for raw_eff2 in arrival_effects:
		pending.append(raw_eff2)
	var events: Array = []
	var guard: int = 0
	while not pending.is_empty():
		guard += 1
		if guard > 100000:
			return {"ok": false, "reason": "settle_guard", "state": state, "events": events}
		var eff: Dictionary = pending.pop_front()
		var etype: String = str(eff.get("type", ""))
		match etype:
			"bus_dispatched":
				if collect_events:
					events.append({
						"type": "vehicle_dispatched",
						"vehicle_id": str(eff.get("vehicle_id", "")),
						"vehicle_index": int(eff.get("vehicle_index", -1)),
						"bay": int(eff.get("bay", -1)),
					})
			"bus_arrived":
				if collect_events:
					events.append({
						"type": "bus_arrived",
						"vehicle_id": str(eff.get("vehicle_id", "")),
						"vehicle_index": int(eff.get("vehicle_index", -1)),
						"color": str(eff.get("color", "")),
						"capacity": int(eff.get("capacity", 0)),
					})
			"wa_to_bus":
				var boarded_vid: String = str(eff.get("bus_id", ""))
				if collect_events:
					events.append({
						"type": "tourist_claimed",
						"vehicle_id": boarded_vid,
						"vehicle_index": int(eff.get("bus_index", -1)),
						"slot": int(eff.get("slot", -1)),
						"color": str(eff.get("color", "")),
						"seat_id": int(eff.get("seat_id", -1)),
					})
				var before_st: Dictionary = model.bus_states.get(boarded_vid, {})
				var onboard_before: int = int(before_st.get("onboard", 0))
				var cap: int = int(before_st.get("capacity", 0))
				var arrived_effects: Array = model.tourist_reached_bus(boarded_vid)
				if collect_events:
					events.append({
						"type": "tourist_boarded",
						"vehicle_id": boarded_vid,
						"vehicle_index": int(eff.get("bus_index", -1)),
						"color": str(eff.get("color", "")),
						"onboard": onboard_before + 1,
						"capacity": cap,
					})
				for raw_eff3 in arrived_effects:
					pending.append(raw_eff3)
			"feed_to_wa":
				var feed_slot: int = int(eff.get("slot", -1))
				var feed_color: String = str(eff.get("color", ""))
				var feed_index: int = int(eff.get("feed_index", -1))
				if collect_events:
					events.append({
						"type": "feed_requested",
						"slot": feed_slot,
						"color": feed_color,
						"feed_index": feed_index,
						"source_queue": int(eff.get("source_queue", -1)),
					})
				var landed_effects: Array = model.tourist_reached_wa(feed_slot, feed_color, feed_index)
				if collect_events:
					events.append({
						"type": "slot_refilled",
						"slot": feed_slot,
						"color": feed_color,
						"feed_index": feed_index,
					})
				for raw_eff4 in landed_effects:
					pending.append(raw_eff4)
			"departure_requested":
				if collect_events:
					events.append({
						"type": "vehicle_departed",
						"vehicle_id": str(eff.get("vehicle_id", "")),
						"vehicle_index": int(eff.get("vehicle_index", -1)),
						"bay": int(eff.get("bay", -1)),
					})
			_:
				pass
	var next_state: GameState = model.build_state(state.outcome)
	return {"ok": true, "reason": "", "state": next_state, "events": events}


static func dispatch_fast(level: LevelDef, state: GameState, vehicle_index: int) -> GameState:
	## Solver transition: applies one legal dispatch and cascade without events
	## or outcome shortcuts. Returns null if the dispatch is illegal.
	var result: Dictionary = _dispatch_core(level, state, vehicle_index, false)
	if not bool(result["ok"]):
		return null
	return result["state"]


static func make_outcome_changed_event(from_outcome: int, to_outcome: int) -> Dictionary:
	return {
		"type": "outcome_changed",
		"from": GameState.outcome_name(from_outcome),
		"to": GameState.outcome_name(to_outcome),
	}


static func evaluate_outcome(level: LevelDef, state: GameState, options: Dictionary = {}) -> int:
	## Structural outcome order: win -> auto-finish trigger -> immediate
	## deadlock -> ongoing. Early doom is layered on by Core.evaluate_outcome.
	if state.is_won():
		return GameState.OUTCOME_WIN
	if bool(options.get("auto_finish", true)) and can_auto_finish(level, state):
		return GameState.OUTCOME_AUTO_FINISH
	if legal_vehicle_indices_structural(level, state).is_empty():
		return GameState.OUTCOME_DEADLOCK_LOSS
	return GameState.OUTCOME_ONGOING


static func apply_action(level: LevelDef, state: GameState, vehicle_id: String, options: Dictionary = {}) -> ActionResult:
	## Raw core transition with structural outcome evaluation (win, optional
	## auto-finish trigger, immediate deadlock). Early doom is added by Core.
	if state.outcome != GameState.OUTCOME_ONGOING:
		return ActionResult.new(false, "not_ongoing", state, [], state.outcome)
	var idx: int = level.vehicle_index(vehicle_id)
	var result: Dictionary = _dispatch_core(level, state, idx, true)
	if not bool(result["ok"]):
		return ActionResult.new(false, str(result["reason"]), state, [], state.outcome)
	var next_state: GameState = result["state"]
	var events: Array = result["events"]
	var previous_outcome: int = state.outcome
	var new_outcome: int = evaluate_outcome(level, next_state, options)
	next_state.outcome = new_outcome
	if new_outcome != previous_outcome:
		events.append(make_outcome_changed_event(previous_outcome, new_outcome))
	return ActionResult.new(true, "", next_state, events, new_outcome)


static func resolve_dispatch(level: LevelDef, state: GameState, vehicle_id: String, options: Dictionary = {}) -> ActionResult:
	## Core.resolve_dispatch compatibility alias: dispatch + cascade + structural
	## outcome evaluation (no early-doom check).
	return apply_action(level, state, vehicle_id, options)


static func auto_finish(level: LevelDef, state: GameState) -> ActionResult:
	## Only valid when can_auto_finish is true. Equivalent to dispatching every
	## remaining garage vehicle in deterministic level order with normal
	## cascade semantics, then declaring WIN. Emits the same runtime event types.
	if not can_auto_finish(level, state):
		return ActionResult.new(false, "cannot_auto_finish", state, [], state.outcome)
	var remaining_indices: Array[int] = []
	for idx in range(level.vehicles.size()):
		if (state.garage_mask & (1 << idx)) != 0:
			remaining_indices.append(idx)
	var current_state: GameState = state
	var all_events: Array = []
	for idx2 in remaining_indices:
		var result: Dictionary = _dispatch_core(level, current_state, idx2, true)
		if not bool(result["ok"]):
			return ActionResult.new(false, str(result["reason"]), current_state, all_events, current_state.outcome)
		current_state = result["state"]
		for ev in result["events"]:
			all_events.append(ev)
	if not current_state.is_won():
		return ActionResult.new(false, "auto_finish_did_not_win", current_state, all_events, current_state.outcome)
	var previous_outcome: int = state.outcome
	current_state.outcome = GameState.OUTCOME_WIN
	all_events.append(make_outcome_changed_event(previous_outcome, GameState.OUTCOME_WIN))
	return ActionResult.new(true, "", current_state, all_events, GameState.OUTCOME_WIN)


static func canonical_key(level: LevelDef, state: GameState) -> String:
	## Canonical rules-state key for solver memoisation. Excludes presentation
	## bay assignment and outcome/action_count; includes waiting slot order,
	## feed cursor, remaining garage mask and parked order/onboard counts.
	var key: String = "g" + str(state.garage_mask) + "|f" + str(state.feed_cursor) + "|w"
	for slot in state.waiting_slots:
		key += str(slot.length()) + ":" + slot
	key += "|p"
	for p in state.parked:
		key += str(p.vehicle_index) + ":" + str(p.onboard) + ";"
	return key
