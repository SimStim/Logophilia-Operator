use levelgen_rs::generate;
use levelgen_rs::geometry;
use levelgen_rs::level::{json_i64, Level};
use levelgen_rs::proof;
use levelgen_rs::rules;
use levelgen_rs::solver::{self, Cache};
use levelgen_rs::spec;
use levelgen_rs::state::GameState;
use levelgen_rs::validate;
use serde_json::{json, Map, Value};
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

const DIGEST_MOD: i64 = 1_000_000_007;

fn hash_bytes(h: i64, bytes: &[u8]) -> i64 {
    let mut out = h;
    for &b in bytes {
        out = (out * 131 + b as i64) % DIGEST_MOD;
    }
    out
}

fn digest_sequences(seqs: &[Vec<usize>]) -> i64 {
    let mut h: i64 = 0;
    for seq in seqs {
        h = (h * 131 + seq.len() as i64 + 1) % DIGEST_MOD;
        for &idx in seq {
            h = (h * 131 + idx as i64 + 1) % DIGEST_MOD;
        }
    }
    h = (h * 131 + seqs.len() as i64) % DIGEST_MOD;
    h
}

fn state_graph_digest(level: &Level, initial: &GameState) -> (usize, i64) {
    let mut seen: HashSet<String> = HashSet::new();
    let mut states = Vec::new();
    let initial_key = rules::canonical_key(level, initial);
    seen.insert(initial_key);
    states.push(initial.clone());
    let mut head = 0usize;
    while head < states.len() {
        let current = states[head].clone();
        head += 1;
        for idx in rules::legal_vehicle_indices_structural(level, &current) {
            if let Some(child) = rules::dispatch_fast(level, &current, idx) {
                let key = rules::canonical_key(level, &child);
                if seen.insert(key) {
                    states.push(child);
                }
            }
        }
    }
    let mut h: i64 = 0;
    for state in &states {
        let key = rules::canonical_key(level, state);
        h = hash_bytes(h, key.as_bytes());
        h = (h * 131 + 10) % DIGEST_MOD;
        for idx in rules::legal_vehicle_indices_structural(level, state) {
            if let Some(child) = rules::dispatch_fast(level, state, idx) {
                let ckey = rules::canonical_key(level, &child);
                h = hash_bytes(h, ckey.as_bytes());
                h = (h * 131 + 11) % DIGEST_MOD;
            }
        }
    }
    h = (h * 131 + states.len() as i64) % DIGEST_MOD;
    (states.len(), h)
}

fn metrics_to_json(metrics: &BTreeMap<String, i64>) -> Value {
    let mut map = Map::new();
    for (k, v) in metrics {
        map.insert(k.clone(), json!(*v));
    }
    Value::Object(map)
}

