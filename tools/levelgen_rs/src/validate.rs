//! Structural/geometry validation for generated gameplay JSON.
//!
//! Mirrors the canonical `LevelDef`/`Validator` structural checks closely
//! enough that only the GDScript sieve is authoritative for shipping, while
//! Rust can reject invalid candidates early.

use crate::geometry;
use crate::level::{json_i64, Level};
use crate::rules;
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet, HashMap};

pub const VEHICLE_TYPES: [(&str, i64); 5] = [
    ("car", 4),
    ("minibus", 8),
    ("coaster", 12),
    ("long_bus", 16),
    ("double_decker", 24),
];

pub const WAITING_SLOTS_MIN: i64 = 2;
pub const WAITING_SLOTS_MAX: i64 = 30;
pub const PARKING_BAYS_MIN: i64 = 4;
pub const PARKING_BAYS_MAX: i64 = 7;

pub fn capacity_for_type(type_id: &str) -> Option<i64> {
    VEHICLE_TYPES
        .iter()
        .find(|(name, _)| *name == type_id)
        .map(|(_, cap)| *cap)
}

pub fn footprint_for_type(type_id: &str) -> Option<(i64, i64)> {
    match type_id {
        "car" => Some((170, 75)),
        "minibus" => Some((210, 85)),
        "coaster" => Some((250, 95)),
        "long_bus" => Some((290, 100)),
        "double_decker" => Some((330, 110)),
        _ => None,
    }
}

pub fn is_kebab_case(value: &str) -> bool {
    if value.is_empty() {
        return false;
    }
    let mut previous_dash = true;
    for ch in value.chars() {
        let is_lower = ch.is_ascii_lowercase();
        let is_digit = ch.is_ascii_digit();
        if is_lower || is_digit {
            previous_dash = false;
        } else if ch == '-' {
            if previous_dash {
                return false;
            }
            previous_dash = true;
        } else {
            return false;
        }
    }
    !previous_dash
}

fn read_i64(value: &Value, key: &str, ctx: &str, errors: &mut Vec<String>) -> Option<i64> {
    match value.get(key) {
        Some(v) => match json_i64(v) {
            Some(n) => Some(n),
            None => {
                errors.push(format!("{ctx}.{key} must be an integer"));
                None
            }
        },
        None => {
            errors.push(format!("{ctx} missing '{key}'"));
            None
        }
    }
}

fn read_string(value: &Value, key: &str, ctx: &str, errors: &mut Vec<String>) -> Option<String> {
    match value.get(key) {
        Some(Value::String(s)) => Some(s.clone()),
        Some(_) => {
            errors.push(format!("{ctx}.{key} must be a string"));
            None
        }
        None => {
            errors.push(format!("{ctx} missing '{key}'"));
            None
        }
    }
}

fn read_string_array(
    value: &Value,
    key: &str,
    ctx: &str,
    errors: &mut Vec<String>,
) -> Option<Vec<String>> {
    match value.get(key) {
        Some(Value::Array(items)) => {
            let mut out = Vec::with_capacity(items.len());
            for item in items {
                match item {
                    Value::String(s) => out.push(s.clone()),
                    _ => {
                        errors.push(format!("{ctx}.{key} must contain only strings"));
                        return None;
                    }
                }
            }
            Some(out)
        }
        Some(_) => {
            errors.push(format!("{ctx}.{key} must be an array of strings"));
            None
        }
        None => {
            errors.push(format!("{ctx} missing '{key}'"));
            None
        }
    }
}

