//! M2 candidate generation, parallel worker pool, pool selection and staged output.

use crate::layout::{self, LayoutQuality, PlacementSpec};
use crate::level::Level;
use crate::metrics::{self, ToolMetrics};
use crate::rng::Rng;
use crate::rules;
use crate::solver::{self, Cache};
use crate::spec::{Config, Job, PreparedCandidate};
use crate::validate;
use serde_json::{json, Map, Value};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs;
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

#[derive(Clone, Debug)]
pub struct CandidateDiagnostics {
    pub data: Value,
    pub score: i64,
    pub score_breakdown: BTreeMap<String, i64>,
    pub metrics: BTreeMap<String, i64>,
    pub tool_metrics: ToolMetrics,
    pub layout_quality: LayoutQuality,
    pub layout_algorithm: String,
    pub layout_attempts: usize,
    pub solution_count: String,
    pub solution_count_capped: bool,
    pub solution_cap: i64,
    pub vehicle_count: usize,
    pub waiting_slots: i64,
    pub parking_bays: i64,
    pub feed_strategy: String,
    pub feed_split: String,
    pub queues: usize,
}

#[derive(Clone, Debug)]
pub struct JobOutcome {
    pub job: Job,
    pub accepted: bool,
    pub selected: bool,
    pub stage: String,
    pub reason: String,
    pub candidate: Option<CandidateDiagnostics>,
    pub rejected_data: Option<Value>,
    pub rejected_diagnostics: Option<CandidateDiagnostics>,
    pub tier_rank: Option<usize>,
    pub rank: Option<usize>,
    pub candidate_file: Option<String>,
}

#[derive(Clone, Debug)]
pub struct GenerateOptions {
    pub workers: usize,
    pub top_per_tier: usize,
    /// Number of deterministic Rust-rejected candidate samples to stage for
    /// M3 false-negative auditing (0 disables rejected staging).
    pub rejected_sample_size: usize,
}

fn btree_to_json(map: &BTreeMap<String, i64>) -> Value {
    let mut obj = Map::new();
    for (k, v) in map {
        obj.insert(k.clone(), json!(*v));
    }
    Value::Object(obj)
}

fn quality_to_json(q: &LayoutQuality) -> Value {
    json!({
        "distinctAngles": q.distinct_angles,
        "nonCardinalAngles": q.non_cardinal_angles,
        "initialUnblocked": q.initial_unblocked,
        "blockedVehicles": q.blocked_vehicles,
        "maxBlockers": q.max_blockers,
        "maxBlockerDepth": q.max_blocker_depth,
        "minDispatchesBeforeAllUnblocked": q.min_dispatches_before_all_unblocked,
    })
}

fn rejected(job: &Job, stage: &str, reason: String) -> JobOutcome {
    JobOutcome {
        job: job.clone(),
        accepted: false,
        selected: false,
        stage: stage.to_owned(),
        reason,
        candidate: None,
        rejected_data: None,
        rejected_diagnostics: None,
        tier_rank: None,
        rank: None,
        candidate_file: None,
    }
}

fn rejected_with_data(job: &Job, stage: &str, reason: String, data: Value) -> JobOutcome {
    let mut out = rejected(job, stage, reason);
    out.rejected_data = Some(data);
    out
}

fn rejected_with_diagnostics(job: &Job, stage: &str, reason: String, diag: CandidateDiagnostics) -> JobOutcome {
    let mut out = rejected(job, stage, reason);
    out.rejected_diagnostics = Some(diag);
    out
}

