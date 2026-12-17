import Foundation
import SQLite3

public enum HistoryStoreError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "History DB open failed: \(msg)"
        case .prepareFailed(let msg): return "History DB prepare failed: \(msg)"
        case .stepFailed(let msg): return "History DB step failed: \(msg)"
        }
    }
}

internal let kernSqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public actor HistoryStore {
    public nonisolated static var defaultDatabaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("HogWatch", isDirectory: true)
            .appendingPathComponent("history.sqlite", isDirectory: false)
    }

    public let databaseURL: URL
    public let aggregationIntervalSeconds: TimeInterval
    public let gapThresholdSeconds: TimeInterval
    public let maxTopProcessesPerFrame: Int

    internal var db: OpaquePointer?
    private var pendingFrames: [HistoryFrame] = []
    private var pendingProcesses: [HistoryProcessSample] = []
    private var lastPersistedTimestamp: Date?
    private var lastPruneDate: Date?
    private var retentionDays: Int

    public init(
        databaseURL: URL = HistoryStore.defaultDatabaseURL,
        aggregationIntervalSeconds: TimeInterval = 5.0,
        gapThresholdSeconds: TimeInterval = 25.0,
        retentionDays: Int = 30,
        maxTopProcessesPerFrame: Int = 20
    ) throws {
        self.databaseURL = databaseURL
        self.aggregationIntervalSeconds = max(1.0, aggregationIntervalSeconds)
        self.gapThresholdSeconds = max(5.0, gapThresholdSeconds)
        self.retentionDays = max(1, retentionDays)
        self.maxTopProcessesPerFrame = max(5, maxTopProcessesPerFrame)

        let parent = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(databaseURL.path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let err = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            if let handle { sqlite3_close(handle) }
            throw HistoryStoreError.openFailed(err)
        }
        self.db = opened
        try Self.execSQL(db: opened, sql: HistorySchema.migrationSQL)
        self.lastPersistedTimestamp = Self.fetchLatestFrameTimestamp(db: opened)
    }

    deinit {
        if let db { sqlite3_close_v2(db) }
    }

    public func updateRetentionDays(_ days: Int) {
        retentionDays = max(1, days)
    }

    public func recordSample(_ snapshot: SystemSnapshot, enabled: Bool = true) throws {
        guard enabled else { return }
        let frame = LiveMetricsBuffer.frame(from: snapshot)
        let topProcs = Self.selectTopProcesses(from: snapshot.processes, at: snapshot.timestamp, limit: maxTopProcessesPerFrame)
        try recordSample(frame: frame, processes: topProcs)
    }

    public func recordSample(frame: HistoryFrame, processes: [HistoryProcessSample] = []) throws {
        if let lastTs = lastPersistedTimestamp,
           pendingFrames.isEmpty,
           frame.timestamp.timeIntervalSince(lastTs) > gapThresholdSeconds {
            try insertGapRow(HistoryGap(startTime: lastTs, endTime: frame.timestamp, reason: "Sleep or App Inactive"))
        }

        if let firstPending = pendingFrames.first,
           frame.timestamp.timeIntervalSince(firstPending.timestamp) > gapThresholdSeconds {
            try flush()
            if let lastTs = lastPersistedTimestamp,
               frame.timestamp.timeIntervalSince(lastTs) > gapThresholdSeconds {
                try insertGapRow(HistoryGap(startTime: lastTs, endTime: frame.timestamp, reason: "Sleep or App Inactive"))
            }
        }

        pendingFrames.append(frame)
        pendingProcesses.append(contentsOf: processes)

        if let firstTs = pendingFrames.first?.timestamp,
           frame.timestamp.timeIntervalSince(firstTs) >= aggregationIntervalSeconds {
            try flush()
        }
    }

    public func flush() throws {
        guard !pendingFrames.isEmpty else { return }
        let aggregated = Self.aggregateFrames(pendingFrames)
        let aggProcs = Self.aggregateProcesses(pendingProcesses, timestamp: aggregated.timestamp, limit: maxTopProcessesPerFrame)

        try persistAggregated(frame: aggregated, processes: aggProcs)
        pendingFrames.removeAll(keepingCapacity: true)
        pendingProcesses.removeAll(keepingCapacity: true)
        lastPersistedTimestamp = aggregated.timestamp

        let now = Date()
        if lastPruneDate == nil || now.timeIntervalSince(lastPruneDate!) >= 3600 {
            try prune(olderThanDays: retentionDays, referenceDate: now)
            lastPruneDate = now
        }
    }

    public func insertDirect(frame: HistoryFrame, processes: [HistoryProcessSample] = []) throws {
        try persistAggregated(frame: frame, processes: processes)
        if lastPersistedTimestamp == nil || frame.timestamp > lastPersistedTimestamp! {
            lastPersistedTimestamp = frame.timestamp
        }
    }

    public func recordGap(_ gap: HistoryGap) throws {
        try insertGapRow(gap)
    }

    public func prune(olderThanDays days: Int? = nil, referenceDate: Date = Date()) throws {
        let effectiveDays = max(1, days ?? retentionDays)
        let cutoff = referenceDate.timeIntervalSince1970 - Double(effectiveDays) * 86400.0
        try withTransaction { db in
            try Self.executeDelete(db: db, sql: "DELETE FROM history_frames WHERE ts < ?1;", cutoff: cutoff)
            try Self.executeDelete(db: db, sql: "DELETE FROM history_processes WHERE ts < ?1;", cutoff: cutoff)
            try Self.executeDelete(db: db, sql: "DELETE FROM history_gaps WHERE end_ts < ?1;", cutoff: cutoff)
        }
        if let db {
            try? Self.execSQL(db: db, sql: "PRAGMA wal_checkpoint(PASSIVE);")
        }
    }

    public func clearAll() throws {
        pendingFrames.removeAll()
        pendingProcesses.removeAll()
        lastPersistedTimestamp = nil
        try withTransaction { db in
            try Self.execSQL(db: db, sql: "DELETE FROM history_frames;")
            try Self.execSQL(db: db, sql: "DELETE FROM history_processes;")
            try Self.execSQL(db: db, sql: "DELETE FROM history_gaps;")
        }
        if let db {
            try? Self.execSQL(db: db, sql: "PRAGMA wal_checkpoint(TRUNCATE); VACUUM;")
        }
    }

    public func databaseSizeBytes() -> UInt64 {
        let fm = FileManager.default
        let paths = [databaseURL.path, databaseURL.path + "-wal", databaseURL.path + "-shm"]
        return paths.reduce(UInt64(0)) { acc, path in
            let attrs = try? fm.attributesOfItem(atPath: path)
            return acc &+ ((attrs?[.size] as? NSNumber)?.uint64Value ?? 0)
        }
    }

    private func persistAggregated(frame: HistoryFrame, processes: [HistoryProcessSample]) throws {
        try withTransaction { db in
            try Self.insertFrame(db: db, frame: frame)
            for proc in processes {
                try Self.insertProcess(db: db, sample: proc, frameTimestamp: frame.timestamp)
            }
        }
    }

    private func insertGapRow(_ gap: HistoryGap) throws {
        guard let db else { return }
        let sql = "INSERT OR REPLACE INTO history_gaps (id, start_ts, end_ts, duration_sec, reason) VALUES (?1, ?2, ?3, ?4, ?5);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, gap.id, -1, kernSqliteTransient)
        sqlite3_bind_double(stmt, 2, gap.startTime.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 3, gap.endTime.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 4, gap.durationSeconds)
        sqlite3_bind_text(stmt, 5, gap.reason, -1, kernSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw HistoryStoreError.stepFailed(Self.errorMessage(db))
        }
    }

    private func withTransaction(_ body: (OpaquePointer) throws -> Void) throws {
        guard let db else { return }
        try Self.execSQL(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
        do {
            try body(db)
            try Self.execSQL(db: db, sql: "COMMIT;")
        } catch {
            try? Self.execSQL(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    internal static func execSQL(db: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? errorMessage(db)
            sqlite3_free(errMsg)
            throw HistoryStoreError.stepFailed(msg)
        }
    }

    internal static func errorMessage(_ db: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(db))
    }

    private static func fetchLatestFrameTimestamp(db: OpaquePointer) -> Date? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT MAX(ts) FROM history_frames;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, sqlite3_column_type(stmt, 0) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))
    }

    private static func executeDelete(db: OpaquePointer, sql: String, cutoff: Double) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, cutoff)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw HistoryStoreError.stepFailed(errorMessage(db))
        }
    }

    private static func insertFrame(db: OpaquePointer, frame: HistoryFrame) throws {
        let sql = """
        INSERT OR REPLACE INTO history_frames (
            ts, cpu, cpu_max, kernel_cpu, cpu_temp, cpu_watts,
            mem_used_pct, mem_used_bytes, swap_used_bytes,
            disk_read_bps, disk_write_bps, net_rx_bps, net_tx_bps,
            gpu_pct, gpu_temp, battery_pct, battery_watts,
            process_count, thread_count, fd_count
        ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, frame.timestamp.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, frame.cpu)
        sqlite3_bind_double(stmt, 3, frame.cpuMax)
        sqlite3_bind_double(stmt, 4, frame.kernelCpu)
        bindOptionalDouble(stmt, 5, frame.cpuTemp)
        bindOptionalDouble(stmt, 6, frame.cpuWatts)
        sqlite3_bind_double(stmt, 7, frame.memUsedPct)
        sqlite3_bind_int64(stmt, 8, clampedInt64(frame.memUsedBytes))
        sqlite3_bind_int64(stmt, 9, clampedInt64(frame.swapUsedBytes))
        sqlite3_bind_int64(stmt, 10, clampedInt64(frame.diskReadBps))
        sqlite3_bind_int64(stmt, 11, clampedInt64(frame.diskWriteBps))
        sqlite3_bind_int64(stmt, 12, clampedInt64(frame.netRxBps))
        sqlite3_bind_int64(stmt, 13, clampedInt64(frame.netTxBps))
        bindOptionalDouble(stmt, 14, frame.gpuPct)
        bindOptionalDouble(stmt, 15, frame.gpuTemp)
        bindOptionalDouble(stmt, 16, frame.batteryPct)
        bindOptionalDouble(stmt, 17, frame.batteryWatts)
        sqlite3_bind_int(stmt, 18, Int32(frame.processCount))
        sqlite3_bind_int(stmt, 19, Int32(frame.threadCount))
        sqlite3_bind_int(stmt, 20, Int32(frame.fdCount))
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw HistoryStoreError.stepFailed(errorMessage(db)) }
    }

    private static func insertProcess(db: OpaquePointer, sample: HistoryProcessSample, frameTimestamp: Date) throws {
        let sql = """
        INSERT OR REPLACE INTO history_processes (
            ts, pid, name, display_name, bundle_id, category,
            cpu_percent, memory_bytes, disk_read_bps, disk_write_bps, network_bps, gpu_percent
        ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, frameTimestamp.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 2, sample.pid)
        sqlite3_bind_text(stmt, 3, sample.name, -1, kernSqliteTransient)
        sqlite3_bind_text(stmt, 4, sample.displayName, -1, kernSqliteTransient)
        if let bundleId = sample.bundleId {
            sqlite3_bind_text(stmt, 5, bundleId, -1, kernSqliteTransient)
        } else {
            sqlite3_bind_null(stmt, 5)
        }
        sqlite3_bind_text(stmt, 6, sample.category.rawValue, -1, kernSqliteTransient)
        sqlite3_bind_double(stmt, 7, sample.cpuPercent)
        sqlite3_bind_int64(stmt, 8, clampedInt64(sample.memoryBytes))
        sqlite3_bind_int64(stmt, 9, clampedInt64(sample.diskReadBps))
        sqlite3_bind_int64(stmt, 10, clampedInt64(sample.diskWriteBps))
        sqlite3_bind_int64(stmt, 11, clampedInt64(sample.networkBps))
        sqlite3_bind_double(stmt, 12, sample.gpuPercent)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw HistoryStoreError.stepFailed(errorMessage(db)) }
    }

    private static func clampedInt64(_ value: UInt64) -> Int64 {
        Int64(min(value, UInt64(Int64.max)))
    }

    private static func bindOptionalDouble(_ stmt: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }

    private static func selectTopProcesses(from processes: [ProcessInfoItem], at timestamp: Date, limit: Int) -> [HistoryProcessSample] {
        let sorted = processes.sorted {
            ($0.cpuPercent * 10.0 + Double($0.memoryBytes) / 104_857_600.0) >
            ($1.cpuPercent * 10.0 + Double($1.memoryBytes) / 104_857_600.0)
        }
        return sorted.prefix(limit).map { p in
            HistoryProcessSample(
                timestamp: timestamp, pid: p.pid, name: p.name, displayName: p.displayName,
                bundleId: p.bundleId, category: p.category, cpuPercent: p.cpuPercent,
                memoryBytes: p.memoryBytes, diskReadBps: p.diskReadBytesPerSec,
                diskWriteBps: p.diskWriteBytesPerSec, networkBps: p.networkBytesPerSec, gpuPercent: p.gpuPercent
            )
        }
    }

    private static func aggregateFrames(_ items: [HistoryFrame]) -> HistoryFrame {
        let n = Double(items.count)
        let ts = items.last!.timestamp
        func avgOpt(_ extract: (HistoryFrame) -> Double?) -> Double? {
            let vals = items.compactMap(extract)
            return vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count)
        }
        return HistoryFrame(
            timestamp: ts,
            cpu: items.map(\.cpu).reduce(0, +) / n,
            cpuMax: items.map(\.cpuMax).max() ?? 0,
            kernelCpu: items.map(\.kernelCpu).reduce(0, +) / n,
            cpuTemp: avgOpt(\.cpuTemp), cpuWatts: avgOpt(\.cpuWatts),
            memUsedPct: items.map(\.memUsedPct).reduce(0, +) / n,
            memUsedBytes: UInt64(items.map { Double($0.memUsedBytes) }.reduce(0, +) / n),
            swapUsedBytes: UInt64(items.map { Double($0.swapUsedBytes) }.reduce(0, +) / n),
            diskReadBps: UInt64(items.map { Double($0.diskReadBps) }.reduce(0, +) / n),
            diskWriteBps: UInt64(items.map { Double($0.diskWriteBps) }.reduce(0, +) / n),
            netRxBps: UInt64(items.map { Double($0.netRxBps) }.reduce(0, +) / n),
            netTxBps: UInt64(items.map { Double($0.netTxBps) }.reduce(0, +) / n),
            gpuPct: avgOpt(\.gpuPct), gpuTemp: avgOpt(\.gpuTemp),
            batteryPct: avgOpt(\.batteryPct), batteryWatts: avgOpt(\.batteryWatts),
            processCount: Int((items.map { Double($0.processCount) }.reduce(0, +) / n).rounded()),
            threadCount: Int((items.map { Double($0.threadCount) }.reduce(0, +) / n).rounded()),
            fdCount: Int((items.map { Double($0.fdCount) }.reduce(0, +) / n).rounded())
        )
    }

    private static func aggregateProcesses(_ items: [HistoryProcessSample], timestamp: Date, limit: Int) -> [HistoryProcessSample] {
        let grouped = Dictionary(grouping: items, by: \.pid)
        let merged: [HistoryProcessSample] = grouped.values.compactMap { group in
            guard let first = group.last else { return nil }
            let n = Double(group.count)
            return HistoryProcessSample(
                timestamp: timestamp, pid: first.pid, name: first.name, displayName: first.displayName,
                bundleId: first.bundleId, category: first.category,
                cpuPercent: group.map(\.cpuPercent).reduce(0, +) / n,
                memoryBytes: group.map(\.memoryBytes).max() ?? first.memoryBytes,
                diskReadBps: UInt64(group.map { Double($0.diskReadBps) }.reduce(0, +) / n),
                diskWriteBps: UInt64(group.map { Double($0.diskWriteBps) }.reduce(0, +) / n),
                networkBps: UInt64(group.map { Double($0.networkBps) }.reduce(0, +) / n),
                gpuPercent: group.map(\.gpuPercent).reduce(0, +) / n
            )
        }
        return merged.sorted {
            ($0.cpuPercent * 10.0 + Double($0.memoryBytes) / 104_857_600.0) >
            ($1.cpuPercent * 10.0 + Double($1.memoryBytes) / 104_857_600.0)
        }.prefix(limit).map { $0 }
    }
}
