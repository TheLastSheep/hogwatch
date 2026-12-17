import Foundation
import SQLite3

public struct HistoryMetricsSummary: Sendable, Codable, Equatable {
    public let frameCount: Int
    public let gapCount: Int
    public let earliestTimestamp: Date?
    public let latestTimestamp: Date?
    public let availableMetrics: [HistoryMetricKind]

    public init(
        frameCount: Int,
        gapCount: Int,
        earliestTimestamp: Date?,
        latestTimestamp: Date?,
        availableMetrics: [HistoryMetricKind]
    ) {
        self.frameCount = frameCount
        self.gapCount = gapCount
        self.earliestTimestamp = earliestTimestamp
        self.latestTimestamp = latestTimestamp
        self.availableMetrics = availableMetrics
    }
}

extension HistoryStore {
    public func querySeries(
        metric: HistoryMetricKind,
        from: Date,
        to: Date,
        targetBuckets: Int = 120
    ) throws -> [HistorySeriesPoint] {
        guard let db, to > from else { return [] }
        let startTs = from.timeIntervalSince1970
        let endTs = to.timeIntervalSince1970
        let bucketSeconds = max(5.0, (endTs - startTs) / Double(max(1, targetBuckets)))
        let col = metric.sqlColumn

        let sql = """
        SELECT
            MIN(ts) AS bucket_ts,
            MIN(\(col)),
            AVG(\(col)),
            MAX(\(col)),
            COUNT(\(col))
        FROM history_frames
        WHERE ts >= ?1 AND ts <= ?2 AND \(col) IS NOT NULL
        GROUP BY CAST((ts - ?1) / ?3 AS INTEGER)
        ORDER BY bucket_ts ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, startTs)
        sqlite3_bind_double(stmt, 2, endTs)
        sqlite3_bind_double(stmt, 3, bucketSeconds)

        var points: [HistorySeriesPoint] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let count = Int(sqlite3_column_int(stmt, 4))
            guard count > 0 else { continue }
            points.append(HistorySeriesPoint(
                timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0)),
                minValue: sqlite3_column_double(stmt, 1),
                avgValue: sqlite3_column_double(stmt, 2),
                maxValue: sqlite3_column_double(stmt, 3),
                sampleCount: count
            ))
        }
        return points
    }

    public func queryFrames(from: Date, to: Date, limit: Int = 2000) throws -> [HistoryFrame] {
        guard let db, to >= from, limit > 0 else { return [] }
        let sql = """
        SELECT ts, cpu, cpu_max, kernel_cpu, cpu_temp, cpu_watts,
               mem_used_pct, mem_used_bytes, swap_used_bytes,
               disk_read_bps, disk_write_bps, net_rx_bps, net_tx_bps,
               gpu_pct, gpu_temp, battery_pct, battery_watts,
               process_count, thread_count, fd_count
        FROM history_frames
        WHERE ts >= ?1 AND ts <= ?2
        ORDER BY ts ASC
        LIMIT ?3;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, from.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, to.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 3, Int32(limit))

