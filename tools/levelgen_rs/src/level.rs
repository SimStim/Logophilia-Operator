use serde_json::Value;
use std::collections::HashMap;

#[derive(Clone, Debug)]
pub struct Vehicle {
    pub id: String,
    pub vehicle_type: String,
    pub color: String,
    pub capacity: i64,
    pub pose_x: i64,
    pub pose_y: i64,
    pub pose_angle: i64,
    pub length: i64,
    pub width: i64,
    pub exit_paths: Vec<String>,
    pub blocker_indices: Vec<usize>,
    pub blocker_mask: u64,
}

#[derive(Clone, Debug)]
pub struct Level {
    pub id: String,
    pub title: String,
    pub tier: String,
    pub colors: Vec<String>,
    pub garage_width: i64,
    pub garage_height: i64,
    pub pattern: Vec<i64>,
    pub queues: Vec<Vec<String>>,
    pub feed_stream: Vec<String>,
    pub feed_sources: Vec<usize>,
    pub waiting_slots_count: usize,
    pub parking_bays: usize,
    pub vehicles: Vec<Vehicle>,
    pub vehicle_index_by_id: HashMap<String, usize>,
    pub all_vehicles_mask: u64,
    pub solver_metadata: Option<Value>,
}

pub fn json_i64(value: &Value) -> Option<i64> {
    match value {
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                Some(i)
            } else {
                n.as_f64().and_then(|f| {
                    if f.is_finite() && f.fract() == 0.0 {
                        Some(f as i64)
                    } else {
                        None
                    }
                })
            }
        }
        _ => None,
    }
}

fn req_i64(value: &Value, key: &str, ctx: &str) -> Result<i64, String> {
    let v = value
        .get(key)
        .ok_or_else(|| format!("missing {ctx}.{key}"))?;
    json_i64(v).ok_or_else(|| format!("{ctx}.{key} must be an integer"))
}

fn req_string(value: &Value, key: &str, ctx: &str) -> Result<String, String> {
    value
        .get(key)
        .and_then(Value::as_str)
        .map(str::to_owned)
        .ok_or_else(|| format!("{ctx}.{key} must be a string"))
}

pub fn build_feed(queues: &[Vec<String>], pattern: &[i64]) -> (Vec<String>, Vec<usize>) {
    let queue_count = queues.len();
    let mut stream = Vec::new();
    let mut sources = Vec::new();
    if queue_count == 0 {
        return (stream, sources);
    }
    let mut heads = vec![0usize; queue_count];
    let remaining: usize = queues.iter().map(Vec::len).sum();
    if remaining == 0 || pattern.is_empty() {
        return (stream, sources);
    }
    let mut pattern_cursor: usize = 0;
    let mut left = remaining;
    while left > 0 {
        let raw_preferred = pattern[pattern_cursor % pattern.len()];
        pattern_cursor += 1;
        let preferred = raw_preferred;
        let mut chosen: Option<usize> = None;
        if preferred >= 0 && (preferred as usize) < queue_count {
            let p = preferred as usize;
            if heads[p] < queues[p].len() {
                chosen = Some(p);
            }
        }
        if chosen.is_none() {
            let mut start = preferred.rem_euclid(queue_count as i64) as usize;
            if start >= queue_count {
                start = 0;
            }
            for offset in 1..=queue_count {
                let idx = (start + offset) % queue_count;
                if heads[idx] < queues[idx].len() {
                    chosen = Some(idx);
                    break;
                }
            }
        }
        let Some(idx) = chosen else { break };
        stream.push(queues[idx][heads[idx]].clone());
        sources.push(idx);
        heads[idx] += 1;
        left -= 1;
    }
    (stream, sources)
}

