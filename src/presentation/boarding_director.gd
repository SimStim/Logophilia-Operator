extends Node
## Presentation orchestrator for the event-driven boarding model.
## Owns the FIFO event queue and transient tourist-token flights. Model
## transitions are synchronous; only token flights are animated.

const TouristToken = preload("res://src/presentation/tourist_token.gd")
const BoardingModel = preload("res://src/core/boarding_model.gd")
const BoardLayout = preload("res://src/presentation/board_layout.gd")

const BOARDING_FLIGHT_SECONDS: float = 0.72
const REFILL_FLIGHT_SECONDS: float = 0.48 / 1.5
## Temporary tourist-only animation slowdown (buses keep their own pacing).
## 2.0 = half speed (duration doubled); set back to 1.0 to restore.
const TOURIST_ANIMATION_SLOWDOWN: float = 2.0
## Tourist token flights run 25% faster (duration divided by 1.25).
const TOURIST_ANIMATION_SPEEDUP: float = 1.25
## Temporary visual pacing pause after a WA slot is emptied; event execution
## waits briefly while animations/rendering keep running. Set to 0.0 to restore.
const WA_SLOT_EMPTY_PAUSE_SECONDS: float = 0.08

var screen: Control = null
var board_view: Control = null
var level: RefCounted = null
var model: RefCounted = null

var _event_queue: Array = []
var _draining: bool = false
var _gen: int = 0
var _active_jobs: int = 0
var _boarding_step: int = 0
var _feed_spawn_queue: Array = []
var _feed_spawn_running: bool = false


func setup(p_screen: Control, p_board_view: Control, p_level: RefCounted) -> void:
	screen = p_screen
	board_view = p_board_view
	level = p_level
	if model == null:
		model = BoardingModel.new()
	model.setup(level)
	_gen += 1
	_event_queue.clear()
	_feed_spawn_queue.clear()
	_feed_spawn_running = false
	_draining = false
	_active_jobs = 0
	_boarding_step = 0
	if board_view != null:
		board_view.clear_queue_visual_offsets()


func reset_state() -> void:
	## Full hard reset (restart/vault/forfeit): kill pending flights/shifts and
	## return the boarding model to initial state.
	_gen += 1
	_event_queue.clear()
	_feed_spawn_queue.clear()
	_feed_spawn_running = false
	_draining = false
	_active_jobs = 0
	_boarding_step = 0
	if model != null:
		model.reset()
	if board_view != null:
		board_view.clear_queue_visual_offsets()


func is_busy() -> bool:
	return _draining or not _event_queue.is_empty() or _active_jobs > 0


func post_event(ev: Dictionary) -> void:
	_event_queue.append(ev)
	if not _draining:
		_drain()


func on_bus_arrived(vehicle_id: String) -> void:
	post_event({"type": "bus_arrived", "vehicle_id": vehicle_id})


func _drain() -> void:
	if _draining:
		return
	_draining = true
	var gen: int = _gen
	while not _event_queue.is_empty() and gen == _gen:
		var ev: Dictionary = _event_queue.pop_front()
		_handle_event(ev, gen)
		if gen != _gen:
			return
	if gen == _gen:
		_draining = false


func _handle_event(ev: Dictionary, gen: int) -> void:
	if gen != _gen or model == null:
		return
	var ev_type: String = str(ev.get("type", ""))
	match ev_type:
		"bus_arrived":
			var effects: Array = model.bus_arrived(str(ev.get("vehicle_id", "")))
			_apply_transition(effects, gen)
		"feed_landed":
			var effects2: Array = model.tourist_reached_wa(
				int(ev.get("slot", -1)),
				str(ev.get("color", "")),
				int(ev.get("feed_index", -1))
			)
			_apply_transition(effects2, gen)
		"tourist_reached_bus":
			var effects3: Array = model.tourist_reached_bus(str(ev.get("vehicle_id", "")))
			_apply_transition(effects3, gen)


func _apply_transition(effects: Array, gen: int) -> void:
	if gen != _gen:
		return
	if screen != null:
		screen._on_boarding_model_updated(effects)
	_process_effects(effects, gen)


