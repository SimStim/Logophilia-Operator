use levelgen_rs::feedgen;
use levelgen_rs::generate::{self, GenerateOptions};
use levelgen_rs::geometry;
use levelgen_rs::layout::{self, LayoutOptions, PlacementSpec};
use levelgen_rs::level::Level;
use levelgen_rs::metrics;
use levelgen_rs::rng::Rng;
use levelgen_rs::rules;
use levelgen_rs::solver::{self, Cache};
use levelgen_rs::spec;
use levelgen_rs::spec::Config;
use levelgen_rs::validate;
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

fn temp_dir(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "levelgen_rs_m2_{}_{}",
        name,
        std::process::id()
    ));
    let _ = fs::remove_dir_all(&dir);
    dir
}

fn layout_test_data(poses: &[layout::Pose]) -> Value {
    let total_capacity: i64 = poses.iter().map(|_| 4).sum();
    let mut vehicles = Vec::new();
    for (i, p) in poses.iter().enumerate() {
        vehicles.push(json!({
            "id": format!("v{i}"),
            "type": "car",
            "color": "color-1",
            "capacity": 4,
            "exitPaths": [],
            "pose": {
                "x": p.x, "y": p.y, "angle": p.angle,
                "length": p.length, "width": p.width
            }
        }));
    }
    let feed: Vec<Value> = (0..total_capacity)
        .map(|_| Value::String("color-1".to_owned()))
        .collect();
    json!({
        "schemaVersion": 2,
        "rulesVersion": 2,
        "id": "layout-test",
        "title": "Layout Test",
        "tier": "uncommon",
        "colors": ["color-1"],
        "garage": {"width": 1000, "height": 700},
        "feed": {"pattern": [0], "queues": [feed]},
        "waitingSlots": 4,
        "parkingBays": 4,
        "vehicles": vehicles
    })
}

#[test]
fn rng_is_deterministic_and_local() {
    let mut a = Rng::new(12345);
    let mut b = Rng::new(12345);
    let seq_a: Vec<u64> = (0..16).map(|_| a.next_u64()).collect();
    let seq_b: Vec<u64> = (0..16).map(|_| b.next_u64()).collect();
    assert_eq!(seq_a, seq_b);
    let mut c = Rng::new(12346);
    assert_ne!(c.next_u64(), seq_a[0]);
    let mut items_a = vec![1, 2, 3, 4, 5, 6, 7, 8];
    let mut items_b = items_a.clone();
    let mut r1 = Rng::new(7);
    let mut r2 = Rng::new(7);
    r1.shuffle(&mut items_a);
    r2.shuffle(&mut items_b);
    assert_eq!(items_a, items_b);
    assert_eq!(r1.choose_weighted(&[0, 3, 1]), r2.choose_weighted(&[0, 3, 1]));
}

