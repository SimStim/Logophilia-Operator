extends RefCounted
## Event-driven boarding state (prototype): waiting slots, feed cursor, seat
## queue and parked buses. Pure data + synchronous atomic transitions; no
## nodes, time, floats or randomness. Animation completions are fed back in as
## events by the presentation director.

const GameState = preload("res://src/core/game_state.gd")
const ParkedVehicle = preload("res://src/core/parked_vehicle.gd")

var level: RefCounted = null
var waiting_slots: Array[String] = []
var feed_cursor: int = 0
var garage_mask: int = 0
var parked: Array = []  # Array[ParkedVehicle], oldest dispatch first
var action_count: int = 0
var seats: Array = []  # flat SQ: {seat_id,color,bus_id,bus_index,claimed}
var next_seat_id: int = 0
var bus_states: Dictionary = {}  # vehicle_id -> {index,color,capacity,onboard,arrived,dispatched,departed,bay}


func _init(p_level: RefCounted = null) -> void:
	if p_level != null:
		setup(p_level)


func setup(p_level: RefCounted) -> void:
	level = p_level
	reset()


func reset() -> void:
	waiting_slots = []
	feed_cursor = 0
	garage_mask = 0
	parked = []
	action_count = 0
	seats = []
	next_seat_id = 0
	bus_states = {}
	if level == null:
		return
	var w: int = level.waiting_slots_count
	for i in range(w):
		if i < level.feed_stream.size():
			waiting_slots.append(str(level.feed_stream[i]))
		else:
			waiting_slots.append("")
	feed_cursor = min(w, level.feed_stream.size())
	garage_mask = level.all_vehicles_mask
	for i in range(level.vehicles.size()):
		var v = level.vehicles[i]
		bus_states[v.id] = {
			"index": i,
			"color": v.color,
			"capacity": int(v.capacity),
			"onboard": 0,
			"arrived": false,
			"dispatched": false,
			"departed": false,
			"bay": -1,
		}


func dispatch(vehicle_id: String) -> Dictionary:
	## Removes a garage vehicle into the approach/parking pipeline. Seats are
	## only announced when the bus actually arrives at its platform.
	var idx: int = level.vehicle_index(vehicle_id)
	if idx < 0 or (garage_mask & (1 << idx)) == 0:
		return {"ok": false, "reason": "not_in_garage", "effects": []}
	if parked.size() >= level.parking_bays:
		return {"ok": false, "reason": "parking_full", "effects": []}
	garage_mask &= ~(1 << idx)
	action_count += 1
	var occupied: Dictionary = {}
	for p in parked:
		if p.bay >= 0:
			occupied[p.bay] = true
	var bay: int = -1
	for b in range(level.parking_bays):
		if not occupied.has(b):
			bay = b
			break
	if bay < 0:
		return {"ok": false, "reason": "parking_full", "effects": []}
	var st: Dictionary = bus_states[vehicle_id]
	st["dispatched"] = true
	st["bay"] = bay
	parked.append(ParkedVehicle.new(idx, 0, bay))
	return {
		"ok": true,
		"reason": "",
		"effects": [{
			"type": "bus_dispatched",
			"vehicle_id": vehicle_id,
			"vehicle_index": idx,
			"bay": bay,
		}],
	}


func set_bus_bay(vehicle_id: String, bay: int) -> void:
	var st: Dictionary = bus_states.get(vehicle_id, {})
	if st.is_empty():
		return
	st["bay"] = bay
	var idx: int = int(st.get("index", -1))
	for p in parked:
		if p.vehicle_index == idx:
			p.bay = bay
			break


func bus_arrived(vehicle_id: String) -> Array:
	## Announces every vacant seat of the bus to the seat queue (SQ), then
	## matches available SQ seats with occupied waiting slots, left-to-right.
	var effects: Array = []
	var st: Dictionary = bus_states.get(vehicle_id, {})
	if st.is_empty() or bool(st.get("arrived", false)):
		return effects
	st["arrived"] = true
	var color: String = str(st.get("color", ""))
	var capacity: int = int(st.get("capacity", 0))
	var idx: int = int(st.get("index", -1))
	for i in range(capacity):
		var seat: Dictionary = {
			"seat_id": next_seat_id,
			"color": color,
			"bus_id": vehicle_id,
			"bus_index": idx,
			"claimed": false,
		}
		next_seat_id += 1
		seats.append(seat)
	effects.append({
		"type": "bus_arrived",
		"vehicle_id": vehicle_id,
		"vehicle_index": idx,
		"color": color,
		"capacity": capacity,
	})
	_match_seats_and_waiting(effects)
	return effects


func tourist_reached_wa(slot: int, color: String, _feed_index: int) -> Array:
	## Feed token landed in a waiting slot. Fill it, then immediately check SQ
	## for an unclaimed matching seat (claim + send to bus + request next feed).
	var effects: Array = []
	if slot < 0 or slot >= waiting_slots.size():
		return effects
	waiting_slots[slot] = color
	_match_seats_and_waiting(effects)
	return effects


