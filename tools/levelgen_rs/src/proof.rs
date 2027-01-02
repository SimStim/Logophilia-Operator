use crate::level::Level;
use crate::solver::{self, Cache};
use crate::state::GameState;
use std::collections::BTreeMap;

pub const FORMAT_WINNING_V1: &str = "vehicle_indices_v1";
pub const FORMAT_LOSING_V1: &str = "losing_indices_v1";

#[derive(Clone, Debug)]
pub struct ProofBlock {
    pub ok: bool,
    pub reason: String,
    pub all_winnable: bool,
    pub solution_format: String,
    pub solution_count: String,
    pub solution_count_capped: bool,
    pub stored_kind: String,
    pub stored_count: usize,
    pub solutions: Vec<Vec<usize>>,
    pub witness: Vec<String>,
    pub metrics: BTreeMap<String, i64>,
}

fn sequences_weight(sequences: &[Vec<usize>]) -> usize {
    // Matches Godot JSON.stringify(sequences).length() for compact integer
    // arrays (no whitespace).
    let mut s = String::from("[");
    for (i, seq) in sequences.iter().enumerate() {
        if i > 0 {
            s.push(',');
        }
        s.push('[');
        for (j, v) in seq.iter().enumerate() {
            if j > 0 {
                s.push(',');
            }
            s.push_str(&v.to_string());
        }
        s.push(']');
    }
    s.push(']');
    s.len()
}

pub fn build_solver_block(
    level: &Level,
    initial: &GameState,
    max_solutions: usize,
    cache: &mut Cache,
    metrics: &BTreeMap<String, i64>,
    allow_all_winnable: bool,
) -> ProofBlock {
    let all_winnable = metrics.get("losingStates").copied().unwrap_or(0) == 0;
    if all_winnable {
        if !allow_all_winnable {
            return ProofBlock {
                ok: false,
                reason: "all_winnable".to_owned(),
                all_winnable: true,
                solution_format: String::new(),
                solution_count: "0".to_owned(),
                solution_count_capped: false,
                stored_kind: String::new(),
                stored_count: 0,
                solutions: Vec::new(),
                witness: Vec::new(),
                metrics: metrics.clone(),
            };
        }
        let (solution_count, capped) =
            solver::count_solutions(level, initial, max_solutions as i64);
        let witness_ids = solver::witness(level, initial, cache);
        return ProofBlock {
            ok: true,
            reason: String::new(),
            all_winnable: true,
            solution_format: FORMAT_LOSING_V1.to_owned(),
            solution_count,
            solution_count_capped: capped,
            stored_kind: "losing".to_owned(),
            stored_count: 0,
            solutions: Vec::new(),
            witness: witness_ids,
            metrics: metrics.clone(),
        };
    }

    let (win_seqs, win_capped) =
        solver::enumerate_winning_sequences(level, initial, max_solutions, cache);
    let (lose_seqs, lose_capped) =
        solver::enumerate_losing_conditions(level, initial, max_solutions, cache);
    if win_capped && lose_capped {
        return ProofBlock {
            ok: false,
            reason: "excessive_solutions".to_owned(),
            all_winnable: false,
            solution_format: String::new(),
            solution_count: max_solutions.to_string(),
            solution_count_capped: true,
            stored_kind: String::new(),
            stored_count: 0,
            solutions: Vec::new(),
            witness: Vec::new(),
            metrics: metrics.clone(),
        };
    }

    let (solution_count, count_capped) = if !win_capped {
        (win_seqs.len().to_string(), false)
    } else {
        solver::count_solutions(level, initial, max_solutions as i64)
    };

    let choose_losing = if !win_capped && !lose_capped {
        sequences_weight(&lose_seqs) <= sequences_weight(&win_seqs)
    } else {
        !lose_capped
    };
    let (chosen, format_name, stored_kind) = if choose_losing {
        (
            lose_seqs,
            FORMAT_LOSING_V1.to_owned(),
            "losing".to_owned(),
        )
    } else {
        (
            win_seqs.clone(),
            FORMAT_WINNING_V1.to_owned(),
            "winning".to_owned(),
        )
    };

    let witness_ids = if !win_capped && !win_seqs.is_empty() {
        win_seqs[0]
            .iter()
            .map(|&idx| level.vehicles[idx].id.clone())
            .collect()
    } else {
        solver::witness(level, initial, cache)
    };

    ProofBlock {
        ok: true,
        reason: String::new(),
        all_winnable: false,
        solution_format: format_name,
        solution_count,
        solution_count_capped: count_capped,
        stored_kind,
        stored_count: chosen.len(),
        solutions: chosen,
        witness: witness_ids,
        metrics: metrics.clone(),
    }
}
