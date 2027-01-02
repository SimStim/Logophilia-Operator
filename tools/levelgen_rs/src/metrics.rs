//! M2 tool-side difficulty metrics, candidate ranking and target filtering.
//!
//! These metrics are generator diagnostics only; the canonical GDScript
//! sieve remains authoritative for shipping levels and final tiers.

use crate::level::{json_i64, Level};
use crate::layout::LayoutQuality;
use crate::rules;
use crate::solver::{self, Cache};
use crate::state::GameState;
use serde_json::{Map, Value};
use std::collections::{BTreeMap, HashSet, VecDeque};

/// Auto-finish states at or before this dispatch depth count as "early".
pub const EARLY_AUTO_FINISH_DEPTH: i64 = 2;

#[derive(Clone, Debug)]
pub struct ToolMetrics {
    pub choice_states: i64,
    pub critical_states: i64,
    pub risky_states: i64,
    pub min_trap_depth: i64,
    pub min_auto_finish_depth: i64,
    pub early_auto_finish_states: i64,
}

impl Default for ToolMetrics {
    fn default() -> Self {
        Self {
            choice_states: 0,
            critical_states: 0,
            risky_states: 0,
            min_trap_depth: -1,
            min_auto_finish_depth: -1,
            early_auto_finish_states: 0,
        }
    }
}

impl ToolMetrics {
    pub fn insert_into(&self, out: &mut BTreeMap<String, i64>) {
        out.insert("choiceStates".to_owned(), self.choice_states);
        out.insert("criticalStates".to_owned(), self.critical_states);
        out.insert("riskyStates".to_owned(), self.risky_states);
        out.insert("minTrapDepth".to_owned(), self.min_trap_depth);
        out.insert("minAutoFinishDepth".to_owned(), self.min_auto_finish_depth);
        out.insert(
            "earlyAutoFinishStates".to_owned(),
            self.early_auto_finish_states,
        );
    }

    pub fn to_btreemap(&self) -> BTreeMap<String, i64> {
        let mut out = BTreeMap::new();
        self.insert_into(&mut out);
        out
    }
}

pub fn merge_metrics(
    solver_metrics: &BTreeMap<String, i64>,
    tool_metrics: &ToolMetrics,
) -> BTreeMap<String, i64> {
    let mut out = solver_metrics.clone();
    tool_metrics.insert_into(&mut out);
    out
}

pub fn reachable_capped(
    level: &Level,
    initial: &GameState,
    max_states: usize,
) -> Result<usize, usize> {
    let mut seen: HashSet<String> = HashSet::new();
    let initial_key = rules::canonical_key(level, initial);
    seen.insert(initial_key);
    let mut queue: VecDeque<GameState> = VecDeque::new();
    queue.push_back(initial.clone());
    while let Some(current) = queue.pop_front() {
        for idx in rules::legal_vehicle_indices_structural(level, &current) {
            let Some(child) = rules::dispatch_fast(level, &current, idx) else {
                continue;
            };
            let key = rules::canonical_key(level, &child);
            if seen.contains(&key) {
                continue;
            }
            seen.insert(key);
            queue.push_back(child);
            if seen.len() > max_states {
                return Err(seen.len());
            }
        }
    }
    Ok(seen.len())
}

