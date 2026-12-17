use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};

use directories::BaseDirs;
use rusqlite::{params, Connection};

use crate::config::{clamp_u64_to_i64, HistoryConfig};
use crate::error::HistoryError;
use crate::types::{
    category_to_str, HistoryBatch, HistoryGapRow, HistoryStoreDiagnostics, IngestOutcome,
    PruneReport,
};

const INIT_PRAGMAS_SQL: &str = "
PRAGMA journal_mode=WAL;
PRAGMA synchronous=NORMAL;
PRAGMA busy_timeout=5000;
";

const SCHEMA_SQL: &str = "
CREATE TABLE IF NOT EXISTS history_frames (
    ts REAL PRIMARY KEY,
    cpu REAL NOT NULL,
    cpu_max REAL NOT NULL,
    kernel_cpu REAL NOT NULL,
    cpu_temp REAL,
    cpu_watts REAL,
    mem_used_pct REAL NOT NULL,
    mem_used_bytes INTEGER NOT NULL,
    swap_used_bytes INTEGER NOT NULL,
    disk_read_bps INTEGER NOT NULL,
    disk_write_bps INTEGER NOT NULL,
    net_rx_bps INTEGER NOT NULL,
    net_tx_bps INTEGER NOT NULL,
    gpu_pct REAL,
    gpu_temp REAL,
    battery_pct REAL,
    battery_watts REAL,
    process_count INTEGER NOT NULL,
    thread_count INTEGER NOT NULL,
    fd_count INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS history_processes (
    ts REAL NOT NULL,
    pid INTEGER NOT NULL,
    name TEXT NOT NULL,
    display_name TEXT NOT NULL,
    bundle_id TEXT,
    category TEXT NOT NULL,
    cpu_percent REAL NOT NULL,
    memory_bytes INTEGER NOT NULL,
    disk_read_bps INTEGER NOT NULL,
    disk_write_bps INTEGER NOT NULL,
    network_bps INTEGER NOT NULL,
    gpu_percent REAL NOT NULL,
    PRIMARY KEY (ts, pid)
);

CREATE INDEX IF NOT EXISTS idx_history_processes_ts ON history_processes(ts);

CREATE TABLE IF NOT EXISTS history_gaps (
    id TEXT PRIMARY KEY,
    start_ts REAL NOT NULL,
    end_ts REAL NOT NULL,
    duration_sec REAL NOT NULL,
    reason TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_history_gaps_range ON history_gaps(start_ts, end_ts);
";

pub(crate) struct StoreInner {
    pub(crate) conn: Connection,
    pub(crate) config: HistoryConfig,
    pub(crate) path: Option<PathBuf>,
}

/// Thread-safe SQLite WAL history store.
#[derive(Clone)]
pub struct HistoryStore {
    inner: Arc<Mutex<StoreInner>>,
}

impl std::fmt::Debug for HistoryStore {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let path = self.inner.lock().ok().and_then(|g| g.path.clone());
        f.debug_struct("HistoryStore").field("path", &path).finish()
    }
}

impl HistoryStore {
    /// Resolves `%LOCALAPPDATA%\HogWatch\history.sqlite` on Windows
    /// or `~/Library/Application Support/HogWatch/history.sqlite` on macOS.
    pub fn default_path() -> Result<PathBuf, HistoryError> {
        let base = BaseDirs::new().ok_or(HistoryError::NoDefaultDataDir)?;
        Ok(base
            .data_local_dir()
            .join("HogWatch")
            .join("history.sqlite"))
    }

    /// Opens or creates the store at [`Self::default_path`].
    pub fn open_default() -> Result<Self, HistoryError> {
        Self::open(Self::default_path()?)
    }

    /// Opens or creates a file-backed SQLite WAL store with default config.
    pub fn open(path: impl AsRef<Path>) -> Result<Self, HistoryError> {
        Self::open_with_config(path, HistoryConfig::default())
    }

    /// Opens or creates a file-backed SQLite WAL store with custom config.
    pub fn open_with_config(
        path: impl AsRef<Path>,
        config: HistoryConfig,
    ) -> Result<Self, HistoryError> {
        let path_buf = path.as_ref().to_path_buf();
        if let Some(parent) = path_buf.parent().filter(|p| !p.as_os_str().is_empty()) {
            fs::create_dir_all(parent)?;
        }
        let conn = Connection::open(&path_buf)?;
        init_connection(&conn)?;
        Ok(Self {
            inner: Arc::new(Mutex::new(StoreInner {
                conn,
                config: config.sanitized(),
                path: Some(path_buf),
            })),
        })
    }

    /// Opens an in-memory SQLite store (for tests) with default config.
    pub fn open_in_memory() -> Result<Self, HistoryError> {
        Self::open_in_memory_with_config(HistoryConfig::default())
    }

    /// Opens an in-memory SQLite store (for tests) with custom config.
    pub fn open_in_memory_with_config(config: HistoryConfig) -> Result<Self, HistoryError> {
        let conn = Connection::open_in_memory()?;
        init_connection(&conn)?;
        Ok(Self {
            inner: Arc::new(Mutex::new(StoreInner {
                conn,
                config: config.sanitized(),
                path: None,
            })),
        })
    }

    pub(crate) fn lock_inner(&self) -> Result<MutexGuard<'_, StoreInner>, HistoryError> {
        self.inner.lock().map_err(|_| HistoryError::LockPoisoned)
    }

    pub fn config(&self) -> Result<HistoryConfig, HistoryError> {
        Ok(self.lock_inner()?.config.clone())
    }

    pub fn set_config(&self, config: HistoryConfig) -> Result<(), HistoryError> {
        self.lock_inner()?.config = config.sanitized();
        Ok(())
    }

    pub fn path(&self) -> Result<Option<PathBuf>, HistoryError> {
        Ok(self.lock_inner()?.path.clone())
    }

    /// Persists one aggregated frame and its top processes in a `BEGIN IMMEDIATE TRANSACTION`.
    pub fn record_batch(&self, batch: &HistoryBatch) -> Result<(), HistoryError> {
        validate_finite(batch.frame.ts, "frame.ts")?;
        let guard = self.lock_inner()?;
        with_immediate_tx(&guard.conn, |conn| insert_batch_in_tx(conn, batch))
    }

    /// Persists multiple aggregated batches in a single `BEGIN IMMEDIATE TRANSACTION`.
    pub fn record_batches(&self, batches: &[HistoryBatch]) -> Result<(), HistoryError> {
        if batches.is_empty() {
            return Ok(());
        }
        for batch in batches {
            validate_finite(batch.frame.ts, "frame.ts")?;
        }
        let guard = self.lock_inner()?;
        with_immediate_tx(&guard.conn, |conn| {
            for batch in batches {
                insert_batch_in_tx(conn, batch)?;
            }
            Ok(())
        })
    }

    /// Persists a detected sleep/inactivity gap in a `BEGIN IMMEDIATE TRANSACTION`.
    pub fn record_gap(&self, gap: &HistoryGapRow) -> Result<(), HistoryError> {
        validate_finite(gap.start_ts, "gap.start_ts")?;
        validate_finite(gap.end_ts, "gap.end_ts")?;
        validate_finite(gap.duration_sec, "gap.duration_sec")?;
        let guard = self.lock_inner()?;
        with_immediate_tx(&guard.conn, |conn| insert_gap_in_tx(conn, gap))
    }

    /// Persists any flushed batch and/or gap from `HistoryAggregator::ingest`.
    pub fn record_outcome(&self, outcome: &IngestOutcome) -> Result<(), HistoryError> {
        if outcome.flushed.is_none() && outcome.gap.is_none() {
            return Ok(());
        }
        if let Some(batch) = &outcome.flushed {
            validate_finite(batch.frame.ts, "frame.ts")?;
        }
        if let Some(gap) = &outcome.gap {
            validate_finite(gap.start_ts, "gap.start_ts")?;
            validate_finite(gap.end_ts, "gap.end_ts")?;
            validate_finite(gap.duration_sec, "gap.duration_sec")?;
        }
        let guard = self.lock_inner()?;
        with_immediate_tx(&guard.conn, |conn| {
            if let Some(batch) = &outcome.flushed {
                insert_batch_in_tx(conn, batch)?;
            }
            if let Some(gap) = &outcome.gap {
                insert_gap_in_tx(conn, gap)?;
            }
            Ok(())
        })
    }

    /// Deletes frames, process samples, and gaps older than `retention_days` relative
    /// to `now_ts`, then runs `PRAGMA wal_checkpoint(PASSIVE);`.
    pub fn prune(&self, now_ts: f64) -> Result<PruneReport, HistoryError> {
        validate_finite(now_ts, "now_ts")?;
        let guard = self.lock_inner()?;
        let cutoff = now_ts - guard.config.retention_seconds();
        let report = with_immediate_tx(&guard.conn, |conn| {
            let processes_deleted = conn.execute(
                "DELETE FROM history_processes WHERE ts < ?1;",
                params![cutoff],
            )?;
            let frames_deleted =
                conn.execute("DELETE FROM history_frames WHERE ts < ?1;", params![cutoff])?;
            let gaps_deleted = conn.execute(
                "DELETE FROM history_gaps WHERE end_ts < ?1;",
                params![cutoff],
            )?;
            Ok(PruneReport {
                frames_deleted,
                processes_deleted,
                gaps_deleted,
            })
        })?;
        guard
            .conn
            .execute_batch("PRAGMA wal_checkpoint(PASSIVE);")?;
        Ok(report)
    }

    /// Clears all persisted history tables and runs `PRAGMA wal_checkpoint(TRUNCATE); VACUUM;`.
    pub fn clear_all(&self) -> Result<(), HistoryError> {
        let guard = self.lock_inner()?;
        with_immediate_tx(&guard.conn, |conn| {
            conn.execute("DELETE FROM history_processes;", [])?;
            conn.execute("DELETE FROM history_frames;", [])?;
            conn.execute("DELETE FROM history_gaps;", [])?;
            Ok(())
        })?;
        guard
            .conn
            .execute_batch("PRAGMA wal_checkpoint(TRUNCATE); VACUUM;")?;
        Ok(())
    }

    /// Returns active SQLite WAL PRAGMA configuration, table row counts, and DB file size.
    pub fn diagnostics(&self) -> Result<HistoryStoreDiagnostics, HistoryError> {
        let guard = self.lock_inner()?;
        let journal_mode: String = guard
            .conn
            .query_row("PRAGMA journal_mode;", [], |r| r.get(0))?;
        let synchronous: i64 = guard
            .conn
            .query_row("PRAGMA synchronous;", [], |r| r.get(0))?;
        let busy_timeout_ms: i64 = guard
            .conn
            .query_row("PRAGMA busy_timeout;", [], |r| r.get(0))?;
        let frame_count: i64 =
            guard
                .conn
                .query_row("SELECT COUNT(*) FROM history_frames;", [], |r| r.get(0))?;
        let process_row_count: i64 =
            guard
                .conn
                .query_row("SELECT COUNT(*) FROM history_processes;", [], |r| r.get(0))?;
        let gap_count: i64 =
            guard
                .conn
                .query_row("SELECT COUNT(*) FROM history_gaps;", [], |r| r.get(0))?;
        let db_size_bytes = guard
            .path
            .as_deref()
            .and_then(|p| fs::metadata(p).ok().map(|m| m.len()));

        Ok(HistoryStoreDiagnostics {
            journal_mode,
            synchronous,
            busy_timeout_ms,
            frame_count: frame_count.max(0) as u64,
            process_row_count: process_row_count.max(0) as u64,
            gap_count: gap_count.max(0) as u64,
            db_size_bytes,
        })
    }
}

