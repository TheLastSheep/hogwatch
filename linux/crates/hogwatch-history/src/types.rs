use hogwatch_model::{HistoryEventSeverity, HistoryMetricKind, ProcessCategory};
use serde::{Deserialize, Serialize};

use crate::config::process_ranking_score;

/// Sort field for `HistoryStore::top_processes` matching `spec/mcp-tools.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HistoryProcessSort {
    #[default]
    Cpu,
    Memory,
    Disk,
    Network,
    Gpu,
}

impl HistoryProcessSort {
    /// Parses a sort key from MCP / UI strings (`cpu`, `memory`, `disk`, `network`, `gpu`).
    pub fn from_key(key: &str) -> Option<Self> {
        match key.trim().to_ascii_lowercase().as_str() {
            "cpu" => Some(Self::Cpu),
            "memory" | "mem" => Some(Self::Memory),
            "disk" => Some(Self::Disk),
            "network" | "net" => Some(Self::Network),
            "gpu" => Some(Self::Gpu),
            _ => None,
        }
    }

    pub const fn as_key(self) -> &'static str {
        match self {
            Self::Cpu => "cpu",
            Self::Memory => "memory",
            Self::Disk => "disk",
            Self::Network => "network",
            Self::Gpu => "gpu",
        }
    }

    /// Returns a strictly whitelisted SQLite `ORDER BY` expression.
    pub const fn sql_order_expr(self) -> &'static str {
        match self {
            Self::Cpu => "AVG(cpu_percent)",
            Self::Memory => "AVG(memory_bytes)",
            Self::Disk => "AVG(disk_read_bps + disk_write_bps)",
            Self::Network => "AVG(network_bps)",
            Self::Gpu => "AVG(gpu_percent)",
        }
    }
}

/// Returns the contract display name from `spec/history-schema.sql`.
pub const fn metric_display_name(metric: HistoryMetricKind) -> &'static str {
    match metric {
        HistoryMetricKind::Cpu => "CPU Usage",
        HistoryMetricKind::CpuMax => "CPU Peak Core",
        HistoryMetricKind::KernelCpu => "Kernel CPU",
        HistoryMetricKind::CpuTemp => "CPU Temperature",
        HistoryMetricKind::CpuWatts => "CPU Power",
        HistoryMetricKind::MemUsedPct => "Memory Usage (%)",
        HistoryMetricKind::MemUsedBytes => "Memory Used",
        HistoryMetricKind::SwapUsedBytes => "Swap Used",
        HistoryMetricKind::DiskReadBps => "Disk Read",
        HistoryMetricKind::DiskWriteBps => "Disk Write",
        HistoryMetricKind::NetRxBps => "Network Download",
        HistoryMetricKind::NetTxBps => "Network Upload",
        HistoryMetricKind::GpuPct => "GPU Usage",
        HistoryMetricKind::GpuTemp => "GPU Temperature",
        HistoryMetricKind::BatteryPct => "Battery Level",
        HistoryMetricKind::BatteryWatts => "Battery Power",
        HistoryMetricKind::ProcessCount => "Process Count",
        HistoryMetricKind::ThreadCount => "Thread Count",
        HistoryMetricKind::FdCount => "Open File Descriptors",
    }
}

/// Returns the contract unit string from `spec/history-schema.sql`.
pub const fn metric_unit(metric: HistoryMetricKind) -> &'static str {
    match metric {
        HistoryMetricKind::Cpu
        | HistoryMetricKind::CpuMax
        | HistoryMetricKind::KernelCpu
        | HistoryMetricKind::MemUsedPct
        | HistoryMetricKind::GpuPct
        | HistoryMetricKind::BatteryPct => "%",
        HistoryMetricKind::CpuTemp | HistoryMetricKind::GpuTemp => "°C",
        HistoryMetricKind::CpuWatts | HistoryMetricKind::BatteryWatts => "W",
        HistoryMetricKind::MemUsedBytes | HistoryMetricKind::SwapUsedBytes => "bytes",
        HistoryMetricKind::DiskReadBps
        | HistoryMetricKind::DiskWriteBps
        | HistoryMetricKind::NetRxBps
        | HistoryMetricKind::NetTxBps => "B/s",
        HistoryMetricKind::ProcessCount
        | HistoryMetricKind::ThreadCount
        | HistoryMetricKind::FdCount => "count",
    }
}

/// Persisted aggregated frame row matching `history_frames`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryFrameRow {
    pub ts: f64,
    pub cpu: f64,
    pub cpu_max: f64,
    pub kernel_cpu: f64,
    pub cpu_temp: Option<f64>,
    pub cpu_watts: Option<f64>,
    pub mem_used_pct: f64,
    pub mem_used_bytes: u64,
    pub swap_used_bytes: u64,
    pub disk_read_bps: u64,
    pub disk_write_bps: u64,
    pub net_rx_bps: u64,
    pub net_tx_bps: u64,
    pub gpu_pct: Option<f64>,
    pub gpu_temp: Option<f64>,
    pub battery_pct: Option<f64>,
    pub battery_watts: Option<f64>,
    pub process_count: u32,
    pub thread_count: u32,
    pub fd_count: u32,
}