pub fn compute_tool_metrics(level: &Level, initial: &GameState, cache: &mut Cache) -> ToolMetrics {
    let mut out = ToolMetrics::default();
    let initial_key = rules::canonical_key(level, initial);
    let mut seen: HashSet<String> = HashSet::new();
    seen.insert(initial_key);
    let mut queue: VecDeque<(GameState, i64)> = VecDeque::new();
    queue.push_back((initial.clone(), 0));
    while let Some((current, depth)) = queue.pop_front() {
        let won = current.is_won();
        let winnable = won || solver::is_winnable(level, &current, cache);
        if !winnable {
            if out.min_trap_depth < 0 || depth < out.min_trap_depth {
                out.min_trap_depth = depth;
            }
        }
        if !won && rules::can_auto_finish(level, &current) {
            if out.min_auto_finish_depth < 0 || depth < out.min_auto_finish_depth {
                out.min_auto_finish_depth = depth;
            }
            if depth <= EARLY_AUTO_FINISH_DEPTH {
                out.early_auto_finish_states += 1;
            }
        }
        let legal = rules::legal_vehicle_indices_structural(level, &current);
        let mut winning_count = 0i64;
        let mut losing_count = 0i64;
        for idx in &legal {
            let Some(child) = rules::dispatch_fast(level, &current, *idx) else {
                continue;
            };
            let child_winnable = child.is_won() || solver::is_winnable(level, &child, cache);
            if child_winnable {
                winning_count += 1;
            } else {
                losing_count += 1;
            }
            let key = rules::canonical_key(level, &child);
            if seen.insert(key) {
                queue.push_back((child, depth + 1));
            }
        }
        if winnable && !won && !legal.is_empty() {
            if legal.len() >= 2 {
                out.choice_states += 1;
            }
            if winning_count == 1 && losing_count > 0 {
                out.critical_states += 1;
            }
            if winning_count >= 2 && losing_count > 0 {
                out.risky_states += 1;
            }
        }
    }
    out
}

const MIN_BASE_SCORE: i64 = 100;
const MAX_BASE_SCORE: i64 = 10000;
const BASE_SCORE_FLOOR: i64 = 1000;
const TRAP_WEIGHT: i64 = 2800;
const CRITICAL_WEIGHT: i64 = 2800;
const EARLY_TRAP_WEIGHT: i64 = 900;
const EARLY_CRITICAL_BONUS: i64 = 160;
const AUTO_FINISH_WEIGHT: i64 = 2800;
const SEARCH_WEIGHT: i64 = 1200;
const LAYOUT_BLOCKED_WEIGHT: i64 = 900;
const LAYOUT_DEPTH_WEIGHT: i64 = 400;
const LOG2_CAP: i64 = 16;

fn score_div(numerator: i64, denominator: i64) -> i64 {
    if denominator <= 0 {
        0
    } else {
        numerator / denominator
    }
}

fn score_ratio_bp(numerator: i64, denominator: i64) -> i64 {
    score_div(numerator * 10000, denominator).clamp(0, 10000)
}

fn score_ilog2(value: i64) -> i64 {
    let mut v = value.max(0);
    let mut out = 0i64;
    while v > 1 {
        v >>= 1;
        out += 1;
    }
    out
}

/// Canonical bounded composite difficulty score (scoreVersion 3), synchronized
/// with src/app/scoring.gd and tools/index_levels.php.
pub fn base_score_from_metrics(metrics: &BTreeMap<String, i64>) -> i64 {
    let get = |key: &str| metrics.get(key).copied().unwrap_or(0);
    let winning = get("winningStates").max(1);
    let losing = get("losingStates").max(0);
    let reachable = get("reachableStates").max(1);
    let reachable = if metrics.contains_key("reachableStates") {
        reachable
    } else {
        (winning + losing).max(1)
    };
    let decision = get("decisionStates").max(0);
    let decision_den = decision.max(1);
    let forced = get("forcedStates").clamp(0, decision);
    let trap = get("trapStates").clamp(0, decision);
    let auto_finish = get("autoFinishStates").max(0);
    let legal_first = get("legalFirstMoves").max(1);
    let losing_first = get("losingFirstMoves").clamp(0, legal_first);
    let winning_first = get("winningFirstMoves").clamp(0, legal_first);
    let depth = get("maxSolutionDepth").max(1);

    let trap_bp = score_ratio_bp(trap, decision_den);
    let forced_bp = score_ratio_bp(forced, decision_den);
    let critical_bp = score_div(
        trap_bp.min(forced_bp) + score_div(trap_bp * forced_bp, 10000),
        2,
    );
    let trap_points = score_div(trap_bp * TRAP_WEIGHT, 10000);
    let critical_points = score_div(critical_bp * CRITICAL_WEIGHT, 10000);

    let opening_bp = score_ratio_bp(losing_first, legal_first);
    let mut early_points = score_div(opening_bp * EARLY_TRAP_WEIGHT, 10000);
    if losing_first > 0 && winning_first == 1 {
        early_points += EARLY_CRITICAL_BONUS;
    }
    early_points = early_points.min(EARLY_TRAP_WEIGHT);

    let auto_bp = score_ratio_bp(auto_finish, decision_den);
    let auto_penalty = score_div(auto_bp * AUTO_FINISH_WEIGHT, 10000);

    let log_reach = score_ilog2(reachable).min(LOG2_CAP);
    let log_decision = score_ilog2(decision.max(1)).min(LOG2_CAP);
    let search_points = score_div((log_reach + log_decision) * SEARCH_WEIGHT, 32);

    let blocked_bp = score_ratio_bp((depth - legal_first).max(0), depth);
    let depth_bp = score_ratio_bp((depth - 6).clamp(0, 14), 14);
    let layout_points = score_div(blocked_bp * LAYOUT_BLOCKED_WEIGHT, 10000)
        + score_div(depth_bp * LAYOUT_DEPTH_WEIGHT, 10000);

    let total = BASE_SCORE_FLOOR + trap_points + critical_points + early_points
        + search_points + layout_points
        - auto_penalty;
    total.clamp(MIN_BASE_SCORE, MAX_BASE_SCORE)
}