fn build_level_data(prep: &PreparedCandidate, poses: &[layout::Pose], blockers: &[Vec<usize>]) -> Value {
    let vehicles: Vec<Value> = prep
        .vehicles
        .iter()
        .enumerate()
        .map(|(i, v)| {
            let pose = poses[i];
            let exit_paths: Vec<Value> = blockers[i]
                .iter()
                .map(|&j| Value::String(prep.vehicles[j].id.clone()))
                .collect();
            json!({
                "id": v.id,
                "type": v.vehicle_type,
                "color": v.color,
                "capacity": v.capacity,
                "exitPaths": exit_paths,
                "pose": {
                    "x": pose.x,
                    "y": pose.y,
                    "angle": pose.angle,
                    "length": v.length,
                    "width": v.width,
                }
            })
        })
        .collect();
    let colors_json: Vec<Value> = prep.colors.iter().map(|c| Value::String(c.clone())).collect();
    let queues_json: Vec<Value> = prep
        .feed
        .queues
        .iter()
        .map(|q| {
            Value::Array(q.iter().map(|c| Value::String(c.clone())).collect())
        })
        .collect();
    // `tier` is only a schema-valid placeholder; the requested target tier is
    // recorded in the manifest and the final tier is assigned by the GDScript
    // sieve/indexer (M3/M4).
    json!({
        "schemaVersion": 2,
        "rulesVersion": 2,
        "id": "candidate",
        "title": "Candidate",
        "tier": "common",
        "colors": colors_json,
        "garage": {"width": prep.garage_width, "height": prep.garage_height},
        "feed": {"pattern": prep.feed.pattern, "queues": queues_json},
        "waitingSlots": prep.waiting_slots,
        "parkingBays": prep.parking_bays,
        "vehicles": vehicles,
    })
}

fn process_job(config: &Config, job: &Job) -> JobOutcome {
    let Some(spec) = config.spec(&job.spec_id) else {
        return rejected(job, "spec", format!("unknown spec_id:{}", job.spec_id));
    };
    let prep = match spec.prepare(job.seed, &job.target_tier, &config.tier_targets) {
        Ok(p) => p,
        Err(reason) => return rejected(job, "prepare", reason),
    };
    let placement_specs: Vec<PlacementSpec> = prep
        .vehicles
        .iter()
        .map(|v| PlacementSpec {
            id: v.id.clone(),
            length: v.length,
            width: v.width,
        })
        .collect();
    let mut layout_rng = Rng::new(prep.layout_seed);
    let layout_result = match layout::generate_layout(
        &placement_specs,
        prep.garage_width,
        prep.garage_height,
        &prep.layout_algorithm,
        &mut layout_rng,
        &prep.layout_options,
    ) {
        Ok(r) => r,
        Err(reason) => return rejected(job, "layout", reason),
    };
    let data = build_level_data(&prep, &layout_result.poses, &layout_result.blockers);
    let validation_errors = validate::validate_level_data(&data, true);
    if !validation_errors.is_empty() {
        return rejected_with_data(job, "structural", validation_errors.join("; "), data);
    }
    let level = match Level::from_json(&data) {
        Ok(l) => l,
        Err(reason) => return rejected_with_data(job, "parse", reason, data),
    };
    let initial = rules::initial_state(&level);
    let tier_budget = prep.max_reachable_states;
    let target_max_reachable = prep
        .target
        .get("maxReachableStates")
        .and_then(crate::level::json_i64)
        .filter(|&v| v > 0)
        .map(|v| v as usize);
    let check_budget = target_max_reachable
        .map(|t| t.min(tier_budget))
        .unwrap_or(tier_budget);
    if let Err(reachable) = metrics::reachable_capped(&level, &initial, check_budget) {
        return rejected_with_data(
            job,
            "over_budget",
            format!("reachableStates={reachable} > budget={check_budget}"),
            data,
        );
    }
    let mut cache = Cache::default();
    let solve = solver::solve(&level, &initial, prep.solution_cap, &mut cache);
    if !solve.winnable {
        return rejected_with_data(job, "unwinnable", "level is not winnable".to_owned(), data);
    }
    let tool_metrics = metrics::compute_tool_metrics(&level, &initial, &mut cache);
    let merged_metrics = metrics::merge_metrics(&solve.metrics, &tool_metrics);
    let (score, score_breakdown) = metrics::ranking_score(
        &merged_metrics,
        &layout_result.quality,
        level.vehicles.len() as i64,
    );
    let diagnostics = CandidateDiagnostics {
        data,
        score,
        score_breakdown,
        metrics: merged_metrics,
        tool_metrics,
        layout_quality: layout_result.quality,
        layout_algorithm: layout_result.algorithm,
        layout_attempts: layout_result.attempts,
        solution_count: solve.solution_count,
        solution_count_capped: solve.solution_count_capped,
        solution_cap: prep.solution_cap,
        vehicle_count: level.vehicles.len(),
        waiting_slots: prep.waiting_slots,
        parking_bays: prep.parking_bays,
        feed_strategy: prep.feed_strategy,
        feed_split: prep.feed_split,
        queues: prep.feed_queue_count,
    };
    if let Err(reason) = metrics::evaluate_targets(
        &prep.target,
        &diagnostics.metrics,
        &diagnostics.layout_quality,
        &diagnostics.solution_count,
        diagnostics.solution_count_capped,
    ) {
        return rejected_with_diagnostics(job, "target", reason, diagnostics);
    }
    JobOutcome {
        job: job.clone(),
        accepted: true,
        selected: false,
        stage: "accepted".to_owned(),
        reason: String::new(),
        candidate: Some(diagnostics),
        rejected_data: None,
        rejected_diagnostics: None,
        tier_rank: None,
        rank: None,
        candidate_file: None,
    }
}