pub fn validate_level_data(data: &Value, enforce_content_bounds: bool) -> Vec<String> {
    let mut errors = Vec::new();
    if !data.is_object() {
        return vec!["level JSON root must be an object".to_owned()];
    }
    let schema_version = read_i64(data, "schemaVersion", "level", &mut errors);
    if schema_version != Some(2) {
        errors.push(format!(
            "unsupported schemaVersion {:?} (expected 2)",
            schema_version
        ));
    }
    let rules_version = read_i64(data, "rulesVersion", "level", &mut errors);
    if rules_version != Some(2) {
        errors.push(format!(
            "unsupported rulesVersion {:?} (expected 2)",
            rules_version
        ));
    }
    if let Some(id) = read_string(data, "id", "level", &mut errors) {
        if !is_kebab_case(&id) {
            errors.push(format!(
                "level id must be non-empty lowercase kebab-case: '{id}'"
            ));
        }
    }
    if let Some(title) = read_string(data, "title", "level", &mut errors) {
        if title.is_empty() {
            errors.push("level.title must not be empty".to_owned());
        }
    }
    if let Some(tier) = read_string(data, "tier", "level", &mut errors) {
        if !["common", "uncommon", "rare", "epic", "legendary"].contains(&tier.as_str()) {
            errors.push(format!("unknown tier '{tier}'"));
        }
    }

    let colors = read_string_array(data, "colors", "level", &mut errors).unwrap_or_default();
    if let Some(arr) = data.get("colors").and_then(Value::as_array) {
        if arr.is_empty() {
            errors.push("level.colors must not be empty".to_owned());
        }
    }
    let mut seen_colors = BTreeSet::new();
    for color in &colors {
        if !seen_colors.insert(color.clone()) {
            errors.push(format!("duplicate color '{color}' in level.colors"));
        }
    }

    let mut garage_width = 0i64;
    let mut garage_height = 0i64;
    match data.get("garage") {
        Some(Value::Object(garage)) => {
            let gv = Value::Object(garage.clone());
            if let Some(w) = read_i64(&gv, "width", "garage", &mut errors) {
                garage_width = w;
                if w <= 0 {
                    errors.push("garage.width must be a positive integer".to_owned());
                }
            }
            if let Some(h) = read_i64(&gv, "height", "garage", &mut errors) {
                garage_height = h;
                if h <= 0 {
                    errors.push("garage.height must be a positive integer".to_owned());
                }
            }
        }
        Some(_) => errors.push("level.garage must be an object with width and height".to_owned()),
        None => errors.push("level.garage missing".to_owned()),
    }

    let mut pattern: Vec<i64> = Vec::new();
    let mut queues: Vec<Vec<String>> = Vec::new();
    match data.get("feed") {
        Some(Value::Object(feed)) => {
            match feed.get("pattern") {
                Some(Value::Array(items)) => {
                    for item in items {
                        match json_i64(item) {
                            Some(n) => pattern.push(n),
                            None => errors.push("feed.pattern must contain only integers".to_owned()),
                        }
                    }
                    if pattern.is_empty() {
                        errors.push("feed.pattern must not be empty".to_owned());
                    }
                }
                Some(_) => errors.push("feed.pattern must be a non-empty array of integers".to_owned()),
                None => errors.push("feed.pattern missing".to_owned()),
            }
            match feed.get("queues") {
                Some(Value::Array(raw_queues)) => {
                    if raw_queues.is_empty() {
                        errors.push("feed.queues must contain at least one queue".to_owned());
                    }
                    for (qi, raw_q) in raw_queues.iter().enumerate() {
                        match raw_q {
                            Value::Array(items) => {
                                let mut q = Vec::new();
                                for item in items {
                                    match item {
                                        Value::String(s) => q.push(s.clone()),
                                        _ => errors.push(
                                            "feed queues must contain only colour strings".to_owned(),
                                        ),
                                    }
                                }
                                if q.is_empty() {
                                    errors.push("feed queues must be non-empty".to_owned());
                                }
                                queues.push(q);
                            }
                            _ => errors.push(format!(
                                "feed.queues[{qi}] must be an array of colour strings"
                            )),
                        }
                    }
                }
                Some(_) => errors.push("feed.queues must be an array of tourist-colour arrays".to_owned()),
                None => errors.push("feed.queues missing".to_owned()),
            }
        }
        Some(_) => errors.push("level.feed must be an object with pattern and queues".to_owned()),
        None => errors.push("level.feed missing".to_owned()),
    }
    for &idx in &pattern {
        if idx < 0 || idx >= queues.len() as i64 {
            errors.push(format!(
                "feed.pattern index {idx} out of range for {} queues",
                queues.len()
            ));
        }
    }

    let waiting_slots = read_i64(data, "waitingSlots", "level", &mut errors).unwrap_or(1);
    if waiting_slots < 1 {
        errors.push("waitingSlots must be >= 1".to_owned());
    }
    let parking_bays = read_i64(data, "parkingBays", "level", &mut errors).unwrap_or(1);
    if parking_bays < 1 {
        errors.push("parkingBays must be >= 1".to_owned());
    }
    if enforce_content_bounds {
        if waiting_slots < WAITING_SLOTS_MIN || waiting_slots > WAITING_SLOTS_MAX {
            errors.push(format!(
                "waitingSlots {waiting_slots} is outside frozen content bounds {WAITING_SLOTS_MIN}..{WAITING_SLOTS_MAX}"
            ));
        }
        if parking_bays < PARKING_BAYS_MIN || parking_bays > PARKING_BAYS_MAX {
            errors.push(format!(
                "parkingBays {parking_bays} is outside frozen content bounds {PARKING_BAYS_MIN}..{PARKING_BAYS_MAX}"
            ));
        }
    }

    let mut vehicle_ids: Vec<String> = Vec::new();
    let mut vehicle_specs: Vec<(String, String, String, i64, i64, i64, i64, i64, i64, Vec<String>)> =
        Vec::new();
    match data.get("vehicles") {
        Some(Value::Array(raw_vehicles)) => {
            if raw_vehicles.is_empty() {
                errors.push("level.vehicles must not be empty".to_owned());
            }
            if raw_vehicles.len() > 62 {
                errors.push(format!(
                    "level has {} vehicles; at most 62 supported by the bitmask state encoding",
                    raw_vehicles.len()
                ));
            }
            for (vi, raw_v) in raw_vehicles.iter().enumerate() {
                let ctx = format!("vehicles[{vi}]");
                if !raw_v.is_object() {
                    errors.push(format!("{ctx} must be an object"));
                    continue;
                }
                let id = read_string(raw_v, "id", &ctx, &mut errors).unwrap_or_default();
                if id.is_empty() {
                    errors.push(format!("{ctx}.id must be a non-empty string"));
                }
                let type_id = read_string(raw_v, "type", &ctx, &mut errors).unwrap_or_default();
                let color = read_string(raw_v, "color", &ctx, &mut errors).unwrap_or_default();
                let capacity = read_i64(raw_v, "capacity", &ctx, &mut errors).unwrap_or(0);
                if capacity <= 0 {
                    errors.push(format!("{ctx}.capacity must be a positive integer"));
                }
                match capacity_for_type(&type_id) {
                    Some(expected) => {
                        if capacity != expected {
                            errors.push(format!(
                                "{ctx}.capacity {capacity} does not match type '{type_id}' capacity {expected}"
                            ));
                        }
                    }
                    None => errors.push(format!(
                        "{ctx}.type '{type_id}' not found in vehicle type table"
                    )),
                }
                if !seen_colors.contains(&color) {
                    errors.push(format!(
                        "vehicle '{id}' color '{color}' is not listed in level.colors"
                    ));
                }
                let mut pose_x = 0i64;
                let mut pose_y = 0i64;
                let mut pose_angle = 0i64;
                let mut length = 0i64;
                let mut width = 0i64;
                match raw_v.get("pose") {
                    Some(Value::Object(pose)) => {
                        let pv = Value::Object(pose.clone());
                        pose_x = read_i64(&pv, "x", &format!("{ctx}.pose"), &mut errors).unwrap_or(0);
                        pose_y = read_i64(&pv, "y", &format!("{ctx}.pose"), &mut errors).unwrap_or(0);
                        pose_angle =
                            read_i64(&pv, "angle", &format!("{ctx}.pose"), &mut errors).unwrap_or(0);
                        length =
                            read_i64(&pv, "length", &format!("{ctx}.pose"), &mut errors).unwrap_or(0);
                        width = read_i64(&pv, "width", &format!("{ctx}.pose"), &mut errors).unwrap_or(0);
                        if pose_angle < 0 || pose_angle > 359 {
                            errors.push(format!(
                                "{ctx}.pose.angle must be an integer in 0..359"
                            ));
                        }
                        if length <= 0 || width <= 0 {
                            errors.push(format!(
                                "{ctx}.pose length and width must be positive integers"
                            ));
                        }
                    }
                    Some(_) => errors.push(format!(
                        "{ctx}.pose must be an object with x, y, angle, length, width"
                    )),
                    None => errors.push(format!("{ctx}.pose missing")),
                }
                let exit_paths =
                    read_string_array(raw_v, "exitPaths", &ctx, &mut errors).unwrap_or_default();
                vehicle_ids.push(id.clone());
                vehicle_specs.push((
                    id,
                    type_id,
                    color,
                    capacity,
                    pose_x,
                    pose_y,
                    pose_angle,
                    length,
                    width,
                    exit_paths,
                ));
            }
        }
        Some(_) => errors.push("level.vehicles must be an array".to_owned()),
        None => errors.push("level.vehicles missing".to_owned()),
    }

    let mut id_set: HashMap<String, usize> = HashMap::new();
    for (i, id) in vehicle_ids.iter().enumerate() {
        if id_set.insert(id.clone(), i).is_some() {
            errors.push(format!("duplicate vehicle id '{id}'"));
        }
    }
    for (vi, spec) in vehicle_specs.iter().enumerate() {
        let id = &spec.0;
        let mut seen_blockers = BTreeSet::new();
        for bid in &spec.9 {
            if bid == id {
                errors.push(format!("vehicle '{id}' exitPaths references itself"));
            }
            if !seen_blockers.insert(bid.clone()) {
                errors.push(format!("vehicle '{id}' exitPaths has duplicate blocker '{bid}'"));
            }
            if !id_set.contains_key(bid) {
                errors.push(format!(
                    "vehicle '{id}' exitPaths references unknown vehicle '{bid}'"
                ));
            }
        }
        let _ = vi;
    }

    // Parse into Level for canonical feed + geometry checks.
    let level = match Level::from_json(data) {
        Ok(l) => Some(l),
        Err(e) => {
            errors.push(format!("level parse error: {e}"));
            None
        }
    };
    if let Some(level) = level {
        let mut feed_counts: BTreeMap<String, i64> = BTreeMap::new();
        for color in &level.feed_stream {
            *feed_counts.entry(color.clone()).or_insert(0) += 1;
        }
        let mut seats_by_color: BTreeMap<String, i64> = BTreeMap::new();
        let mut total_seats = 0i64;
        for v in &level.vehicles {
            total_seats += v.capacity;
            *seats_by_color.entry(v.color.clone()).or_insert(0) += v.capacity;
            if !seen_colors.contains(&v.color) {
                errors.push(format!(
                    "vehicle '{}' color '{}' is not listed in level.colors",
                    v.id, v.color
                ));
            }
        }
        let total_tourists = level.feed_stream.len() as i64;
        if (waiting_slots as usize) > level.feed_stream.len() {
            errors.push(format!(
                "waitingSlots {waiting_slots} exceeds total tourists {total_tourists}"
            ));
        }
        if total_seats != total_tourists {
            errors.push(format!(
                "sum of vehicle capacities {total_seats} does not equal total tourists {total_tourists}"
            ));
        }
        for color in &level.colors {
            let tourists = feed_counts.get(color).copied().unwrap_or(0);
            let seats = seats_by_color.get(color).copied().unwrap_or(0);
            if tourists == 0 && seats == 0 {
                errors.push(format!(
                    "color '{color}' is listed but used by neither tourists nor vehicles"
                ));
            } else if tourists == 0 {
                errors.push(format!("color '{color}' has vehicles but no tourists"));
            } else if seats == 0 {
                errors.push(format!("color '{color}' has tourists but no vehicles"));
            } else if tourists != seats {
                errors.push(format!(
                    "color '{color}' vehicle capacity {seats} does not equal tourist count {tourists}"
                ));
            }
        }
        for color in feed_counts.keys() {
            if !seen_colors.contains(color) {
                errors.push(format!("tourist color '{color}' is not listed in level.colors"));
            }
        }
        for color in seats_by_color.keys() {
            if !seen_colors.contains(color) {
                errors.push(format!("vehicle color '{color}' is not listed in level.colors"));
            }
        }
        // Geometry: bounds, pairwise non-overlap/touch, exact blockers, peel.
        if garage_width > 0 && garage_height > 0 {
            let gw_fixed = garage_width * geometry::FIXED;
            let gh_fixed = garage_height * geometry::FIXED;
            for v in &level.vehicles {
                if v.length <= 0 || v.width <= 0 {
                    continue;
                }
                if v.pose_angle < 0 || v.pose_angle > 359 {
                    continue;
                }
                let corners = geometry::vehicle_corners_fixed(v);
                let mut outside = false;
                for p in &corners {
                    if p.x < 0 || p.x > gw_fixed || p.y < 0 || p.y > gh_fixed {
                        outside = true;
                        break;
                    }
                }
                if outside {
                    errors.push(format!(
                        "vehicle '{}' footprint lies outside the {}x{} garage",
                        v.id, garage_width, garage_height
                    ));
                }
            }
            for i in 0..level.vehicles.len() {
                let a = &level.vehicles[i];
                if a.length <= 0 || a.width <= 0 || a.pose_angle < 0 || a.pose_angle > 359 {
                    continue;
                }
                let ca = geometry::vehicle_corners_fixed(a);
                for j in (i + 1)..level.vehicles.len() {
                    let b = &level.vehicles[j];
                    if b.length <= 0 || b.width <= 0 || b.pose_angle < 0 || b.pose_angle > 359 {
                        continue;
                    }
                    let cb = geometry::vehicle_corners_fixed(b);
                    if geometry::polygons_intersect_closed(&ca, &cb) {
                        errors.push(format!(
                            "footprints of vehicles '{}' and '{}' overlap or touch",
                            a.id, b.id
                        ));
                    }
                }
            }
            for i in 0..level.vehicles.len() {
                let v = &level.vehicles[i];
                if v.length <= 0
                    || v.width <= 0
                    || v.pose_angle < 0
                    || v.pose_angle > 359
                {
                    continue;
                }
                let listed: BTreeSet<String> = v.exit_paths.iter().cloned().collect();
                let expected_indices = geometry::forward_blocker_indices(&level, i);
                let expected: BTreeSet<String> = expected_indices
                    .iter()
                    .map(|&idx| level.vehicles[idx].id.clone())
                    .collect();
                for bid in &listed {
                    if !expected.contains(bid) {
                        errors.push(format!(
                            "vehicle '{}' exitPaths lists '{}', which does not intersect its forward corridor",
                            v.id, bid
                        ));
                    }
                }
                for eid in &expected {
                    if !listed.contains(eid) {
                        errors.push(format!(
                            "vehicle '{}' exitPaths is missing intersecting blocker '{}'",
                            v.id, eid
                        ));
                    }
                }
            }
        }
        let peel = geometry::peel(&level);
        if !peel.ok {
            let remaining: Vec<String> = peel
                .remaining_indices
                .iter()
                .map(|&i| level.vehicles[i].id.clone())
                .collect();
            errors.push(format!(
                "peeling invariant violated: remaining vehicles after peeling: {}",
                remaining.join(", ")
            ));
        }
        if level.vehicles.is_empty() {
            errors.push("level must contain at least one vehicle".to_owned());
        }
        let initial = rules::initial_state(&level);
        if rules::can_auto_finish(&level, &initial) {
            errors.push(
                "initial state satisfies the auto-finish condition (levels must require at least one player decision)"
                    .to_owned(),
            );
        }
    }
    errors
}
