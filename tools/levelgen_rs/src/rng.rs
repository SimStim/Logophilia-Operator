//! Small deterministic worker-local RNG (SplitMix64).
//!
//! Every generator job owns its own RNG instance seeded from the job's
//! explicit seed. There is no global RNG state, so parallel scheduling can
//! never affect generated content.

#[derive(Clone, Debug)]
pub struct Rng {
    state: u64,
}

impl Rng {
    pub fn new(seed: u64) -> Self {
        Self { state: seed }
    }

    pub fn from_i64(seed: i64) -> Self {
        Self::new(seed as u64)
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }

    pub fn next_u32(&mut self) -> u32 {
        (self.next_u64() >> 32) as u32
    }

    /// Uniform integer in `[lo, hi_exclusive)`. Returns `lo` for empty range.
    pub fn range_u64(&mut self, lo: u64, hi_exclusive: u64) -> u64 {
        if hi_exclusive <= lo {
            return lo;
        }
        let span = hi_exclusive - lo;
        // Rejection-free unbiased enough for our small ranges; use modulo.
        lo + (self.next_u64() % span)
    }

    /// Inclusive integer range `[lo, hi]`, safe for negative values.
    pub fn range_i64(&mut self, lo: i64, hi: i64) -> i64 {
        if hi <= lo {
            return lo;
        }
        let span = (hi as i128 - lo as i128 + 1) as u128;
        let value = ((self.next_u64() as u128) % span) as i128;
        (lo as i128 + value) as i64
    }

    pub fn range_usize(&mut self, lo: usize, hi_inclusive: usize) -> usize {
        if hi_inclusive <= lo {
            return lo;
        }
        self.range_i64(lo as i64, hi_inclusive as i64) as usize
    }

    pub fn chance(&mut self, numerator: u64, denominator: u64) -> bool {
        if denominator == 0 {
            return false;
        }
        self.next_u64() % denominator < numerator
    }

    pub fn shuffle<T>(&mut self, items: &mut [T]) {
        if items.len() < 2 {
            return;
        }
        for i in (1..items.len()).rev() {
            let j = self.range_usize(0, i);
            items.swap(i, j);
        }
    }

    pub fn choose_index(&mut self, len: usize) -> usize {
        if len == 0 {
            return 0;
        }
        self.range_usize(0, len - 1)
    }

    pub fn choose_weighted(&mut self, weights: &[u64]) -> Option<usize> {
        let total: u128 = weights.iter().map(|&w| w as u128).sum();
        if total == 0 {
            return None;
        }
        let mut pick = (self.next_u64() as u128) % total;
        for (i, &w) in weights.iter().enumerate() {
            let w = w as u128;
            if pick < w {
                return Some(i);
            }
            pick -= w;
        }
        weights.iter().rposition(|&w| w > 0)
    }

    pub fn derive(&mut self) -> Rng {
        Rng::new(self.next_u64())
    }
}