fn level_report(
    level: &Level,
    cap_solutions: usize,
    with_state_digest: bool,
) -> Value {
    let initial = rules::initial_state(level);
    let initial_key = rules::canonical_key(level, &initial);
    let mut cache = Cache::default();
    let solve = solver::solve(level, &initial, cap_solutions as i64, &mut cache);
    let proof = proof::build_solver_block(
        level,
        &initial,
        cap_solutions,
        &mut cache,
        &solve.metrics,
        true,
    );
    let blockers: Vec<Value> = (0..level.vehicles.len())
        .map(|i| {
            json!(geometry::forward_blocker_ids(level, i))
        })
        .collect();
    let peel = geometry::peel(level);

    let mut geometry_json = Map::new();
    geometry_json.insert("blockers".to_owned(), Value::Array(blockers));
    geometry_json.insert("peel_ok".to_owned(), json!(peel.ok));
    geometry_json.insert(
        "peel_remaining".to_owned(),
        json!(peel.remaining_indices),
    );

    let mut proof_json = Map::new();
    proof_json.insert("ok".to_owned(), json!(proof.ok));
    proof_json.insert("reason".to_owned(), json!(proof.reason));
    proof_json.insert("all_winnable".to_owned(), json!(proof.all_winnable));
    proof_json.insert("solution_format".to_owned(), json!(proof.solution_format));
    proof_json.insert("solution_count".to_owned(), json!(proof.solution_count));
    proof_json.insert(
        "solution_count_capped".to_owned(),
        json!(proof.solution_count_capped),
    );
    proof_json.insert("stored_kind".to_owned(), json!(proof.stored_kind));
    proof_json.insert("stored_count".to_owned(), json!(proof.stored_count));
    proof_json.insert(
        "solutions_count".to_owned(),
        json!(proof.solutions.len()),
    );
    proof_json.insert(
        "solutions_digest".to_owned(),
        json!(digest_sequences(&proof.solutions)),
    );

    let mut nwa = Map::new();
    nwa.insert("ok".to_owned(), json!(solve.next_winning_action.ok));
    nwa.insert(
        "vehicle_id".to_owned(),
        json!(solve.next_winning_action.vehicle_id),
    );
    nwa.insert("reason".to_owned(), json!(solve.next_winning_action.reason));

    let mut report = Map::new();
    report.insert("winnable".to_owned(), json!(solve.winnable));
    report.insert("witness".to_owned(), json!(solve.witness));
    report.insert("next_winning_action".to_owned(), Value::Object(nwa));
    report.insert("metrics".to_owned(), metrics_to_json(&solve.metrics));
    report.insert("solution_count".to_owned(), json!(solve.solution_count));
    report.insert(
        "solution_count_capped".to_owned(),
        json!(solve.solution_count_capped),
    );
    report.insert("proof".to_owned(), Value::Object(proof_json));
    report.insert("geometry".to_owned(), Value::Object(geometry_json));
    report.insert("initial_key".to_owned(), json!(initial_key));
    if with_state_digest {
        let (state_count, digest) = state_graph_digest(level, &initial);
        report.insert(
            "state_digest".to_owned(),
            json!({"state_count": state_count, "digest": digest}),
        );
    }
    Value::Object(report)
}

fn collect_level_files(inputs: &[PathBuf]) -> Vec<PathBuf> {
    let mut files = Vec::new();
    for input in inputs {
        if input.is_dir() {
            if let Ok(entries) = fs::read_dir(input) {
                let mut dir_files: Vec<PathBuf> = entries
                    .filter_map(Result::ok)
                    .map(|e| e.path())
                    .filter(|p| p.extension().and_then(|e| e.to_str()) == Some("json"))
                    .collect();
                dir_files.sort();
                files.extend(dir_files);
            }
        } else {
            files.push(input.clone());
        }
    }
    files.sort();
    files
}

