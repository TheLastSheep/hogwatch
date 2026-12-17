//! HogWatch SQLite WAL history store, 5s aggregator, gap tracker, and query engine.

pub mod aggregator;
mod anomalies;
pub mod config;
pub mod error;
mod queries;
pub mod store;
pub mod types;

pub use aggregator::HistoryAggregator;
pub use config::{
    clamp_u64_to_i64, process_ranking_score, HistoryConfig, DEFAULT_AGGREGATION_INTERVAL_SECONDS,
    DEFAULT_GAP_REASON, DEFAULT_GAP_THRESHOLD_SECONDS, DEFAULT_MAX_TOP_PROCESSES_PER_FRAME,
    DEFAULT_RETENTION_DAYS, MAX_RETENTION_DAYS, MIN_AGGREGATION_INTERVAL_SECONDS,
    MIN_GAP_THRESHOLD_SECONDS, MIN_MAX_TOP_PROCESSES_PER_FRAME, MIN_RETENTION_DAYS,
    PRUNE_INTERVAL_SECONDS,
};
pub use error::HistoryError;
pub use hogwatch_model::{HistoryEventSeverity, HistoryMetricKind, ProcessCategory};
pub use store::HistoryStore;
pub use types::{
    metric_display_name, metric_unit, HistoryAnomalyEvent, HistoryBatch, HistoryCatalogSummary,
    HistoryFrameRow, HistoryGapRow, HistoryProcessRow, HistoryProcessSort, HistorySnapshotResult,
    HistoryStoreDiagnostics, HistoryTimeseriesBucket, HistoryTimeseriesResult, HourlyHeatmapCell,
    IngestOutcome, MetricCoverage, PruneReport, TopHistoricalProcess,
};