fn init_connection(conn: &Connection) -> Result<(), HistoryError> {
    conn.execute_batch(INIT_PRAGMAS_SQL)?;
    conn.execute_batch(SCHEMA_SQL)?;
    Ok(())
}

fn with_immediate_tx<T>(
    conn: &Connection,
    f: impl FnOnce(&Connection) -> Result<T, HistoryError>,
) -> Result<T, HistoryError> {
    conn.execute_batch("BEGIN IMMEDIATE TRANSACTION;")?;
    match f(conn) {
        Ok(value) => {
            conn.execute_batch("COMMIT;")?;
            Ok(value)
        }
        Err(err) => {
            let _ = conn.execute_batch("ROLLBACK;");
            Err(err)
        }
    }
}

fn insert_batch_in_tx(conn: &Connection, batch: &HistoryBatch) -> Result<(), HistoryError> {
    let f = &batch.frame;
    let mut frame_stmt = conn.prepare_cached(
        "INSERT OR REPLACE INTO history_frames (
            ts, cpu, cpu_max, kernel_cpu, cpu_temp, cpu_watts,
            mem_used_pct, mem_used_bytes, swap_used_bytes,
            disk_read_bps, disk_write_bps, net_rx_bps, net_tx_bps,
            gpu_pct, gpu_temp, battery_pct, battery_watts,
            process_count, thread_count, fd_count
        ) VALUES (
            ?1, ?2, ?3, ?4, ?5, ?6,
            ?7, ?8, ?9,
            ?10, ?11, ?12, ?13,
            ?14, ?15, ?16, ?17,
            ?18, ?19, ?20
        );",
    )?;
    frame_stmt.execute(params![
        f.ts,
        f.cpu,
        f.cpu_max,
        f.kernel_cpu,
        f.cpu_temp,
        f.cpu_watts,
        f.mem_used_pct,
        clamp_u64_to_i64(f.mem_used_bytes),
        clamp_u64_to_i64(f.swap_used_bytes),
        clamp_u64_to_i64(f.disk_read_bps),
        clamp_u64_to_i64(f.disk_write_bps),
        clamp_u64_to_i64(f.net_rx_bps),
        clamp_u64_to_i64(f.net_tx_bps),
        f.gpu_pct,
        f.gpu_temp,
        f.battery_pct,
        f.battery_watts,
        i64::from(f.process_count),
        i64::from(f.thread_count),
        i64::from(f.fd_count),
    ])?;

    let mut del_stmt = conn.prepare_cached("DELETE FROM history_processes WHERE ts = ?1;")?;
    del_stmt.execute(params![f.ts])?;

    let mut proc_stmt = conn.prepare_cached(
        "INSERT OR REPLACE INTO history_processes (
            ts, pid, name, display_name, bundle_id, category,
            cpu_percent, memory_bytes, disk_read_bps, disk_write_bps,
            network_bps, gpu_percent
        ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12);",
    )?;
    for p in &batch.processes {
        proc_stmt.execute(params![
            f.ts,
            i64::from(p.pid),
            p.name,
            p.display_name,
            p.bundle_id,
            category_to_str(p.category),
            p.cpu_percent,
            clamp_u64_to_i64(p.memory_bytes),
            clamp_u64_to_i64(p.disk_read_bps),
            clamp_u64_to_i64(p.disk_write_bps),
            clamp_u64_to_i64(p.network_bps),
            p.gpu_percent,
        ])?;
    }
    Ok(())
}

fn insert_gap_in_tx(conn: &Connection, gap: &HistoryGapRow) -> Result<(), HistoryError> {
    let mut stmt = conn.prepare_cached(
        "INSERT OR REPLACE INTO history_gaps (id, start_ts, end_ts, duration_sec, reason)
         VALUES (?1, ?2, ?3, ?4, ?5);",
    )?;
    stmt.execute(params![
        gap.id,
        gap.start_ts,
        gap.end_ts,
        gap.duration_sec,
        gap.reason,
    ])?;
    Ok(())
}

pub(crate) fn validate_finite(ts: f64, label: &str) -> Result<(), HistoryError> {
    if ts.is_finite() {
        Ok(())
    } else {
        Err(HistoryError::InvalidTimestamp(format!(
            "{label} must be finite (got {ts})"
        )))
    }
}