impl Level {
    pub fn from_json(data: &Value) -> Result<Level, String> {
        if !data.is_object() {
            return Err("level JSON root must be an object".to_owned());
        }
        let id = data
            .get("id")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_owned();
        let title = data
            .get("title")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_owned();
        let tier = data
            .get("tier")
            .and_then(Value::as_str)
            .unwrap_or("common")
            .to_owned();

        let mut colors = Vec::new();
        if let Some(arr) = data.get("colors").and_then(Value::as_array) {
            for c in arr {
                colors.push(c.as_str().ok_or("color must be string")?.to_owned());
            }
        }

        let garage = data.get("garage").ok_or("missing garage")?;
        let garage_width = req_i64(garage, "width", "garage")?;
        let garage_height = req_i64(garage, "height", "garage")?;

        let feed = data.get("feed").ok_or("missing feed")?;
        let mut pattern = Vec::new();
        if let Some(arr) = feed.get("pattern").and_then(Value::as_array) {
            for p in arr {
                pattern.push(json_i64(p).ok_or("feed.pattern must be integer")?);
            }
        }
        let mut queues = Vec::new();
        if let Some(arr) = feed.get("queues").and_then(Value::as_array) {
            for raw_q in arr {
                let qarr = raw_q.as_array().ok_or("feed queue must be array")?;
                let mut q = Vec::with_capacity(qarr.len());
                for c in qarr {
                    q.push(c.as_str().ok_or("feed queue color must be string")?.to_owned());
                }
                queues.push(q);
            }
        }

        let waiting_slots_count = req_i64(data, "waitingSlots", "level")? as usize;
        let parking_bays = req_i64(data, "parkingBays", "level")? as usize;

        let mut vehicles = Vec::new();
        let raw_vehicles = data
            .get("vehicles")
            .and_then(Value::as_array)
            .ok_or("missing vehicles")?;
        for (vi, raw_v) in raw_vehicles.iter().enumerate() {
            let ctx = format!("vehicles[{vi}]");
            let pose = raw_v.get("pose").ok_or_else(|| format!("missing {ctx}.pose"))?;
            let mut exit_paths = Vec::new();
            if let Some(arr) = raw_v.get("exitPaths").and_then(Value::as_array) {
                for b in arr {
                    exit_paths.push(b.as_str().ok_or("exitPaths entry must be string")?.to_owned());
                }
            }
            vehicles.push(Vehicle {
                id: req_string(raw_v, "id", &ctx)?,
                vehicle_type: req_string(raw_v, "type", &ctx)?,
                color: req_string(raw_v, "color", &ctx)?,
                capacity: req_i64(raw_v, "capacity", &ctx)?,
                pose_x: req_i64(pose, "x", &format!("{ctx}.pose"))?,
                pose_y: req_i64(pose, "y", &format!("{ctx}.pose"))?,
                pose_angle: req_i64(pose, "angle", &format!("{ctx}.pose"))?,
                length: req_i64(pose, "length", &format!("{ctx}.pose"))?,
                width: req_i64(pose, "width", &format!("{ctx}.pose"))?,
                exit_paths,
                blocker_indices: Vec::new(),
                blocker_mask: 0,
            });
        }

        let mut vehicle_index_by_id = HashMap::new();
        for (i, v) in vehicles.iter().enumerate() {
            vehicle_index_by_id.insert(v.id.clone(), i);
        }
        let mut all_vehicles_mask: u64 = 0;
        for i in 0..vehicles.len() {
            all_vehicles_mask |= 1u64 << i;
        }
        for v in &mut vehicles {
            let mut mask: u64 = 0;
            for bid in &v.exit_paths {
                if let Some(&idx) = vehicle_index_by_id.get(bid) {
                    v.blocker_indices.push(idx);
                    mask |= 1u64 << idx;
                }
            }
            v.blocker_mask = mask;
        }

        let (feed_stream, feed_sources) = build_feed(&queues, &pattern);
        Ok(Level {
            id,
            title,
            tier,
            colors,
            garage_width,
            garage_height,
            pattern,
            queues,
            feed_stream,
            feed_sources,
            waiting_slots_count,
            parking_bays,
            vehicles,
            vehicle_index_by_id,
            all_vehicles_mask,
            solver_metadata: data.get("solver").cloned(),
        })
    }

    pub fn vehicle_index(&self, vehicle_id: &str) -> Option<usize> {
        self.vehicle_index_by_id.get(vehicle_id).copied()
    }
}