#[test]
fn feed_per_queue_local_shuffle_and_run_constraints() {
    let colors = vec!["color-1".to_owned(), "color-2".to_owned()];
    let mut counts = BTreeMap::new();
    counts.insert("color-1".to_owned(), 10);
    counts.insert("color-2".to_owned(), 8);
    let plan_a = feedgen::generate_feed(
        &counts,
        &colors,
        "per_queue_shuffle",
        3,
        "chunks",
        99,
        None,
        true,
        Some(2),
    )
    .expect("per_queue_shuffle");
    let plan_b = feedgen::generate_feed(
        &counts,
        &colors,
        "per_queue_shuffle",
        3,
        "chunks",
        99,
        None,
        true,
        Some(2),
    )
    .expect("per_queue_shuffle repeat");
    assert_eq!(plan_a.queues, plan_b.queues);
    assert_eq!(plan_a.pattern, plan_b.pattern);
    assert_eq!(plan_a.queues.len(), 3);
    let mut seen: BTreeMap<String, usize> = BTreeMap::new();
    for queue in &plan_a.queues {
        assert!(!queue.is_empty());
        let mut run = 0usize;
        let mut prev = "";
        for token in queue {
            *seen.entry(token.clone()).or_insert(0) += 1;
            if token == prev {
                run += 1;
            } else {
                prev = token.as_str();
                run = 1;
            }
            assert!(run <= 2, "max run constraint violated: {queue:?}");
        }
    }
    assert_eq!(seen.get("color-1"), Some(&10));
    assert_eq!(seen.get("color-2"), Some(&8));

    // Infeasible max-run constraint is reported, not silently ignored.
    let mut infeasible = BTreeMap::new();
    infeasible.insert("color-1".to_owned(), 7);
    infeasible.insert("color-2".to_owned(), 1);
    let err = feedgen::generate_feed(
        &infeasible,
        &colors,
        "per_queue_shuffle",
        1,
        "chunks",
        1,
        None,
        false,
        Some(1),
    )
    .expect_err("infeasible run constraint");
    assert_eq!(err, "run_constraint_infeasible");

    // Long same-genre runs remain a valid intentional style (blocks, 1 queue).
    let mut blocks_counts = BTreeMap::new();
    blocks_counts.insert("color-1".to_owned(), 5);
    blocks_counts.insert("color-2".to_owned(), 2);
    let blocks_plan = feedgen::generate_feed(
        &blocks_counts,
        &colors,
        "blocks",
        1,
        "chunks",
        4,
        None,
        false,
        None,
    )
    .expect("blocks");
    let queue = &blocks_plan.queues[0];
    let mut max_run = 1usize;
    let mut run = 1usize;
    for w in queue.windows(2) {
        if w[0] == w[1] {
            run += 1;
            max_run = max_run.max(run);
        } else {
            run = 1;
        }
    }
    assert!(max_run >= 5, "blocks strategy should keep long runs");
    // maxRun is a per-queue local-shuffle constraint; blocks keeps long runs even if configured.
    let blocks_with_constraint = feedgen::generate_feed(
        &blocks_counts,
        &colors,
        "blocks",
        1,
        "chunks",
        4,
        None,
        false,
        Some(1),
    )
    .expect("blocks with maxRun configured");
    assert_eq!(blocks_with_constraint.queues.len(), 1);

    // Pattern override validation.
    let pat = feedgen::generate_feed(
        &counts,
        &colors,
        "shuffled",
        2,
        "chunks",
        5,
        Some(&[1, 0]),
        false,
        None,
    )
    .expect("pattern override");
    assert_eq!(pat.pattern, vec![1, 0]);
    assert!(feedgen::generate_feed(
        &counts,
        &colors,
        "shuffled",
        2,
        "chunks",
        5,
        Some(&[2]),
        false,
        None
    )
    .is_err());
}

#[test]
fn layout_algorithms_produce_valid_geometry_and_are_deterministic() {
    let specs: Vec<PlacementSpec> = (0..5)
        .map(|i| PlacementSpec {
            id: format!("v{i}"),
            length: 170,
            width: 75,
        })
        .collect();
    let opts = LayoutOptions {
        max_attempts: 80,
        placement_attempts: 120,
        require_some_blocked: true,
        min_clearance: 10,
        backtrack_nodes: 800,
        repair_iterations: 80,
        anneal_iterations: 80,
        anneal_temperature: 100,
        angle_mode: "any".to_owned(),
        ..LayoutOptions::default()
    };
    for algorithm in ["random", "constructive", "backtracking", "repair", "annealing"] {
        let mut success = None;
        for seed in 1..=25u64 {
            let mut rng_a = Rng::new(seed);
            let res_a = layout::generate_layout(&specs, 1000, 700, algorithm, &mut rng_a, &opts);
            let mut rng_b = Rng::new(seed);
            let res_b = layout::generate_layout(&specs, 1000, 700, algorithm, &mut rng_b, &opts);
            match (&res_a, &res_b) {
                (Ok(a), Ok(b)) => {
                    assert_eq!(a.poses, b.poses, "{algorithm} deterministic");
                    assert_eq!(a.blockers, b.blockers, "{algorithm} blockers deterministic");
                    let mut data = layout_test_data(&a.poses);
                    // Fill exitPaths from layout blockers.
                    let mut vehicles = data["vehicles"].as_array().unwrap().clone();
                    for (i, v) in vehicles.iter_mut().enumerate() {
                        let paths: Vec<Value> = a.blockers[i]
                            .iter()
                            .map(|&j| Value::String(format!("v{j}")))
                            .collect();
                        v.as_object_mut().unwrap().insert("exitPaths".to_owned(), Value::Array(paths));
                    }
                    data["vehicles"] = Value::Array(vehicles);
                    let errors = validate::validate_level_data(&data, true);
                    assert!(errors.is_empty(), "{algorithm} seed {seed}: {errors:?}");
                    success = Some(a.quality.clone());
                    break;
                }
                (Err(_), Err(_)) => continue,
                _ => panic!("{algorithm} nondeterministic error/success"),
            }
        }
        assert!(success.is_some(), "{algorithm} failed to produce a valid layout");
    }
}