/// Persisted aggregated per-process row matching `history_processes`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryProcessRow {
    pub ts: f64,
    pub pid: u32,
    pub name: String,
    pub display_name: String,
    pub bundle_id: Option<String>,
    pub category: ProcessCategory,
    pub cpu_percent: f64,
    pub memory_bytes: u64,
    pub disk_read_bps: u64,
    pub disk_write_bps: u64,
    pub network_bps: u64,
    pub gpu_percent: f64,
}

impl HistoryProcessRow {
    /// Contract ranking score used to prune top processes per frame.
    pub fn ranking_score(&self) -> f64 {
        process_ranking_score(self.cpu_percent, self.memory_bytes)
    }
}

/// Flushed aggregation batch containing one frame and its top process rows.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryBatch {
    pub frame: HistoryFrameRow,
    pub processes: Vec<HistoryProcessRow>,
}

/// Persisted recording gap row matching `history_gaps`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryGapRow {
    pub id: String,
    pub start_ts: f64,
    pub end_ts: f64,
    pub duration_sec: f64,
    pub reason: String,
}

/// Output from `HistoryAggregator::ingest`.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct IngestOutcome {
    pub flushed: Option<HistoryBatch>,
    pub gap: Option<HistoryGapRow>,
}

/// Per-metric availability and summary statistics returned in `HistoryCatalogSummary`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MetricCoverage {
    pub metric: HistoryMetricKind,
    pub display_name: String,
    pub unit: String,
    pub available: bool,
    pub sample_count: u64,
    pub min_value: Option<f64>,
    pub avg_value: Option<f64>,
    pub max_value: Option<f64>,
}

/// Coverage summary for a time range (`history_catalog`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryCatalogSummary {
    pub from_ts: f64,
    pub to_ts: f64,
    pub frame_count: u64,
    pub process_row_count: u64,
    pub gap_count: u64,
    pub total_gap_seconds: f64,
    pub earliest_ts: Option<f64>,
    pub latest_ts: Option<f64>,
    pub db_size_bytes: Option<u64>,
    pub metrics: Vec<MetricCoverage>,
    pub gaps: Vec<HistoryGapRow>,
}

/// One bucketed min/avg/max datapoint from `history_timeseries`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryTimeseriesBucket {
    pub bucket_ts: f64,
    pub min: f64,
    pub avg: f64,
    pub max: f64,
    pub sample_count: u64,
}

/// Result of `history_timeseries`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryTimeseriesResult {
    pub metric: HistoryMetricKind,
    pub display_name: String,
    pub unit: String,
    pub from_ts: f64,
    pub to_ts: f64,
    pub bucket_seconds: f64,
    pub buckets: Vec<HistoryTimeseriesBucket>,
    pub gaps: Vec<HistoryGapRow>,
}

/// One day-hour bucket from the 30x24 localtime heatmap query.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HourlyHeatmapCell {
    pub day: String,
    pub hour: u8,
    pub avg_cpu: f64,
    pub max_cpu: f64,
    pub avg_mem_pct: f64,
    pub sample_count: u64,
}

/// Aggregated historical resource usage for a process group (`history_top_processes`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TopHistoricalProcess {
    pub name: String,
    pub bundle_id: Option<String>,
    pub category: ProcessCategory,
    pub display_name: String,
    pub avg_cpu_percent: f64,
    pub max_cpu_percent: f64,
    pub avg_memory_bytes: f64,
    pub max_memory_bytes: u64,
    pub avg_disk_bps: f64,
    pub avg_network_bps: f64,
    pub avg_gpu_percent: f64,
    pub sample_count: u64,
}

/// Closest historical frame and top processes near a target timestamp (`history_snapshot_at`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistorySnapshotResult {
    pub target_ts: f64,
    pub tolerance_seconds: f64,
    pub frame: Option<HistoryFrameRow>,
    pub delta_seconds: Option<f64>,
    pub processes: Vec<HistoryProcessRow>,
    pub gap: Option<HistoryGapRow>,
}

/// Detected historical anomaly or spike event (`history_anomalies`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryAnomalyEvent {
    pub ts: f64,
    pub metric: HistoryMetricKind,
    pub severity: HistoryEventSeverity,
    pub value: f64,
    pub baseline_avg: f64,
    pub baseline_stddev: f64,
    pub z_score: Option<f64>,
    pub peak_process: Option<String>,
    pub summary: String,
}

/// Row counts deleted during `HistoryStore::prune`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PruneReport {
    pub frames_deleted: usize,
    pub processes_deleted: usize,
    pub gaps_deleted: usize,
}

/// SQLite WAL settings and table row-count diagnostics.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryStoreDiagnostics {
    pub journal_mode: String,
    pub synchronous: i64,
    pub busy_timeout_ms: i64,
    pub frame_count: u64,
    pub process_row_count: u64,
    pub gap_count: u64,
    pub db_size_bytes: Option<u64>,
}

pub(crate) fn category_to_str(category: ProcessCategory) -> &'static str {
    match category {
        ProcessCategory::Application => "application",
        ProcessCategory::Background => "background",
        ProcessCategory::System => "system",
    }
}

pub(crate) fn category_from_str(raw: &str) -> ProcessCategory {
    match raw.trim().to_ascii_lowercase().as_str() {
        "application" => ProcessCategory::Application,
        "system" => ProcessCategory::System,
        _ => ProcessCategory::Background,
    }
}
