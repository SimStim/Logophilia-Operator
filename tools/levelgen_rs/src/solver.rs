use crate::level::Level;
use crate::rules;
use crate::state::GameState;
use std::collections::{BTreeMap, HashMap, HashSet};

#[derive(Default, Clone)]
pub struct Cache {
    pub winnable: HashMap<String, bool>,
    pub winning_action: HashMap<String, i64>,
    pub depth: HashMap<String, i64>,
}

#[derive(Clone, Debug)]
pub struct NextWinningAction {
    pub ok: bool,
    pub vehicle_id: String,
    pub vehicle_index: i64,
    pub reason: String,
}

pub fn is_winnable(level: &Level, state: &GameState, cache: &mut Cache) -> bool {
    if state.is_won() {
        return true;
    }
    let key = rules::canonical_key(level, state);
    if let Some(&v) = cache.winnable.get(&key) {
        return v;
    }
    let actions = rules::legal_vehicle_indices_structural(level, state);
    let mut result = false;
    for idx in actions {
        if let Some(child) = rules::dispatch_fast(level, state, idx) {
            if child.is_won() || is_winnable(level, &child, cache) {
                result = true;
                break;
            }
        }
    }
    cache.winnable.insert(key, result);
    result
}

fn winning_action_index(level: &Level, state: &GameState, cache: &mut Cache) -> i64 {
    if state.is_won() {
        return -1;
    }
    let key = rules::canonical_key(level, state);
    if let Some(&v) = cache.winning_action.get(&key) {
        return v;
    }
    let actions = rules::legal_vehicle_indices_structural(level, state);
    let mut found: i64 = -1;
    for idx in actions {
        if let Some(child) = rules::dispatch_fast(level, state, idx) {
            if child.is_won() || is_winnable(level, &child, cache) {
                found = idx as i64;
                break;
            }
        }
    }
    cache.winning_action.insert(key, found);
    found
}

pub fn next_winning_action(level: &Level, state: &GameState, cache: &mut Cache) -> NextWinningAction {
    if state.is_won() {
        return NextWinningAction {
            ok: false,
            vehicle_id: String::new(),
            vehicle_index: -1,
            reason: "won".to_owned(),
        };
    }
    if !is_winnable(level, state, cache) {
        return NextWinningAction {
            ok: false,
            vehicle_id: String::new(),
            vehicle_index: -1,
            reason: "not_winnable".to_owned(),
        };
    }
    let idx = winning_action_index(level, state, cache);
    if idx < 0 {
        return NextWinningAction {
            ok: false,
            vehicle_id: String::new(),
            vehicle_index: -1,
            reason: "no_winning_action".to_owned(),
        };
    }
    let ui = idx as usize;
    NextWinningAction {
        ok: true,
        vehicle_id: level.vehicles[ui].id.clone(),
        vehicle_index: idx,
        reason: String::new(),
    }
}

pub fn witness(level: &Level, state: &GameState, cache: &mut Cache) -> Vec<String> {
    let mut out = Vec::new();
    if !is_winnable(level, state, cache) {
        return out;
    }
    let mut current = state.clone();
    while !current.is_won() {
        let idx = winning_action_index(level, &current, cache);
        if idx < 0 {
            return Vec::new();
        }
        let ui = idx as usize;
        out.push(level.vehicles[ui].id.clone());
        match rules::dispatch_fast(level, &current, ui) {
            Some(next) => current = next,
            None => return Vec::new(),
        }
    }
    out
}

fn add_decimal(a: &str, b: &str) -> String {
    let mut ai = a.len() as isize - 1;
    let mut bi = b.len() as isize - 1;
    let mut carry = 0u8;
    let mut reversed = Vec::new();
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    while ai >= 0 || bi >= 0 || carry > 0 {
        let da = if ai >= 0 { ab[ai as usize] - b'0' } else { 0 };
        let db = if bi >= 0 { bb[bi as usize] - b'0' } else { 0 };
        let total = da + db + carry;
        reversed.push((b'0' + total % 10) as char);
        carry = total / 10;
        ai -= 1;
        bi -= 1;
    }
    reversed.into_iter().rev().collect()
}

fn compare_decimal(a: &str, b: &str) -> i32 {
    let aa = a.trim_start_matches('0');
    let bb = b.trim_start_matches('0');
    let aa = if aa.is_empty() { "0" } else { aa };
    let bb = if bb.is_empty() { "0" } else { bb };
    if aa.len() != bb.len() {
        return if aa.len() < bb.len() { -1 } else { 1 };
    }
    if aa == bb {
        0
    } else if aa < bb {
        -1
    } else {
        1
    }
}

