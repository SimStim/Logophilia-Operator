//! Oriented-garage layout generation for the M2 generator.
//!
//! All geometry goes through the fixed-point `geometry` module so generated
//! layouts match the canonical GDScript semantics. Algorithms:
//! - random (legacy random placement port)
//! - constructive (greedy placement favoring blocker relationships)
//! - backtracking (bounded recursive placement)
//! - repair (random placement plus local repair of blocker cycles)
//! - annealing (local search maximizing layout pressure/depth)

use crate::geometry::{self, Point};
use crate::rng::Rng;
use std::collections::{BTreeSet, HashMap};

#[derive(Clone, Debug)]
pub struct PlacementSpec {
    pub id: String,
    pub length: i64,
    pub width: i64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pose {
    pub x: i64,
    pub y: i64,
    pub angle: i64,
    pub length: i64,
    pub width: i64,
}

#[derive(Clone, Debug)]
pub struct ObjectiveWeights {
    pub max_blocker_depth: i64,
    pub min_dispatches: i64,
    pub blocked_vehicles: i64,
    pub initial_unblocked: i64,
    pub max_blockers: i64,
    pub distinct_angles: i64,
    pub non_cardinal_angles: i64,
}

impl Default for ObjectiveWeights {
    fn default() -> Self {
        Self {
            max_blocker_depth: 40,
            min_dispatches: 25,
            blocked_vehicles: 10,
            initial_unblocked: 10,
            max_blockers: 5,
            distinct_angles: 3,
            non_cardinal_angles: 2,
        }
    }
}

impl ObjectiveWeights {
    pub fn score(&self, q: &LayoutQuality) -> i64 {
        q.max_blocker_depth * self.max_blocker_depth
            + q.min_dispatches_before_all_unblocked * self.min_dispatches
            + q.blocked_vehicles * self.blocked_vehicles
            - q.initial_unblocked * self.initial_unblocked
            + q.max_blockers * self.max_blockers
            + q.distinct_angles * self.distinct_angles
            + q.non_cardinal_angles * self.non_cardinal_angles
    }
}

#[derive(Clone, Debug)]
pub struct LayoutOptions {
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

impl Default for LayoutOptions {
    fn default() -> Self {
        Self {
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

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct LayoutQuality {
    pub distinct_angles: i64,
    pub non_cardinal_angles: i64,
    pub initial_unblocked: i64,
    pub blocked_vehicles: i64,
    pub max_blockers: i64,
    pub max_blocker_depth: i64,
    pub min_dispatches_before_all_unblocked: i64,
}

#[derive(Clone, Debug)]
pub struct LayoutResult {
    pub poses: Vec<Pose>,
    pub blockers: Vec<Vec<usize>>,
    pub quality: LayoutQuality,
    pub algorithm: String,
    pub attempts: usize,
}

#[derive(Clone, Copy, Debug)]
struct BBox {
    min_x: i64,
    min_y: i64,
    max_x: i64,
    max_y: i64,
}

fn bbox_of(poly: &[Point]) -> BBox {
    let mut min_x = i64::MAX;
    let mut min_y = i64::MAX;
    let mut max_x = i64::MIN;
    let mut max_y = i64::MIN;
    for p in poly {
        min_x = min_x.min(p.x);
        min_y = min_y.min(p.y);
        max_x = max_x.max(p.x);
        max_y = max_y.max(p.y);
    }
    BBox {
        min_x,
        min_y,
        max_x,
        max_y,
    }
}

fn bboxes_disjoint(a: BBox, b: BBox) -> bool {
    a.max_x < b.min_x || b.max_x < a.min_x || a.max_y < b.min_y || b.max_y < a.min_y
}

fn polys_intersect_cached(a: &[Point], ab: BBox, b: &[Point], bb: BBox) -> bool {
    if bboxes_disjoint(ab, bb) {
        return false;
    }
    geometry::polygons_intersect_closed(a, b)
}

fn pose_corners(pose: &Pose) -> Vec<Point> {
    geometry::pose_corners_fixed(pose.x, pose.y, pose.angle, pose.length, pose.width)
}

fn check_corners(pose: &Pose, min_clearance: i64) -> Vec<Point> {
    if min_clearance > 0 {
        geometry::pose_corners_fixed(
            pose.x,
            pose.y,
            pose.angle,
            pose.length + min_clearance,
            pose.width + min_clearance,
        )
    } else {
        pose_corners(pose)
    }
}

fn ceil_div(a: i64, b: i64) -> i64 {
    if a >= 0 {
        (a + b - 1) / b
    } else {
        a / b
    }
}

fn floor_div(a: i64, b: i64) -> i64 {
    if a >= 0 {
        a / b
    } else {
        -((-a + b - 1) / b)
    }
}

fn pose_inside(pose: &Pose, gw: i64, gh: i64) -> bool {
    let gw_fixed = gw * geometry::FIXED;
    let gh_fixed = gh * geometry::FIXED;
    for p in pose_corners(pose) {
        if p.x < 0 || p.x > gw_fixed || p.y < 0 || p.y > gh_fixed {
            return false;
        }
    }
    true
}

fn angle_for_mode(rng: &mut Rng, mode: &str) -> i64 {
    match mode {
        "cardinal" => {
            let choices = [0i64, 90, 180, 270];
            choices[rng.choose_index(choices.len())]
        }
        "non_cardinal" => loop {
            let angle = rng.range_i64(0, 359);
            if angle % 90 != 0 {
                return angle;
            }
        },
        _ => rng.range_i64(0, 359),
    }
}

fn sample_pose_inside(
    rng: &mut Rng,
    gw: i64,
    gh: i64,
    length: i64,
    width: i64,
    angle_mode: &str,
) -> Option<Pose> {
    let angle = angle_for_mode(rng, angle_mode);
    let offsets = geometry::pose_corners_fixed(0, 0, angle, length, width);
    let ob = bbox_of(&offsets);
    let x_lo = ceil_div(-ob.min_x, geometry::FIXED).max(0);
    let x_hi = floor_div(gw * geometry::FIXED - ob.max_x, geometry::FIXED).min(gw);
    let y_lo = ceil_div(-ob.min_y, geometry::FIXED).max(0);
    let y_hi = floor_div(gh * geometry::FIXED - ob.max_y, geometry::FIXED).min(gh);
    if x_lo > x_hi || y_lo > y_hi {
        return None;
    }
    Some(Pose {
        x: rng.range_i64(x_lo, x_hi),
        y: rng.range_i64(y_lo, y_hi),
        angle,
        length,
        width,
    })
}

fn compute_blockers(
    _specs: &[PlacementSpec],
    poses: &[Pose],
    gw: i64,
    gh: i64,
) -> Vec<Vec<usize>> {
    let n = poses.len();
    let corners: Vec<Vec<Point>> = poses.iter().map(pose_corners).collect();
    let corner_boxes: Vec<BBox> = corners.iter().map(|p| bbox_of(p)).collect();
    let sweeps: Vec<Vec<Point>> = poses
        .iter()
        .map(|p| {
            geometry::sweep_polygon_for_pose_default(
                gw,
                gh,
                p.x,
                p.y,
                p.angle,
                p.length,
                p.width,
            )
        })
        .collect();
    let sweep_boxes: Vec<BBox> = sweeps.iter().map(|p| bbox_of(p)).collect();
    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        let mut blockers = Vec::new();
        for j in 0..n {
            if i == j {
                continue;
            }
            if polys_intersect_cached(&sweeps[i], sweep_boxes[i], &corners[j], corner_boxes[j]) {
                blockers.push(j);
            }
        }
        out.push(blockers);
    }
    out
}

fn blocker_masks(blockers: &[Vec<usize>]) -> Vec<u64> {
    blockers
        .iter()
        .map(|list| {
            let mut mask = 0u64;
            for &j in list {
                mask |= 1u64 << j;
            }
            mask
        })
        .collect()
}

fn masks_peel_ok(masks: &[u64]) -> bool {
    let n = masks.len();
    if n >= 63 {
        return false;
    }
    let mut remaining = if n == 0 { 0 } else { (1u64 << n) - 1 };
    while remaining != 0 {
        let mut chosen = None;
        let mut bits = remaining;
        while bits != 0 {
            let idx = bits.trailing_zeros() as usize;
            bits &= bits - 1;
            if (masks[idx] & remaining) == 0 {
                chosen = Some(idx);
                break;
            }
        }
        let Some(c) = chosen else {
            return false;
        };
        remaining &= !(1u64 << c);
    }
    true
}

fn peel_remaining_mask(blockers: &[Vec<usize>]) -> u64 {
    let masks = blocker_masks(blockers);
    let n = masks.len();
    if n >= 63 {
        return u64::MAX;
    }
    let mut remaining = if n == 0 { 0 } else { (1u64 << n) - 1 };
    loop {
        let mut chosen = None;
        let mut bits = remaining;
        while bits != 0 {
            let idx = bits.trailing_zeros() as usize;
            bits &= bits - 1;
            if (masks[idx] & remaining) == 0 {
                chosen = Some(idx);
                break;
            }
        }
        let Some(c) = chosen else {
            break;
        };
        remaining &= !(1u64 << c);
    }
    remaining
}

fn max_independent_set(mask: u64, adjacency: &[u64], memo: &mut HashMap<u64, i64>) -> i64 {
    if mask == 0 {
        return 0;
    }
    if let Some(&v) = memo.get(&mask) {
        return v;
    }
    let v = mask.trailing_zeros() as usize;
    let without_v = mask & !(1u64 << v);
    let skip = max_independent_set(without_v, adjacency, memo);
    let take = 1 + max_independent_set(without_v & !adjacency[v], adjacency, memo);
    let result = skip.max(take);
    memo.insert(mask, result);
    result
}

fn blocker_depth(
    blockers: &[Vec<usize>],
    idx: usize,
    memo: &mut [i64],
    visiting: &mut [bool],
) -> i64 {
    if memo[idx] >= 0 {
        return memo[idx];
    }
    if visiting[idx] {
        return 0;
    }
    visiting[idx] = true;
    let mut best = 0;
    for &blocker in &blockers[idx] {
        best = best.max(1 + blocker_depth(blockers, blocker, memo, visiting));
    }
    visiting[idx] = false;
    memo[idx] = best;
    best
}

pub fn compute_quality(blockers: &[Vec<usize>], poses: &[Pose]) -> LayoutQuality {
    let n = poses.len();
    let mut angles = BTreeSet::new();
    let mut non_cardinal = 0i64;
    let mut initial_unblocked = 0i64;
    let mut max_blockers = 0i64;
    let mut adjacency = vec![0u64; n];
    for i in 0..n {
        angles.insert(poses[i].angle);
        if poses[i].angle % 90 != 0 {
            non_cardinal += 1;
        }
        max_blockers = max_blockers.max(blockers[i].len() as i64);
        if blockers[i].is_empty() {
            initial_unblocked += 1;
        }
        for &j in &blockers[i] {
            if j < n {
                adjacency[i] |= 1u64 << j;
                adjacency[j] |= 1u64 << i;
            }
        }
    }
    let mut depth_memo = vec![-1i64; n];
    let mut visiting = vec![false; n];
    let mut max_depth = 0i64;
    for i in 0..n {
        max_depth = max_depth.max(blocker_depth(blockers, i, &mut depth_memo, &mut visiting));
    }
    let mut mis_memo = HashMap::new();
    let all_mask = if n >= 63 { 0 } else { (1u64 << n) - 1 };
    let mis = max_independent_set(all_mask, &adjacency, &mut mis_memo);
    LayoutQuality {
        distinct_angles: angles.len() as i64,
        non_cardinal_angles: non_cardinal,
        initial_unblocked,
        blocked_vehicles: n as i64 - initial_unblocked,
        max_blockers,
        max_blocker_depth: max_depth,
        min_dispatches_before_all_unblocked: n as i64 - mis,
    }
}

fn overlaps_placed(
    check: &[Point],
    check_bbox: BBox,
    placed_checks: &[Vec<Point>],
    placed_boxes: &[BBox],
) -> bool {
    for (prev, prev_box) in placed_checks.iter().zip(placed_boxes.iter()) {
        if polys_intersect_cached(check, check_bbox, prev, *prev_box) {
            return true;
        }
    }
    false
}

fn random_place_once(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    rng: &mut Rng,
    opts: &LayoutOptions,
    check_peel: bool,
) -> Result<Vec<Pose>, String> {
    let n = specs.len();
    let mut poses = Vec::with_capacity(n);
    let mut checks_list: Vec<Vec<Point>> = Vec::with_capacity(n);
    let mut check_boxes: Vec<BBox> = Vec::with_capacity(n);
    for spec in specs {
        let mut placed = false;
        for _ in 0..opts.placement_attempts.max(1) {
            let Some(pose) = sample_pose_inside(
                rng,
                gw,
                gh,
                spec.length,
                spec.width,
                &opts.angle_mode,
            ) else {
                continue;
            };
            if !pose_inside(&pose, gw, gh) {
                continue;
            }
            let check = check_corners(&pose, opts.min_clearance);
            let check_box = bbox_of(&check);
            if overlaps_placed(&check, check_box, &checks_list, &check_boxes) {
                continue;
            }
            poses.push(pose);
            checks_list.push(check);
            check_boxes.push(check_box);
            placed = true;
            break;
        }
        if !placed {
            return Err("placement_failed".to_owned());
        }
    }
    let blockers = compute_blockers(specs, &poses, gw, gh);
    if opts.require_some_blocked && blockers.iter().all(Vec::is_empty) {
        return Err("no_blocked_vehicle".to_owned());
    }
    if check_peel && !masks_peel_ok(&blocker_masks(&blockers)) {
        return Err("peel_failed".to_owned());
    }
    Ok(poses)
}

fn random_layout(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    rng: &mut Rng,
    opts: &LayoutOptions,
) -> Result<(Vec<Pose>, usize), String> {
    let mut last_reason = "attempts_exhausted".to_owned();
    for attempt in 0..opts.max_attempts.max(1) {
        match random_place_once(specs, gw, gh, rng, opts, true) {
            Ok(poses) => return Ok((poses, attempt + 1)),
            Err(reason) => last_reason = reason,
        }
    }
    Err(last_reason)
}

fn ordered_by_area(specs: &[PlacementSpec]) -> Vec<usize> {
    let mut order: Vec<usize> = (0..specs.len()).collect();
    order.sort_by(|&a, &b| {
        let aa = specs[a].length * specs[a].width;
        let ab = specs[b].length * specs[b].width;
        ab.cmp(&aa).then_with(|| a.cmp(&b))
    });
    order
}

fn unorder_poses(order: &[usize], ordered_poses: Vec<Pose>, full_len: usize) -> Vec<Pose> {
    let mut poses = vec![
        Pose {
            x: 0,
            y: 0,
            angle: 0,
            length: 0,
            width: 0,
        };
        full_len
    ];
    for (pos, &original_idx) in order.iter().enumerate() {
        poses[original_idx] = ordered_poses[pos];
    }
    poses
}

struct PartialPlacement {
    poses: Vec<Pose>,
    corners: Vec<Vec<Point>>,
    corner_boxes: Vec<BBox>,
    checks: Vec<Vec<Point>>,
    check_boxes: Vec<BBox>,
    sweeps: Vec<Vec<Point>>,
    sweep_boxes: Vec<BBox>,
    masks: Vec<u64>,
}

impl PartialPlacement {
    fn new() -> Self {
        Self {
            poses: Vec::new(),
            corners: Vec::new(),
            corner_boxes: Vec::new(),
            checks: Vec::new(),
            check_boxes: Vec::new(),
            sweeps: Vec::new(),
            sweep_boxes: Vec::new(),
            masks: Vec::new(),
        }
    }
}

struct CandidateData {
    pose: Pose,
    masks: Vec<u64>,
    score: i64,
    corners: Vec<Point>,
    corner_box: BBox,
    check: Vec<Point>,
    check_box: BBox,
    sweep: Vec<Point>,
    sweep_box: BBox,
}

fn candidate_placement(
    placed: &PartialPlacement,
    pose: Pose,
    gw: i64,
    gh: i64,
    opts: &LayoutOptions,
) -> Option<CandidateData> {
    let check = check_corners(&pose, opts.min_clearance);
    let check_box = bbox_of(&check);
    if overlaps_placed(&check, check_box, &placed.checks, &placed.check_boxes) {
        return None;
    }
    let corners = pose_corners(&pose);
    let corner_box = bbox_of(&corners);
    let sweep = geometry::sweep_polygon_for_pose_default(
        gw,
        gh,
        pose.x,
        pose.y,
        pose.angle,
        pose.length,
        pose.width,
    );
    let sweep_box = bbox_of(&sweep);
    let new_idx = placed.poses.len();
    let mut new_masks = placed.masks.clone();
    new_masks.push(0);
    let mut blocks = 0i64;
    let mut blocked_by = 0i64;
    for j in 0..new_idx {
        if polys_intersect_cached(&sweep, sweep_box, &placed.corners[j], placed.corner_boxes[j]) {
            new_masks[j] |= 1u64 << new_idx;
            blocks += 1;
        }
        if polys_intersect_cached(&placed.sweeps[j], placed.sweep_boxes[j], &corners, corner_box) {
            new_masks[new_idx] |= 1u64 << j;
            blocked_by += 1;
        }
    }
    if !masks_peel_ok(&new_masks) {
        return None;
    }
    let score = blocks * 4 + blocked_by * 3 + blocks + blocked_by;
    Some(CandidateData {
        pose,
        masks: new_masks,
        score,
        corners,
        corner_box,
        check,
        check_box,
        sweep,
        sweep_box,
    })
}

fn constructive_layout(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    rng: &mut Rng,
    opts: &LayoutOptions,
) -> Result<(Vec<Pose>, usize), String> {
    let order = ordered_by_area(specs);
    let ordered_specs: Vec<PlacementSpec> = order.iter().map(|&i| specs[i].clone()).collect();
    let mut last_reason = "attempts_exhausted".to_owned();
    for attempt in 0..opts.max_attempts.max(1) {
        let mut placed = PartialPlacement::new();
        let mut failed = false;
        for spec in &ordered_specs {
            let mut best: Option<CandidateData> = None;
            for _ in 0..opts.placement_attempts.max(1) {
                let Some(pose) = sample_pose_inside(
                    rng,
                    gw,
                    gh,
                    spec.length,
                    spec.width,
                    &opts.angle_mode,
                ) else {
                    continue;
                };
                if !pose_inside(&pose, gw, gh) {
                    continue;
                }
                let Some(cand) = candidate_placement(&placed, pose, gw, gh, opts) else {
                    continue;
                };
                let better = match &best {
                    None => true,
                    Some(prev) => {
                        if cand.score > prev.score {
                            true
                        } else if cand.score == prev.score {
                            rng.chance(1, 2)
                        } else {
                            false
                        }
                    }
                };
                if better {
                    best = Some(cand);
                }
            }
            let Some(cand) = best else {
                failed = true;
                last_reason = "placement_failed".to_owned();
                break;
            };
            placed.poses.push(cand.pose);
            placed.corners.push(cand.corners);
            placed.corner_boxes.push(cand.corner_box);
            placed.checks.push(cand.check);
            placed.check_boxes.push(cand.check_box);
            placed.sweeps.push(cand.sweep);
            placed.sweep_boxes.push(cand.sweep_box);
            placed.masks = cand.masks;
        }
        if failed {
            continue;
        }
        let blockers = compute_blockers(&ordered_specs, &placed.poses, gw, gh);
        if opts.require_some_blocked && blockers.iter().all(Vec::is_empty) {
            last_reason = "no_blocked_vehicle".to_owned();
            continue;
        }
        if !masks_peel_ok(&blocker_masks(&blockers)) {
            last_reason = "peel_failed".to_owned();
            continue;
        }
        return Ok((unorder_poses(&order, placed.poses, specs.len()), attempt + 1));
    }
    Err(last_reason)
}

struct BtCtx<'a> {
    specs: &'a [PlacementSpec],
    gw: i64,
    gh: i64,
    opts: &'a LayoutOptions,
    rng: &'a mut Rng,
    nodes: i64,
}

fn bt_search(ctx: &mut BtCtx, idx: usize, placed: &mut PartialPlacement) -> bool {
    if ctx.nodes <= 0 {
        return false;
    }
    if idx == ctx.specs.len() {
        let blockers = compute_blockers(ctx.specs, &placed.poses, ctx.gw, ctx.gh);
        if ctx.opts.require_some_blocked && blockers.iter().all(Vec::is_empty) {
            return false;
        }
        return masks_peel_ok(&blocker_masks(&blockers));
    }
    let spec = &ctx.specs[idx];
    let candidate_limit = ctx.opts.placement_attempts.min(32).max(1);
    let mut candidates: Vec<CandidateData> = Vec::new();
    let mut tries = 0usize;
    let max_tries = ctx.opts.placement_attempts.max(1) * 4;
    while candidates.len() < candidate_limit && tries < max_tries {
        tries += 1;
        let Some(pose) =
            sample_pose_inside(ctx.rng, ctx.gw, ctx.gh, spec.length, spec.width, &ctx.opts.angle_mode)
        else {
            continue;
        };
        if !pose_inside(&pose, ctx.gw, ctx.gh) {
            continue;
        }
        if let Some(cand) = candidate_placement(placed, pose, ctx.gw, ctx.gh, ctx.opts) {
            candidates.push(cand);
        }
    }
    candidates.sort_by(|a, b| b.score.cmp(&a.score));
    for cand in candidates {
        ctx.nodes -= 1;
        if ctx.nodes <= 0 {
            return false;
        }
        placed.poses.push(cand.pose);
        placed.corners.push(cand.corners);
        placed.corner_boxes.push(cand.corner_box);
        placed.checks.push(cand.check);
        placed.check_boxes.push(cand.check_box);
        placed.sweeps.push(cand.sweep);
        placed.sweep_boxes.push(cand.sweep_box);
        let old_masks = std::mem::replace(&mut placed.masks, cand.masks);
        if bt_search(ctx, idx + 1, placed) {
            return true;
        }
        placed.masks = old_masks;
        placed.poses.pop();
        placed.corners.pop();
        placed.corner_boxes.pop();
        placed.checks.pop();
        placed.check_boxes.pop();
        placed.sweeps.pop();
        placed.sweep_boxes.pop();
    }
    false
}

fn backtracking_layout(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    rng: &mut Rng,
    opts: &LayoutOptions,
) -> Result<(Vec<Pose>, usize), String> {
    let order = ordered_by_area(specs);
    let ordered_specs: Vec<PlacementSpec> = order.iter().map(|&i| specs[i].clone()).collect();
    for attempt in 0..opts.max_attempts.max(1) {
        let mut placed = PartialPlacement::new();
        let mut ctx = BtCtx {
            specs: &ordered_specs,
            gw,
            gh,
            opts,
            rng,
            nodes: opts.backtrack_nodes.max(1) as i64,
        };
        if bt_search(&mut ctx, 0, &mut placed) {
            return Ok((unorder_poses(&order, placed.poses, specs.len()), attempt + 1));
        }
    }
    Err("backtracking_exhausted".to_owned())
}

fn any_blocked(blockers: &[Vec<usize>]) -> bool {
    blockers.iter().any(|b| !b.is_empty())
}

fn repair_layout(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    rng: &mut Rng,
    opts: &LayoutOptions,
) -> Result<(Vec<Pose>, usize), String> {
    let mut last_reason = "attempts_exhausted".to_owned();
    for attempt in 0..opts.max_attempts.max(1) {
        let mut poses = match random_place_once(specs, gw, gh, rng, opts, false) {
            Ok(p) => p,
            Err(reason) => {
                last_reason = reason;
                continue;
            }
        };
        let mut blockers = compute_blockers(specs, &poses, gw, gh);
        let mut remaining = peel_remaining_mask(&blockers);
        let valid_now = |b: &[Vec<usize>], rem: u64| {
            rem == 0 && (!opts.require_some_blocked || any_blocked(b))
        };
        if valid_now(&blockers, remaining) {
            return Ok((poses, attempt + 1));
        }
        let mut accepted = false;
        for _ in 0..opts.repair_iterations {
            if valid_now(&blockers, remaining) {
                accepted = true;
                break;
            }
            let mut cycle_members: Vec<usize> = Vec::new();
            if remaining != 0 {
                let mut bits = remaining;
                while bits != 0 {
                    let idx = bits.trailing_zeros() as usize;
                    bits &= bits - 1;
                    if idx < specs.len() {
                        cycle_members.push(idx);
                    }
                }
            }
            let idx = if cycle_members.is_empty() {
                rng.choose_index(specs.len())
            } else {
                cycle_members[rng.choose_index(cycle_members.len())]
            };
            let mut best_trial: Option<(Vec<Pose>, Vec<Vec<usize>>, u64)> = None;
            for _ in 0..8 {
                let Some(new_pose) = sample_pose_inside(
                    rng,
                    gw,
                    gh,
                    specs[idx].length,
                    specs[idx].width,
                    &opts.angle_mode,
                ) else {
                    continue;
                };
                if !pose_inside(&new_pose, gw, gh) {
                    continue;
                }
                let check = check_corners(&new_pose, opts.min_clearance);
                let check_box = bbox_of(&check);
                let mut overlaps = false;
                for j in 0..specs.len() {
                    if j == idx {
                        continue;
                    }
                    let other_check = check_corners(&poses[j], opts.min_clearance);
                    let other_box = bbox_of(&other_check);
                    if polys_intersect_cached(&check, check_box, &other_check, other_box) {
                        overlaps = true;
                        break;
                    }
                }
                if overlaps {
                    continue;
                }
                let mut trial_poses = poses.clone();
                trial_poses[idx] = new_pose;
                let trial_blockers = compute_blockers(specs, &trial_poses, gw, gh);
                let trial_remaining = peel_remaining_mask(&trial_blockers);
                let trial_valid = valid_now(&trial_blockers, trial_remaining);
                let current_count = remaining.count_ones();
                let trial_count = trial_remaining.count_ones();
                let good = if current_count > 0 {
                    trial_count < current_count
                        || (trial_count == current_count && rng.chance(1, 4))
                } else {
                    trial_valid
                };
                if good {
                    let better = match &best_trial {
                        None => true,
                        Some((_, _, best_rem)) => trial_count < best_rem.count_ones(),
                    };
                    if better {
                        best_trial = Some((trial_poses, trial_blockers, trial_remaining));
                    }
                    if trial_valid {
                        break;
                    }
                }
            }
            if let Some((trial_poses, trial_blockers, trial_remaining)) = best_trial {
                poses = trial_poses;
                blockers = trial_blockers;
                remaining = trial_remaining;
            }
        }
        if valid_now(&blockers, remaining) {
            accepted = true;
        }
        if accepted {
            return Ok((poses, attempt + 1));
        }
        last_reason = "repair_failed".to_owned();
    }
    Err(last_reason)
}

fn annealing_layout(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    rng: &mut Rng,
    opts: &LayoutOptions,
) -> Result<(Vec<Pose>, usize), String> {
    let mut start_attempts = 0usize;
    let mut start_poses: Option<Vec<Pose>> = None;
    let mut last_reason = "attempts_exhausted".to_owned();
    for attempt in 0..opts.max_attempts.max(1) {
        match random_place_once(specs, gw, gh, rng, opts, true) {
            Ok(p) => {
                start_attempts = attempt + 1;
                start_poses = Some(p);
                break;
            }
            Err(reason) => last_reason = reason,
        }
    }
    let Some(mut poses) = start_poses else {
        return Err(last_reason);
    };
    let mut blockers = compute_blockers(specs, &poses, gw, gh);
    let quality = compute_quality(&blockers, &poses);
    let mut current_obj = opts.objective_weights.score(&quality);
    let mut best_poses = poses.clone();
    let mut best_obj = current_obj;
    let iterations = opts.anneal_iterations;
    if iterations == 0 {
        return Ok((best_poses, start_attempts));
    }
    let temp_start = opts.anneal_temperature.max(1);
    for iter in 0..iterations {
        let idx = rng.choose_index(specs.len());
        let Some(new_pose) = sample_pose_inside(
            rng,
            gw,
            gh,
            specs[idx].length,
            specs[idx].width,
            &opts.angle_mode,
        ) else {
            continue;
        };
        if !pose_inside(&new_pose, gw, gh) {
            continue;
        }
        let check = check_corners(&new_pose, opts.min_clearance);
        let check_box = bbox_of(&check);
        let mut overlaps = false;
        for j in 0..specs.len() {
            if j == idx {
                continue;
            }
            let other_check = check_corners(&poses[j], opts.min_clearance);
            let other_box = bbox_of(&other_check);
            if polys_intersect_cached(&check, check_box, &other_check, other_box) {
                overlaps = true;
                break;
            }
        }
        if overlaps {
            continue;
        }
        let mut trial_poses = poses.clone();
        trial_poses[idx] = new_pose;
        let trial_blockers = compute_blockers(specs, &trial_poses, gw, gh);
        if opts.require_some_blocked && trial_blockers.iter().all(Vec::is_empty) {
            continue;
        }
        if !masks_peel_ok(&blocker_masks(&trial_blockers)) {
            continue;
        }
        let trial_quality = compute_quality(&trial_blockers, &trial_poses);
        let trial_obj = opts.objective_weights.score(&trial_quality);
        let delta = trial_obj - current_obj;
        let accept = if delta >= 0 {
            true
        } else {
            let remaining = (iterations - iter).max(1) as i64;
            let temp = (temp_start * remaining / iterations as i64).max(1);
            let penalty = (-delta).min(i64::MAX / 2);
            rng.chance(temp as u64, (temp + penalty) as u64)
        };
        if accept {
            poses = trial_poses;
            blockers = trial_blockers;
            current_obj = trial_obj;
            if trial_obj > best_obj {
                best_obj = trial_obj;
                best_poses = poses.clone();
            }
        }
    }
    let _ = blockers;
    Ok((best_poses, start_attempts))
}

fn with_quality(
    specs: &[PlacementSpec],
    poses: Vec<Pose>,
    gw: i64,
    gh: i64,
    algorithm: &str,
    attempts: usize,
) -> LayoutResult {
    let blockers = compute_blockers(specs, &poses, gw, gh);
    let quality = compute_quality(&blockers, &poses);
    LayoutResult {
        poses,
        blockers,
        quality,
        algorithm: algorithm.to_owned(),
        attempts,
    }
}

pub fn generate_layout(
    specs: &[PlacementSpec],
    gw: i64,
    gh: i64,
    algorithm: &str,
    rng: &mut Rng,
    opts: &LayoutOptions,
) -> Result<LayoutResult, String> {
    if specs.is_empty() {
        return Err("no_vehicles".to_owned());
    }
    if specs.len() > 62 {
        return Err("too_many_vehicles".to_owned());
    }
    if gw <= 0 || gh <= 0 {
        return Err("invalid_garage".to_owned());
    }
    match algorithm {
        "random" => {
            let (poses, attempts) = random_layout(specs, gw, gh, rng, opts)?;
            Ok(with_quality(specs, poses, gw, gh, algorithm, attempts))
        }
        "constructive" => {
            let (poses, attempts) = constructive_layout(specs, gw, gh, rng, opts)?;
            Ok(with_quality(specs, poses, gw, gh, algorithm, attempts))
        }
        "backtracking" => {
            let (poses, attempts) = backtracking_layout(specs, gw, gh, rng, opts)?;
            Ok(with_quality(specs, poses, gw, gh, algorithm, attempts))
        }
        "repair" => {
            let (poses, attempts) = repair_layout(specs, gw, gh, rng, opts)?;
            Ok(with_quality(specs, poses, gw, gh, algorithm, attempts))
        }
        "annealing" => {
            let (poses, attempts) = annealing_layout(specs, gw, gh, rng, opts)?;
            Ok(with_quality(specs, poses, gw, gh, algorithm, attempts))
        }
        other => Err(format!("unknown_layout_algorithm:{other}")),
    }
}
