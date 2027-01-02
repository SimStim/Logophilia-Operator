//! Deterministic job specs/config parsing and candidate template sampling.

use crate::feedgen::{self, FeedPlan};
use crate::layout::{LayoutOptions, ObjectiveWeights};
use crate::level::json_i64;
use crate::rng::Rng;
use crate::validate::{capacity_for_type, footprint_for_type, VEHICLE_TYPES};
use serde_json::{Map, Value};
use std::collections::{BTreeMap, HashMap};

pub const DEFAULT_PALETTE: [&str; 6] = [
    "color-1", "color-2", "color-3", "color-4", "color-5", "color-6",
];

#[derive(Clone, Debug)]
pub struct IntRange {
    pub lo: i64,
    pub hi: i64,
}

impl IntRange {
    pub fn new(lo: i64, hi: i64) -> Self {
        if hi < lo {
            Self { lo: hi, hi: lo }
        } else {
            Self { lo, hi }
        }
    }

    pub fn exact(v: i64) -> Self {
        Self { lo: v, hi: v }
    }

    pub fn sample(&mut self, rng: &mut Rng) -> i64 {
        if self.hi <= self.lo {
            self.lo
        } else {
            rng.range_i64(self.lo, self.hi)
        }
    }
}

pub fn tier_max_reachable_states(tier: &str) -> usize {
    match tier {
        "common" => 500,
        "uncommon" => 3_000,
        "rare" => 12_000,
        "epic" => 40_000,
        "legendary" => 60_000,
        _ => 12_000,
    }
}

fn default_waiting_slots(tier: &str) -> IntRange {
    match tier {
        "common" => IntRange::new(10, 14),
        "uncommon" => IntRange::new(12, 18),
        "rare" => IntRange::new(16, 22),
        "epic" => IntRange::new(20, 26),
        "legendary" => IntRange::new(24, 30),
        _ => IntRange::new(10, 18),
    }
}

fn default_parking_bays(tier: &str) -> i64 {
    match tier {
        "common" => 4,
        "uncommon" => 4,
        "rare" => 5,
        "epic" => 5,
        "legendary" => 6,
        _ => 4,
    }
}

fn parse_int(value: &Value, ctx: &str) -> Result<i64, String> {
    json_i64(value).ok_or_else(|| format!("{ctx} must be an integer"))
}

fn parse_bool_field(obj: &Map<String, Value>, key: &str, default: bool) -> Result<bool, String> {
    match obj.get(key) {
        None => Ok(default),
        Some(Value::Bool(b)) => Ok(*b),
        Some(_) => Err(format!("{key} must be a boolean")),
    }
}

fn parse_string_field(obj: &Map<String, Value>, key: &str, default: &str) -> Result<String, String> {
    match obj.get(key) {
        None => Ok(default.to_owned()),
        Some(Value::String(s)) => Ok(s.clone()),
        Some(_) => Err(format!("{key} must be a string")),
    }
}

fn parse_int_field(obj: &Map<String, Value>, key: &str, default: i64) -> Result<i64, String> {
    match obj.get(key) {
        None => Ok(default),
        Some(v) => parse_int(v, key),
    }
}

fn parse_range_value(value: &Value, ctx: &str) -> Result<IntRange, String> {
    match value {
        Value::Number(_) => Ok(IntRange::exact(parse_int(value, ctx)?)),
        Value::Array(items) => {
            if items.is_empty() || items.len() > 2 {
                return Err(format!("{ctx} range must be [min, max]"));
            }
            let lo = parse_int(&items[0], ctx)?;
            let hi = if items.len() == 2 {
                parse_int(&items[1], ctx)?
            } else {
                lo
            };
            Ok(IntRange::new(lo, hi))
        }
        Value::Object(map) => {
            let lo = map
                .get("min")
                .map(|v| parse_int(v, &format!("{ctx}.min")))
                .transpose()?
                .unwrap_or(0);
            let hi = map
                .get("max")
                .map(|v| parse_int(v, &format!("{ctx}.max")))
                .transpose()?
                .unwrap_or(lo);
            Ok(IntRange::new(lo, hi))
        }
        _ => Err(format!("{ctx} must be an integer or [min, max] range")),
    }
}

fn parse_range_field(
    obj: &Map<String, Value>,
    key: &str,
    default: IntRange,
) -> Result<IntRange, String> {
    match obj.get(key) {
        None => Ok(default),
        Some(v) => parse_range_value(v, key),
    }
}

fn parse_optional_range_field(
    obj: &Map<String, Value>,
    key: &str,
) -> Result<Option<IntRange>, String> {
    match obj.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(v) => Ok(Some(parse_range_value(v, key)?)),
    }
}

fn weight_value(v: &Value, ctx: &str) -> Result<u64, String> {
    if let Some(i) = v.as_i64() {
        if i <= 0 {
            return Err(format!("{ctx} weight must be positive"));
        }
        return Ok(i as u64);
    }
    if let Some(f) = v.as_f64() {
        if !f.is_finite() || f <= 0.0 {
            return Err(format!("{ctx} weight must be positive"));
        }
        let scaled = (f * 1_000_000.0).round().max(1.0) as u64;
        return Ok(scaled);
    }
    Err(format!("{ctx} weight must be numeric"))
}