#[test]
fn tool_metrics_and_target_evaluation() {
    let level_path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../data/levels/old/level-0164.json");
    let text = fs::read_to_string(&level_path).expect("existing level-0164.json");
    let data: Value = serde_json::from_str(&text).unwrap();
    let level = Level::from_json(&data).unwrap();
    let initial = rules::initial_state(&level);
    let mut cache = Cache::default();
    let solve = solver::solve(&level, &initial, 5000, &mut cache);
    assert!(solve.winnable);
    let tool = metrics::compute_tool_metrics(&level, &initial, &mut cache);
    assert!(solve.metrics.get("losingStates").copied().unwrap_or(0) > 0);
    assert!(tool.min_trap_depth >= 1);
    assert!(tool.min_auto_finish_depth >= 0);
    assert!(tool.critical_states <= solve.metrics["trapStates"]);
    assert!(tool.risky_states <= solve.metrics["trapStates"]);
    assert!(tool.choice_states <= solve.metrics["decisionStates"]);
    let merged = metrics::merge_metrics(&solve.metrics, &tool);
    let quality = layout::compute_quality(&{
        let mut blockers = Vec::new();
        for i in 0..level.vehicles.len() {
            blockers.push(geometry::forward_blocker_indices(&level, i));
        }
        blockers
    }, &level
        .vehicles
        .iter()
        .map(|v| layout::Pose {
            x: v.pose_x,
            y: v.pose_y,
            angle: v.pose_angle,
            length: v.length,
            width: v.width,
        })
        .collect::<Vec<_>>());
    let (score, breakdown) = metrics::ranking_score(&merged, &quality, level.vehicles.len() as i64);
    assert!(score > 0);
    assert!(breakdown.contains_key("baseScore"));

    let mut pass_targets = serde_json::Map::new();
    pass_targets.insert("minTrapStates".to_owned(), json!(1));
    pass_targets.insert("maxReachableStates".to_owned(), json!(1_000_000));
    assert!(metrics::evaluate_targets(
        &pass_targets,
        &merged,
        &quality,
        &solve.solution_count,
        solve.solution_count_capped
    )
    .is_ok());
    let mut fail_targets = serde_json::Map::new();
    fail_targets.insert("minTrapStates".to_owned(), json!(999999));
    assert!(metrics::evaluate_targets(
        &fail_targets,
        &merged,
        &quality,
        &solve.solution_count,
        solve.solution_count_capped
    )
    .is_err());
    let mut bad_key = serde_json::Map::new();
    bad_key.insert("minNotAMetric".to_owned(), json!(1));
    assert!(metrics::evaluate_targets(
        &bad_key,
        &merged,
        &quality,
        "1",
        false
    )
    .is_err());
}

const TEST_CONFIG: &str = r#"{
  "schemaVersion": 1,
  "solutionCap": 5000,
  "topPerTier": 2,
  "tierTargets": {
    "uncommon": {"minReachableStates": 1, "maxReachableStates": 3000}
  },
  "specs": [
    {
      "id": "test-spec-a",
      "tier": "uncommon",
      "vehicles": [5, 6],
      "colors": [2, 3],
      "vehicleTypes": ["car"],
      "colorAssignment": "balanced",
      "parkingBays": 4,
      "garage": {"width": [850, 950], "height": [600, 680]},
      "waitingSlots": [4, 8],
      "feed": {
        "queues": [1, 2],
        "strategies": {"per_queue_shuffle": 2, "shuffled": 1},
        "splits": {"chunks": 1, "interleave": 1},
        "maxRun": [2, 3],
        "shufflePattern": true
      },
      "layout": {
        "algorithms": {"random": 2, "constructive": 1},
        "maxAttempts": 40,
        "placementAttempts": 120,
        "minClearance": 0
      }
    }
  ]
}"#;

fn parse_test_config() -> Config {
    spec::parse_config_text(TEST_CONFIG).expect("test config")
}

fn read_candidate_files(manifest: &Value, dir: &Path) -> Vec<String> {
    manifest["candidates"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| {
            let name = c["candidate_file"].as_str().unwrap();
            fs::read_to_string(dir.join(name)).unwrap()
        })
        .collect()
}

