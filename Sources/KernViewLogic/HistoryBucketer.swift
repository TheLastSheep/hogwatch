import KernCore
import Foundation

/// Pure logic for History time-series downsampling, sleep/gap detection, and 30-day heatmaps.
public enum HistoryBucketer {
    // MARK: - Gap Detection

    /// Detects unrecorded time gaps strictly longer than `2 * expectedIntervalSeconds`.
    public static func detectGaps(
        frames: [HistoryFrame],
        expectedIntervalSeconds: TimeInterval,
        rangeStart: Date? = nil,
        rangeEnd: Date? = nil,
        reason: String = "Sleep or App Inactive"
    ) -> [HistoryGap] {
        let interval = max(1.0, expectedIntervalSeconds)
        let threshold = interval * 2.0
        let sorted = ensureChronological(frames)

        guard let first = sorted.first, let last = sorted.last else {
            if let start = rangeStart, let end = rangeEnd {
                let dt = end.timeIntervalSince(start)
                if dt > threshold {
                    return [HistoryGap(startTime: start, endTime: end, durationSeconds: dt, reason: reason)]
                }
            }
            return []
        }

        var gaps: [HistoryGap] = []

        if let start = rangeStart {
            let leading = first.timestamp.timeIntervalSince(start)
            if leading > threshold {
                gaps.append(HistoryGap(
                    startTime: start,
                    endTime: first.timestamp,
                    durationSeconds: leading,
                    reason: reason
                ))
            }
        }

        if sorted.count >= 2 {
            for index in 0..<(sorted.count - 1) {
                let current = sorted[index]
                let next = sorted[index + 1]
                let delta = next.timestamp.timeIntervalSince(current.timestamp)
                if delta > threshold {
                    gaps.append(HistoryGap(
                        startTime: current.timestamp,
                        endTime: next.timestamp,
                        durationSeconds: delta,
                        reason: reason
                    ))
                }
            }
        }

        if let end = rangeEnd {
            let trailing = end.timeIntervalSince(last.timestamp)
            if trailing > threshold {
                gaps.append(HistoryGap(
                    startTime: last.timestamp,
                    endTime: end,
                    durationSeconds: trailing,
                    reason: reason
                ))
            }
        }

        return gaps
    }

    // MARK: - Step-Point Downsampling

    private struct BucketAccumulator {
        var count: Int = 0
        var sum: Double = 0
        var minVal: Double = .greatestFiniteMagnitude
        var maxVal: Double = -.greatestFiniteMagnitude

        mutating func add(_ value: Double) {
            count += 1
            sum += value
            if value < minVal { minVal = value }
            if value > maxVal { maxVal = value }
        }
    }

    /// Downsamples frames into up to `bucketCount` uniform time buckets preserving `(min, avg, max)`.
    /// Empty buckets are omitted so charts do not synthesize zero values across gaps.
    public static func downsample(
        frames: [HistoryFrame],
        metric: HistoryMetricKind,
        bucketCount: Int,
        rangeStart: Date? = nil,
        rangeEnd: Date? = nil
    ) -> [HistorySeriesPoint] {
        downsampleMultiple(
            frames: frames,
            metrics: [metric],
            bucketCount: bucketCount,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd
        )[metric] ?? []
    }

    /// Single-pass downsampling across multiple metrics sharing identical time buckets.
    public static func downsampleMultiple(
        frames: [HistoryFrame],
        metrics: [HistoryMetricKind],
        bucketCount: Int,
        rangeStart: Date? = nil,
        rangeEnd: Date? = nil
    ) -> [HistoryMetricKind: [HistorySeriesPoint]] {
        guard bucketCount > 0, !frames.isEmpty, !metrics.isEmpty else { return [:] }
        let sorted = ensureChronological(frames)

        let tStart = rangeStart ?? sorted.first!.timestamp
        let tEnd = rangeEnd ?? sorted.last!.timestamp
        let inRange = sorted.filter { $0.timestamp >= tStart && $0.timestamp <= tEnd }
        guard !inRange.isEmpty else { return [:] }

        let effectiveSpan = tEnd.timeIntervalSince(tStart)
        let bucketWidth = (effectiveSpan > 0 && bucketCount > 1)
            ? effectiveSpan / Double(bucketCount)
            : 0

        var accumulators: [HistoryMetricKind: [BucketAccumulator]] = [:]
        for metric in metrics {
            accumulators[metric] = Array(repeating: BucketAccumulator(), count: bucketCount)
        }

        for frame in inRange {
            let bucketIdx: Int
            if bucketWidth > 0 {
                let raw = Int(floor(frame.timestamp.timeIntervalSince(tStart) / bucketWidth))
                bucketIdx = min(bucketCount - 1, max(0, raw))
            } else {
                bucketIdx = 0
            }
            for metric in metrics {
                guard let val = frame.value(for: metric), val.isFinite else { continue }
                accumulators[metric]?[bucketIdx].add(val)
            }
        }

        var result: [HistoryMetricKind: [HistorySeriesPoint]] = [:]
        for metric in metrics {
            guard let buckets = accumulators[metric] else { continue }
            var points: [HistorySeriesPoint] = []
            points.reserveCapacity(bucketCount)
            for idx in 0..<bucketCount {
                let acc = buckets[idx]
                guard acc.count > 0 else { continue }
                let timestamp = bucketWidth > 0
                    ? tStart.addingTimeInterval(Double(idx) * bucketWidth)
                    : tStart
                points.append(HistorySeriesPoint(
                    timestamp: timestamp,
                    minValue: acc.minVal,
                    avgValue: acc.sum / Double(acc.count),
                    maxValue: acc.maxVal,
                    sampleCount: acc.count
                ))
            }
            result[metric] = points
        }
        return result
    }

