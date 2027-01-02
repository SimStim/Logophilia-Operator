use crate::level::Level;
use crate::state::{GameState, ParkedVehicle};

#[derive(Clone, Debug)]
pub enum Effect {
    BusDispatched {
        vehicle_id: String,
        vehicle_index: usize,
        bay: i64,
    },
    ApproachPromoted {
        vehicle_id: String,
        vehicle_index: usize,
        bay: i64,
    },
    BusArrived {
        vehicle_id: String,
        vehicle_index: usize,
        color: String,
        capacity: i64,
    },
    WaToBus {
        slot: usize,
        color: String,
        bus_id: String,
        bus_index: usize,
        seat_id: i64,
    },
    FeedToWa {
        slot: usize,
        color: String,
        feed_index: usize,
        source_queue: i64,
    },
    DepartureRequested {
        vehicle_id: String,
        vehicle_index: usize,
        bay: i64,
    },
}

#[derive(Clone, Debug)]
struct BusState {
    color: String,
    capacity: i64,
    onboard: i64,
    arrived: bool,
    dispatched: bool,
    departed: bool,
    bay: i64,
}

#[derive(Clone, Debug)]
struct Seat {
    seat_id: i64,
    color: String,
    bus_index: usize,
    claimed: bool,
}

pub struct BoardingModel<'a> {
    pub level: &'a Level,
    pub waiting_slots: Vec<String>,
    pub feed_cursor: usize,
    pub garage_mask: u64,
    pub parked: Vec<ParkedVehicle>,
    pub approach: Vec<usize>,
    pub action_count: i64,
    seats: Vec<Seat>,
    next_seat_id: i64,
    bus_states: Vec<BusState>,
}

impl<'a> BoardingModel<'a> {
    pub fn from_quiescent_state(level: &'a Level, state: &GameState) -> Self {
        let mut waiting_slots = Vec::with_capacity(state.waiting_slots.len());
        for slot in &state.waiting_slots {
            waiting_slots.push(slot.clone());
        }
        let mut bus_states = Vec::with_capacity(level.vehicles.len());
        for v in level.vehicles.iter() {
            bus_states.push(BusState {
                color: v.color.clone(),
                capacity: v.capacity,
                onboard: 0,
                arrived: false,
                dispatched: false,
                departed: false,
                bay: -1,
            });
        }
        let mut m = BoardingModel {
            level,
            waiting_slots,
            feed_cursor: state.feed_cursor,
            garage_mask: state.garage_mask,
            parked: Vec::new(),
            approach: Vec::new(),
            action_count: state.action_count,
            seats: Vec::new(),
            next_seat_id: 0,
            bus_states,
        };
        let mut parked_indices = vec![false; level.vehicles.len()];
        for raw_p in &state.parked {
            let p = ParkedVehicle::new(raw_p.vehicle_index, raw_p.onboard, raw_p.bay);
            m.parked.push(p.clone());
            parked_indices[p.vehicle_index] = true;
            let st = &mut m.bus_states[p.vehicle_index];
            st.dispatched = true;
            st.arrived = true;
            st.onboard = p.onboard;
            st.bay = p.bay;
            let remaining = std::cmp::max(0, st.capacity - p.onboard);
            let color = st.color.clone();
            for _ in 0..remaining {
                m.seats.push(Seat {
                    seat_id: m.next_seat_id,
                    color: color.clone(),
                    bus_index: p.vehicle_index,
                    claimed: false,
                });
                m.next_seat_id += 1;
            }
        }
        let mut approach_indices = vec![false; level.vehicles.len()];
        for &aidx in &state.approach {
            m.approach.push(aidx);
            approach_indices[aidx] = true;
            let st = &mut m.bus_states[aidx];
            st.dispatched = true;
            st.arrived = false;
            st.departed = false;
            st.bay = -1;
        }
        for i in 0..level.vehicles.len() {
            if (m.garage_mask & (1u64 << i)) != 0 || parked_indices[i] || approach_indices[i] {
                continue;
            }
            let st = &mut m.bus_states[i];
            st.dispatched = true;
            st.arrived = true;
            st.departed = true;
        }
        m
    }

    pub fn dispatch(&mut self, vehicle_index: usize) -> Option<Vec<Effect>> {
        if vehicle_index >= self.level.vehicles.len()
            || (self.garage_mask & (1u64 << vehicle_index)) == 0
        {
            return None;
        }
        self.garage_mask &= !(1u64 << vehicle_index);
        self.action_count += 1;
        let vehicle_id = self.level.vehicles[vehicle_index].id.clone();
        self.bus_states[vehicle_index].dispatched = true;
        self.approach.push(vehicle_index);
        let mut effects = vec![Effect::BusDispatched {
            vehicle_id,
            vehicle_index,
            bay: -1,
        }];
        self.promote_approach(&mut effects);
        let bay = self.bus_states[vehicle_index].bay;
        if let Effect::BusDispatched { bay: b, .. } = &mut effects[0] {
            *b = bay;
        }
        Some(effects)
    }

    fn free_parking_bay(&self) -> Option<usize> {
        let mut occupied = vec![false; self.level.parking_bays];
        for p in &self.parked {
            if p.bay >= 0 {
                let b = p.bay as usize;
                if b < occupied.len() {
                    occupied[b] = true;
                }
            }
        }
        occupied.iter().position(|&o| !o)
    }

