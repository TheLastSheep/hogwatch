import Foundation
import SQLite3

internal enum HistorySchema {
    static let migrationSQL = """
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
    """

    static func decodeFrameRow(_ stmt: OpaquePointer) -> HistoryFrame {
        func optDouble(_ idx: Int32) -> Double? {
            sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, idx)
        }
        return HistoryFrame(
            timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0)),
            cpu: sqlite3_column_double(stmt, 1),
            cpuMax: sqlite3_column_double(stmt, 2),
            kernelCpu: sqlite3_column_double(stmt, 3),
            cpuTemp: optDouble(4),
            cpuWatts: optDouble(5),
            memUsedPct: sqlite3_column_double(stmt, 6),
            memUsedBytes: UInt64(bitPattern: sqlite3_column_int64(stmt, 7)),
            swapUsedBytes: UInt64(bitPattern: sqlite3_column_int64(stmt, 8)),
            diskReadBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 9)),
            diskWriteBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 10)),
            netRxBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 11)),
            netTxBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 12)),
            gpuPct: optDouble(13),
            gpuTemp: optDouble(14),
            batteryPct: optDouble(15),
            batteryWatts: optDouble(16),
            processCount: Int(sqlite3_column_int(stmt, 17)),
            threadCount: Int(sqlite3_column_int(stmt, 18)),
            fdCount: Int(sqlite3_column_int(stmt, 19))
        )
    }

    static func columnString(_ stmt: OpaquePointer, _ idx: Int32) -> String {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, idx) else {
            return ""
        }
        return String(cString: ptr)
    }

    static func optionalColumnString(_ stmt: OpaquePointer, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, idx) else {
            return nil
        }
        return String(cString: ptr)
    }

    static func decodeProcessRow(_ stmt: OpaquePointer) -> HistoryProcessSample {
        let bundleId = optionalColumnString(stmt, 4)
        let catStr = columnString(stmt, 5)
        return HistoryProcessSample(
            timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0)),
            pid: sqlite3_column_int(stmt, 1),
            name: columnString(stmt, 2),
            displayName: columnString(stmt, 3),
            bundleId: bundleId,
            category: ProcessCategory(rawValue: catStr) ?? .background,
            cpuPercent: sqlite3_column_double(stmt, 6),
            memoryBytes: UInt64(bitPattern: sqlite3_column_int64(stmt, 7)),
            diskReadBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 8)),
            diskWriteBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 9)),
            networkBps: UInt64(bitPattern: sqlite3_column_int64(stmt, 10)),
            gpuPercent: sqlite3_column_double(stmt, 11)
        )
    }
}