/// Deterministic composite ranking score used only by the M2 candidate pool.
/// Higher is better. The canonical game score/tiers are decided later by the
/// GDScript sieve/indexer (M3/M4).
pub fn ranking_score(
    metrics: &BTreeMap<String, i64>,
    quality: &LayoutQuality,
    vehicle_count: i64,
) -> (i64, BTreeMap<String, i64>) {
    let get = |key: &str| metrics.get(key).copied().unwrap_or(0);
    let decision = get("decisionStates").max(1);
    let trap_bp = 10_000 * get("trapStates") / decision;
    let crit_bp = 10_000 * get("criticalStates") / decision;
    let risky_bp = 10_000 * get("riskyStates") / decision;
    let choice_bp = 10_000 * get("choiceStates") / decision;
    let base = base_score_from_metrics(metrics);
    let trap_depth = get("minTrapDepth");
    let early_trap_bonus = if trap_depth >= 0 {
        (vehicle_count - trap_depth + 1).max(0) * 80
    } else {
        0
    };
    let auto_finish_bp = 10_000 * get("autoFinishStates") / decision;
    let early_af = get("earlyAutoFinishStates");
    let min_af = get("minAutoFinishDepth");
    let auto_penalty = auto_finish_bp / 5
        + early_af * 120
        + if min_af >= 0 && min_af <= EARLY_AUTO_FINISH_DEPTH {
            200
        } else {
            0
        };
    let layout_bonus = quality.max_blocker_depth * 40
        + quality.min_dispatches_before_all_unblocked * 25
        + quality.max_blockers * 6
        + quality.distinct_angles * 3
        + quality.non_cardinal_angles * 2
        - quality.initial_unblocked * 18;
    let search_bonus = get("reachableStates").min(60_000) / 25;
    let score = (base
        + trap_bp * 4 / 10
        + crit_bp * 6 / 10
        + risky_bp * 3 / 10
        + choice_bp / 10
        + early_trap_bonus
        + layout_bonus
        + search_bonus
        - auto_penalty)
        .max(0);
    let mut breakdown = BTreeMap::new();
    breakdown.insert("baseScore".to_owned(), base);
    breakdown.insert("trapDensityBp".to_owned(), trap_bp);
    breakdown.insert("criticalDensityBp".to_owned(), crit_bp);
    breakdown.insert("riskyDensityBp".to_owned(), risky_bp);
    breakdown.insert("choiceDensityBp".to_owned(), choice_bp);
    breakdown.insert("earlyTrapBonus".to_owned(), early_trap_bonus);
    breakdown.insert("layoutBonus".to_owned(), layout_bonus);
    breakdown.insert("searchBonus".to_owned(), search_bonus);
    breakdown.insert("autoFinishPenalty".to_owned(), auto_penalty);
    (score, breakdown)
}

fn camel_case(name: &str) -> String {
    let mut chars = name.chars();
    match chars.next() {
        Some(first) => first.to_ascii_lowercase().to_string() + chars.as_str(),
        None => String::new(),
    }
}