    fn promote_approach(&mut self, effects: &mut Vec<Effect>) {
        while !self.approach.is_empty() {
            let Some(bay) = self.free_parking_bay() else {
                return;
            };
            let idx = self.approach.remove(0);
            let vehicle_id = self.level.vehicles[idx].id.clone();
            let st = &mut self.bus_states[idx];
            st.dispatched = true;
            st.arrived = false;
            st.departed = false;
            st.bay = bay as i64;
            self.parked.push(ParkedVehicle::new(idx, 0, bay as i64));
            effects.push(Effect::ApproachPromoted {
                vehicle_id,
                vehicle_index: idx,
                bay: bay as i64,
            });
        }
    }

    pub fn bus_arrived(&mut self, vehicle_index: usize) -> Vec<Effect> {
        let mut effects = Vec::new();
        if vehicle_index >= self.bus_states.len() {
            return effects;
        }
        if self.bus_states[vehicle_index].arrived
            || self.approach.contains(&vehicle_index)
        {
            return effects;
        }
        self.bus_states[vehicle_index].arrived = true;
        let color = self.bus_states[vehicle_index].color.clone();
        let capacity = self.bus_states[vehicle_index].capacity;
        let vehicle_id = self.level.vehicles[vehicle_index].id.clone();
        for _ in 0..capacity {
            self.seats.push(Seat {
                seat_id: self.next_seat_id,
                color: color.clone(),
                bus_index: vehicle_index,
                claimed: false,
            });
            self.next_seat_id += 1;
        }
        effects.push(Effect::BusArrived {
            vehicle_id,
            vehicle_index,
            color,
            capacity,
        });
        self.match_seats_and_waiting(&mut effects);
        effects
    }

    pub fn tourist_reached_wa(&mut self, slot: usize, color: String) -> Vec<Effect> {
        let mut effects = Vec::new();
        if slot >= self.waiting_slots.len() {
            return effects;
        }
        self.waiting_slots[slot] = color;
        self.match_seats_and_waiting(&mut effects);
        effects
    }

    pub fn tourist_reached_bus(&mut self, bus_index: usize) -> Vec<Effect> {
        let mut effects = Vec::new();
        let mut seat_pos: Option<usize> = None;
        for (i, seat) in self.seats.iter().enumerate() {
            if seat.bus_index == bus_index && seat.claimed {
                seat_pos = Some(i);
                break;
            }
        }
        let Some(sp) = seat_pos else { return effects };
        self.seats.remove(sp);
        let onboard = self.bus_states[bus_index].onboard + 1;
        self.bus_states[bus_index].onboard = onboard;
        for p in &mut self.parked {
            if p.vehicle_index == bus_index {
                p.onboard = onboard;
                break;
            }
        }
        if onboard >= self.bus_states[bus_index].capacity {
            self.bus_states[bus_index].departed = true;
            let bay = self.bus_states[bus_index].bay;
            let vehicle_id = self.level.vehicles[bus_index].id.clone();
            if let Some(pos) = self
                .parked
                .iter()
                .position(|p| p.vehicle_index == bus_index)
            {
                self.parked.remove(pos);
            }
            effects.push(Effect::DepartureRequested {
                vehicle_id,
                vehicle_index: bus_index,
                bay,
            });
            self.promote_approach(&mut effects);
        }
        effects
    }

    fn request_feed(&mut self, slot: usize, effects: &mut Vec<Effect>) {
        if self.feed_cursor >= self.level.feed_stream.len() {
            return;
        }
        let feed_index = self.feed_cursor;
        let color = self.level.feed_stream[feed_index].clone();
        let source_queue = if feed_index < self.level.feed_sources.len() {
            self.level.feed_sources[feed_index] as i64
        } else {
            -1
        };
        self.feed_cursor += 1;
        effects.push(Effect::FeedToWa {
            slot,
            color,
            feed_index,
            source_queue,
        });
    }

    fn match_seats_and_waiting(&mut self, effects: &mut Vec<Effect>) {
        let mut matched = true;
        while matched {
            matched = false;
            let mut si = 0;
            while si < self.seats.len() {
                if self.seats[si].claimed {
                    si += 1;
                    continue;
                }
                let color = self.seats[si].color.clone();
                let mut matched_slot: Option<usize> = None;
                for (ws, slot) in self.waiting_slots.iter().enumerate() {
                    if slot == &color {
                        matched_slot = Some(ws);
                        break;
                    }
                }
                if let Some(ws) = matched_slot {
                    self.seats[si].claimed = true;
                    let bus_index = self.seats[si].bus_index;
                    let seat_id = self.seats[si].seat_id;
                    let bus_id = self.level.vehicles[bus_index].id.clone();
                    self.waiting_slots[ws].clear();
                    effects.push(Effect::WaToBus {
                        slot: ws,
                        color,
                        bus_id,
                        bus_index,
                        seat_id,
                    });
                    self.request_feed(ws, effects);
                    matched = true;
                    break;
                }
                si += 1;
            }
        }
    }

    pub fn build_state(&self, outcome: i64) -> GameState {
        GameState {
            waiting_slots: self.waiting_slots.clone(),
            feed_cursor: self.feed_cursor,
            garage_mask: self.garage_mask,
            parked: self.parked.clone(),
            approach: self.approach.clone(),
            outcome,
            action_count: self.action_count,
        }
    }
}