fn parse_weights(
    value: Option<&Value>,
    defaults: &[(&str, u64)],
    ctx: &str,
) -> Result<Vec<(String, u64)>, String> {
    match value {
        None => Ok(defaults.iter().map(|(k, w)| ((*k).to_owned(), *w)).collect()),
        Some(Value::String(s)) => Ok(vec![(s.clone(), 1)]),
        Some(Value::Array(items)) => {
            let mut out = Vec::new();
            for item in items {
                match item {
                    Value::String(s) => out.push((s.clone(), 1)),
                    _ => return Err(format!("{ctx} array must contain only strings")),
                }
            }
            if out.is_empty() {
                return Err(format!("{ctx} must not be empty"));
            }
            Ok(out)
        }
        Some(Value::Object(map)) => {
            if map.is_empty() {
                return Err(format!("{ctx} must not be empty"));
            }
            let mut out = Vec::new();
            for (k, v) in map {
                out.push((k.clone(), weight_value(v, &format!("{ctx}.{k}"))?));
            }
            Ok(out)
        }
        Some(_) => Err(format!(
            "{ctx} must be a string, string array or name->weight object"
        )),
    }
}

fn parse_numeric_map(map: &Map<String, Value>, ctx: &str) -> Result<HashMap<String, u64>, String> {
    let mut out = HashMap::new();
    for (k, v) in map {
        out.insert(k.clone(), weight_value(v, &format!("{ctx}.{k}"))?);
    }
    Ok(out)
}

#[derive(Clone, Debug)]
pub enum ColorSpec {
    Explicit(Vec<String>),
    Count(IntRange),
}

#[derive(Clone, Debug)]
pub struct FeedSpec {
    pub queues: IntRange,
    pub strategies: Vec<(String, u64)>,
    pub splits: Vec<(String, u64)>,
    pub max_run: Option<IntRange>,
    pub shuffle_pattern: bool,
    pub pattern: Option<Vec<i64>>,
    pub seed_offset: i64,
}

impl Default for FeedSpec {
    fn default() -> Self {
        Self {
            queues: IntRange::new(1, 3),
            strategies: vec![
                ("shuffled".to_owned(), 1),
                ("blocks".to_owned(), 1),
                ("round_robin".to_owned(), 1),
                ("per_queue_shuffle".to_owned(), 2),
            ],
            splits: vec![("chunks".to_owned(), 1), ("interleave".to_owned(), 1)],
            max_run: None,
            shuffle_pattern: false,
            pattern: None,
            seed_offset: 0,
        }
    }
}

#[derive(Clone, Debug)]
pub struct LayoutSpec {
    pub algorithms: Vec<(String, u64)>,
    pub max_attempts: usize,
    pub placement_attempts: usize,
    pub require_some_blocked: bool,
    pub min_clearance: i64,
    pub backtrack_nodes: usize,
    pub repair_iterations: usize,
    pub anneal_iterations: usize,
    pub anneal_temperature: i64,
    pub angle_mode: String,
    pub objective_weights: ObjectiveWeights,
}

