use crate::level::Level;
use crate::trig::{self, TRIG_SCALE};

pub const FIXED: i64 = 64;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Point {
    pub x: i64,
    pub y: i64,
}

impl Point {
    pub fn new(x: i64, y: i64) -> Self {
        Self { x, y }
    }
}

pub fn round_div(num: i64, den: i64) -> i64 {
    if den == 0 {
        return 0;
    }
    if num >= 0 {
        (num + den / 2) / den
    } else {
        -((-num + den / 2) / den)
    }
}

pub fn heading_fixed(angle: i64) -> Point {
    Point::new(trig::cos_fp(angle), trig::sin_fp(angle))
}

pub fn pose_corners_fixed(
    pose_x: i64,
    pose_y: i64,
    pose_angle: i64,
    length: i64,
    width: i64,
) -> Vec<Point> {
    let c = trig::cos_fp(pose_angle);
    let s = trig::sin_fp(pose_angle);
    let cx = pose_x * FIXED;
    let cy = pose_y * FIXED;
    let den = 2 * TRIG_SCALE;
    let local_pairs = [(length, width), (length, -width), (-length, -width), (-length, width)];
    let mut corners = Vec::with_capacity(4);
    for (lx2, ly2) in local_pairs {
        let ox = round_div((lx2 * c - ly2 * s) * FIXED, den);
        let oy = round_div((lx2 * s + ly2 * c) * FIXED, den);
        corners.push(Point::new(cx + ox, cy + oy));
    }
    corners
}

pub fn vehicle_corners_fixed(v: &crate::level::Vehicle) -> Vec<Point> {
    pose_corners_fixed(v.pose_x, v.pose_y, v.pose_angle, v.length, v.width)
}

fn project_polygon(poly: &[Point], axis: Point) -> (i64, i64) {
    let ax = axis.x;
    let ay = axis.y;
    let first = poly[0];
    let mut min_v = first.x * ax + first.y * ay;
    let mut max_v = min_v;
    for p in poly.iter().skip(1) {
        let val = p.x * ax + p.y * ay;
        if val < min_v {
            min_v = val;
        }
        if val > max_v {
            max_v = val;
        }
    }
    (min_v, max_v)
}

fn edge_axes(poly: &[Point]) -> Vec<Point> {
    let n = poly.len();
    let mut axes = Vec::with_capacity(n);
    for i in 0..n {
        let a = poly[i];
        let b = poly[(i + 1) % n];
        let ex = b.x - a.x;
        let ey = b.y - a.y;
        if ex == 0 && ey == 0 {
            continue;
        }
        axes.push(Point::new(-ey, ex));
    }
    axes
}

pub fn polygons_intersect_closed(poly_a: &[Point], poly_b: &[Point]) -> bool {
    if poly_a.is_empty() || poly_b.is_empty() {
        return false;
    }
    let mut axes = edge_axes(poly_a);
    axes.extend(edge_axes(poly_b));
    for axis in axes {
        let (amin, amax) = project_polygon(poly_a, axis);
        let (bmin, bmax) = project_polygon(poly_b, axis);
        if amax < bmin || bmax < amin {
            return false;
        }
    }
    true
}

pub fn polygons_overlap_positive(poly_a: &[Point], poly_b: &[Point]) -> bool {
    if poly_a.is_empty() || poly_b.is_empty() {
        return false;
    }
    let mut axes = edge_axes(poly_a);
    axes.extend(edge_axes(poly_b));
    for axis in axes {
        let (amin, amax) = project_polygon(poly_a, axis);
        let (bmin, bmax) = project_polygon(poly_b, axis);
        if amax <= bmin || bmax <= amin {
            return false;
        }
    }
    true
}

pub fn translate_polygon(poly: &[Point], dx_fixed: i64, dy_fixed: i64) -> Vec<Point> {
    poly.iter()
        .map(|p| Point::new(p.x + dx_fixed, p.y + dy_fixed))
        .collect()
}

