extends RefCounted
## Core tests for the event-driven boarding model (SQ/WA/feed transitions).

const BoardingModel = preload("res://src/core/boarding_model.gd")
const Helpers = preload("res://tests/helpers.gd")
const GameState = preload("res://src/core/game_state.gd")


static func _effects_of(events: Array, type: String) -> Array:
	var out: Array = []
	for ev in events:
		if str(ev.get("type", "")) == type:
			out.append(ev)
	return out


static func run(t) -> void:
	t.begin("boarding-model")

	# --- Bus arrival announces seats, matches WA left-to-right, requests feed ---
	var lv1 = Helpers.simple_level(
		[
			{"id": "A", "color": "color-1", "capacity": 2},
			{"id": "B", "color": "color-2", "capacity": 2},
		],
		[["color-1", "color-2", "color-2"], ["color-2", "color-1", "color-1"]],
		[0, 1],
		2,
		2
	)
	t.check(lv1 != null, "model level fixture parses")
	if lv1 != null:
		var m = BoardingModel.new(lv1)
		t.arr_eq(m.waiting_slots, ["color-1", "color-2"], "initial WA holds first W feed tourists")
		t.eq(m.feed_cursor, 2, "initial feed cursor past WA")
		var disp: Dictionary = m.dispatch("A")
		t.check(bool(disp.get("ok", false)), "dispatch A removed from garage")
		t.arr_eq(m.waiting_slots, ["color-1", "color-2"], "dispatch does not board before arrival")
		t.eq(m.seats.size(), 0, "no seats announced before arrival")
		var ev_a: Array = m.bus_arrived("A")
		t.eq(_effects_of(ev_a, "bus_arrived").size(), 1, "bus arrival announces seats once")
		var board_a: Array = _effects_of(ev_a, "wa_to_bus")
		t.eq(board_a.size(), 1, "one matching WA slot board on arrival")
		t.eq(int(board_a[0].get("slot", -1)), 0, "first WA slot matched")
		t.eq(str(board_a[0].get("bus_id", "")), "A", "tourist sent to arriving bus")
		t.eq(str(board_a[0].get("color", "")), "color-1", "matched colour")
		t.eq(m.seats.size(), 2, "SQ holds both announced seats")
		t.check(bool(m.seats[0]["claimed"]), "matched seat marked claimed")
		t.check(not bool(m.seats[1]["claimed"]), "unmatched seat stays unclaimed")
		var feed_a: Array = _effects_of(ev_a, "feed_to_wa")
		t.eq(feed_a.size(), 1, "emptied WA slot immediately requests feed")
		t.eq(int(feed_a[0].get("slot", -1)), 0, "feed request addressed to emptied slot")
		t.eq(int(feed_a[0].get("feed_index", -1)), 2, "feed index advanced atomically")
		t.eq(str(feed_a[0].get("color", "")), "color-2", "feed tourist colour")
		t.eq(int(feed_a[0].get("source_queue", -1)), 0, "feed source queue recorded")
		t.eq(m.feed_cursor, 3, "feed cursor advanced immediately (no animation)")
		t.arr_eq(m.waiting_slots, ["", "color-2"], "slot emptied during in-flight feed refill")

		# --- Claimed seat removal / onboard / full departure ---
		var leave_a: Array = m.tourist_reached_bus("A")
		t.eq(leave_a.size(), 0, "non-full bus has no departure effect")
		t.eq(m.seats.size(), 1, "claimed seat removed from SQ on tourist arrival")
		t.eq(int(m.parked[0].onboard), 1, "parked onboard count updated")

		# --- Second bus arrival queues its seats after older SQ seats ---
		t.check(bool(m.dispatch("B").get("ok", false)), "dispatch B accepted")
		var ev_b: Array = m.bus_arrived("B")
		var board_b: Array = _effects_of(ev_b, "wa_to_bus")
		t.eq(board_b.size(), 1, "B arrival matches remaining blue WA slot")
		t.eq(int(board_b[0].get("slot", -1)), 1, "second WA slot matched")
		t.eq(str(board_b[0].get("bus_id", "")), "B", "blue tourist sent to B")
		t.eq(m.seats.size(), 3, "SQ now has A unclaimed red + two B seats")
		t.eq(str(m.seats[0].get("bus_id", "")), "A", "older bus unclaimed seat remains first in SQ")
		var feed_b: Array = _effects_of(ev_b, "feed_to_wa")
		t.eq(feed_b.size(), 1, "second emptied slot requests feed")
		t.eq(int(feed_b[0].get("feed_index", -1)), 3, "next feed tourist reserved")

		# --- Feed token landing fills slot and immediately claims an SQ seat ---
		var land: Array = m.tourist_reached_wa(0, "color-2", 2)
		var land_board: Array = _effects_of(land, "wa_to_bus")
		t.eq(land_board.size(), 1, "feed landing immediately matches unclaimed SQ seat")
		t.eq(str(land_board[0].get("bus_id", "")), "B", "blue tourist claims B seat")
		t.eq(str(m.seats[0].get("bus_id", "")), "A", "older A seat still unclaimed (no red tourist)")
		t.check(bool(m.seats[1]["claimed"]) and bool(m.seats[2]["claimed"]), "B seats claimed one-to-one")
		var land_feed: Array = _effects_of(land, "feed_to_wa")
		t.eq(land_feed.size(), 1, "slot emptied by match requests next feed immediately")
		t.eq(int(land_feed[0].get("feed_index", -1)), 4, "next feed index reserved")
		t.eq(m.feed_cursor, 5, "feed cursor tracks all immediate reservations")

		# --- Full bus triggers departure and leaves parked set ---
		m.tourist_reached_bus("B")
		t.eq(m.parked.size(), 2, "B still parked with one seat onboard")
		var dep: Array = m.tourist_reached_bus("B")
		t.eq(_effects_of(dep, "departure_requested").size(), 1, "full B requests departure")
		t.eq(str(dep[0].get("vehicle_id", "")), "B", "departure effect names B")
		t.eq(m.parked.size(), 1, "full B removed from parked set")
		t.eq(m.seats.size(), 1, "only A unclaimed red seat remains in SQ")
		var st = m.build_state()
		t.eq(st.action_count, 2, "state snapshot action count")
		t.eq(st.parked.size(), 1, "state snapshot reflects departed B")
		t.eq(int(st.parked[0].onboard), 1, "state snapshot reflects A onboard")

	# --- Oldest SQ seat served first (no fewest-remaining-seats priority) ---
	var lv2 = Helpers.simple_level(
		[
			{"id": "A", "color": "color-1", "capacity": 4},
			{"id": "B", "color": "color-1", "capacity": 1},
		],
		[["color-1", "color-1", "color-1", "color-1", "color-1"]],
		[0],
		1,
		2
	)
	if lv2 != null:
		var m2 = BoardingModel.new(lv2)
		t.arr_eq(m2.waiting_slots, ["color-1"], "single-slot fixture initial WA")
		m2.dispatch("A")
		m2.bus_arrived("A")  # claims A seat 0, requests feed index 1
		m2.dispatch("B")
		m2.bus_arrived("B")  # B seat (cap 1) unclaimed
		var land2: Array = m2.tourist_reached_wa(0, "color-1", 1)
		var chosen: Array = _effects_of(land2, "wa_to_bus")
		t.eq(chosen.size(), 1, "feed landing claims one seat")
		t.eq(str(chosen[0].get("bus_id", "")), "A", "SQ FIFO serves oldest bus seat, not fewest-remaining B")

	# --- One-to-one atomic matching across multiple slots/seats ---
	var lv3 = Helpers.simple_level(
		[{"id": "A", "color": "color-1", "capacity": 2}],
		[["color-1", "color-1", "color-2"]],
		[0],
		2,
		1
	)
	if lv3 != null:
		var m3 = BoardingModel.new(lv3)
		m3.dispatch("A")
		var ev3: Array = m3.bus_arrived("A")
		var b3: Array = _effects_of(ev3, "wa_to_bus")
		t.eq(b3.size(), 2, "both waiting slots matched by two new seats")
		t.check(int(b3[0].get("seat_id", -1)) != int(b3[1].get("seat_id", -1)), "each tourist claims a distinct seat")
		t.check(int(b3[0].get("slot", -1)) == 0 and int(b3[1].get("slot", -1)) == 1, "slots matched left-to-right")
		var f3: Array = _effects_of(ev3, "feed_to_wa")
		t.eq(f3.size(), 1, "only one feed tourist remains to refill the first emptied slot")
		t.eq(int(f3[0].get("slot", -1)), 0, "remaining feed fills left-to-right first slot")
		t.arr_eq(m3.waiting_slots, ["", ""], "both slots stay empty until feed animations land")
		t.eq(m3.feed_cursor, 3, "feed exhausted atomically")
		# Feed landing without match stays in WA slot.
		m3.tourist_reached_wa(0, "color-2", 2)
		m3.tourist_reached_bus("A")
		var ev3b: Array = m3.tourist_reached_bus("A")
		t.eq(_effects_of(ev3b, "departure_requested").size(), 1, "bus departs when last claimed seat arrives")
		t.arr_eq(m3.waiting_slots, ["color-2", ""], "unmatched refilled tourist remains in WA slot")

	# --- Feed exhausted: emptied slot stays empty; last bus wins ---
	var lv4 = Helpers.simple_level(
		[{"id": "A", "color": "color-1", "capacity": 1}],
		[["color-1"]],
		[0],
		1,
		1
	)
	if lv4 != null:
		var m4 = BoardingModel.new(lv4)
		m4.dispatch("A")
		var ev4: Array = m4.bus_arrived("A")
		t.eq(_effects_of(ev4, "feed_to_wa").size(), 0, "no feed request when feed is exhausted")
		t.arr_eq(m4.waiting_slots, [""], "emptied slot stays empty with no feed")
		var dep4: Array = m4.tourist_reached_bus("A")
		t.eq(_effects_of(dep4, "departure_requested").size(), 1, "single-seat bus requests departure")
		var st4 = m4.build_state()
		t.check(st4.is_won(), "no garage and no parked buses means won")
		t.eq(st4.outcome, GameState.OUTCOME_ONGOING, "model snapshot keeps supplied outcome")

	# --- Duplicate bus_arrived is ignored (idempotent seat announcement) ---
	if lv4 != null:
		var m5 = BoardingModel.new(lv4)
		m5.dispatch("A")
		m5.bus_arrived("A")
		var n_before: int = m5.seats.size()
		var repeat: Array = m5.bus_arrived("A")
		t.eq(repeat.size(), 0, "duplicate bus arrival produces no effects")
		t.eq(m5.seats.size(), n_before, "duplicate bus arrival does not duplicate SQ seats")
