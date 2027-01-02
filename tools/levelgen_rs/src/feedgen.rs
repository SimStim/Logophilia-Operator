//! Feed/queue generation strategies for the M2 generator.
//!
//! Supports the legacy pipelines styles (`shuffled`, `blocks`, `round_robin`),
//! new per-queue/local shuffles and optional per-queue max-run constraints.
//! Long same-genre runs remain valid by default (`blocks`, or any strategy
//! without a run constraint).

use crate::rng::Rng;
use std::collections::BTreeMap;

#[derive(Clone, Debug)]
pub struct FeedPlan {
    pub queues: Vec<Vec<String>>,
    pub pattern: Vec<i64>,
}

fn color_entries(color_counts: &BTreeMap<String, i64>, colors: &[String]) -> Vec<(String, usize)> {
    let mut entries = Vec::new();
    let mut seen = Vec::new();
    for color in colors {
        let count = color_counts.get(color).copied().unwrap_or(0);
        if count > 0 {
            entries.push((color.clone(), count as usize));
            seen.push(color.clone());
        }
    }
    for (color, &count) in color_counts {
        if count > 0 && !seen.contains(color) {
            entries.push((color.clone(), count as usize));
        }
    }
    entries
}

fn build_sequence(entries: &[(String, usize)], strategy: &str, rng: &mut Rng) -> Result<Vec<String>, String> {
    let total: usize = entries.iter().map(|(_, c)| *c).sum();
    if total == 0 {
        return Err("empty_feed".to_owned());
    }
    let mut out = Vec::with_capacity(total);
    match strategy {
        "blocks" => {
            let len = entries.len();
            let start = rng.choose_index(len);
            for k in 0..len {
                let (color, count) = &entries[(start + k) % len];
                for _ in 0..*count {
                    out.push(color.clone());
                }
            }
        }
        "round_robin" => {
            let len = entries.len();
            let start = rng.choose_index(len);
            let mut remaining: Vec<usize> = entries.iter().map(|(_, c)| *c).collect();
            let mut left = total;
            while left > 0 {
                for k in 0..len {
                    let idx = (start + k) % len;
                    if remaining[idx] > 0 {
                        out.push(entries[idx].0.clone());
                        remaining[idx] -= 1;
                        left -= 1;
                    }
                }
            }
        }
        "shuffled" => {
            for (color, count) in entries {
                for _ in 0..*count {
                    out.push(color.clone());
                }
            }
            rng.shuffle(&mut out);
        }
        other => return Err(format!("unknown_feed_strategy:{other}")),
    }
    Ok(out)
}

fn split_queues(sequence: &[String], queue_count: usize, split_mode: &str) -> Result<Vec<Vec<String>>, String> {
    let total = sequence.len();
    if total == 0 {
        return Err("empty_feed".to_owned());
    }
    let q_count = queue_count.max(1).min(total);
    let mut queues: Vec<Vec<String>> = vec![Vec::new(); q_count];
    match split_mode {
        "interleave" => {
            for (i, token) in sequence.iter().enumerate() {
                queues[i % q_count].push(token.clone());
            }
        }
        "chunks" => {
            let base = total / q_count;
            let extra = total % q_count;
            let mut pos = 0;
            for (q, queue) in queues.iter_mut().enumerate() {
                let take = base + if q < extra { 1 } else { 0 };
                for _ in 0..take {
                    queue.push(sequence[pos].clone());
                    pos += 1;
                }
            }
        }
        other => return Err(format!("unknown_feed_split:{other}")),
    }
    // The level format requires all queues non-empty.
    for q in 0..q_count {
        if queues[q].is_empty() {
            for other in 0..q_count {
                if queues[other].len() > 1 {
                    if let Some(token) = queues[other].pop() {
                        queues[q].push(token);
                        break;
                    }
                }
            }
        }
        if queues[q].is_empty() {
            return Err("empty_queue".to_owned());
        }
    }
    Ok(queues)
}

fn build_per_queue_shuffle(
    entries: &[(String, usize)],
    queue_count: usize,
    rng: &mut Rng,
) -> Result<Vec<Vec<String>>, String> {
    let total: usize = entries.iter().map(|(_, c)| *c).sum();
    if total == 0 {
        return Err("empty_feed".to_owned());
    }
    let q_count = queue_count.max(1).min(total);
    let base = total / q_count;
    let extra = total % q_count;
    let mut remaining_caps = vec![0usize; q_count];
    for (q, cap) in remaining_caps.iter_mut().enumerate() {
        *cap = base + if q < extra { 1 } else { 0 };
    }
    let mut queues: Vec<Vec<String>> = vec![Vec::new(); q_count];
    let mut per_color_load = vec![vec![0usize; q_count]; entries.len()];
    // Shuffle the processing order of colors so different seeds vary local
    // composition while retaining exact per-color totals.
    let mut order: Vec<usize> = (0..entries.len()).collect();
    rng.shuffle(&mut order);
    for &ci in &order {
        let (color, count) = &entries[ci];
        for _ in 0..*count {
            let mut best_load = usize::MAX;
            for q in 0..q_count {
                if remaining_caps[q] > 0 && per_color_load[ci][q] < best_load {
                    best_load = per_color_load[ci][q];
                }
            }
            let mut candidates = Vec::new();
            for q in 0..q_count {
                if remaining_caps[q] > 0 && per_color_load[ci][q] == best_load {
                    candidates.push(q);
                }
            }
            let max_cap = candidates
                .iter()
                .map(|&q| remaining_caps[q])
                .max()
                .unwrap_or(0);
            let capped: Vec<usize> = candidates
                .into_iter()
                .filter(|&q| remaining_caps[q] == max_cap)
                .collect();
            let pick = capped[rng.choose_index(capped.len())];
            queues[pick].push(color.clone());
            remaining_caps[pick] -= 1;
            per_color_load[ci][pick] += 1;
        }
    }
    for queue in queues.iter_mut() {
        rng.shuffle(queue);
    }
    if queues.iter().any(Vec::is_empty) {
        return Err("empty_queue".to_owned());
    }
    Ok(queues)
}

