-- HogWatch SQLite WAL History Schema & Query Contract
--
-- Storage paths:
--   macOS:   ~/Library/Application Support/HogWatch/history.sqlite
--   Windows: %LOCALAPPDATA%\HogWatch\history.sqlite
--
-- Operational defaults & invariants:
--   aggregationIntervalSeconds = 5.0  (clamped >= 1.0)
--   gapThresholdSeconds        = 25.0 (clamped >= 5.0; default reason: 'Sleep or App Inactive')
--   retentionDays              = 30   (clamped 1..365; hourly prune every 3600s)
--   maxTopProcessesPerFrame    = 20   (clamped >= 5)
--
-- Frame & process aggregation rules:
--   1. Process ranking score: cpu_percent * 10.0 + (memory_bytes / 104857600.0)
--      where 104857600 bytes = 100 MiB adds 1.0 score point.
--   2. When flushing pending frames (default 5s window):
--      - ts = latest sample timestamp in the batch (Unix epoch seconds, REAL).
--      - cpu, kernel_cpu, mem_used_pct, mem_used_bytes, swap_used_bytes,
--        disk_read_bps, disk_write_bps, net_rx_bps, net_tx_bps = arithmetic mean.
--      - cpu_max = MAX(cpu_max) across the batch.
--      - process_count, thread_count, fd_count = rounded arithmetic mean.
--      - Optional sensors (cpu_temp, cpu_watts, gpu_pct, gpu_temp, battery_pct, battery_watts):
--        arithmetic mean over non-NULL samples; NULL if all samples are NULL.
--   3. Per-process aggregation within a flush batch (grouped by pid):
--      - cpu_percent, disk_read_bps, disk_write_bps, network_bps, gpu_percent = arithmetic mean.
--      - memory_bytes = MAX(memory_bytes) in the batch.
--      - Keep top `maxTopProcessesPerFrame` ranked by the score above.
--   4. Unsigned 64-bit byte/rate counters MUST be clamped to INT64_MAX (9223372036854775807)
--      before binding to SQLite 64-bit signed INTEGER columns.
--   5. Transactions & maintenance:
--      - Wrap all frame/process batch writes and prune deletes in `BEGIN IMMEDIATE TRANSACTION;` ... `COMMIT;`.
--      - Run `PRAGMA wal_checkpoint(PASSIVE);` after periodic `prune`.
--      - Run `PRAGMA wal_checkpoint(TRUNCATE); VACUUM;` after `clearAll`.

PRAGMA journal_mode=WAL;
PRAGMA synchronous=NORMAL;
PRAGMA busy_timeout=5000;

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

-- =============================================================================
-- Metric Key Mapping (19 HistoryMetricKind values)
-- =============================================================================
--   metric key     | SQL column      | Display Name           | Unit
--   ---------------+-----------------+------------------------+-------
--   cpu            | cpu             | CPU Usage              | %
--   cpuMax         | cpu_max         | CPU Peak Core          | %
--   kernelCpu      | kernel_cpu      | Kernel CPU             | %
--   cpuTemp        | cpu_temp        | CPU Temperature        | °C
--   cpuWatts       | cpu_watts       | CPU Power              | W
--   memUsedPct     | mem_used_pct    | Memory Usage (%)       | %
--   memUsedBytes   | mem_used_bytes  | Memory Used            | bytes
--   swapUsedBytes  | swap_used_bytes | Swap Used              | bytes
--   diskReadBps    | disk_read_bps   | Disk Read              | B/s
--   diskWriteBps   | disk_write_bps  | Disk Write             | B/s
--   netRxBps       | net_rx_bps      | Network Download       | B/s
--   netTxBps       | net_tx_bps      | Network Upload         | B/s
--   gpuPct         | gpu_pct         | GPU Usage              | %
--   gpuTemp        | gpu_temp        | GPU Temperature        | °C
--   batteryPct     | battery_pct     | Battery Level          | %
--   batteryWatts   | battery_watts   | Battery Power          | W
--   processCount   | process_count   | Process Count          | count
--   threadCount    | thread_count    | Thread Count           | count
--   fdCount        | fd_count        | Open File Descriptors  | count

-- =============================================================================
-- Reference Query 1: Bucketed Time Series (history_timeseries)
--   Bind ?1 = start_ts (REAL), ?2 = end_ts (REAL),
--        ?3 = bucket_seconds = MAX(5.0, (end_ts - start_ts) / MAX(1, target_buckets))
--   Substitute validated whitelist `<col>` from HistoryMetricKind mapping above.
-- =============================================================================
-- SELECT
--     MIN(ts) AS bucket_ts,
--     MIN(<col>),
--     AVG(<col>),
--     MAX(<col>),
--     COUNT(<col>)
-- FROM history_frames
-- WHERE ts >= ?1 AND ts <= ?2 AND <col> IS NOT NULL
-- GROUP BY CAST((ts - ?1) / ?3 AS INTEGER)
-- ORDER BY bucket_ts ASC;

-- =============================================================================
-- Reference Query 2: 30x24 Hourly Load Heatmap
--   Bind ?1 = start_day_ts (local midnight UTC epoch), ?2 = end_ts
-- =============================================================================
-- SELECT
--     strftime('%Y-%m-%d', ts, 'unixepoch', 'localtime') AS day_str,
--     CAST(strftime('%H', ts, 'unixepoch', 'localtime') AS INTEGER) AS hour_num,
--     AVG(cpu),
--     MAX(cpu),
--     AVG(mem_used_pct),
--     COUNT(*)
-- FROM history_frames
-- WHERE ts >= ?1 AND ts <= ?2
-- GROUP BY day_str, hour_num
-- ORDER BY day_str ASC, hour_num ASC;

-- =============================================================================
-- Reference Query 3: Top Historical Processes (history_top_processes)
--   Bind ?1 = start_ts, ?2 = end_ts, ?3 = limit (clamped 1..100)
-- =============================================================================
-- SELECT
--     name,
--     bundle_id,
--     category,
--     MAX(display_name),
--     AVG(cpu_percent),
--     MAX(cpu_percent),
--     AVG(memory_bytes),
--     MAX(memory_bytes),
--     AVG(disk_read_bps + disk_write_bps),
--     AVG(network_bps),
--     AVG(gpu_percent),
--     COUNT(*)
-- FROM history_processes
-- WHERE ts >= ?1 AND ts <= ?2
-- GROUP BY name, COALESCE(bundle_id, '')
-- ORDER BY <validated_sort_expr> DESC
-- LIMIT ?3;