#[test]
fn generate_pool_contract_and_parallel_determinism() {
    let config = parse_test_config();
    let jobs = spec::expand_jobs(&config, 1, 8).expect("jobs");
    assert!(jobs.iter().all(|j| !j.job_id.is_empty()));
    let dir_a = temp_dir("a");
    let dir_b = temp_dir("b");
    let manifest_a = generate::generate_pool(
        &config,
        &jobs,
        &GenerateOptions {
            workers: 1,
            top_per_tier: 2,
            rejected_sample_size: 4,
        },
        Some(&dir_a),
    )
    .expect("generate a");
    let manifest_b = generate::generate_pool(
        &config,
        &jobs,
        &GenerateOptions {
            workers: 4,
            top_per_tier: 2,
            rejected_sample_size: 4,
        },
        Some(&dir_b),
    )
    .expect("generate b");
    assert_eq!(manifest_a, manifest_b, "worker count must not change output");
    let manifest_a_text = fs::read_to_string(dir_a.join("manifest.json")).unwrap();
    let manifest_b_text = fs::read_to_string(dir_b.join("manifest.json")).unwrap();
    assert_eq!(manifest_a_text, manifest_b_text);
    let files_a = read_candidate_files(&manifest_a, &dir_a);
    let files_b = read_candidate_files(&manifest_b, &dir_b);
    assert_eq!(files_a, files_b);
    assert!(!files_a.is_empty(), "test config should generate candidates");
    assert!(files_a.len() <= 2, "top-per-tier selection limit honored");
    assert_eq!(manifest_a["jobs"].as_array().unwrap().len(), jobs.len());
    assert_eq!(manifest_a["candidates"].as_array().unwrap().len(), files_a.len());
    // Rejected audit samples are staged deterministically too.
    let rejected_samples = manifest_a["rejected_samples"].as_array().unwrap();
    assert!(rejected_samples.len() <= 4);
    for sample in rejected_samples {
        let rel = sample["candidate_file"].as_str().unwrap();
        let a = fs::read_to_string(dir_a.join(rel)).unwrap();
        let b = fs::read_to_string(dir_b.join(rel)).unwrap();
        assert_eq!(a, b);
        let data: Value = serde_json::from_str(&a).unwrap();
        assert!(data.get("solver").is_none());
        assert!(data.get("contentHash").is_none());
    }

    // Candidate contract: raw gameplay JSON without solver/contentHash/proof.
    for text in &files_a {
        let data: Value = serde_json::from_str(text).unwrap();
        assert!(data.get("solver").is_none());
        assert!(data.get("contentHash").is_none());
        assert_eq!(data["tier"], "common", "placeholder tier only");
        let errors = validate::validate_level_data(&data, true);
        assert!(errors.is_empty(), "candidate invalid: {errors:?}");
        let manifest_id = None::<String>;
        let _ = manifest_id;
    }
    // Candidate entries sorted by (score DESC, seed ASC, spec_id ASC).
    let candidates = manifest_a["candidates"].as_array().unwrap();
    let mut previous: Option<(i64, u64, String)> = None;
    for c in candidates {
        let key = (
            c["score"].as_i64().unwrap(),
            c["seed"].as_u64().unwrap(),
            c["spec_id"].as_str().unwrap().to_owned(),
        );
        if let Some(prev) = &previous {
            let ordered = prev.0 > key.0
                || (prev.0 == key.0 && prev.1 < key.1)
                || (prev.0 == key.0 && prev.1 == key.1 && prev.2 <= key.2);
            assert!(ordered, "candidate ordering broken: {prev:?} vs {key:?}");
        }
        previous = Some(key);
        for field in ["job_id", "spec_id", "seed", "target_tier", "score", "metrics", "tool_metrics", "layout_quality", "solution_cap"] {
            assert!(c.get(field).is_some(), "manifest candidate missing {field}");
        }
        assert!(c["metrics"].get("choiceStates").is_some());
        assert!(c["metrics"].get("minTrapDepth").is_some());
    }
    // Tear down temp dirs.
    let _ = fs::remove_dir_all(&dir_a);
    let _ = fs::remove_dir_all(&dir_b);
}