fn rank_cmp(a: &JobOutcome, b: &JobOutcome) -> std::cmp::Ordering {
    let a_c = a.candidate.as_ref().unwrap();
    let b_c = b.candidate.as_ref().unwrap();
    b_c.score
        .cmp(&a_c.score)
        .then_with(|| a.job.seed.cmp(&b.job.seed))
        .then_with(|| a.job.spec_id.cmp(&b.job.spec_id))
        .then_with(|| a.job.job_id.cmp(&b.job.job_id))
}

fn run_jobs_parallel(config: &Config, jobs: &[Job], workers: usize) -> Vec<JobOutcome> {
    if jobs.is_empty() {
        return Vec::new();
    }
    let worker_count = workers.max(1).min(jobs.len());
    if worker_count == 1 {
        return jobs.iter().map(|job| process_job(config, job)).collect();
    }
    let next = AtomicUsize::new(0);
    let results: Mutex<Vec<Option<JobOutcome>>> =
        Mutex::new((0..jobs.len()).map(|_| None).collect());
    std::thread::scope(|scope| {
        for _ in 0..worker_count {
            scope.spawn(|| loop {
                let idx = next.fetch_add(1, Ordering::Relaxed);
                if idx >= jobs.len() {
                    break;
                }
                let outcome = process_job(config, &jobs[idx]);
                let mut guard = results.lock().unwrap();
                guard[idx] = Some(outcome);
            });
        }
    });
    let guard = results.into_inner().unwrap();
    guard
        .into_iter()
        .map(|item| item.expect("worker outcome missing"))
        .collect()
}

fn atomic_write(path: &Path, text: &str) -> Result<(), String> {
    let parent = path
        .parent()
        .ok_or_else(|| format!("no parent dir for {}", path.display()))?;
    let file_name = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("file");
    let tmp = parent.join(format!(".{file_name}.tmp"));
    fs::write(&tmp, text).map_err(|e| format!("write {}: {e}", tmp.display()))?;
    fs::rename(&tmp, path).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        format!("rename {} -> {}: {e}", tmp.display(), path.display())
    })
}

fn candidate_entry_json(
    rank: usize,
    tier_rank: usize,
    file_name: &str,
    outcome: &JobOutcome,
) -> Value {
    let c = outcome.candidate.as_ref().unwrap();
    json!({
        "rank": rank,
        "tier_rank": tier_rank,
        "candidate_file": file_name,
        "job_id": outcome.job.job_id,
        "spec_id": outcome.job.spec_id,
        "seed": outcome.job.seed,
        "target_tier": outcome.job.target_tier,
        "score": c.score,
        "score_breakdown": btree_to_json(&c.score_breakdown),
        "winnable": true,
        "solution_count": c.solution_count,
        "solution_count_capped": c.solution_count_capped,
        "solution_cap": c.solution_cap,
        "metrics": btree_to_json(&c.metrics),
        "tool_metrics": btree_to_json(&c.tool_metrics.to_btreemap()),
        "layout_quality": quality_to_json(&c.layout_quality),
        "layout_algorithm": c.layout_algorithm,
        "layout_attempts": c.layout_attempts,
        "vehicle_count": c.vehicle_count,
        "waiting_slots": c.waiting_slots,
        "parking_bays": c.parking_bays,
        "queues": c.queues,
        "feed_strategy": c.feed_strategy,
        "feed_split": c.feed_split,
    })
}

