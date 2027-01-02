extends RefCounted
## Final scoring, scoreVersion = 3 (see GAME_RULES.md section 9 and
## docs/ARCHITECTURE.md section 8). Pure deterministic integer math over the
## stored offline solver metrics; never runs a solver at runtime.
##
## Base score is a bounded composite difficulty score (100..10000) built from
## the canonical stored solver metrics: trap/critical-choice density, early
## root traps, auto-finish triviality, search/decision size and layout pressure.

const SCORE_VERSION: int = 3
const MIN_BASE_SCORE: int = 100
const MAX_BASE_SCORE: int = 10000
const BASE_SCORE_FLOOR: int = 1000
const TRAP_WEIGHT: int = 2800
const CRITICAL_WEIGHT: int = 2800
const EARLY_TRAP_WEIGHT: int = 900
const EARLY_CRITICAL_BONUS: int = 160
const AUTO_FINISH_WEIGHT: int = 2800
const SEARCH_WEIGHT: int = 1200
const LAYOUT_BLOCKED_WEIGHT: int = 900
const LAYOUT_DEPTH_WEIGHT: int = 400
const LOG2_CAP: int = 16


static func _clamp_int(value: int, lo: int, hi: int) -> int:
	if value < lo:
		return lo
	if value > hi:
		return hi
	return value


@warning_ignore("integer_division")
static func _div_int(numerator: int, denominator: int) -> int:
	if denominator <= 0:
		return 0
	return int(numerator) / int(denominator)


static func _ratio_bp(numerator: int, denominator: int) -> int:
	## Non-negative basis points (0..10000), integer floor.
	return _clamp_int(_div_int(int(numerator) * 10000, int(denominator)), 0, 10000)


static func _ilog2(value: int) -> int:
	var v: int = max(0, int(value))
	var out: int = 0
	while v > 1:
		v = v >> 1
		out += 1
	return out


static func base_score_from_metrics(metrics: Dictionary) -> int:
	var winning: int = max(1, int(metrics.get("winningStates", 0)))
	var losing: int = max(0, int(metrics.get("losingStates", 0)))
	var reachable: int = max(1, int(metrics.get("reachableStates", winning + losing)))
	var decision: int = max(0, int(metrics.get("decisionStates", 0)))
	var decision_den: int = max(1, decision)
	var forced: int = _clamp_int(int(metrics.get("forcedStates", 0)), 0, decision)
	var trap: int = _clamp_int(int(metrics.get("trapStates", 0)), 0, decision)
	var auto_finish: int = max(0, int(metrics.get("autoFinishStates", 0)))
	var legal_first: int = max(1, int(metrics.get("legalFirstMoves", 0)))
	var losing_first: int = _clamp_int(int(metrics.get("losingFirstMoves", 0)), 0, legal_first)
	var winning_first: int = _clamp_int(int(metrics.get("winningFirstMoves", 0)), 0, legal_first)
	var depth: int = max(1, int(metrics.get("maxSolutionDepth", 0)))

	# Trap/critical decision density. Critical states (exactly one winning
	# dispatch with at least one losing alternative) are approximated from the
	# trap/forced marginals: midpoint of the subset bound and independence estimate.
	var trap_bp: int = _ratio_bp(trap, decision_den)
	var forced_bp: int = _ratio_bp(forced, decision_den)
	var critical_bp: int = _div_int(
		min(trap_bp, forced_bp) + _div_int(trap_bp * forced_bp, 10000), 2
	)
	var trap_points: int = _div_int(trap_bp * TRAP_WEIGHT, 10000)
	var critical_points: int = _div_int(critical_bp * CRITICAL_WEIGHT, 10000)

	# Early (root) traps: losing opening moves, with a bonus when only one
	# opening move is winning.
	var opening_bp: int = _ratio_bp(losing_first, legal_first)
	var early_points: int = _div_int(opening_bp * EARLY_TRAP_WEIGHT, 10000)
	if losing_first > 0 and winning_first == 1:
		early_points += EARLY_CRITICAL_BONUS
	early_points = min(EARLY_TRAP_WEIGHT, early_points)

	# Auto-finish triviality: states that shortcut straight to the win.
	var auto_bp: int = _ratio_bp(auto_finish, decision_den)
	var auto_penalty: int = _div_int(auto_bp * AUTO_FINISH_WEIGHT, 10000)

	# Search/decision size, logarithmically compressed into a bounded range.
	var log_reach: int = min(LOG2_CAP, _ilog2(reachable))
	var log_decision: int = min(LOG2_CAP, _ilog2(max(1, decision)))
	var search_points: int = _div_int((log_reach + log_decision) * SEARCH_WEIGHT, 32)

	# Layout pressure proxy from the canonical metrics: blocking at the start
	# and total dispatch depth (vehicle count).
	var blocked_bp: int = _ratio_bp(max(0, depth - legal_first), depth)
	var depth_bp: int = _ratio_bp(_clamp_int(depth - 6, 0, 14), 14)
	var layout_points: int = _div_int(blocked_bp * LAYOUT_BLOCKED_WEIGHT, 10000) \
		+ _div_int(depth_bp * LAYOUT_DEPTH_WEIGHT, 10000)

	var total: int = BASE_SCORE_FLOOR + trap_points + critical_points + early_points \
		+ search_points + layout_points - auto_penalty
	return _clamp_int(total, MIN_BASE_SCORE, MAX_BASE_SCORE)


static func base_score(level: RefCounted) -> int:
	if level == null:
		return BASE_SCORE_FLOOR
	var solver: Dictionary = level.solver_metadata if level.solver_metadata != null else {}
	var metrics: Dictionary = solver.get("metrics", {})
	return base_score_from_metrics(metrics)


static func compute(level: RefCounted, elapsed_ms: int, hint_calls: int = 0) -> Dictionary:
	var base: int = base_score(level)
	return compute_values(base, elapsed_ms, hint_calls)


static func compute_values(base: int, elapsed_ms: int, hint_calls: int = 0) -> Dictionary:
	var safe_base: int = max(0, base)
	var safe_ms: int = max(0, elapsed_ms)
	var calls: int = max(0, hint_calls)
	var elapsed_seconds: int = int(floor(float(safe_ms) / 1000.0))
	var max_time_loss: int = int(floor(float(safe_base * 10) / 100.0))
	var time_loss: int = min(elapsed_seconds, max_time_loss)
	var clean_score: int = max(0, safe_base - time_loss)
	var hint_penalty: int = int(floor(float(clean_score * 10) / 100.0))
	var hint_total_penalty: int = calls * hint_penalty
	var final_score: int = max(0, clean_score - hint_total_penalty)
	return {
		"scoreVersion": SCORE_VERSION,
		"baseScore": safe_base,
		"elapsedMs": safe_ms,
		"elapsedSeconds": elapsed_seconds,
		"timeLoss": time_loss,
		"cleanScore": clean_score,
		"hintCalls": calls,
		"hintPenalty": hint_penalty,
		"hintTotalPenalty": hint_total_penalty,
		"finalScore": final_score,
		"assisted": calls > 0,
	}