        var result: [HistoryFrame] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(HistorySchema.decodeFrameRow(stmt))
        }
        return result
    }

    public func queryFrameAtMoment(near timestamp: Date, toleranceSeconds: TimeInterval = 30) throws -> HistoryFrame? {
        guard let db else { return nil }
        let target = timestamp.timeIntervalSince1970
        let tol = max(1.0, toleranceSeconds)
        let sql = """
        SELECT ts, cpu, cpu_max, kernel_cpu, cpu_temp, cpu_watts,
               mem_used_pct, mem_used_bytes, swap_used_bytes,
               disk_read_bps, disk_write_bps, net_rx_bps, net_tx_bps,
               gpu_pct, gpu_temp, battery_pct, battery_watts,
               process_count, thread_count, fd_count
        FROM history_frames
        WHERE ts >= ?1 AND ts <= ?2
        ORDER BY ABS(ts - ?3) ASC
        LIMIT 1;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, target - tol)
        sqlite3_bind_double(stmt, 2, target + tol)
        sqlite3_bind_double(stmt, 3, target)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return HistorySchema.decodeFrameRow(stmt)
    }

    public func queryProcessesAtMoment(
        near timestamp: Date,
        toleranceSeconds: TimeInterval = 30,
        limit: Int = 15
    ) throws -> [HistoryProcessSample] {
        guard let db, limit > 0 else { return [] }
        let target = timestamp.timeIntervalSince1970
        let tol = max(1.0, toleranceSeconds)

        let tsSQL = """
        SELECT ts FROM history_processes
        WHERE ts >= ?1 AND ts <= ?2
        ORDER BY ABS(ts - ?3) ASC
        LIMIT 1;
        """
        var tsStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, tsSQL, -1, &tsStmt, nil) == SQLITE_OK, let tsStmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        sqlite3_bind_double(tsStmt, 1, target - tol)
        sqlite3_bind_double(tsStmt, 2, target + tol)
        sqlite3_bind_double(tsStmt, 3, target)
        let matchedTs: Double? = (sqlite3_step(tsStmt) == SQLITE_ROW) ? sqlite3_column_double(tsStmt, 0) : nil
        sqlite3_finalize(tsStmt)

        guard let matchedTs else { return [] }
        let sql = """
        SELECT ts, pid, name, display_name, bundle_id, category,
               cpu_percent, memory_bytes, disk_read_bps, disk_write_bps, network_bps, gpu_percent
        FROM history_processes
        WHERE ts = ?1
        ORDER BY cpu_percent DESC, memory_bytes DESC
        LIMIT ?2;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, matchedTs)
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var samples: [HistoryProcessSample] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            samples.append(HistorySchema.decodeProcessRow(stmt))
        }
        return samples
    }

    public func queryTopProcesses(
        from: Date,
        to: Date,
        sortBy: String = "cpu",
        limit: Int = 20
    ) throws -> [HistoryProcessSample] {
        guard let db, to >= from, limit > 0 else { return [] }
        let orderExpr: String
        switch sortBy.lowercased() {
        case "memory": orderExpr = "MAX(memory_bytes) DESC"
        case "disk": orderExpr = "AVG(disk_read_bps + disk_write_bps) DESC"
        case "network": orderExpr = "AVG(network_bps) DESC"
        case "gpu": orderExpr = "AVG(gpu_percent) DESC"
        default: orderExpr = "AVG(cpu_percent) DESC"
        }

        let sql = """
        SELECT MAX(ts), MAX(pid), name, MAX(display_name), MAX(bundle_id), MAX(category),
               AVG(cpu_percent), MAX(memory_bytes),
               CAST(AVG(disk_read_bps) AS INTEGER),
               CAST(AVG(disk_write_bps) AS INTEGER),
               CAST(AVG(network_bps) AS INTEGER),
               AVG(gpu_percent)
        FROM history_processes
        WHERE ts >= ?1 AND ts <= ?2
        GROUP BY name, COALESCE(bundle_id, '')
        ORDER BY \(orderExpr)
        LIMIT ?3;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, from.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, to.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 3, Int32(limit))

        var samples: [HistoryProcessSample] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            samples.append(HistorySchema.decodeProcessRow(stmt))
        }
        return samples
    }

    public func metricsSummary(from: Date, to: Date) throws -> HistoryMetricsSummary {
        guard let db else {
            return HistoryMetricsSummary(frameCount: 0, gapCount: 0, earliestTimestamp: nil, latestTimestamp: nil, availableMetrics: [])
        }
        let sql = "SELECT COUNT(*), MIN(ts), MAX(ts) FROM history_frames WHERE ts >= ?1 AND ts <= ?2;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        sqlite3_bind_double(stmt, 1, from.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, to.timeIntervalSince1970)
        var count = 0
        var earliest: Date?
        var latest: Date?
        if sqlite3_step(stmt) == SQLITE_ROW {
            count = Int(sqlite3_column_int(stmt, 0))
            if sqlite3_column_type(stmt, 1) != SQLITE_NULL {
                earliest = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
            }
            if sqlite3_column_type(stmt, 2) != SQLITE_NULL {
                latest = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
            }
        }
        sqlite3_finalize(stmt)

        let gaps = try queryGaps(from: from, to: to)
        var available: [HistoryMetricKind] = []
        if count > 0 {
            let cases = HistoryMetricKind.allCases
            let selectExprs = cases.map { "COUNT(\($0.sqlColumn))" }.joined(separator: ", ")
            let metricSQL = "SELECT \(selectExprs) FROM history_frames WHERE ts >= ?1 AND ts <= ?2;"
            var metricStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, metricSQL, -1, &metricStmt, nil) == SQLITE_OK, let metricStmt else {
                throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
            }
            defer { sqlite3_finalize(metricStmt) }
            sqlite3_bind_double(metricStmt, 1, from.timeIntervalSince1970)
            sqlite3_bind_double(metricStmt, 2, to.timeIntervalSince1970)
            if sqlite3_step(metricStmt) == SQLITE_ROW {
                for (idx, kind) in cases.enumerated() where sqlite3_column_int(metricStmt, Int32(idx)) > 0 {
                    available.append(kind)
                }
            }
        }
        return HistoryMetricsSummary(
            frameCount: count,
            gapCount: gaps.count,
            earliestTimestamp: earliest,
            latestTimestamp: latest,
            availableMetrics: available
        )
    }
}