pub fn generate_pool(
    config: &Config,
    jobs: &[Job],
    options: &GenerateOptions,
    out_dir: Option<&Path>,
) -> Result<Value, String> {
    let outcomes = run_jobs_parallel(config, jobs, options.workers);
    let mut outcomes = outcomes;
    let top_per_tier = options.top_per_tier.max(1);
    if jobs.iter().map(|j| &j.job_id).collect::<BTreeSet<_>>().len() != jobs.len() {
        return Err("duplicate job_id in jobs list".to_owned());
    }
    let mut accepted_by_tier: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    for (idx, outcome) in outcomes.iter().enumerate() {
        if outcome.accepted {
            accepted_by_tier
                .entry(outcome.job.target_tier.clone())
                .or_default()
                .push(idx);
        }
    }
    let mut selected_indices: Vec<(usize, usize)> = Vec::new(); // (outcome idx, tier_rank)
    for (_, mut indices) in accepted_by_tier {
        indices.sort_by(|&a, &b| rank_cmp(&outcomes[a], &outcomes[b]));
        for (pos, idx) in indices.into_iter().enumerate() {
            if pos < top_per_tier {
                selected_indices.push((idx, pos + 1));
            }
        }
    }
    selected_indices.sort_by(|&(a, _), &(b, _)| rank_cmp(&outcomes[a], &outcomes[b]));
    let mut files: Vec<(String, Value)> = Vec::new();
    let mut candidate_entries: Vec<Value> = Vec::new();
    for (pos, &(idx, tier_rank)) in selected_indices.iter().enumerate() {
        let rank = pos + 1;
        let stem = format!("candidate-{rank:04}");
        let file_name = format!("{stem}.json");
        outcomes[idx].selected = true;
        outcomes[idx].rank = Some(rank);
        outcomes[idx].tier_rank = Some(tier_rank);
        outcomes[idx].candidate_file = Some(file_name.clone());
        let mut data = outcomes[idx].candidate.as_ref().unwrap().data.clone();
        if let Some(obj) = data.as_object_mut() {
            obj.insert("id".to_owned(), Value::String(stem.clone()));
            obj.insert(
                "title".to_owned(),
                Value::String(format!("Candidate {rank:04}")),
            );
        }
        candidate_entries.push(candidate_entry_json(rank, tier_rank, &file_name, &outcomes[idx]));
        files.push((file_name, data));
    }

    // Per-tier and rejection summaries.
    let tiers_order = ["common", "uncommon", "rare", "epic", "legendary"];
    let mut tier_summaries: BTreeMap<String, Value> = BTreeMap::new();
    for tier in tiers_order {
        tier_summaries.insert(
            tier.to_owned(),
            json!({
                "jobs": 0,
                "accepted": 0,
                "selected": 0,
                "rejections": {},
            }),
        );
    }
    for outcome in &outcomes {
        let tier = outcome.job.target_tier.clone();
        let entry = tier_summaries
            .entry(tier)
            .or_insert_with(|| json!({"jobs": 0, "accepted": 0, "selected": 0, "rejections": {}}));
        let obj = entry.as_object_mut().unwrap();
        let jobs_count = obj.get("jobs").and_then(Value::as_i64).unwrap_or(0) + 1;
        obj.insert("jobs".to_owned(), json!(jobs_count));
        if outcome.accepted {
            let acc = obj.get("accepted").and_then(Value::as_i64).unwrap_or(0) + 1;
            obj.insert("accepted".to_owned(), json!(acc));
        }
        if outcome.selected {
            let sel = obj.get("selected").and_then(Value::as_i64).unwrap_or(0) + 1;
            obj.insert("selected".to_owned(), json!(sel));
        }
        if !outcome.accepted {
            let mut rej: BTreeMap<String, i64> = BTreeMap::new();
            if let Some(Value::Object(existing)) = obj.get("rejections") {
                for (k, v) in existing {
                    if let Some(n) = v.as_i64() {
                        rej.insert(k.clone(), n);
                    }
                }
            }
            *rej.entry(outcome.stage.clone()).or_insert(0) += 1;
            obj.insert(
                "rejections".to_owned(),
                btree_to_json(&rej),
            );
        }
    }

    // Deterministic sample of Rust-rejected candidates with full gameplay
    // JSON, staged under rejected/ so the M3 GDScript sieve can audit
    // false-negative pruning. Round-robin across rejection stages, then
    // sorted deterministically.
    let sample_limit = options.rejected_sample_size;
    let mut eligible_by_stage: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    for (idx, outcome) in outcomes.iter().enumerate() {
        if outcome.accepted {
            continue;
        }
        let has_data = outcome.rejected_diagnostics.is_some() || outcome.rejected_data.is_some();
        if has_data {
            eligible_by_stage
                .entry(outcome.stage.clone())
                .or_default()
                .push(idx);
        }
    }
    for indices in eligible_by_stage.values_mut() {
        indices.sort_by(|&a, &b| {
            outcomes[a]
                .job
                .spec_id
                .cmp(&outcomes[b].job.spec_id)
                .then_with(|| outcomes[a].job.seed.cmp(&outcomes[b].job.seed))
                .then_with(|| outcomes[a].job.job_id.cmp(&outcomes[b].job.job_id))
        });
    }
    let mut sampled_indices: Vec<usize> = Vec::new();
    let mut cursor_by_stage: BTreeMap<String, usize> = BTreeMap::new();
    let stage_names: Vec<String> = eligible_by_stage.keys().cloned().collect();
    while sampled_indices.len() < sample_limit {
        let mut added_any = false;
        for stage in &stage_names {
            if sampled_indices.len() >= sample_limit {
                break;
            }
            let list = &eligible_by_stage[stage];
            let cursor = cursor_by_stage.entry(stage.clone()).or_insert(0);
            if *cursor < list.len() {
                sampled_indices.push(list[*cursor]);
                *cursor += 1;
                added_any = true;
            }
        }
        if !added_any {
            break;
        }
    }
    sampled_indices.sort_by(|&a, &b| {
        outcomes[a]
            .stage
            .cmp(&outcomes[b].stage)
            .then_with(|| outcomes[a].job.spec_id.cmp(&outcomes[b].job.spec_id))
            .then_with(|| outcomes[a].job.seed.cmp(&outcomes[b].job.seed))
            .then_with(|| outcomes[a].job.job_id.cmp(&outcomes[b].job.job_id))
    });
    let mut rejected_entries: Vec<Value> = Vec::new();
    let mut rejected_files: Vec<(String, Value)> = Vec::new();
    for (sample_i, &idx) in sampled_indices.iter().enumerate() {
        let outcome = &outcomes[idx];
        let data = if let Some(diag) = &outcome.rejected_diagnostics {
            diag.data.clone()
        } else {
            outcome.rejected_data.clone().unwrap()
        };
        let file_name = format!("rejected-{:04}.json", sample_i + 1);
        let rel_path = format!("rejected/{file_name}");
        let mut obj = Map::new();
        obj.insert("job_id".to_owned(), json!(outcome.job.job_id));
        obj.insert("spec_id".to_owned(), json!(outcome.job.spec_id));
        obj.insert("seed".to_owned(), json!(outcome.job.seed));
        obj.insert("target_tier".to_owned(), json!(outcome.job.target_tier));
        obj.insert("stage".to_owned(), json!(outcome.stage));
        obj.insert("reason".to_owned(), json!(outcome.reason));
        obj.insert("candidate_file".to_owned(), json!(rel_path));
        if let Some(diag) = &outcome.rejected_diagnostics {
            obj.insert("score".to_owned(), json!(diag.score));
            obj.insert("metrics".to_owned(), btree_to_json(&diag.metrics));
            obj.insert("tool_metrics".to_owned(), btree_to_json(&diag.tool_metrics.to_btreemap()));
            obj.insert("layout_quality".to_owned(), quality_to_json(&diag.layout_quality));
            obj.insert("solution_count".to_owned(), json!(diag.solution_count));
            obj.insert("solution_count_capped".to_owned(), json!(diag.solution_count_capped));
            obj.insert("solution_cap".to_owned(), json!(diag.solution_cap));
        }
        rejected_entries.push(Value::Object(obj));
        rejected_files.push((rel_path, data));
    }

    let mut job_entries: Vec<Value> = Vec::new();
    let mut sorted_outcomes: Vec<&JobOutcome> = outcomes.iter().collect();
    sorted_outcomes.sort_by(|a, b| {
        a.job
            .spec_id
            .cmp(&b.job.spec_id)
            .then_with(|| a.job.seed.cmp(&b.job.seed))
            .then_with(|| a.job.job_id.cmp(&b.job.job_id))
    });
    for outcome in sorted_outcomes {
        let status = if outcome.selected {
            "selected"
        } else if outcome.accepted {
            "accepted_dropped"
        } else {
            "rejected"
        };
        let mut obj = Map::new();
        obj.insert("job_id".to_owned(), json!(outcome.job.job_id));
        obj.insert("spec_id".to_owned(), json!(outcome.job.spec_id));
        obj.insert("seed".to_owned(), json!(outcome.job.seed));
        obj.insert("target_tier".to_owned(), json!(outcome.job.target_tier));
        obj.insert("status".to_owned(), json!(status));
        if let Some(rank) = outcome.rank {
            obj.insert("rank".to_owned(), json!(rank));
        }
        if let Some(tier_rank) = outcome.tier_rank {
            obj.insert("tier_rank".to_owned(), json!(tier_rank));
        }
        if let Some(file) = &outcome.candidate_file {
            obj.insert("candidate_file".to_owned(), json!(file));
        }
        if let Some(c) = &outcome.candidate {
            obj.insert("score".to_owned(), json!(c.score));
        }
        if !outcome.accepted {
            obj.insert("stage".to_owned(), json!(outcome.stage));
            obj.insert("reason".to_owned(), json!(outcome.reason));
        }
        job_entries.push(Value::Object(obj));
    }

    let manifest = json!({
        "schemaVersion": 1,
        "generator": "levelgen_rs",
        "scoreVersion": 1,
        "ranking": {
            "order": ["score DESC", "seed ASC", "spec_id ASC", "job_id ASC"],
            "scoreDescription": "M2 Rust candidate-pool ranking score; final tier/proof is assigned by the GDScript sieve",
        },
        "selection": {
            "topPerTier": top_per_tier,
        },
        "tierOrder": ["common", "uncommon", "rare", "epic", "legendary"],
        "candidates": candidate_entries,
        "rejected_samples": rejected_entries,
        "tiers": tier_summaries,
        "jobs": job_entries,
    });

    if let Some(dir) = out_dir {
        fs::create_dir_all(dir).map_err(|e| format!("create_dir_all {}: {e}", dir.display()))?;
        let mut written_names: BTreeSet<String> = BTreeSet::new();
        for (file_name, data) in &files {
            let text = serde_json::to_string_pretty(data)
                .map_err(|e| format!("serialize {file_name}: {e}"))?
                + "\n";
            atomic_write(&dir.join(file_name), &text)?;
            written_names.insert(file_name.clone());
        }
        let mut written_rejected: BTreeSet<String> = BTreeSet::new();
        if !rejected_files.is_empty() {
            fs::create_dir_all(dir.join("rejected"))
                .map_err(|e| format!("create rejected dir: {e}"))?;
        }
        for (rel_path, data) in &rejected_files {
            let text = serde_json::to_string_pretty(data)
                .map_err(|e| format!("serialize {rel_path}: {e}"))?
                + "\n";
            atomic_write(&dir.join(rel_path), &text)?;
            if let Some(name) = Path::new(rel_path).file_name().and_then(|s| s.to_str()) {
                written_rejected.insert(name.to_owned());
            }
        }
        let manifest_text = serde_json::to_string_pretty(&manifest)
            .map_err(|e| format!("serialize manifest: {e}"))?
            + "\n";
        atomic_write(&dir.join("manifest.json"), &manifest_text)?;
        // Remove stale generated candidate files from prior runs in this staging dir.
        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if !name.starts_with("candidate-") || !name.ends_with(".json") {
                    continue;
                }
                let stem = &name[..name.len() - 5];
                if !stem["candidate-".len()..].chars().all(|c| c.is_ascii_digit()) {
                    continue;
                }
                if !written_names.contains(&name) {
                    let _ = fs::remove_file(entry.path());
                }
            }
        }
        let rejected_dir = dir.join("rejected");
        if let Ok(entries) = fs::read_dir(&rejected_dir) {
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if !name.starts_with("rejected-") || !name.ends_with(".json") {
                    continue;
                }
                let stem = &name[..name.len() - 5];
                if !stem["rejected-".len()..].chars().all(|c| c.is_ascii_digit()) {
                    continue;
                }
                if !written_rejected.contains(&name) {
                    let _ = fs::remove_file(entry.path());
                }
            }
        }
    }
    Ok(manifest)
}

pub fn manifest_candidate_count(manifest: &Value) -> usize {
    manifest
        .get("candidates")
        .and_then(Value::as_array)
        .map(Vec::len)
        .unwrap_or(0)
}

pub fn manifest_jobs(manifest: &Value) -> Vec<Value> {
    manifest
        .get("jobs")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default()
}

pub fn candidate_files_to_map(files: &[(String, Value)]) -> HashMap<String, Value> {
    files.iter().cloned().collect()
}