func _process_effects(effects: Array, gen: int) -> void:
	if screen != null and screen.instant_animations:
		for raw_eff in effects:
			if gen != _gen:
				return
			var inst_eff: Dictionary = raw_eff
			match str(inst_eff.get("type", "")):
				"wa_to_bus":
					_process_wa_to_bus(inst_eff)
				"feed_to_wa":
					_process_feed_to_wa(inst_eff)
				"departure_requested":
					_handle_departure_effect(inst_eff)
				_:
					pass
		return
	# Spawn every waiting->bus flight in one frame first so later waiting slots
	# don't disappear from the waiting row while earlier slots sit through the
	# empty-slot pause.
	for raw_eff in effects:
		if gen != _gen:
			return
		var eff: Dictionary = raw_eff
		if str(eff.get("type", "")) == "wa_to_bus":
			_process_wa_to_bus(eff)
	# Schedule refill flights with the per-slot empty pause without blocking the
	# event queue: landing events must be processed promptly or refill tokens
	# finish their flight before their waiting slot sprite can appear.
	var pause: float = _wa_slot_empty_pause()
	var pending_delay: float = 0.0
	for raw_eff in effects:
		if gen != _gen:
			return
		var eff2: Dictionary = raw_eff
		var eff_type: String = str(eff2.get("type", ""))
		match eff_type:
			"wa_to_bus":
				pending_delay += pause
			"feed_to_wa":
				_schedule_feed_spawn(eff2, pending_delay, gen)
				pending_delay = 0.0
			"departure_requested":
				_handle_departure_effect(eff2)
			_:
				pass


func _handle_departure_effect(eff: Dictionary) -> void:
	if screen == null:
		return
	if screen.audio_service != null:
		screen.audio_service.play_cue("departure")
	screen._on_boarding_departure_requested(eff)


func _schedule_feed_spawn(eff: Dictionary, delay: float, gen: int) -> void:
	if delay <= 0.0 and not _feed_spawn_running and _feed_spawn_queue.is_empty():
		_process_feed_to_wa(eff)
		return
	_begin_animation()
	_feed_spawn_queue.append({"eff": eff, "delay": maxf(0.0, delay)})
	if not _feed_spawn_running:
		_run_feed_spawn_queue(gen)


func _run_feed_spawn_queue(pump_gen: int) -> void:
	_feed_spawn_running = true
	while pump_gen == _gen and not _feed_spawn_queue.is_empty() and is_inside_tree():
		var task: Dictionary = _feed_spawn_queue[0]
		var delay: float = maxf(0.0, float(task.get("delay", 0.0)))
		if delay > 0.0:
			await get_tree().create_timer(delay).timeout
			if pump_gen != _gen:
				return
			if not is_inside_tree():
				_feed_spawn_running = false
				return
		if _feed_spawn_queue.is_empty():
			break
		_feed_spawn_queue.pop_front()
		_process_feed_to_wa(task.get("eff", {}) as Dictionary)
		_end_animation(pump_gen)
		if pump_gen == _gen and not _draining and not _event_queue.is_empty():
			_drain()
	if pump_gen == _gen:
		_feed_spawn_running = false


func _wa_slot_empty_pause() -> float:
	if WA_SLOT_EMPTY_PAUSE_SECONDS <= 0.0:
		return 0.0
	if screen != null and screen.instant_animations:
		return 0.0
	var tscale: float = 1.0
	if screen != null:
		tscale = maxf(0.05, screen._anim_speed())
	return WA_SLOT_EMPTY_PAUSE_SECONDS / tscale


func _process_wa_to_bus(eff: Dictionary) -> void:
	if screen != null and screen.audio_service != null:
		screen.audio_service.play_cue("boarding", _boarding_step)
	_boarding_step += 1
	var slot: int = int(eff.get("slot", -1))
	var vid: String = str(eff.get("bus_id", ""))
	var color: String = str(eff.get("color", ""))
	var completion: Dictionary = {"type": "tourist_reached_bus", "vehicle_id": vid}
	if screen.instant_animations:
		_event_queue.append(completion)
		return
	if board_view == null or slot < 0:
		_event_queue.append(completion)
		return
	var slot_rect: Rect2 = board_view.waiting_slot_rect(slot)
	if slot_rect.size.x <= 0.0:
		_event_queue.append(completion)
		return
	var d: float = BoardLayout.waiting_token_diameter(slot_rect)
	var target_center: Vector2 = screen._parking_target_center(vid)
	_spawn_token_flight(slot_rect.get_center(), target_center, d, d, color, BOARDING_FLIGHT_SECONDS, completion, true)


