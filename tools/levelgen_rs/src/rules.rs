use crate::boarding::{BoardingModel, Effect};
use crate::geometry;
use crate::level::Level;
use crate::state::{GameState, OUTCOME_ONGOING};
use std::collections::VecDeque;

pub fn initial_state(level: &Level) -> GameState {
    let w = level.waiting_slots_count;
    let mut waiting_slots = Vec::with_capacity(w);
    for i in 0..w {
        if i < level.feed_stream.len() {
            waiting_slots.push(level.feed_stream[i].clone());
        } else {
            waiting_slots.push(String::new());
        }
    }
    let cursor = std::cmp::min(w, level.feed_stream.len());
    GameState {
        waiting_slots,
        feed_cursor: cursor,
        garage_mask: level.all_vehicles_mask,
        parked: Vec::new(),
        approach: Vec::new(),
        outcome: OUTCOME_ONGOING,
        action_count: 0,
    }
}

pub fn is_unblocked_index(level: &Level, state: &GameState, vehicle_index: usize) -> bool {
    if vehicle_index >= level.vehicles.len() {
        return false;
    }
    if (state.garage_mask & (1u64 << vehicle_index)) == 0 {
        return false;
    }
    geometry::is_unblocked_in_mask(level, state.garage_mask, vehicle_index)
}

pub fn legal_vehicle_indices_structural(level: &Level, state: &GameState) -> Vec<usize> {
    let mut out = Vec::new();
    for idx in 0..level.vehicles.len() {
        if (state.garage_mask & (1u64 << idx)) == 0 {
            continue;
        }
        if geometry::is_unblocked_in_mask(level, state.garage_mask, idx) {
            out.push(idx);
        }
    }
    out
}

fn popcount(mask: u64, bit_count: usize) -> usize {
    let mut total = 0usize;
    for i in 0..bit_count {
        if (mask & (1u64 << i)) != 0 {
            total += 1;
        }
    }
    total
}

pub fn can_auto_finish(level: &Level, state: &GameState) -> bool {
    if state.is_won() {
        return false;
    }
    if state.garage_mask == 0 {
        return false;
    }
    if !state.approach.is_empty() {
        return false;
    }
    let free_bays = level.parking_bays as i64 - state.parked.len() as i64;
    if free_bays < 0 {
        return false;
    }
    let garage_count = popcount(state.garage_mask, level.vehicles.len());
    if free_bays < garage_count as i64 {
        return false;
    }
    for idx in 0..level.vehicles.len() {
        if (state.garage_mask & (1u64 << idx)) == 0 {
            continue;
        }
        if !geometry::is_unblocked_in_mask(level, state.garage_mask, idx) {
            return false;
        }
    }
    true
}

pub fn canonical_key(level: &Level, state: &GameState) -> String {
    // `level` is currently only used for parity with the GDScript signature;
    // the key itself is derived entirely from the state snapshot.
    let _ = level;
    let mut key = format!("g{}|f{}|w", state.garage_mask, state.feed_cursor);
    for slot in &state.waiting_slots {
        key.push_str(&slot.chars().count().to_string());
        key.push(':');
        key.push_str(slot);
    }
    key.push_str("|p");
    for p in &state.parked {
        key.push_str(&p.vehicle_index.to_string());
        key.push(':');
        key.push_str(&p.onboard.to_string());
        key.push(';');
    }
    key.push_str("|a");
    for a in &state.approach {
        key.push_str(&a.to_string());
        key.push(';');
    }
    key
}

pub fn dispatch_fast(level: &Level, state: &GameState, vehicle_index: usize) -> Option<GameState> {
    let mut model = BoardingModel::from_quiescent_state(level, state);
    let mut pending: VecDeque<Effect> = model.dispatch(vehicle_index)?.into();
    let mut guard: usize = 0;
    while let Some(eff) = pending.pop_front() {
        guard += 1;
        if guard > 100_000 {
            return None;
        }
        match eff {
            Effect::BusDispatched { .. } => {}
            Effect::ApproachPromoted { vehicle_index, .. } => {
                let fx = model.bus_arrived(vehicle_index);
                pending.extend(fx);
            }
            Effect::BusArrived { .. } => {}
            Effect::WaToBus { bus_index, .. } => {
                let fx = model.tourist_reached_bus(bus_index);
                pending.extend(fx);
            }
            Effect::FeedToWa { slot, color, .. } => {
                let fx = model.tourist_reached_wa(slot, color);
                pending.extend(fx);
            }
            Effect::DepartureRequested { .. } => {}
        }
    }
    Some(model.build_state(state.outcome))
}

pub fn auto_finish(level: &Level, state: &GameState) -> Option<GameState> {
    if !can_auto_finish(level, state) {
        return None;
    }
    let mut remaining_indices = Vec::new();
    for idx in 0..level.vehicles.len() {
        if (state.garage_mask & (1u64 << idx)) != 0 {
            remaining_indices.push(idx);
        }
    }
    let mut current = state.clone();
    for idx in remaining_indices {
        current = dispatch_fast(level, &current, idx)?;
    }
    if !current.is_won() {
        return None;
    }
    current.outcome = crate::state::OUTCOME_WIN;
    Some(current)
}