fn rearrange_max_run(tokens: &[String], max_run: usize, rng: &mut Rng) -> Result<Vec<String>, String> {
    if max_run == 0 || tokens.len() <= 1 {
        return Ok(tokens.to_vec());
    }
    let len = tokens.len();
    let mut counts: BTreeMap<String, usize> = BTreeMap::new();
    for token in tokens {
        *counts.entry(token.clone()).or_insert(0) += 1;
    }
    let max_count = counts.values().copied().max().unwrap_or(0);
    let other = len - max_count;
    if max_count > (other + 1).saturating_mul(max_run) {
        return Err("run_constraint_infeasible".to_owned());
    }
    let mut out = Vec::with_capacity(len);
    let mut last: Option<String> = None;
    let mut run = 0usize;
    while out.len() < len {
        let mut max_remaining = 0usize;
        for (color, &count) in counts.iter() {
            if count == 0 {
                continue;
            }
            let blocked = last.as_deref() == Some(color.as_str()) && run >= max_run;
            if !blocked && count > max_remaining {
                max_remaining = count;
            }
        }
        if max_remaining == 0 {
            return Err("run_constraint_infeasible".to_owned());
        }
        let mut candidates: Vec<String> = Vec::new();
        for (color, &count) in counts.iter() {
            if count == 0 || count != max_remaining {
                continue;
            }
            let blocked = last.as_deref() == Some(color.as_str()) && run >= max_run;
            if !blocked {
                candidates.push(color.clone());
            }
        }
        candidates.sort();
        if candidates.is_empty() {
            return Err("run_constraint_infeasible".to_owned());
        }
        let pick = candidates[rng.choose_index(candidates.len())].clone();
        out.push(pick.clone());
        if last.as_deref() == Some(pick.as_str()) {
            run += 1;
        } else {
            last = Some(pick.clone());
            run = 1;
        }
        let new_count = {
            let entry = counts.get_mut(&pick).unwrap();
            *entry -= 1;
            *entry
        };
        if new_count == 0 {
            counts.remove(&pick);
        }
    }
    // Validate the result (also catches any pathological greedy failure).
    let mut prev: Option<&str> = None;
    let mut current_run = 0usize;
    for token in &out {
        if prev == Some(token.as_str()) {
            current_run += 1;
        } else {
            prev = Some(token.as_str());
            current_run = 1;
        }
        if current_run > max_run {
            return Err("run_constraint_infeasible".to_owned());
        }
    }
    Ok(out)
}

pub fn generate_feed(
    color_counts: &BTreeMap<String, i64>,
    colors: &[String],
    strategy: &str,
    queue_count: usize,
    split_mode: &str,
    seed: i64,
    pattern_override: Option<&[i64]>,
    shuffle_pattern: bool,
    max_run: Option<usize>,
) -> Result<FeedPlan, String> {
    let entries = color_entries(color_counts, colors);
    let total: usize = entries.iter().map(|(_, c)| *c).sum();
    if total == 0 {
        return Err("empty_feed".to_owned());
    }
    let requested_q = queue_count.max(1).min(total);
    let mut rng = Rng::from_i64(seed);
    let is_per_queue = matches!(
        strategy,
        "per_queue_shuffle" | "per_queue_local" | "local_shuffle" | "per_queue"
    );
    let mut queues: Vec<Vec<String>> = match strategy {
        "per_queue_shuffle" | "per_queue_local" | "local_shuffle" | "per_queue" => {
            build_per_queue_shuffle(&entries, requested_q, &mut rng)?
        }
        other => {
            let sequence = build_sequence(&entries, other, &mut rng)?;
            split_queues(&sequence, requested_q, split_mode)?
        }
    };
    // Optional max-run constraints belong to the per-queue/local shuffle
    // algorithms. Legacy `blocks` and unconstrained strategies intentionally
    // keep long same-genre runs valid.
    if is_per_queue {
        if let Some(max_run) = max_run {
            if max_run > 0 {
                for queue in queues.iter_mut() {
                    let rearranged = rearrange_max_run(queue, max_run, &mut rng)?;
                    *queue = rearranged;
                }
            }
        }
    }
    let q_count = queues.len();
    let pattern: Vec<i64> = if let Some(raw) = pattern_override {
        if raw.is_empty() {
            return Err("empty_feed_pattern".to_owned());
        }
        for &p in raw {
            if p < 0 || p as usize >= q_count {
                return Err(format!("feed_pattern_out_of_range:{p}"));
            }
        }
        raw.to_vec()
    } else {
        let mut pat: Vec<i64> = (0..q_count as i64).collect();
        if shuffle_pattern {
            rng.shuffle(&mut pat);
        }
        pat
    };
    Ok(FeedPlan { queues, pattern })
}