fn metric_value(
    metric_camel: &str,
    metrics: &BTreeMap<String, i64>,
    quality: &LayoutQuality,
) -> Option<i64> {
    if let Some(v) = metrics.get(metric_camel) {
        return Some(*v);
    }
    let alias = match metric_camel {
        "earliestTrapDepth" => Some("minTrapDepth"),
        "earliestAutoFinishDepth" => Some("minAutoFinishDepth"),
        _ => None,
    };
    if let Some(alias) = alias {
        if let Some(v) = metrics.get(alias) {
            return Some(*v);
        }
    }
    let quality_value = match metric_camel {
        "distinctAngles" => Some(quality.distinct_angles),
        "nonCardinalAngles" => Some(quality.non_cardinal_angles),
        "initialUnblocked" => Some(quality.initial_unblocked),
        "blockedVehicles" => Some(quality.blocked_vehicles),
        "maxBlockers" => Some(quality.max_blockers),
        "maxBlockerDepth" => Some(quality.max_blocker_depth),
        "minDispatchesBeforeAllUnblocked" => {
            Some(quality.min_dispatches_before_all_unblocked)
        }
        _ => None,
    };
    quality_value
}

pub fn is_known_target_key(key: &str) -> bool {
    if key == "minSolutions" || key == "maxSolutions" {
        return true;
    }
    let rest = if let Some(r) = key.strip_prefix("min") {
        r
    } else if let Some(r) = key.strip_prefix("max") {
        r
    } else {
        return false;
    };
    if rest.is_empty() {
        return false;
    }
    let name = camel_case(rest);
    matches!(
        name.as_str(),
        "legalFirstMoves"
            | "winningFirstMoves"
            | "losingFirstMoves"
            | "reachableStates"
            | "winningStates"
            | "losingStates"
            | "decisionStates"
            | "forcedStates"
            | "trapStates"
            | "autoFinishStates"
            | "maxSolutionDepth"
            | "choiceStates"
            | "criticalStates"
            | "riskyStates"
            | "minTrapDepth"
            | "minAutoFinishDepth"
            | "earlyAutoFinishStates"
            | "earliestTrapDepth"
            | "earliestAutoFinishDepth"
            | "distinctAngles"
            | "nonCardinalAngles"
            | "initialUnblocked"
            | "blockedVehicles"
            | "maxBlockers"
            | "maxBlockerDepth"
            | "minDispatchesBeforeAllUnblocked"
    )
}

pub fn evaluate_targets(
    targets: &Map<String, Value>,
    metrics: &BTreeMap<String, i64>,
    quality: &LayoutQuality,
    solution_count: &str,
    solution_count_capped: bool,
) -> Result<(), String> {
    let mut errors: Vec<String> = Vec::new();
    for (key, raw_value) in targets {
        let expected = match json_i64(raw_value) {
            Some(v) => v,
            None => {
                errors.push(format!("target {key} must be an integer"));
                continue;
            }
        };
        if key == "minSolutions" || key == "maxSolutions" {
            if solution_count_capped && key == "maxSolutions" {
                errors.push("solutionCount capped above maxSolutions".to_owned());
                continue;
            }
            let actual: i64 = solution_count.parse::<i64>().unwrap_or(i64::MAX);
            let ok = if key == "minSolutions" {
                actual >= expected
            } else {
                actual <= expected
            };
            if !ok {
                let op = if key == "minSolutions" { "<" } else { ">" };
                errors.push(format!("solutionCount={actual} {op} {key}={expected}"));
            }
            continue;
        }
        let (is_min, rest) = if let Some(rest) = key.strip_prefix("min") {
            (true, rest)
        } else if let Some(rest) = key.strip_prefix("max") {
            (false, rest)
        } else {
            errors.push(format!("unknown target key {key}"));
            continue;
        };
        if rest.is_empty() {
            errors.push(format!("unknown target key {key}"));
            continue;
        }
        let metric_name = camel_case(rest);
        let Some(actual) = metric_value(&metric_name, metrics, quality) else {
            errors.push(format!("unknown target key {key}"));
            continue;
        };
        if is_min {
            if actual < expected {
                errors.push(format!("{metric_name}={actual} < {key}={expected}"));
            }
        } else if actual > expected {
            errors.push(format!("{metric_name}={actual} > {key}={expected}"));
        }
    }
    if errors.is_empty() {
        Ok(())
    } else {
        Err(errors.join("; "))
    }
}