fn count_recursive(
    level: &Level,
    state: &GameState,
    cap: i64,
    counts_memo: &mut HashMap<String, (String, bool)>,
) -> (String, bool) {
    if state.is_won() {
        return ("1".to_owned(), false);
    }
    let key = rules::canonical_key(level, state);
    if let Some(v) = counts_memo.get(&key) {
        return v.clone();
    }
    let actions = rules::legal_vehicle_indices_structural(level, state);
    if actions.is_empty() {
        let zero = ("0".to_owned(), false);
        counts_memo.insert(key, zero.clone());
        return zero;
    }
    let mut total = "0".to_owned();
    let mut is_capped = false;
    let cap_string = cap.to_string();
    for idx in actions {
        let Some(child) = rules::dispatch_fast(level, state, idx) else {
            continue;
        };
        let child_res = count_recursive(level, &child, cap, counts_memo);
        if child_res.1 {
            is_capped = true;
        }
        total = add_decimal(&total, &child_res.0);
        if cap > 0 && compare_decimal(&total, &cap_string) >= 0 {
            total = cap_string.clone();
            is_capped = true;
            break;
        }
    }
    let result = (total, is_capped);
    counts_memo.insert(key, result.clone());
    result
}

pub fn count_solutions(level: &Level, state: &GameState, cap: i64) -> (String, bool) {
    let mut memo = HashMap::new();
    count_recursive(level, state, cap, &mut memo)
}

pub fn enumerate_winning_sequences(
    level: &Level,
    state: &GameState,
    cap: usize,
    cache: &mut Cache,
) -> (Vec<Vec<usize>>, bool) {
    let mut out = Vec::new();
    let mut path = Vec::new();
    let limit = if cap > 0 { Some(cap + 1) } else { None };
    enum_winning_rec(level, state, &mut path, &mut out, limit, cache);
    let capped = cap > 0 && out.len() > cap;
    if capped && out.len() > cap + 1 {
        out.truncate(cap + 1);
    }
    (out, capped)
}

fn enum_winning_rec(
    level: &Level,
    state: &GameState,
    path: &mut Vec<usize>,
    out: &mut Vec<Vec<usize>>,
    limit: Option<usize>,
    cache: &mut Cache,
) -> bool {
    if let Some(l) = limit {
        if out.len() >= l {
            return false;
        }
    }
    if state.is_won() {
        out.push(path.clone());
        return match limit {
            Some(l) => out.len() < l,
            None => true,
        };
    }
    for idx in rules::legal_vehicle_indices_structural(level, state) {
        let Some(child) = rules::dispatch_fast(level, state, idx) else {
            continue;
        };
        if !child.is_won() && !is_winnable(level, &child, cache) {
            continue;
        }
        path.push(idx);
        let keep_going = enum_winning_rec(level, &child, path, out, limit, cache);
        path.pop();
        if !keep_going {
            return false;
        }
    }
    true
}

fn has_losing_descendant(
    level: &Level,
    state: &GameState,
    cache: &mut Cache,
    memo: &mut HashMap<String, bool>,
) -> bool {
    let key = rules::canonical_key(level, state);
    if let Some(&v) = memo.get(&key) {
        return v;
    }
    memo.insert(key.clone(), false);
    let mut result = false;
    for idx in rules::legal_vehicle_indices_structural(level, state) {
        let Some(child) = rules::dispatch_fast(level, state, idx) else {
            continue;
        };
        if child.is_won() {
            continue;
        }
        if !is_winnable(level, &child, cache) {
            result = true;
            break;
        }
        if has_losing_descendant(level, &child, cache, memo) {
            result = true;
            break;
        }
    }
    memo.insert(key, result);
    result
}

pub fn enumerate_losing_conditions(
    level: &Level,
    state: &GameState,
    cap: usize,
    cache: &mut Cache,
) -> (Vec<Vec<usize>>, bool) {
    let mut out = Vec::new();
    let mut path = Vec::new();
    let limit = if cap > 0 { Some(cap + 1) } else { None };
    let mut has_losing_memo = HashMap::new();
    if is_winnable(level, state, cache) {
        enum_losing_rec(
            level,
            state,
            &mut path,
            &mut out,
            limit,
            cache,
            &mut has_losing_memo,
        );
    }
    let capped = cap > 0 && out.len() > cap;
    if capped && out.len() > cap + 1 {
        out.truncate(cap + 1);
    }
    (out, capped)
}

fn enum_losing_rec(
    level: &Level,
    state: &GameState,
    path: &mut Vec<usize>,
    out: &mut Vec<Vec<usize>>,
    limit: Option<usize>,
    cache: &mut Cache,
    has_losing_memo: &mut HashMap<String, bool>,
) -> bool {
    for idx in rules::legal_vehicle_indices_structural(level, state) {
        if let Some(l) = limit {
            if out.len() >= l {
                return false;
            }
        }
        let Some(child) = rules::dispatch_fast(level, state, idx) else {
            continue;
        };
        if child.is_won() {
            continue;
        }
        path.push(idx);
        if !is_winnable(level, &child, cache) {
            out.push(path.clone());
        } else if has_losing_descendant(level, &child, cache, has_losing_memo) {
            if !enum_losing_rec(
                level,
                &child,
                path,
                out,
                limit,
                cache,
                has_losing_memo,
            ) {
                path.pop();
                return false;
            }
        }
        path.pop();
    }
    true
}