#[test]
fn prepared_spec_balances_colors_and_respects_bounds() {
    let config_text = r#"{
      "specs": [{
        "id": "balance-spec",
        "tier": "uncommon",
        "vehicles": [12, 12],
        "colors": [4, 4],
        "vehicleTypes": {"car": 2, "minibus": 2, "coaster": 1},
        "colorAssignment": "balanced",
        "parkingBays": 5,
        "garage": {"width": 1200, "height": 800},
        "waitingSlots": [10, 14],
        "feed": {
          "queues": [3, 3],
          "strategyWeights": {"per_queue_shuffle": 1},
          "splitWeights": {"chunks": 1},
          "maxRun": 3
        },
        "layout": {"algorithms": {"random": 1}},
        "target": {"minTrapStates": 0}
      }]
    }"#;
    let config = spec::parse_config_text(config_text).expect("balance config");
    let spec = &config.specs[0];
    let prep_a = spec.prepare(4242, "uncommon", &config.tier_targets).expect("prepare");
    let prep_b = spec.prepare(4242, "uncommon", &config.tier_targets).expect("prepare repeat");
    assert_eq!(prep_a.colors, prep_b.colors);
    assert_eq!(prep_a.vehicles.len(), prep_b.vehicles.len());
    assert_eq!(prep_a.feed.queues, prep_b.feed.queues);
    assert_eq!(prep_a.vehicles.len(), 12);
    assert_eq!(prep_a.colors.len(), 4);
    let mut capacity_by_color: BTreeMap<String, i64> = BTreeMap::new();
    for v in &prep_a.vehicles {
        *capacity_by_color.entry(v.color.clone()).or_insert(0) += v.capacity;
    }
    for color in &prep_a.colors {
        assert!(capacity_by_color.get(color).copied().unwrap_or(0) > 0);
    }
    let min_cap = *capacity_by_color.values().min().unwrap();
    let max_cap = *capacity_by_color.values().max().unwrap();
    assert!(
        max_cap - min_cap <= 24,
        "balanced color capacities too skewed: {capacity_by_color:?}"
    );
    let total_seats: i64 = capacity_by_color.values().sum();
    let total_tourists: usize = prep_a.feed.queues.iter().map(Vec::len).sum();
    assert_eq!(total_tourists as i64, total_seats);
    assert_eq!(prep_a.feed.queues.len(), 3);
    for queue in &prep_a.feed.queues {
        assert!(!queue.is_empty());
        let mut run = 1usize;
        for w in queue.windows(2) {
            if w[0] == w[1] {
                run += 1;
            } else {
                run = 1;
            }
            assert!(run <= 3, "maxRun constraint violated in {queue:?}");
        }
    }
    assert_eq!(prep_a.parking_bays, 5);
    assert!((10..=14).contains(&prep_a.waiting_slots));
    assert_eq!(prep_a.layout_algorithm, "random");
    assert_eq!(prep_a.target.get("minTrapStates"), Some(&json!(0)));

    // Invalid config keys are rejected early.
    let bad_target = r#"{
      "specs": [{"id": "bad", "target": {"minNotAMetric": 1}}]
    }"#;
    assert!(spec::parse_config_text(bad_target).is_err());
    let bad_strategy = r#"{
      "specs": [{"id": "bad", "feed": {"strategies": ["not_a_strategy"]}}]
    }"#;
    assert!(spec::parse_config_text(bad_strategy).is_err());
}

#[test]
fn jobs_file_parsing_validation_and_tie_breaking() {
    let config = parse_test_config();
    let jobs_value = json!({"jobs": [
        {"job_id": "b", "spec_id": "test-spec-a", "seed": 2},
        {"job_id": "a", "spec_id": "test-spec-a", "seed": 2, "target_tier": "uncommon"}
    ]});
    let jobs = spec::parse_jobs_value(&jobs_value, &config).expect("jobs parse");
    assert_eq!(jobs.len(), 2);
    assert_eq!(jobs[0].job_id, "b");
    assert_eq!(jobs[1].target_tier, "uncommon");
    let dup_jobs = json!({"jobs": [
        {"job_id": "same", "spec_id": "test-spec-a", "seed": 1},
        {"job_id": "same", "spec_id": "test-spec-a", "seed": 2}
    ]});
    assert!(spec::parse_jobs_value(&dup_jobs, &config).is_err());
    let bad_spec = json!({"jobs": [{"spec_id": "missing", "seed": 1}]});
    assert!(spec::parse_jobs_value(&bad_spec, &config).is_err());
}