    // MARK: - 30-Day x 24-Hour Heatmap

    /// Builds a complete 30-day x 24-hour flat array (`720` cells, chronological day -> hour 0...23).
    public static func buildHeatmap30d(
        aggregates: [HourlyHeatmapCell],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [HourlyHeatmapCell] {
        buildHeatmapMatrix30d(
            aggregates: aggregates,
            referenceDate: referenceDate,
            calendar: calendar
        ).flatMap { $0 }
    }

    /// Builds a 30-row by 24-column matrix (`[day][hour]`) ending on `referenceDate`'s calendar day.
    public static func buildHeatmapMatrix30d(
        aggregates: [HourlyHeatmapCell],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [[HourlyHeatmapCell]] {
        let todayStart = calendar.startOfDay(for: referenceDate)

        struct Key: Hashable {
            let dayStart: Date
            let hour: Int
        }

        struct MergeAcc {
            var weightedCpu: Double = 0
            var maxCpu: Double = 0
            var weightedMem: Double = 0
            var totalSamples: Int = 0
        }

        var merged: [Key: MergeAcc] = [:]
        for cell in aggregates {
            guard (0...23).contains(cell.hour), cell.sampleCount > 0 else { continue }
            let day = calendar.startOfDay(for: cell.dayStart)
            let key = Key(dayStart: day, hour: cell.hour)
            var acc = merged[key] ?? MergeAcc()
            let weight = Double(cell.sampleCount)
            acc.weightedCpu += cell.avgCpu * weight
            acc.weightedMem += cell.avgMemoryPct * weight
            acc.maxCpu = max(acc.maxCpu, cell.maxCpu)
            acc.totalSamples += cell.sampleCount
            merged[key] = acc
        }

        var matrix: [[HourlyHeatmapCell]] = []
        matrix.reserveCapacity(30)

        for offset in (-29)...0 {
            guard let dayStart = calendar.date(byAdding: .day, value: offset, to: todayStart) else {
                continue
            }
            var row: [HourlyHeatmapCell] = []
            row.reserveCapacity(24)
            for hour in 0..<24 {
                let key = Key(dayStart: dayStart, hour: hour)
                if let acc = merged[key], acc.totalSamples > 0 {
                    let count = Double(acc.totalSamples)
                    row.append(HourlyHeatmapCell(
                        dayStart: dayStart,
                        hour: hour,
                        avgCpu: acc.weightedCpu / count,
                        maxCpu: acc.maxCpu,
                        avgMemoryPct: acc.weightedMem / count,
                        sampleCount: acc.totalSamples
                    ))
                } else {
                    row.append(HourlyHeatmapCell(
                        dayStart: dayStart,
                        hour: hour,
                        avgCpu: 0,
                        maxCpu: 0,
                        avgMemoryPct: 0,
                        sampleCount: 0
                    ))
                }
            }
            matrix.append(row)
        }
        return matrix
    }

    /// Convenience overload computing hourly aggregates directly from raw `[HistoryFrame]` samples.
    public static func buildHeatmap30d(
        from frames: [HistoryFrame],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [HourlyHeatmapCell] {
        struct Key: Hashable {
            let dayStart: Date
            let hour: Int
        }
        struct RawAcc {
            var cpuSum: Double = 0
            var maxCpu: Double = 0
            var memSum: Double = 0
            var count: Int = 0
        }

        var grouped: [Key: RawAcc] = [:]
        for frame in frames {
            let dayStart = calendar.startOfDay(for: frame.timestamp)
            let hour = calendar.component(.hour, from: frame.timestamp)
            let key = Key(dayStart: dayStart, hour: hour)
            var acc = grouped[key] ?? RawAcc()
            acc.cpuSum += frame.cpu
            acc.maxCpu = max(acc.maxCpu, frame.cpu)
            acc.memSum += frame.memUsedPct
            acc.count += 1
            grouped[key] = acc
        }

        let cells = grouped.map { key, acc in
            HourlyHeatmapCell(
                dayStart: key.dayStart,
                hour: key.hour,
                avgCpu: acc.cpuSum / Double(acc.count),
                maxCpu: acc.maxCpu,
                avgMemoryPct: acc.memSum / Double(acc.count),
                sampleCount: acc.count
            )
        }
        return buildHeatmap30d(aggregates: cells, referenceDate: referenceDate, calendar: calendar)
    }

    // MARK: - Preset Helpers

    public static func durationSeconds(for preset: HistoryRangePreset) -> TimeInterval {
        switch preset {
        case .lastHour: return 3_600
        case .last6Hours: return 21_600
        case .last24Hours: return 86_400
        case .last7Days: return 7 * 86_400
        case .last30Days: return 30 * 86_400
        case .custom: return 3_600
        }
    }

    public static func suggestedBucketCount(for preset: HistoryRangePreset) -> Int {
        switch preset {
        case .lastHour: return 120
        case .last6Hours: return 180
        case .last24Hours: return 240
        case .last7Days: return 280
        case .last30Days: return 360
        case .custom: return 240
        }
    }

    // MARK: - Private

    private static func ensureChronological(_ frames: [HistoryFrame]) -> [HistoryFrame] {
        guard frames.count > 1 else { return frames }
        var isSorted = true
        for idx in 1..<frames.count where frames[idx].timestamp < frames[idx - 1].timestamp {
            isSorted = false
            break
        }
        return isSorted ? frames : frames.sorted { $0.timestamp < $1.timestamp }
    }
}