fn max_winning_depth(level: &Level, state: &GameState, cache: &mut Cache) -> i64 {
    if state.is_won() {
        return 0;
    }
    let key = rules::canonical_key(level, state);
    if let Some(&v) = cache.depth.get(&key) {
        return v;
    }
    if !is_winnable(level, state, cache) {
        cache.depth.insert(key, -1);
        return -1;
    }
    let mut best = 0i64;
    for idx in rules::legal_vehicle_indices_structural(level, state) {
        let Some(child) = rules::dispatch_fast(level, state, idx) else {
            continue;
        };
        if child.is_won() || is_winnable(level, &child, cache) {
            let depth = 1 + max_winning_depth(level, &child, cache);
            if depth > best {
                best = depth;
            }
        }
    }
    cache.depth.insert(key, best);
    best
}

pub fn collect_metrics(
    level: &Level,
    state: &GameState,
    cache: &mut Cache,
) -> BTreeMap<String, i64> {
    let mut seen: HashSet<String> = HashSet::new();
    let mut states_in_order: Vec<GameState> = Vec::new();
    let initial_key = rules::canonical_key(level, state);
    seen.insert(initial_key);
    states_in_order.push(state.clone());
    let mut head: usize = 0;
    while head < states_in_order.len() {
        let current = states_in_order[head].clone();
        head += 1;
        for idx in rules::legal_vehicle_indices_structural(level, &current) {
            let Some(child) = rules::dispatch_fast(level, &current, idx) else {
                continue;
            };
            let child_key = rules::canonical_key(level, &child);
            if seen.contains(&child_key) {
                continue;
            }
            seen.insert(child_key);
            states_in_order.push(child);
        }
    }

    let legal_first = rules::legal_vehicle_indices_structural(level, state);
    let mut winning_first: i64 = 0;
    for idx in &legal_first {
        if let Some(child) = rules::dispatch_fast(level, state, *idx) {
            if child.is_won() || is_winnable(level, &child, cache) {
                winning_first += 1;
            }
        }
    }

    let mut metrics: BTreeMap<String, i64> = BTreeMap::new();
    metrics.insert("legalFirstMoves".to_owned(), legal_first.len() as i64);
    metrics.insert("winningFirstMoves".to_owned(), winning_first);
    metrics.insert(
        "losingFirstMoves".to_owned(),
        legal_first.len() as i64 - winning_first,
    );
    metrics.insert("reachableStates".to_owned(), states_in_order.len() as i64);
    metrics.insert("winningStates".to_owned(), 0);
    metrics.insert("losingStates".to_owned(), 0);
    metrics.insert("decisionStates".to_owned(), 0);
    metrics.insert("forcedStates".to_owned(), 0);
    metrics.insert("trapStates".to_owned(), 0);
    metrics.insert("autoFinishStates".to_owned(), 0);

    for current in &states_in_order {
        let won = current.is_won();
        let winnable = won || is_winnable(level, current, cache);
        if winnable {
            *metrics.get_mut("winningStates").unwrap() += 1;
        } else {
            *metrics.get_mut("losingStates").unwrap() += 1;
        }
        if !won && rules::can_auto_finish(level, current) {
            *metrics.get_mut("autoFinishStates").unwrap() += 1;
        }
        let legal_actions = rules::legal_vehicle_indices_structural(level, current);
        if winnable && !won && !legal_actions.is_empty() {
            *metrics.get_mut("decisionStates").unwrap() += 1;
            let mut winning_count = 0i64;
            let mut losing_count = 0i64;
            for idx in &legal_actions {
                if let Some(child) = rules::dispatch_fast(level, current, *idx) {
                    if child.is_won() || is_winnable(level, &child, cache) {
                        winning_count += 1;
                    } else {
                        losing_count += 1;
                    }
                }
            }
            if winning_count == 1 {
                *metrics.get_mut("forcedStates").unwrap() += 1;
            }
            if losing_count > 0 {
                *metrics.get_mut("trapStates").unwrap() += 1;
            }
        }
    }
    metrics.insert(
        "maxSolutionDepth".to_owned(),
        std::cmp::max(0, max_winning_depth(level, state, cache)),
    );
    metrics
}

pub struct SolveResult {
    pub winnable: bool,
    pub witness: Vec<String>,
    pub next_winning_action: NextWinningAction,
    pub solution_count: String,
    pub solution_count_capped: bool,
    pub metrics: BTreeMap<String, i64>,
}

pub fn solve(level: &Level, state: &GameState, cap: i64, cache: &mut Cache) -> SolveResult {
    let winnable = is_winnable(level, state, cache);
    let witness_ids = if winnable {
        witness(level, state, cache)
    } else {
        Vec::new()
    };
    let nwa = next_winning_action(level, state, cache);
    let (solution_count, solution_count_capped) = count_solutions(level, state, cap);
    let metrics = collect_metrics(level, state, cache);
    SolveResult {
        winnable,
        witness: witness_ids,
        next_winning_action: nwa,
        solution_count,
        solution_count_capped,
        metrics,
    }
}
