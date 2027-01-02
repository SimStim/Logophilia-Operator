#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParkedVehicle {
    pub vehicle_index: usize,
    pub onboard: i64,
    pub bay: i64,
}

impl ParkedVehicle {
    pub fn new(vehicle_index: usize, onboard: i64, bay: i64) -> Self {
        Self {
            vehicle_index,
            onboard,
            bay,
        }
    }
}

pub const OUTCOME_ONGOING: i64 = 0;
pub const OUTCOME_WIN: i64 = 1;
pub const OUTCOME_AUTO_FINISH: i64 = 2;
pub const OUTCOME_DEADLOCK_LOSS: i64 = 3;
pub const OUTCOME_DOOMED_LOSS: i64 = 4;

#[derive(Clone, Debug)]
pub struct GameState {
    pub waiting_slots: Vec<String>,
    pub feed_cursor: usize,
    pub garage_mask: u64,
    pub parked: Vec<ParkedVehicle>,
    pub approach: Vec<usize>,
    pub outcome: i64,
    pub action_count: i64,
}

impl GameState {
    pub fn is_won(&self) -> bool {
        self.garage_mask == 0 && self.parked.is_empty() && self.approach.is_empty()
    }
}
