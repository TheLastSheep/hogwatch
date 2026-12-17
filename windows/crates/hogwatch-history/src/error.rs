use thiserror::Error;

/// Errors returned by `hogwatch-history` storage and query operations.
#[derive(Debug, Error)]
pub enum HistoryError {
    #[error("SQLite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("Invalid timestamp: {0}")]
    InvalidTimestamp(String),
    #[error("Invalid metric key: {0}")]
    InvalidMetric(String),
    #[error("Invalid process sort field: {0}")]
    InvalidSort(String),
    #[error("History store mutex poisoned")]
    LockPoisoned,
    #[error("Unable to resolve local application data directory")]
    NoDefaultDataDir,
}