func tourist_reached_bus(vehicle_id: String) -> Array:
	## A tourist arrived at its bus: consume any claimed seat belonging to that
	## bus (order inside the bus is irrelevant), then check whether the bus is
	## full and (if so) enqueue it for departure.
	var effects: Array = []
	var seat_pos: int = -1
	for i in range(seats.size()):
		var seat: Dictionary = seats[i]
		if str(seat.get("bus_id", "")) == vehicle_id and bool(seat.get("claimed", false)):
			seat_pos = i
			break
	if seat_pos < 0:
		return effects
	seats.remove_at(seat_pos)
	var st: Dictionary = bus_states.get(vehicle_id, {})
	if st.is_empty():
		return effects
	var idx: int = int(st.get("index", -1))
	var onboard: int = int(st.get("onboard", 0)) + 1
	st["onboard"] = onboard
	for p in parked:
		if p.vehicle_index == idx:
			p.onboard = onboard
			break
	if onboard >= int(st.get("capacity", 0)):
		st["departed"] = true
		var bay: int = int(st.get("bay", -1))
		var parked_pos: int = -1
		for i in range(parked.size()):
			if parked[i].vehicle_index == idx:
				parked_pos = i
				break
		if parked_pos >= 0:
			parked.remove_at(parked_pos)
		effects.append({
			"type": "departure_requested",
			"vehicle_id": vehicle_id,
			"vehicle_index": idx,
			"bay": bay,
		})
	return effects


func _match_seats_and_waiting(effects: Array) -> void:
	## Atomic matching passes: SQ seats in array order, waiting slots in
	## array order. Each tourist claims exactly one seat, empties its slot,
	## and immediately asks the feed for the next tourist.
	var matched: bool = true
	while matched:
		matched = false
		for si in range(seats.size()):
			var seat: Dictionary = seats[si]
			if bool(seat.get("claimed", false)):
				continue
			var color: String = str(seat.get("color", ""))
			for ws in range(waiting_slots.size()):
				if waiting_slots[ws] != color:
					continue
				seat["claimed"] = true
				waiting_slots[ws] = ""
				effects.append({
					"type": "wa_to_bus",
					"slot": ws,
					"color": color,
					"bus_id": str(seat.get("bus_id", "")),
					"bus_index": int(seat.get("bus_index", -1)),
					"seat_id": int(seat.get("seat_id", -1)),
				})
				_request_feed(ws, effects)
				matched = true
				break
			if matched:
				break


func _request_feed(slot: int, effects: Array) -> void:
	if level == null or feed_cursor >= level.feed_stream.size():
		return
	var feed_index: int = feed_cursor
	var color: String = str(level.feed_stream[feed_index])
	var source_queue: int = -1
	if feed_index >= 0 and feed_index < level.feed_sources.size():
		source_queue = int(level.feed_sources[feed_index])
	feed_cursor += 1
	effects.append({
		"type": "feed_to_wa",
		"slot": slot,
		"color": color,
		"feed_index": feed_index,
		"source_queue": source_queue,
	})


static func from_quiescent_state(p_level: RefCounted, p_state: RefCounted) -> RefCounted:
	## Reconstructs a model from a settled GameState snapshot. Quiescent states
	## have no in-flight tokens/claimed seats, so each parked bus's remaining
	## unclaimed SQ seats are its (capacity - onboard) seats in parked order.
	var m = new(p_level)
	m.waiting_slots.clear()
	for slot in p_state.waiting_slots:
		m.waiting_slots.append(str(slot))
	m.feed_cursor = int(p_state.feed_cursor)
	m.garage_mask = int(p_state.garage_mask)
	m.action_count = int(p_state.action_count)
	m.parked = []
	m.seats = []
	m.next_seat_id = 0
	m.bus_states = {}
	for i in range(p_level.vehicles.size()):
		var v = p_level.vehicles[i]
		m.bus_states[v.id] = {
			"index": i,
			"color": v.color,
			"capacity": int(v.capacity),
			"onboard": 0,
			"arrived": false,
			"dispatched": false,
			"departed": false,
			"bay": -1,
		}
	var parked_indices: Dictionary = {}
	for raw_p in p_state.parked:
		var p = ParkedVehicle.new(raw_p.vehicle_index, int(raw_p.onboard), int(raw_p.bay))
		m.parked.append(p)
		parked_indices[p.vehicle_index] = true
		var vid: String = p_level.vehicles[p.vehicle_index].id
		var st: Dictionary = m.bus_states[vid]
		st["dispatched"] = true
		st["arrived"] = true
		st["onboard"] = p.onboard
		st["bay"] = p.bay
		var remaining: int = maxi(0, int(st["capacity"]) - p.onboard)
		for k in range(remaining):
			m.seats.append({
				"seat_id": m.next_seat_id,
				"color": str(st["color"]),
				"bus_id": vid,
				"bus_index": p.vehicle_index,
				"claimed": false,
			})
			m.next_seat_id += 1
	for i2 in range(p_level.vehicles.size()):
		if (m.garage_mask & (1 << i2)) != 0 or parked_indices.has(i2):
			continue
		var vid2: String = p_level.vehicles[i2].id
		var st2: Dictionary = m.bus_states[vid2]
		st2["dispatched"] = true
		st2["arrived"] = true
		st2["departed"] = true
	return m


func build_state(outcome: int = GameState.OUTCOME_ONGOING) -> RefCounted:
	var parked_copy: Array = []
	for p in parked:
		parked_copy.append(ParkedVehicle.new(p.vehicle_index, p.onboard, p.bay))
	return GameState.new(waiting_slots, feed_cursor, garage_mask, parked_copy, outcome, action_count)