fn cross(o: Point, a: Point, b: Point) -> i64 {
    (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
}

fn sort_points(points: &[Point]) -> Vec<Point> {
    let mut sorted = points.to_vec();
    for i in 1..sorted.len() {
        let key = sorted[i];
        let mut j = i as isize - 1;
        while j >= 0 {
            let cur = sorted[j as usize];
            if cur.x < key.x || (cur.x == key.x && cur.y <= key.y) {
                break;
            }
            sorted[(j + 1) as usize] = cur;
            j -= 1;
        }
        sorted[(j + 1) as usize] = key;
    }
    sorted
}

pub fn convex_hull(points: &[Point]) -> Vec<Point> {
    let sorted = sort_points(points);
    let mut unique: Vec<Point> = Vec::new();
    for p in sorted {
        if unique.last().copied() != Some(p) {
            unique.push(p);
        }
    }
    if unique.len() <= 2 {
        return unique;
    }
    let mut lower: Vec<Point> = Vec::new();
    for &p in &unique {
        while lower.len() >= 2
            && cross(lower[lower.len() - 2], lower[lower.len() - 1], p) <= 0
        {
            lower.pop();
        }
        lower.push(p);
    }
    let mut upper: Vec<Point> = Vec::new();
    for &p in unique.iter().rev() {
        while upper.len() >= 2
            && cross(upper[upper.len() - 2], upper[upper.len() - 1], p) <= 0
        {
            upper.pop();
        }
        upper.push(p);
    }
    lower.pop();
    upper.pop();
    let mut hull = lower;
    hull.extend(upper);
    hull
}

fn far_distance_design_dims(garage_width: i64, garage_height: i64, length: i64, width: i64) -> i64 {
    garage_width + garage_height + length + width + 16
}

fn far_distance_design(level: &Level, v: &crate::level::Vehicle) -> i64 {
    far_distance_design_dims(level.garage_width, level.garage_height, v.length, v.width)
}

fn translation_fixed_for_distance(angle: i64, distance_design: i64) -> Point {
    let c = trig::cos_fp(angle);
    let s = trig::sin_fp(angle);
    let dist_fixed = distance_design * FIXED;
    Point::new(
        round_div(c * dist_fixed, TRIG_SCALE),
        round_div(s * dist_fixed, TRIG_SCALE),
    )
}

pub fn sweep_polygon_for_pose(
    garage_width: i64,
    garage_height: i64,
    pose_x: i64,
    pose_y: i64,
    pose_angle: i64,
    length: i64,
    width: i64,
    distance_design: i64,
) -> Vec<Point> {
    let corners = pose_corners_fixed(pose_x, pose_y, pose_angle, length, width);
    let dist = if distance_design >= 0 {
        distance_design
    } else {
        far_distance_design_dims(garage_width, garage_height, length, width)
    };
    let trans = translation_fixed_for_distance(pose_angle, dist);
    let moved = translate_polygon(&corners, trans.x, trans.y);
    let mut all_points = corners;
    all_points.extend(moved);
    convex_hull(&all_points)
}

pub fn sweep_polygon_for_pose_default(
    garage_width: i64,
    garage_height: i64,
    pose_x: i64,
    pose_y: i64,
    pose_angle: i64,
    length: i64,
    width: i64,
) -> Vec<Point> {
    sweep_polygon_for_pose(
        garage_width,
        garage_height,
        pose_x,
        pose_y,
        pose_angle,
        length,
        width,
        -1,
    )
}

pub fn sweep_polygon(level: &Level, vehicle_index: usize, distance_design: i64) -> Vec<Point> {
    let v = &level.vehicles[vehicle_index];
    sweep_polygon_for_pose(
        level.garage_width,
        level.garage_height,
        v.pose_x,
        v.pose_y,
        v.pose_angle,
        v.length,
        v.width,
        distance_design,
    )
}

pub fn forward_blocker_indices(level: &Level, vehicle_index: usize) -> Vec<usize> {
    let mut out = Vec::new();
    let sweep = sweep_polygon(level, vehicle_index, -1);
    for j in 0..level.vehicles.len() {
        if j == vehicle_index {
            continue;
        }
        let corners = vehicle_corners_fixed(&level.vehicles[j]);
        if polygons_intersect_closed(&sweep, &corners) {
            out.push(j);
        }
    }
    out
}

pub fn forward_blocker_ids(level: &Level, vehicle_index: usize) -> Vec<String> {
    forward_blocker_indices(level, vehicle_index)
        .into_iter()
        .map(|i| level.vehicles[i].id.clone())
        .collect()
}

pub fn expected_exit_paths(level: &Level) -> Vec<Vec<String>> {
    (0..level.vehicles.len())
        .map(|i| forward_blocker_ids(level, i))
        .collect()
}

pub fn is_unblocked_in_mask(level: &Level, garage_mask: u64, vehicle_index: usize) -> bool {
    let v = &level.vehicles[vehicle_index];
    (v.blocker_mask & garage_mask) == 0
}

pub struct PeelResult {
    pub ok: bool,
    pub remaining_mask: u64,
    pub remaining_indices: Vec<usize>,
    pub removal_order: Vec<usize>,
}

pub fn peel(level: &Level) -> PeelResult {
    let mut remaining = level.all_vehicles_mask;
    let mut removed_order = Vec::new();
    let count = level.vehicles.len();
    while remaining != 0 {
        let mut chosen: Option<usize> = None;
        for i in 0..count {
            if (remaining & (1u64 << i)) == 0 {
                continue;
            }
            let v = &level.vehicles[i];
            if (v.blocker_mask & remaining) == 0 {
                chosen = Some(i);
                break;
            }
        }
        let Some(c) = chosen else { break };
        remaining &= !(1u64 << c);
        removed_order.push(c);
    }
    let mut remaining_indices = Vec::new();
    for i in 0..count {
        if (remaining & (1u64 << i)) != 0 {
            remaining_indices.push(i);
        }
    }
    PeelResult {
        ok: remaining == 0,
        remaining_mask: remaining,
        remaining_indices,
        removal_order: removed_order,
    }
}

fn collides_by(
    distance_fixed: i64,
    corners: &[Point],
    blocker_corners: &[Point],
    cos_fp: i64,
    sin_fp: i64,
) -> bool {
    let dx = round_div(cos_fp * distance_fixed, TRIG_SCALE);
    let dy = round_div(sin_fp * distance_fixed, TRIG_SCALE);
    let moved = translate_polygon(corners, dx, dy);
    let mut all_points = corners.to_vec();
    all_points.extend(moved);
    let hull = convex_hull(&all_points);
    polygons_intersect_closed(&hull, blocker_corners)
}

pub fn contact_distance_fixed(level: &Level, vehicle_index: usize, blocker_index: usize) -> i64 {
    let v = &level.vehicles[vehicle_index];
    let b = &level.vehicles[blocker_index];
    let corners = vehicle_corners_fixed(v);
    let blocker_corners = vehicle_corners_fixed(b);
    let far_design = far_distance_design(level, v);
    let far_fixed = far_design * FIXED;
    let cos_fp = trig::cos_fp(v.pose_angle);
    let sin_fp = trig::sin_fp(v.pose_angle);
    let mut hi = far_fixed;
    let mut lo: i64 = 0;
    if !collides_by(hi, &corners, &blocker_corners, cos_fp, sin_fp) {
        return -1;
    }
    while lo < hi {
        let mid = (lo + hi) / 2;
        if collides_by(mid, &corners, &blocker_corners, cos_fp, sin_fp) {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    hi
}

pub struct NearestBlocker {
    pub blocker_index: usize,
    pub blocker_id: String,
    pub distance_fixed: i64,
    pub angle: i64,
}

pub fn nearest_blocker(level: &Level, garage_mask: u64, vehicle_index: usize) -> Option<NearestBlocker> {
    let v = &level.vehicles[vehicle_index];
    let mut best_index: Option<usize> = None;
    let mut best_dist: i64 = 2_147_483_647;
    for &bidx in &v.blocker_indices {
        if (garage_mask & (1u64 << bidx)) == 0 {
            continue;
        }
        let dist = contact_distance_fixed(level, vehicle_index, bidx);
        if dist < 0 {
            continue;
        }
        if best_index.is_none() || dist < best_dist || (dist == best_dist && bidx < best_index.unwrap()) {
            best_index = Some(bidx);
            best_dist = dist;
        }
    }
    best_index.map(|i| NearestBlocker {
        blocker_index: i,
        blocker_id: level.vehicles[i].id.clone(),
        distance_fixed: best_dist,
        angle: v.pose_angle,
    })
}