impl Default for LayoutSpec {
    fn default() -> Self {
        Self {
            algorithms: vec![
                ("random".to_owned(), 1),
                ("constructive".to_owned(), 1),
                ("backtracking".to_owned(), 1),
                ("repair".to_owned(), 1),
                ("annealing".to_owned(), 1),
            ],
            max_attempts: 80,
            placement_attempts: 120,
            require_some_blocked: true,
            min_clearance: 0,
            backtrack_nodes: 600,
            repair_iterations: 80,
            anneal_iterations: 200,
            anneal_temperature: 120,
            angle_mode: "any".to_owned(),
            objective_weights: ObjectiveWeights::default(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct Spec {
    pub id: String,
    pub tier: String,
    pub vehicles: IntRange,
    pub colors: ColorSpec,
    pub palette: Vec<String>,
    pub color_assignment: String,
    pub color_weights: HashMap<String, u64>,
    pub vehicle_types: Vec<(String, u64)>,
    pub parking_bays: IntRange,
    pub garage_width: IntRange,
    pub garage_height: IntRange,
    pub waiting_slots: IntRange,
    pub feed: FeedSpec,
    pub layout: LayoutSpec,
    pub target: Map<String, Value>,
    pub solution_cap: i64,
}

impl Spec {
    pub fn parse(obj: &Map<String, Value>, default_solution_cap: i64) -> Result<Self, String> {
        let id = obj
            .get("id")
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| "spec.id must be a non-empty string".to_owned())?
            .to_owned();
        let tier = parse_string_field(obj, "tier", "uncommon")?;
        if !["common", "uncommon", "rare", "epic", "legendary"].contains(&tier.as_str()) {
            return Err(format!("spec {id}: unknown tier '{tier}'"));
        }
        let vehicles = parse_range_field(obj, "vehicles", IntRange::new(8, 15))?;
        if vehicles.lo < 1 || vehicles.hi > 62 {
            return Err(format!("spec {id}: vehicles range must be within 1..62"));
        }

        let palette: Vec<String> = match obj.get("colorPalette") {
            None => DEFAULT_PALETTE.iter().map(|s| (*s).to_owned()).collect(),
            Some(Value::Array(items)) => {
                let mut out = Vec::new();
                for item in items {
                    match item {
                        Value::String(s) => out.push(s.clone()),
                        _ => return Err(format!("spec {id}: colorPalette must contain strings")),
                    }
                }
                if out.is_empty() {
                    return Err(format!("spec {id}: colorPalette must not be empty"));
                }
                out
            }
            Some(_) => return Err(format!("spec {id}: colorPalette must be an array")),
        };
        let mut palette_seen = std::collections::BTreeSet::new();
        for c in &palette {
            if !palette_seen.insert(c.clone()) {
                return Err(format!("spec {id}: duplicate colorPalette '{c}'"));
            }
        }

        let colors = match obj.get("colors") {
            None => ColorSpec::Count(IntRange::new(2, 4)),
            Some(Value::Array(items)) => {
                if items.is_empty() {
                    return Err(format!("spec {id}: colors must not be empty"));
                }
                if items.iter().all(|v| v.is_string()) {
                    let mut out = Vec::new();
                    let mut seen = std::collections::BTreeSet::new();
                    for item in items {
                        let s = item.as_str().unwrap().to_owned();
                        if !seen.insert(s.clone()) {
                            return Err(format!("spec {id}: duplicate color '{s}'"));
                        }
                        out.push(s);
                    }
                    ColorSpec::Explicit(out)
                } else {
                    ColorSpec::Count(parse_range_value(&Value::Array(items.clone()), "colors")?)
                }
            }
            Some(v) => ColorSpec::Count(parse_range_value(v, "colors")?),
        };

        let color_assignment = parse_string_field(obj, "colorAssignment", "balanced")?;
        if color_assignment != "balanced" && color_assignment != "random" {
            return Err(format!(
                "spec {id}: colorAssignment must be 'balanced' or 'random'"
            ));
        }
        let color_weights = match obj.get("colorWeights") {
            None => HashMap::new(),
            Some(Value::Object(map)) => parse_numeric_map(map, "colorWeights")?,
            Some(_) => return Err(format!("spec {id}: colorWeights must be an object")),
        };

        let type_weights_value = obj
            .get("vehicleTypeWeights")
            .or_else(|| obj.get("vehicleTypes"));
        let vehicle_types = parse_weights(
            type_weights_value,
            &[
                ("car", 1),
                ("minibus", 1),
                ("coaster", 1),
                ("long_bus", 1),
                ("double_decker", 1),
            ],
            "vehicleTypes",
        )?;
        for (type_id, _) in &vehicle_types {
            if capacity_for_type(type_id).is_none() {
                return Err(format!("spec {id}: unknown vehicle type '{type_id}'"));
            }
        }

        let parking_bays = parse_range_field(
            obj,
            "parkingBays",
            IntRange::exact(default_parking_bays(&tier)),
        )?;
        let garage_width = match obj.get("garage") {
            Some(Value::Object(g)) => parse_range_field(g, "width", IntRange::new(1050, 1400))?,
            Some(_) => return Err(format!("spec {id}: garage must be an object")),
            None => IntRange::new(1050, 1400),
        };
        let garage_height = match obj.get("garage") {
            Some(Value::Object(g)) => parse_range_field(g, "height", IntRange::new(700, 950))?,
            Some(_) => return Err(format!("spec {id}: garage must be an object")),
            None => IntRange::new(700, 950),
        };
        let waiting_slots = parse_range_field(obj, "waitingSlots", default_waiting_slots(&tier))?;
        if waiting_slots.lo < 1 || waiting_slots.hi > 62 {
            return Err(format!(
                "spec {id}: waitingSlots range must be within 1..62"
            ));
        }

        let feed = match obj.get("feed") {
            None => FeedSpec::default(),
            Some(Value::Object(f)) => {
                let queues = parse_range_field(f, "queues", IntRange::new(1, 3))?;
                if queues.lo < 1 || queues.hi > 16 {
                    return Err(format!("spec {id}: feed.queues must be within 1..16"));
                }
                let strategies_value = f
                    .get("strategyWeights")
                    .or_else(|| f.get("strategies"))
                    .or_else(|| f.get("strategy"));
                let strategies = parse_weights(
                    strategies_value,
                    &[
                        ("shuffled", 1),
                        ("blocks", 1),
                        ("round_robin", 1),
                        ("per_queue_shuffle", 2),
                    ],
                    "feed.strategies",
                )?;
                for (strategy, _) in &strategies {
                    if ![
                        "shuffled",
                        "blocks",
                        "round_robin",
                        "per_queue_shuffle",
                        "per_queue_local",
                        "local_shuffle",
                        "per_queue",
                    ]
                    .contains(&strategy.as_str())
                    {
                        return Err(format!("spec {id}: unknown feed strategy '{strategy}'"));
                    }
                }
                let splits_value = f
                    .get("splitWeights")
                    .or_else(|| f.get("splits"))
                    .or_else(|| f.get("split"));
                let splits = parse_weights(
                    splits_value,
                    &[("chunks", 1), ("interleave", 1)],
                    "feed.splits",
                )?;
                for (split, _) in &splits {
                    if !["chunks", "interleave"].contains(&split.as_str()) {
                        return Err(format!("spec {id}: unknown feed split '{split}'"));
                    }
                }
                let max_run = parse_optional_range_field(f, "maxRun")?;
                let shuffle_pattern = parse_bool_field(f, "shufflePattern", false)?;
                let pattern = match f.get("pattern") {
                    None => None,
                    Some(Value::Array(items)) => {
                        let mut pat = Vec::new();
                        for item in items {
                            pat.push(parse_int(item, "feed.pattern")?);
                        }
                        if pat.is_empty() {
                            return Err(format!("spec {id}: feed.pattern must not be empty"));
                        }
                        Some(pat)
                    }
                    Some(_) => return Err(format!("spec {id}: feed.pattern must be an array")),
                };
                let seed_offset = parse_int_field(f, "seedOffset", 0)?;
                FeedSpec {
                    queues,
                    strategies,
                    splits,
                    max_run,
                    shuffle_pattern,
                    pattern,
                    seed_offset,
                }
            }
            Some(_) => return Err(format!("spec {id}: feed must be an object")),
        };

        let layout = match obj.get("layout") {
            None => LayoutSpec::default(),
            Some(Value::Object(l)) => {
                let algorithms_value = l
                    .get("algorithmWeights")
                    .or_else(|| l.get("algorithms"))
                    .or_else(|| l.get("algorithm"));
                let algorithms = parse_weights(
                    algorithms_value,
                    &[
                        ("random", 1),
                        ("constructive", 1),
                        ("backtracking", 1),
                        ("repair", 1),
                        ("annealing", 1),
                    ],
                    "layout.algorithms",
                )?;
                for (alg, _) in &algorithms {
                    if !["random", "constructive", "backtracking", "repair", "annealing"]
                        .contains(&alg.as_str())
                    {
                        return Err(format!("spec {id}: unknown layout algorithm '{alg}'"));
                    }
                }
                let max_attempts = parse_int_field(l, "maxAttempts", 80)?.max(1) as usize;
                let placement_attempts =
                    parse_int_field(l, "placementAttempts", 120)?.max(1) as usize;
                let require_some_blocked = parse_bool_field(l, "requireSomeBlocked", true)?;
                let min_clearance = parse_int_field(l, "minClearance", 0)?.max(0);
                let backtrack_nodes = parse_int_field(l, "backtrackNodes", 600)?.max(1) as usize;
                let repair_iterations = parse_int_field(l, "repairIterations", 80)?.max(0) as usize;
                let anneal_iterations = parse_int_field(l, "annealIterations", 200)?.max(0) as usize;
                let anneal_temperature = parse_int_field(l, "annealTemperature", 120)?.max(1);
                let angle_mode = parse_string_field(l, "angleMode", "any")?;
                if !["any", "cardinal", "non_cardinal"].contains(&angle_mode.as_str()) {
                    return Err(format!(
                        "spec {id}: layout.angleMode must be any/cardinal/non_cardinal"
                    ));
                }
                let mut objective_weights = ObjectiveWeights::default();
                if let Some(Value::Object(w)) = l.get("objectiveWeights") {
                    let get = |camel: &str, snake: &str, default: i64| -> Result<i64, String> {
                        if let Some(v) = w.get(camel).or_else(|| w.get(snake)) {
                            parse_int(v, &format!("layout.objectiveWeights.{camel}"))
                        } else {
                            Ok(default)
                        }
                    };
                    objective_weights.max_blocker_depth =
                        get("maxBlockerDepth", "max_blocker_depth", objective_weights.max_blocker_depth)?;
                    objective_weights.min_dispatches =
                        get("minDispatches", "min_dispatches", objective_weights.min_dispatches)?;
                    objective_weights.blocked_vehicles = get(
                        "blockedVehicles",
                        "blocked_vehicles",
                        objective_weights.blocked_vehicles,
                    )?;
                    objective_weights.initial_unblocked = get(
                        "initialUnblocked",
                        "initial_unblocked",
                        objective_weights.initial_unblocked,
                    )?;
                    objective_weights.max_blockers =
                        get("maxBlockers", "max_blockers", objective_weights.max_blockers)?;
                    objective_weights.distinct_angles =
                        get("distinctAngles", "distinct_angles", objective_weights.distinct_angles)?;
                    objective_weights.non_cardinal_angles = get(
                        "nonCardinalAngles",
                        "non_cardinal_angles",
                        objective_weights.non_cardinal_angles,
                    )?;
                }
                LayoutSpec {
                    algorithms,
                    max_attempts,
                    placement_attempts,
                    require_some_blocked,
                    min_clearance,
                    backtrack_nodes,
                    repair_iterations,
                    anneal_iterations,
                    anneal_temperature,
                    angle_mode,
                    objective_weights,
                }
            }
            Some(_) => return Err(format!("spec {id}: layout must be an object")),
        };

        let target = match obj.get("target") {
            None => Map::new(),
            Some(Value::Object(t)) => {
                validate_target_map(t, &format!("spec {id} target"))?;
                t.clone()
            }
            Some(_) => return Err(format!("spec {id}: target must be an object")),
        };
        let solution_cap = parse_int_field(obj, "solutionCap", default_solution_cap)?.max(1);
        Ok(Spec {
            id,
            tier,
            vehicles,
            colors,
            palette,
            color_assignment,
            color_weights,
            vehicle_types,
            parking_bays,
            garage_width,
            garage_height,
            waiting_slots,
            feed,
            layout,
            target,
            solution_cap,
        })
    }
}

#[derive(Clone, Debug)]
pub struct Config {
    pub tier_targets: BTreeMap<String, Map<String, Value>>,
    pub specs: Vec<Spec>,
    pub top_per_tier: Option<usize>,
}

impl Config {
    pub fn spec(&self, id: &str) -> Option<&Spec> {
        self.specs.iter().find(|s| s.id == id)
    }
}

pub fn parse_config_value(root: &Value) -> Result<Config, String> {
    match root {
        Value::Array(items) => {
            let mut specs = Vec::new();
            for (i, item) in items.iter().enumerate() {
                let obj = item
                    .as_object()
                    .ok_or_else(|| format!("specs[{i}] must be an object"))?;
                specs.push(Spec::parse(obj, 50_000)?);
            }
            check_unique_specs(&specs)?;
            Ok(Config {
                tier_targets: BTreeMap::new(),
                specs,
                top_per_tier: None,
            })
        }
        Value::Object(root) => {
            if let Some(specs_value) = root.get("specs") {
                let specs_arr = specs_value
                    .as_array()
                    .ok_or_else(|| "specs must be an array".to_owned())?;
                let mut tier_targets = BTreeMap::new();
                if let Some(Value::Object(tiers)) = root.get("tierTargets") {
                    for (tier, raw) in tiers {
                        if !["common", "uncommon", "rare", "epic", "legendary"]
                            .contains(&tier.as_str())
                        {
                            return Err(format!("unknown tierTargets tier '{tier}'"));
                        }
                        let obj = raw
                            .as_object()
                            .ok_or_else(|| format!("tierTargets.{tier} must be an object"))?;
                        validate_target_map(obj, &format!("tierTargets.{tier}"))?;
                        tier_targets.insert(tier.clone(), obj.clone());
                    }
                }
                let default_cap = match root.get("solutionCap") {
                    None => 50_000,
                    Some(v) => parse_int(v, "solutionCap")?.max(1),
                };
                let mut specs = Vec::new();
                for (i, item) in specs_arr.iter().enumerate() {
                    let obj = item
                        .as_object()
                        .ok_or_else(|| format!("specs[{i}] must be an object"))?;
                    specs.push(Spec::parse(obj, default_cap)?);
                }
                check_unique_specs(&specs)?;
                let top_per_tier = match root.get("topPerTier") {
                    None => None,
                    Some(v) => Some(parse_int(v, "topPerTier")?.max(1) as usize),
                };
                Ok(Config {
                    tier_targets,
                    specs,
                    top_per_tier,
                })
            } else if root.contains_key("id") {
                let default_cap = match root.get("solutionCap") {
                    None => 50_000,
                    Some(v) => parse_int(v, "solutionCap")?.max(1),
                };
                let spec = Spec::parse(root, default_cap)?;
                Ok(Config {
                    tier_targets: BTreeMap::new(),
                    specs: vec![spec],
                    top_per_tier: None,
                })
            } else {
                Err("config must contain 'specs' or be a single spec with 'id'".to_owned())
            }
        }
        _ => Err("config root must be an object or array".to_owned()),
    }
}

fn validate_target_map(
    map: &Map<String, Value>,
    ctx: &str,
) -> Result<(), String> {
    for (key, value) in map {
        if !crate::metrics::is_known_target_key(key) {
            return Err(format!("{ctx}: unknown target key '{key}'"));
        }
        json_i64(value)
            .ok_or_else(|| format!("{ctx}.{key} must be an integer"))?;
    }
    Ok(())
}

fn check_unique_specs(specs: &[Spec]) -> Result<(), String> {
    let mut seen = std::collections::BTreeSet::new();
    for spec in specs {
        if !seen.insert(spec.id.clone()) {
            return Err(format!("duplicate spec id '{}'", spec.id));
        }
    }
    Ok(())
}

pub fn parse_config_text(text: &str) -> Result<Config, String> {
    let value: Value = serde_json::from_str(text).map_err(|e| format!("config JSON parse error: {e}"))?;
    parse_config_value(&value)
}

#[derive(Clone, Debug)]
pub struct Job {
    pub job_id: String,
    pub spec_id: String,
    pub seed: u64,
    pub target_tier: String,
}

pub fn parse_jobs_value(value: &Value, config: &Config) -> Result<Vec<Job>, String> {
    let items = match value {
        Value::Array(items) => items,
        Value::Object(obj) => obj
            .get("jobs")
            .and_then(Value::as_array)
            .ok_or_else(|| "jobs file must be an array or object with 'jobs'".to_owned())?,
        _ => return Err("jobs file must be an array or object with 'jobs'".to_owned()),
    };
    let mut jobs = Vec::new();
    let mut seen_ids = std::collections::BTreeSet::new();
    for (i, item) in items.iter().enumerate() {
        let obj = item
            .as_object()
            .ok_or_else(|| format!("jobs[{i}] must be an object"))?;
        let spec_id = obj
            .get("spec_id")
            .or_else(|| obj.get("specId"))
            .and_then(Value::as_str)
            .ok_or_else(|| format!("jobs[{i}].spec_id is required"))?
            .to_owned();
        let spec = config
            .spec(&spec_id)
            .ok_or_else(|| format!("jobs[{i}] references unknown spec_id '{spec_id}'"))?;
        let seed_raw = obj
            .get("seed")
            .ok_or_else(|| format!("jobs[{i}].seed is required"))?;
        let seed_i = parse_int(seed_raw, &format!("jobs[{i}].seed"))?;
        if seed_i < 0 {
            return Err(format!("jobs[{i}].seed must be non-negative"));
        }
        let seed = seed_i as u64;
        let target_tier = match obj
            .get("target_tier")
            .or_else(|| obj.get("targetTier"))
        {
            None => spec.tier.clone(),
            Some(Value::String(s)) => {
                if !["common", "uncommon", "rare", "epic", "legendary"].contains(&s.as_str()) {
                    return Err(format!("jobs[{i}].target_tier '{s}' is unknown"));
                }
                s.clone()
            }
            Some(_) => return Err(format!("jobs[{i}].target_tier must be a string")),
        };
        let job_id = match obj.get("job_id").or_else(|| obj.get("jobId")) {
            None => format!("{spec_id}:{seed}"),
            Some(Value::String(s)) if !s.is_empty() => s.clone(),
            Some(_) => return Err(format!("jobs[{i}].job_id must be a non-empty string")),
        };
        if !seen_ids.insert(job_id.clone()) {
            return Err(format!("duplicate job_id '{job_id}'"));
        }
        jobs.push(Job {
            job_id,
            spec_id,
            seed,
            target_tier,
        });
    }
    Ok(jobs)
}

pub fn expand_jobs(
    config: &Config,
    base_seed: u64,
    jobs_per_spec: usize,
) -> Result<Vec<Job>, String> {
    if config.specs.is_empty() {
        return Err("config contains no specs".to_owned());
    }
    if jobs_per_spec == 0 {
        return Err("jobs_per_spec must be >= 1".to_owned());
    }
    let mut jobs = Vec::new();
    let mut seen = std::collections::BTreeSet::new();
    let mut index: u64 = 0;
    for spec in &config.specs {
        for _ in 0..jobs_per_spec {
            let seed = base_seed.wrapping_add(index);
            let job_id = format!("{}:{}", spec.id, seed);
            if !seen.insert(job_id.clone()) {
                return Err(format!("duplicate job_id '{job_id}'"));
            }
            jobs.push(Job {
                job_id,
                spec_id: spec.id.clone(),
                seed,
                target_tier: spec.tier.clone(),
            });
            index += 1;
        }
    }
    Ok(jobs)
}

#[derive(Clone, Debug)]
pub struct PreparedVehicle {
    pub id: String,
    pub vehicle_type: String,
    pub color: String,
    pub capacity: i64,
    pub length: i64,
    pub width: i64,
}

#[derive(Clone, Debug)]
pub struct PreparedCandidate {
    pub spec_id: String,
    pub target_tier: String,
    pub seed: u64,
    pub colors: Vec<String>,
    pub garage_width: i64,
    pub garage_height: i64,
    pub waiting_slots: i64,
    pub parking_bays: i64,
    pub feed: FeedPlan,
    pub vehicles: Vec<PreparedVehicle>,
    pub layout_algorithm: String,
    pub layout_options: LayoutOptions,
    pub layout_seed: u64,
    pub target: Map<String, Value>,
    pub solution_cap: i64,
    pub max_reachable_states: usize,
    pub feed_strategy: String,
    pub feed_split: String,
    pub feed_queue_count: usize,
}

fn resolve_colors(spec: &Spec, rng: &mut Rng, vehicle_count: usize) -> Result<Vec<String>, String> {
    match &spec.colors {
        ColorSpec::Explicit(colors) => {
            if colors.len() > vehicle_count {
                return Err(format!(
                    "spec {}: {} colors declared for only {} vehicles",
                    spec.id,
                    colors.len(),
                    vehicle_count
                ));
            }
            for color in colors {
                if let Some(&w) = spec.color_weights.get(color) {
                    if w == 0 {
                        return Err(format!("spec {}: zero color weight", spec.id));
                    }
                }
            }
            Ok(colors.clone())
        }
        ColorSpec::Count(range) => {
            let mut count = range.clone().sample(rng);
            let max_count = spec.palette.len().min(vehicle_count) as i64;
            count = count.max(1).min(max_count.max(1));
            let mut palette = spec.palette.clone();
            rng.shuffle(&mut palette);
            Ok(palette.into_iter().take(count as usize).collect())
        }
    }
}

fn expand_vehicles(spec: &Spec, rng: &mut Rng, vehicle_count: usize) -> Result<Vec<(String, i64, i64, i64)>, String> {
    let types: Vec<&str> = spec.vehicle_types.iter().map(|(t, _)| t.as_str()).collect();
    let weights: Vec<u64> = spec.vehicle_types.iter().map(|(_, w)| *w).collect();
    let mut out = Vec::with_capacity(vehicle_count);
    for _ in 0..vehicle_count {
        let idx = rng
            .choose_weighted(&weights)
            .ok_or_else(|| "vehicle type weights empty".to_owned())?;
        let type_id = types[idx];
        let cap = capacity_for_type(type_id)
            .ok_or_else(|| format!("unknown vehicle type '{type_id}'"))?;
        let (length, width) = footprint_for_type(type_id)
            .ok_or_else(|| format!("unknown vehicle type '{type_id}'"))?;
        out.push((type_id.to_owned(), cap, length, width));
    }
    Ok(out)
}

fn assign_colors_balanced(
    spec: &Spec,
    rng: &mut Rng,
    vehicles: &[(String, i64, i64, i64)],
    colors: &[String],
) -> Result<Vec<usize>, String> {
    let n = vehicles.len();
    let c = colors.len();
    let weights: Vec<u64> = colors
        .iter()
        .map(|color| spec.color_weights.get(color).copied().unwrap_or(1).max(1))
        .collect();
    let total_weight: i128 = weights.iter().map(|&w| w as i128).sum();
    let mut order: Vec<usize> = (0..n).collect();
    // Largest capacities first, deterministic tie by index.
    order.sort_by(|&a, &b| {
        vehicles[b]
            .1
            .cmp(&vehicles[a].1)
            .then_with(|| a.cmp(&b))
    });
    let mut assignment = vec![0usize; n];
    let mut loads = vec![0i128; c];
    let mut counts = vec![0usize; c];
    let mut remaining = n;
    for &vi in &order {
        let empty_needed = counts.iter().filter(|&&x| x == 0).count();
        let must_empty = remaining == empty_needed;
        let cap = vehicles[vi].1 as i128;
        let mut best_score: Option<i128> = None;
        let mut best: Vec<usize> = Vec::new();
        for ci in 0..c {
            if must_empty && counts[ci] != 0 {
                continue;
            }
            let projected = (loads[ci] + cap) * total_weight / (weights[ci] as i128);
            match best_score {
                None => {
                    best_score = Some(projected);
                    best.push(ci);
                }
                Some(score) if projected < score => {
                    best_score = Some(projected);
                    best.clear();
                    best.push(ci);
                }
                Some(score) if projected == score => best.push(ci),
                _ => {}
            }
        }
        if best.is_empty() {
            return Err("color assignment failed".to_owned());
        }
        // Tie-break by lower current load/count, then RNG for variety.
        let min_load = best.iter().map(|&ci| loads[ci]).min().unwrap_or(0);
        let best: Vec<usize> = best
            .into_iter()
            .filter(|&ci| loads[ci] == min_load)
            .collect();
        let min_count = best.iter().map(|&ci| counts[ci]).min().unwrap_or(0);
        let best: Vec<usize> = best
            .into_iter()
            .filter(|&ci| counts[ci] == min_count)
            .collect();
        let ci = best[rng.choose_index(best.len())];
        assignment[vi] = ci;
        loads[ci] += cap;
        counts[ci] += 1;
        remaining -= 1;
    }
    if counts.iter().any(|&x| x == 0) {
        return Err("color assignment left an unused color".to_owned());
    }
    Ok(assignment)
}

fn assign_colors_random(
    spec: &Spec,
    rng: &mut Rng,
    vehicle_count: usize,
    color_count: usize,
    colors: &[String],
) -> Result<Vec<usize>, String> {
    let weights: Vec<u64> = colors
        .iter()
        .map(|color| spec.color_weights.get(color).copied().unwrap_or(1).max(1))
        .collect();
    let mut order: Vec<usize> = (0..vehicle_count).collect();
    rng.shuffle(&mut order);
    let mut assignment = vec![0usize; vehicle_count];
    for ci in 0..color_count {
        if ci < order.len() {
            assignment[order[ci]] = ci;
        }
    }
    for &vi in order.iter().skip(color_count) {
        let ci = rng
            .choose_weighted(&weights)
            .ok_or_else(|| "no colors available".to_owned())?;
        assignment[vi] = ci;
    }
    Ok(assignment)
}

impl Spec {
    pub fn prepare(
        &self,
        seed: u64,
        target_tier: &str,
        tier_targets: &BTreeMap<String, Map<String, Value>>,
    ) -> Result<PreparedCandidate, String> {
        let mut rng = Rng::new(seed);
        let vehicle_count = self.vehicles.clone().sample(&mut rng).max(1).min(62) as usize;
        if let ColorSpec::Explicit(colors) = &self.colors {
            if colors.len() > vehicle_count {
                return Err("too_many_colors_for_vehicles".to_owned());
            }
        }
        let colors = resolve_colors(self, &mut rng, vehicle_count)?;
        let raw_vehicles = expand_vehicles(self, &mut rng, vehicle_count)?;
        let assignment = if self.color_assignment == "balanced" {
            assign_colors_balanced(self, &mut rng, &raw_vehicles, &colors)?
        } else {
            assign_colors_random(self, &mut rng, vehicle_count, colors.len(), &colors)?
        };
        let mut colored: Vec<(String, String, i64, i64, i64)> = Vec::with_capacity(vehicle_count);
        for (vi, (type_id, cap, length, width)) in raw_vehicles.into_iter().enumerate() {
            let color = colors[assignment[vi]].clone();
            colored.push((type_id, color, cap, length, width));
        }
        // Shuffle vehicle order, then assign stable v0..vN IDs.
        rng.shuffle(&mut colored);
        let mut vehicles = Vec::with_capacity(vehicle_count);
        let mut color_counts: BTreeMap<String, i64> = BTreeMap::new();
        for (vi, (type_id, color, cap, length, width)) in colored.into_iter().enumerate() {
            *color_counts.entry(color.clone()).or_insert(0) += cap;
            vehicles.push(PreparedVehicle {
                id: format!("v{vi}"),
                vehicle_type: type_id,
                color,
                capacity: cap,
                length,
                width,
            });
        }

        let total_tourists: i64 = color_counts.values().sum();
        let max_queue_count = total_tourists.max(1);
        let mut queue_count = self.feed.queues.clone().sample(&mut rng);
        queue_count = queue_count.max(1).min(max_queue_count);
        if let Some(pattern) = &self.feed.pattern {
            if let Some(max_idx) = pattern.iter().copied().max() {
                if max_idx >= 0 {
                    queue_count = queue_count.max(max_idx + 1);
                    queue_count = queue_count.min(max_queue_count);
                }
            }
        }
        let queue_count = queue_count as usize;
        let strategy_idx = rng
            .choose_weighted(
                &self.feed.strategies.iter().map(|(_, w)| *w).collect::<Vec<_>>(),
            )
            .unwrap_or(0);
        let feed_strategy = self.feed.strategies[strategy_idx].0.clone();
        let split_idx = rng
            .choose_weighted(&self.feed.splits.iter().map(|(_, w)| *w).collect::<Vec<_>>())
            .unwrap_or(0);
        let feed_split = self.feed.splits[split_idx].0.clone();
        let max_run = match &self.feed.max_run {
            None => None,
            Some(range) => {
                let v = range.clone().sample(&mut rng);
                if v <= 0 {
                    None
                } else {
                    Some(v as usize)
                }
            }
        };
        let feed_seed = (rng.next_u64() as i64).wrapping_add(self.feed.seed_offset);
        let pattern_override: Option<&[i64]> = self.feed.pattern.as_deref();
        let feed = feedgen::generate_feed(
            &color_counts,
            &colors,
            &feed_strategy,
            queue_count,
            &feed_split,
            feed_seed,
            pattern_override,
            self.feed.shuffle_pattern,
            max_run,
        )?;

        let mut waiting_slots = self.waiting_slots.clone().sample(&mut rng);
        waiting_slots = waiting_slots.min(total_tourists).max(1);
        if waiting_slots < 2 || waiting_slots > 30 {
            return Err("waiting_slots_out_of_bounds".to_owned());
        }
        let parking_bays = self.parking_bays.clone().sample(&mut rng);
        if !(4..=7).contains(&parking_bays) {
            return Err("parking_bays_out_of_bounds".to_owned());
        }
        let garage_width = self.garage_width.clone().sample(&mut rng);
        let garage_height = self.garage_height.clone().sample(&mut rng);
        if garage_width <= 0 || garage_height <= 0 {
            return Err("invalid_garage".to_owned());
        }
        let alg_idx = rng
            .choose_weighted(
                &self.layout.algorithms.iter().map(|(_, w)| *w).collect::<Vec<_>>(),
            )
            .unwrap_or(0);
        let layout_algorithm = self.layout.algorithms[alg_idx].0.clone();
        let layout_seed = rng.next_u64();
        let layout_options = LayoutOptions {
            max_attempts: self.layout.max_attempts,
            placement_attempts: self.layout.placement_attempts,
            require_some_blocked: self.layout.require_some_blocked,
            min_clearance: self.layout.min_clearance,
            backtrack_nodes: self.layout.backtrack_nodes,
            repair_iterations: self.layout.repair_iterations,
            anneal_iterations: self.layout.anneal_iterations,
            anneal_temperature: self.layout.anneal_temperature,
            angle_mode: self.layout.angle_mode.clone(),
            objective_weights: self.layout.objective_weights.clone(),
        };
        let mut target = Map::new();
        if let Some(tier_target) = tier_targets.get(target_tier) {
            for (k, v) in tier_target {
                target.insert(k.clone(), v.clone());
            }
        }
        for (k, v) in &self.target {
            target.insert(k.clone(), v.clone());
        }
        Ok(PreparedCandidate {
            spec_id: self.id.clone(),
            target_tier: target_tier.to_owned(),
            seed,
            colors,
            garage_width,
            garage_height,
            waiting_slots,
            parking_bays,
            feed,
            vehicles,
            layout_algorithm,
            layout_options,
            layout_seed,
            target,
            solution_cap: self.solution_cap,
            max_reachable_states: tier_max_reachable_states(target_tier),
            feed_strategy,
            feed_split,
            feed_queue_count: queue_count,
        })
    }
}

pub fn default_vehicle_types_names() -> Vec<&'static str> {
    VEHICLE_TYPES.iter().map(|(name, _)| *name).collect()
}