func _process_feed_to_wa(eff: Dictionary) -> void:
	if screen != null and screen.audio_service != null:
		screen.audio_service.play_cue("refill")
	var slot: int = int(eff.get("slot", -1))
	var color: String = str(eff.get("color", ""))
	var feed_index: int = int(eff.get("feed_index", -1))
	var source_queue: int = int(eff.get("source_queue", -1))
	var completion: Dictionary = {
		"type": "feed_landed",
		"slot": slot,
		"color": color,
		"feed_index": feed_index,
		"source_queue": source_queue,
	}
	if board_view == null or slot < 0:
		_event_queue.append(completion)
		return
	var slot_rect: Rect2 = board_view.waiting_slot_rect(slot)
	if slot_rect.size.x <= 0.0:
		_event_queue.append(completion)
		return
	# Keep the displayed queues aligned with the feed request being processed,
	# then capture the current visible front token position before shifting the
	# queue down one place immediately (no queue animation).
	if screen != null and feed_index >= 0 and screen._visual_feed_cursor != feed_index:
		screen._visual_feed_cursor = feed_index
		screen._visual_queues_remaining = screen._compute_queues_remaining(feed_index)
		screen._apply_visuals_to_board()
	var source_center: Vector2 = slot_rect.get_center()
	if source_queue >= 0 and source_queue < board_view.queues_remaining.size() \
			and (board_view.queues_remaining[source_queue] as Array).size() > 0:
		source_center = board_view.queue_token_visual_center(source_queue, 0)
	if screen != null:
		screen._visual_feed_cursor = clampi(feed_index + 1, 0, level.feed_stream.size()) \
			if feed_index >= 0 else screen._visual_feed_cursor
		screen._visual_queues_remaining = screen._compute_queues_remaining(screen._visual_feed_cursor)
		screen._apply_visuals_to_board()
	if screen.instant_animations:
		_event_queue.append(completion)
		return
	var slot_d: float = BoardLayout.waiting_token_diameter(slot_rect)
	# Feed/refill flights must stay opaque on landing so the handoff to the
	# waiting-slot sprite (or to a boarding flight) is seamless, never fading
	# out and re-manifesting at the slot.
	_spawn_token_flight(source_center, slot_rect.get_center(), BoardLayout.QUEUE_TOKEN_DIAMETER, slot_d, color, REFILL_FLIGHT_SECONDS, completion, false)


func _spawn_token_flight(from_center: Vector2, to_center: Vector2, start_diameter: float, end_diameter: float, color: String, base_seconds: float, completion_event: Dictionary, fade_out: bool = true) -> void:
	var gen: int = _gen
	_begin_animation()
	var token: TouristToken = TouristToken.new()
	token.color_id = color
	token.fade_out = fade_out
	token.size = Vector2(start_diameter, start_diameter)
	token.position = from_center - Vector2(start_diameter, start_diameter) * 0.5
	board_view.add_child(token)
	var tscale: float = maxf(0.05, screen._anim_speed()) * TOURIST_ANIMATION_SPEEDUP
	var move_time: float = base_seconds * TOURIST_ANIMATION_SLOWDOWN / tscale
	var tw: Tween = screen._make_tween()
	tw.set_parallel(true)
	tw.tween_property(token, "position", to_center - Vector2(end_diameter, end_diameter) * 0.5, move_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(token, "size", Vector2(end_diameter, end_diameter), move_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	if fade_out:
		tw.tween_property(token, "modulate", Color(1, 1, 1, 0), 0.06 / tscale).set_delay(maxf(0.0, move_time - 0.05 / tscale))
	tw.finished.connect(_on_token_tween_finished.bind(gen, token, completion_event))


func _on_token_tween_finished(gen: int, token: Control, completion_event: Dictionary) -> void:
	if is_instance_valid(token):
		token.queue_free()
	if gen != _gen:
		return
	if not completion_event.is_empty():
		post_event(completion_event.duplicate())
	_end_animation(gen)


func _begin_animation() -> void:
	_active_jobs += 1
	if screen != null:
		screen._boarding_animation_started()


func _end_animation(gen: int) -> void:
	if gen != _gen:
		return
	_active_jobs = maxi(0, _active_jobs - 1)
	if screen != null:
		screen._boarding_animation_finished()