fn parse_level_file(path: &Path) -> Result<Level, String> {
    let text = fs::read_to_string(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    let value: Value =
        serde_json::from_str(&text).map_err(|e| format!("parse {}: {e}", path.display()))?;
    Level::from_json(&value).map_err(|e| format!("level {}: {e}", path.display()))
}

fn cmd_report(files: &[PathBuf], cap_solutions: usize, with_state_digest: bool) -> ExitCode {
    let mut levels = Map::new();
    for path in collect_level_files(files) {
        match parse_level_file(&path) {
            Ok(level) => {
                let name = path
                    .file_name()
                    .and_then(|s| s.to_str())
                    .unwrap_or("unknown")
                    .to_owned();
                levels.insert(
                    name,
                    level_report(&level, cap_solutions, with_state_digest),
                );
            }
            Err(e) => {
                eprintln!("error: {e}");
                return ExitCode::from(1);
            }
        }
    }
    let doc = json!({"levels": Value::Object(levels)});
    println!("{}", serde_json::to_string_pretty(&doc).unwrap());
    ExitCode::SUCCESS
}

fn value_int(v: &Value) -> Option<i64> {
    json_i64(v)
}

fn as_string_vec(v: &Value) -> Option<Vec<String>> {
    v.as_array().map(|arr| {
        arr.iter()
            .filter_map(|x| x.as_str().map(str::to_owned))
            .collect()
    })
}

fn cmd_verify_stored(files: &[PathBuf], cap_solutions: usize) -> ExitCode {
    let level_files = collect_level_files(files);
    let mut checked = 0usize;
    let mut mismatched = 0usize;
    let required_metrics = [
        "legalFirstMoves",
        "winningFirstMoves",
        "losingFirstMoves",
        "reachableStates",
        "winningStates",
        "losingStates",
        "decisionStates",
        "forcedStates",
        "trapStates",
        "autoFinishStates",
        "maxSolutionDepth",
    ];
    for path in level_files {
        let level = match parse_level_file(&path) {
            Ok(l) => l,
            Err(e) => {
                eprintln!("error: {e}");
                return ExitCode::from(1);
            }
        };
        let Some(data) = fs::read_to_string(&path)
            .ok()
            .and_then(|t| serde_json::from_str::<Value>(&t).ok())
        else {
            eprintln!("error: parse json {}", path.display());
            return ExitCode::from(1);
        };
        let Some(stored_solver) = data.get("solver") else {
            eprintln!("error: missing solver {}", path.display());
            return ExitCode::from(1);
        };
        checked += 1;
        let initial = rules::initial_state(&level);
        let mut cache = Cache::default();
        let solve = solver::solve(&level, &initial, cap_solutions as i64, &mut cache);
        let mut differences: Vec<String> = Vec::new();

        if stored_solver.get("winnable").and_then(Value::as_bool) != Some(solve.winnable) {
            differences.push(format!(
                "winnable stored={:?} rust={}",
                stored_solver.get("winnable"),
                solve.winnable
            ));
        }
        if let Some(stored_witness) = stored_solver.get("witness").and_then(as_string_vec) {
            if stored_witness != solve.witness {
                differences.push(format!(
                    "witness stored_len={} rust_len={}",
                    stored_witness.len(),
                    solve.witness.len()
                ));
            }
        } else {
            differences.push("missing stored witness".to_owned());
        }
        if let Some(stored_metrics) = stored_solver.get("metrics").and_then(Value::as_object) {
            for key in required_metrics {
                let stored_val = stored_metrics.get(key).and_then(value_int);
                let rust_val = solve.metrics.get(key).copied();
                if stored_val != rust_val {
                    differences.push(format!(
                        "metrics.{key} stored={stored_val:?} rust={rust_val:?}"
                    ));
                }
            }
        } else {
            differences.push("missing stored metrics".to_owned());
        }
        let stored_count = stored_solver
            .get("solutionCount")
            .and_then(Value::as_str)
            .map(str::to_owned)
            .or_else(|| {
                stored_solver
                    .get("solutionCount")
                    .and_then(value_int)
                    .map(|v| v.to_string())
            });
        if stored_count.as_deref() != Some(solve.solution_count.as_str()) {
            differences.push(format!(
                "solutionCount stored={stored_count:?} rust={:?}",
                solve.solution_count
            ));
        }
        if stored_solver
            .get("solutionCountCapped")
            .and_then(Value::as_bool)
            != Some(solve.solution_count_capped)
        {
            differences.push(format!(
                "solutionCountCapped stored={:?} rust={}",
                stored_solver.get("solutionCountCapped"),
                solve.solution_count_capped
            ));
        }
        if !differences.is_empty() {
            mismatched += 1;
            eprintln!("{}:", path.display());
            for d in differences {
                eprintln!("  {d}");
            }
        }
    }
    println!("verify-stored: checked={checked} mismatched={mismatched}");
    if mismatched == 0 {
        ExitCode::SUCCESS
    } else {
        ExitCode::from(1)
    }
}

const DEFAULT_SPECS_JSON: &str = include_str!("../generator_specs.json");

fn usage() {
    eprintln!(
        "Usage:\n  levelgen_rs report [--cap-solutions N] [--state-digest] <level.json|dir>...\n  levelgen_rs verify-stored [--cap-solutions N] <level.json|dir>...\n  levelgen_rs validate [--no-content-bounds] <level.json|dir>...\n  levelgen_rs generate --out <staging-dir> [--specs <config.json>] [--jobs-file <jobs.json>] [--seed N] [--jobs-per-spec N] [--top-per-tier N] [--workers N] [--rejected-sample N] [--quiet]"
    );
}

fn cmd_validate(args: &[String]) -> ExitCode {
    let mut enforce_content_bounds = true;
    let mut files: Vec<PathBuf> = Vec::new();
    for arg in args {
        if arg == "--no-content-bounds" {
            enforce_content_bounds = false;
        } else if arg.starts_with('-') {
            eprintln!("unknown validate option: {arg}");
            return ExitCode::from(2);
        } else {
            files.push(PathBuf::from(arg));
        }
    }
    if files.is_empty() {
        usage();
        return ExitCode::from(2);
    }
    let mut checked = 0usize;
    let mut failed = 0usize;
    for path in collect_level_files(&files) {
        let text = match fs::read_to_string(&path) {
            Ok(t) => t,
            Err(e) => {
                eprintln!("error: read {}: {e}", path.display());
                failed += 1;
                continue;
            }
        };
        let value: Value = match serde_json::from_str(&text) {
            Ok(v) => v,
            Err(e) => {
                eprintln!("error: parse {}: {e}", path.display());
                failed += 1;
                continue;
            }
        };
        checked += 1;
        let errors = validate::validate_level_data(&value, enforce_content_bounds);
        if !errors.is_empty() {
            failed += 1;
            eprintln!("{}:", path.display());
            for error in errors {
                eprintln!("  {error}");
            }
        }
    }
    println!("validate: checked={checked} failed={failed}");
    if failed == 0 {
        ExitCode::SUCCESS
    } else {
        ExitCode::from(1)
    }
}

fn cmd_generate(args: &[String]) -> ExitCode {
    let mut out_dir: Option<PathBuf> = None;
    let mut specs_path: Option<PathBuf> = None;
    let mut jobs_path: Option<PathBuf> = None;
    let mut base_seed: u64 = 1;
    let mut jobs_per_spec: usize = 1;
    let mut top_per_tier: Option<usize> = None;
    let mut workers: Option<usize> = None;
    let mut rejected_sample_size: usize = 16;
    let mut quiet = false;
    let mut i = 0usize;
    while i < args.len() {
        let arg = &args[i];
        match arg.as_str() {
            "--out" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --out");
                    return ExitCode::from(2);
                }
                out_dir = Some(PathBuf::from(&args[i]));
            }
            "--specs" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --specs");
                    return ExitCode::from(2);
                }
                specs_path = Some(PathBuf::from(&args[i]));
            }
            "--jobs-file" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --jobs-file");
                    return ExitCode::from(2);
                }
                jobs_path = Some(PathBuf::from(&args[i]));
            }
            "--seed" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --seed");
                    return ExitCode::from(2);
                }
                match args[i].parse::<i64>() {
                    Ok(v) if v >= 0 => base_seed = v as u64,
                    _ => {
                        eprintln!("invalid --seed");
                        return ExitCode::from(2);
                    }
                }
            }
            "--jobs-per-spec" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --jobs-per-spec");
                    return ExitCode::from(2);
                }
                match args[i].parse::<usize>() {
                    Ok(v) if v >= 1 => jobs_per_spec = v,
                    _ => {
                        eprintln!("invalid --jobs-per-spec");
                        return ExitCode::from(2);
                    }
                }
            }
            "--top-per-tier" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --top-per-tier");
                    return ExitCode::from(2);
                }
                match args[i].parse::<usize>() {
                    Ok(v) if v >= 1 => top_per_tier = Some(v),
                    _ => {
                        eprintln!("invalid --top-per-tier");
                        return ExitCode::from(2);
                    }
                }
            }
            "--workers" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --workers");
                    return ExitCode::from(2);
                }
                match args[i].parse::<usize>() {
                    Ok(v) if v >= 1 => workers = Some(v),
                    _ => {
                        eprintln!("invalid --workers");
                        return ExitCode::from(2);
                    }
                }
            }
            "--rejected-sample" => {
                i += 1;
                if i >= args.len() {
                    eprintln!("missing value for --rejected-sample");
                    return ExitCode::from(2);
                }
                match args[i].parse::<usize>() {
                    Ok(v) => rejected_sample_size = v,
                    Err(_) => {
                        eprintln!("invalid --rejected-sample");
                        return ExitCode::from(2);
                    }
                }
            }
            "--quiet" => quiet = true,
            "--help" | "-h" => {
                usage();
                return ExitCode::SUCCESS;
            }
            other => {
                eprintln!("unknown generate option: {other}");
                usage();
                return ExitCode::from(2);
            }
        }
        i += 1;
    }
    let Some(out_dir) = out_dir else {
        eprintln!("--out is required");
        usage();
        return ExitCode::from(2);
    };
    let config_text = if let Some(path) = &specs_path {
        match fs::read_to_string(path) {
            Ok(t) => t,
            Err(e) => {
                eprintln!("cannot read specs {}: {e}", path.display());
                return ExitCode::from(1);
            }
        }
    } else {
        DEFAULT_SPECS_JSON.to_owned()
    };
    let config = match spec::parse_config_text(&config_text) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("invalid specs: {e}");
            return ExitCode::from(1);
        }
    };
    let jobs = if let Some(path) = &jobs_path {
        let text = match fs::read_to_string(path) {
            Ok(t) => t,
            Err(e) => {
                eprintln!("cannot read jobs {}: {e}", path.display());
                return ExitCode::from(1);
            }
        };
        let value: Value = match serde_json::from_str(&text) {
            Ok(v) => v,
            Err(e) => {
                eprintln!("invalid jobs JSON: {e}");
                return ExitCode::from(1);
            }
        };
        match spec::parse_jobs_value(&value, &config) {
            Ok(j) => j,
            Err(e) => {
                eprintln!("invalid jobs: {e}");
                return ExitCode::from(1);
            }
        }
    } else {
        match spec::expand_jobs(&config, base_seed, jobs_per_spec) {
            Ok(j) => j,
            Err(e) => {
                eprintln!("invalid job expansion: {e}");
                return ExitCode::from(1);
            }
        }
    };
    let resolved_top = top_per_tier.unwrap_or(config.top_per_tier.unwrap_or(5));
    let resolved_workers = workers.unwrap_or_else(|| {
        std::thread::available_parallelism()
            .map(|n| n.get())
            .unwrap_or(1)
    });
    let options = generate::GenerateOptions {
        workers: resolved_workers,
        top_per_tier: resolved_top,
        rejected_sample_size,
    };
    match generate::generate_pool(&config, &jobs, &options, Some(&out_dir)) {
        Ok(manifest) => {
            if !quiet {
                let selected = manifest.get("candidates").and_then(Value::as_array).map(Vec::len).unwrap_or(0);
                println!(
                    "generate: jobs={} selected={} out={}",
                    jobs.len(),
                    selected,
                    out_dir.display()
                );
                if let Some(tiers) = manifest.get("tiers").and_then(Value::as_object) {
                    for (tier, info) in tiers {
                        let jobs_n = info.get("jobs").and_then(Value::as_i64).unwrap_or(0);
                        let sel = info.get("selected").and_then(Value::as_i64).unwrap_or(0);
                        let acc = info.get("accepted").and_then(Value::as_i64).unwrap_or(0);
                        println!("  {tier}: jobs={jobs_n} accepted={acc} selected={sel}");
                    }
                }
            }
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("generate failed: {e}");
            ExitCode::from(1)
        }
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() {
        usage();
        return ExitCode::from(2);
    }
    let command = args[0].clone();
    if command == "generate" {
        return cmd_generate(&args[1..]);
    }
    if command == "validate" {
        return cmd_validate(&args[1..]);
    }
    let mut cap_solutions: usize = 5000;
    let mut with_state_digest = false;
    let mut files: Vec<PathBuf> = Vec::new();
    let mut i = 1;
    while i < args.len() {
        let arg = &args[i];
        if arg == "--cap-solutions" {
            i += 1;
            if i >= args.len() {
                usage();
                return ExitCode::from(2);
            }
            match args[i].parse::<usize>() {
                Ok(v) => cap_solutions = v,
                Err(_) => {
                    eprintln!("invalid --cap-solutions");
                    return ExitCode::from(2);
                }
            }
        } else if arg == "--state-digest" {
            with_state_digest = true;
        } else {
            files.push(PathBuf::from(arg));
        }
        i += 1;
    }
    if files.is_empty() {
        usage();
        return ExitCode::from(2);
    }
    match command.as_str() {
        "report" => cmd_report(&files, cap_solutions, with_state_digest),
        "verify-stored" => cmd_verify_stored(&files, cap_solutions),
        _ => {
            usage();
            ExitCode::from(2)
        }
    }
}
