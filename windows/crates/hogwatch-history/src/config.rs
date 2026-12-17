use serde::{Deserialize, Serialize};

pub const DEFAULT_AGGREGATION_INTERVAL_SECONDS: f64 = 5.0;
pub const MIN_AGGREGATION_INTERVAL_SECONDS: f64 = 1.0;

pub const DEFAULT_GAP_THRESHOLD_SECONDS: f64 = 25.0;
pub const MIN_GAP_THRESHOLD_SECONDS: f64 = 5.0;

pub const DEFAULT_RETENTION_DAYS: u32 = 30;
pub const MIN_RETENTION_DAYS: u32 = 1;
pub const MAX_RETENTION_DAYS: u32 = 365;

pub const DEFAULT_MAX_TOP_PROCESSES_PER_FRAME: usize = 20;
pub const MIN_MAX_TOP_PROCESSES_PER_FRAME: usize = 5;

pub const DEFAULT_GAP_REASON: &str = "Sleep or App Inactive";
pub const PRUNE_INTERVAL_SECONDS: f64 = 3600.0;

const BYTES_PER_100_MIB: f64 = 104_857_600.0;

/// Operational settings for history aggregation, gap tracking, and retention.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct HistoryConfig {
    pub aggregation_interval_seconds: f64,
    pub gap_threshold_seconds: f64,
    pub retention_days: u32,
    pub max_top_processes_per_frame: usize,
}

impl Default for HistoryConfig {
    fn default() -> Self {
        Self {
            aggregation_interval_seconds: DEFAULT_AGGREGATION_INTERVAL_SECONDS,
            gap_threshold_seconds: DEFAULT_GAP_THRESHOLD_SECONDS,
            retention_days: DEFAULT_RETENTION_DAYS,
            max_top_processes_per_frame: DEFAULT_MAX_TOP_PROCESSES_PER_FRAME,
        }
    }
}

impl HistoryConfig {
    /// Returns a copy with every field clamped to contract invariants.
    pub fn sanitized(&self) -> Self {
        Self {
            aggregation_interval_seconds: clamp_min_finite(
                self.aggregation_interval_seconds,
                MIN_AGGREGATION_INTERVAL_SECONDS,
                DEFAULT_AGGREGATION_INTERVAL_SECONDS,
            ),
            gap_threshold_seconds: clamp_min_finite(
                self.gap_threshold_seconds,
                MIN_GAP_THRESHOLD_SECONDS,
                DEFAULT_GAP_THRESHOLD_SECONDS,
            ),
            retention_days: self
                .retention_days
                .clamp(MIN_RETENTION_DAYS, MAX_RETENTION_DAYS),
            max_top_processes_per_frame: self
                .max_top_processes_per_frame
                .max(MIN_MAX_TOP_PROCESSES_PER_FRAME),
        }
    }

    /// Clamps all fields in place to contract invariants.
    pub fn sanitize(&mut self) {
        *self = self.sanitized();
    }

    /// Retention duration in seconds (`retention_days * 86_400`).
    pub fn retention_seconds(&self) -> f64 {
        f64::from(
            self.retention_days
                .clamp(MIN_RETENTION_DAYS, MAX_RETENTION_DAYS),
        ) * 86_400.0
    }
}

/// Clamps an unsigned 64-bit counter to `i64::MAX` before binding to SQLite `INTEGER`.
pub const fn clamp_u64_to_i64(value: u64) -> i64 {
    let max = i64::MAX as u64;
    if value > max {
        i64::MAX
    } else {
        value as i64
    }
}

/// Computes the contract process ranking score:
/// `cpu_percent * 10.0 + (memory_bytes as f64 / 104_857_600.0)`.
pub fn process_ranking_score(cpu_percent: f64, memory_bytes: u64) -> f64 {
    let safe_cpu = if cpu_percent.is_finite() {
        cpu_percent
    } else {
        0.0
    };
    safe_cpu * 10.0 + (memory_bytes as f64 / BYTES_PER_100_MIB)
}

fn clamp_min_finite(value: f64, min: f64, fallback: f64) -> f64 {
    if value.is_finite() {
        value.max(min)
    } else {
        fallback
    }
}
