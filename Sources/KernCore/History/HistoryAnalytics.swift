import Foundation
import SQLite3

extension HistoryStore {
    public func findEvents(
        from: Date,
        to: Date,
        metric: HistoryMetricKind? = nil,
        limit: Int = 20
    ) throws -> [HistoryEvent] {
        let frames = try queryFrames(from: from, to: to, limit: 20_000)
        guard frames.count >= 3 else { return [] }

        let targetMetrics = metric.map { [$0] } ?? [.cpu, .memUsedPct, .cpuTemp, .diskWriteBps, .netRxBps, .gpuPct]
        var detected: [HistoryEvent] = []

        for kind in targetMetrics {
            let pairs: [(Date, Double)] = frames.compactMap { frame in
                guard let val = frame.value(for: kind) else { return nil }
                return (frame.timestamp, val)
            }
            guard pairs.count >= 3 else { continue }
            let sortedVals = pairs.map(\.1).sorted()
            let baseline = sortedVals[sortedVals.count / 2]
            let threshold = Self.anomalyThreshold(for: kind, baseline: baseline)

            var activeCluster: [(Date, Double)] = []
            func finalizeCluster() {
                guard !activeCluster.isEmpty else { return }
                let peak = activeCluster.max(by: { $0.1 < $1.1 })!
                let avg = activeCluster.map(\.1).reduce(0, +) / Double(activeCluster.count)
                let start = activeCluster.first!.0
                let end = activeCluster.last!.0
                let severity = Self.severity(for: kind, peak: peak.1, baseline: baseline)
                let formattedPeak = String(format: "%.1f", peak.1)
                let summary = "\(kind.displayName) spiked to \(formattedPeak) \(kind.unit)"
                detected.append(HistoryEvent(
                    metric: kind,
                    startTime: start,
                    endTime: end,
                    peakTime: peak.0,
                    peakValue: peak.1,
                    avgValue: avg,
                    baselineValue: baseline,
                    severity: severity,
                    summary: summary,
                    topProcessName: nil
                ))
                activeCluster.removeAll()
            }

            for point in pairs {
                if point.1 >= threshold {
                    if let last = activeCluster.last, point.0.timeIntervalSince(last.0) > 30 {
                        finalizeCluster()
                    }
                    activeCluster.append(point)
                } else {
                    finalizeCluster()
                }
            }
            finalizeCluster()
        }

        let topEvents = detected.sorted {
            if $0.severity != $1.severity {
                return Self.severityRank($0.severity) > Self.severityRank($1.severity)
            }
            return $0.peakTime > $1.peakTime
        }.prefix(max(1, limit))

        var procCache: [TimeInterval: String?] = [:]
        return try topEvents.map { ev in
            let tsKey = ev.peakTime.timeIntervalSince1970
            let topProc: String?
            if let cached = procCache[tsKey] {
                topProc = cached
            } else {
                let fetched = try queryProcessesAtMoment(near: ev.peakTime, toleranceSeconds: 30, limit: 1).first?.displayName
                procCache[tsKey] = fetched
                topProc = fetched
            }
            return HistoryEvent(
                id: ev.id,
                metric: ev.metric,
                startTime: ev.startTime,
                endTime: ev.endTime,
                peakTime: ev.peakTime,
                peakValue: ev.peakValue,
                avgValue: ev.avgValue,
                baselineValue: ev.baselineValue,
                severity: ev.severity,
                summary: ev.summary,
                topProcessName: topProc
            )
        }
    }

    public func queryHourlyHeatmap(days: Int = 30, endingAt: Date = Date()) throws -> [HourlyHeatmapCell] {
        guard let db, days > 0 else { return [] }
        let cal = Calendar.current
        let endDayStart = cal.startOfDay(for: endingAt)
        guard let startDate = cal.date(byAdding: .day, value: -(days - 1), to: endDayStart) else {
            return []
        }

        let sql = """
        SELECT
            strftime('%Y-%m-%d', ts, 'unixepoch', 'localtime') AS day_str,
            CAST(strftime('%H', ts, 'unixepoch', 'localtime') AS INTEGER) AS hour_num,
            AVG(cpu),
            MAX(cpu),
            AVG(mem_used_pct),
            COUNT(*)
        FROM history_frames
        WHERE ts >= ?1 AND ts <= ?2
        GROUP BY day_str, hour_num
        ORDER BY day_str ASC, hour_num ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, startDate.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, endingAt.timeIntervalSince1970)

        var cells: [HourlyHeatmapCell] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let dayStr = HistorySchema.columnString(stmt, 0)
            let parts = dayStr.split(separator: "-")
            guard parts.count == 3,
                  let year = Int(parts[0]),
                  let month = Int(parts[1]),
                  let day = Int(parts[2]),
                  let parsedDate = cal.date(from: DateComponents(year: year, month: month, day: day)) else {
                continue
            }
            let dayStart = cal.startOfDay(for: parsedDate)
            let hour = Int(sqlite3_column_int(stmt, 1))
            let avgCpu = sqlite3_column_double(stmt, 2)
            let maxCpu = sqlite3_column_double(stmt, 3)
            let avgMem = sqlite3_column_double(stmt, 4)
            let count = Int(sqlite3_column_int(stmt, 5))
            guard count > 0, (0...23).contains(hour) else { continue }
            cells.append(HourlyHeatmapCell(
                dayStart: dayStart,
                hour: hour,
                avgCpu: avgCpu,
                maxCpu: maxCpu,
                avgMemoryPct: avgMem,
                sampleCount: count
            ))
        }
        return cells
    }

    public func queryGaps(from: Date, to: Date) throws -> [HistoryGap] {
        guard let db, to >= from else { return [] }
        let sql = """
        SELECT id, start_ts, end_ts, duration_sec, reason
        FROM history_gaps
        WHERE end_ts >= ?1 AND start_ts <= ?2
        ORDER BY start_ts ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(Self.errorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, from.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 2, to.timeIntervalSince1970)

        var gaps: [HistoryGap] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            gaps.append(HistoryGap(
                id: HistorySchema.columnString(stmt, 0),
                startTime: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1)),
                endTime: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
                durationSeconds: sqlite3_column_double(stmt, 3),
                reason: HistorySchema.columnString(stmt, 4)
            ))
        }
        return gaps
    }

    private static func anomalyThreshold(for kind: HistoryMetricKind, baseline: Double) -> Double {
        switch kind {
        case .cpu, .cpuMax, .kernelCpu, .gpuPct:
            return min(95.0, max(baseline + 30.0, max(50.0, baseline * 1.8)))
        case .memUsedPct:
            return max(82.0, baseline + 12.0)
        case .cpuTemp, .gpuTemp:
            return max(82.0, baseline + 15.0)
        case .diskReadBps, .diskWriteBps, .netRxBps, .netTxBps:
            return max(10_485_760.0, baseline * 3.0)
        default:
            return max(1.0, baseline * 2.0)
        }
    }

    private static func severity(for kind: HistoryMetricKind, peak: Double, baseline: Double) -> HistoryEventSeverity {
        switch kind {
        case .cpu, .cpuMax, .gpuPct, .memUsedPct:
            return peak >= 90.0 ? .critical : .elevated
        case .cpuTemp, .gpuTemp:
            return peak >= 95.0 ? .critical : .elevated
        default:
            return peak >= baseline * 5.0 ? .critical : .elevated
        }
    }

    private static func severityRank(_ severity: HistoryEventSeverity) -> Int {
        switch severity {
        case .critical: return 3
        case .elevated: return 2
        case .info: return 1
        }
    }
}
