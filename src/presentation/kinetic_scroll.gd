extends RefCounted
## Shared drag-velocity and fling/inertia model for canvas-drawn scroll views.
## Positive velocity/offset means content scrolls down (the finger moved up).

const MIN_FLING_SPEED: float = 140.0
const MAX_FLING_SPEED: float = 9000.0
const FRICTION: float = 4.5
const STOP_SPEED: float = 12.0
const MAX_FRAME_DT: float = 0.05
const VELOCITY_SMOOTHING_SECONDS: float = 0.045
const STALE_DRAG_SECONDS: float = 0.12

var velocity: float = 0.0
var active: bool = false
var _last_y: float = 0.0
var _last_time: float = 0.0
var _has_sample: bool = false


static func now_seconds() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


func reset() -> void:
	velocity = 0.0
	active = false
	_has_sample = false


func begin_drag(y: float, timestamp: float = -1.0) -> void:
	reset()
	_last_y = y
	_last_time = now_seconds() if timestamp < 0.0 else timestamp


func update_drag(y: float, timestamp: float = -1.0) -> void:
	## Record a drag sample. Velocity is an exponential average of recent samples
	## so touch-event jitter does not produce wild flings.
	var now: float = now_seconds() if timestamp < 0.0 else timestamp
	var dy: float = _last_y - y
	var dt: float = now - _last_time
	_last_y = y
	_last_time = now
	if dt > 0.0001 and dt <= STALE_DRAG_SECONDS:
		var sample: float = clampf(dy / dt, -MAX_FLING_SPEED, MAX_FLING_SPEED)
		if _has_sample:
			var alpha: float = clampf(dt / VELOCITY_SMOOTHING_SECONDS, 0.25, 0.85)
			velocity = lerpf(velocity, sample, alpha)
		else:
			velocity = sample
			_has_sample = true
	elif dt > STALE_DRAG_SECONDS:
		velocity = 0.0
		_has_sample = false


func end_drag(timestamp: float = -1.0) -> void:
	var now: float = now_seconds() if timestamp < 0.0 else timestamp
	if not _has_sample or now - _last_time > STALE_DRAG_SECONDS:
		reset()
		return
	velocity = clampf(velocity, -MAX_FLING_SPEED, MAX_FLING_SPEED)
	active = absf(velocity) >= MIN_FLING_SPEED
	if not active:
		velocity = 0.0
	_has_sample = false


func stop() -> void:
	reset()


func step(delta: float, offset: float, max_offset: float) -> float:
	if not active or delta <= 0.0:
		return offset
	var max_s: float = maxf(0.0, max_offset)
	if max_s <= 0.0:
		stop()
		return 0.0
	var dt: float = minf(delta, MAX_FRAME_DT)
	var next_offset: float = offset + velocity * dt
	velocity *= exp(-FRICTION * dt)
	if next_offset <= 0.0:
		next_offset = 0.0
		if velocity < 0.0:
			stop()
	elif next_offset >= max_s:
		next_offset = max_s
		if velocity > 0.0:
			stop()
	if active and absf(velocity) < STOP_SPEED:
		stop()
	return next_offset
