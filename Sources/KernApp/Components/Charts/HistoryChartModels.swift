import SwiftUI

// MARK: - History Chart Models & Helpers

public enum HistoryAxisSide: String, Sendable {
    case left
    case right
}

public struct HistoryPoint: Sendable, Equatable {
    public let timestamp: Date
    public let value: Double
    public let minValue: Double?
    public let maxValue: Double?

    public init(
        timestamp: Date,
        value: Double,
        minValue: Double? = nil,
        maxValue: Double? = nil
    ) {
        self.timestamp = timestamp
        self.value = value
        self.minValue = minValue
        self.maxValue = maxValue
    }
}

public struct HistoryTrack: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let unit: String
    public let color: Color
    public let axis: HistoryAxisSide
    public let minScale: Double
    public let maxScale: Double?
    public let points: [HistoryPoint]
    public let isDashed: Bool
    public let showRangeBand: Bool
    public let formatValue: (@Sendable (Double) -> String)?

    public init(
        id: String,
        label: String,
        unit: String = "",
        color: Color,
        axis: HistoryAxisSide = .left,
        minScale: Double = 0,
        maxScale: Double? = nil,
        points: [HistoryPoint],
        isDashed: Bool = false,
        showRangeBand: Bool = true,
        formatValue: (@Sendable (Double) -> String)? = nil
    ) {
        self.id = id
        self.label = label
        self.unit = unit
        self.color = color
        self.axis = axis
        self.minScale = minScale
        self.maxScale = maxScale
        self.points = points
        self.isDashed = isDashed
        self.showRangeBand = showRangeBand
        self.formatValue = formatValue
    }
}

public struct HistoryGapBand: Identifiable, Sendable, Equatable {
    public let id: String
    public let start: Date
    public let end: Date
    public let reason: String

    public init(id: String? = nil, start: Date, end: Date, reason: String) {
        self.id = id ?? "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)"
        self.start = min(start, end)
        self.end = max(start, end)
        self.reason = reason
    }
}

// MARK: - Internal Coordinate & Sampling Math

enum HistoryMath {
    static func timeSpan(
        explicit: ClosedRange<Date>?,
        tracks: [HistoryTrack],
        gaps: [HistoryGapBand]
    ) -> ClosedRange<Date> {
        if let explicit { return explicit }
        let allDates = tracks.flatMap { $0.points.map(\.timestamp) } + gaps.flatMap { [$0.start, $0.end] }
        if let minD = allDates.min(), let maxD = allDates.max(), maxD > minD {
            return minD...maxD
        }
        let now = Date()
        return now.addingTimeInterval(-3600)...now
    }

    static func axisBounds(for side: HistoryAxisSide, tracks: [HistoryTrack]) -> (min: Double, max: Double) {
        let sideTracks = tracks.filter { $0.axis == side }
        let minVal = sideTracks.map(\.minScale).min() ?? 0
        let explicitMax = sideTracks.compactMap(\.maxScale).max()
        let dataMax = sideTracks.flatMap(\.points).map { $0.maxValue ?? $0.value }.max() ?? 100
        let upper = explicitMax ?? max(dataMax * 1.12, minVal + 1.0)
        return (minVal, max(upper, minVal + 1e-6))
    }

    static func xForDate(_ date: Date, in rect: CGRect, span: ClosedRange<Date>) -> CGFloat {
        let total = max(span.upperBound.timeIntervalSince(span.lowerBound), 1e-6)
        let frac = min(max(date.timeIntervalSince(span.lowerBound) / total, 0), 1)
        return rect.minX + CGFloat(frac) * rect.width
    }

    static func dateForX(_ x: CGFloat, in rect: CGRect, span: ClosedRange<Date>) -> Date {
        let frac = min(max(Double((x - rect.minX) / max(rect.width, 1)), 0), 1)
        let total = span.upperBound.timeIntervalSince(span.lowerBound)
        return span.lowerBound.addingTimeInterval(total * frac)
    }

    static func yForValue(_ val: Double, bounds: (min: Double, max: Double), in rect: CGRect) -> CGFloat {
        let norm = min(max((val - bounds.min) / max(bounds.max - bounds.min, 1e-9), 0), 1)
        return rect.maxY - CGFloat(norm) * rect.height
    }

    static func nearestSampleDate(to target: Date, tracks: [HistoryTrack]) -> Date? {
        var best: Date?
        var bestDist = TimeInterval.greatestFiniteMagnitude
        for track in tracks {
            if let pt = nearestPoint(in: track.points, to: target) {
                let dist = abs(pt.timestamp.timeIntervalSince(target))
                if dist < bestDist {
                    bestDist = dist
                    best = pt.timestamp
                }
            }
        }
        return best
    }

    static func nearestPoint(in points: [HistoryPoint], to date: Date) -> HistoryPoint? {
        guard !points.isEmpty else { return nil }
        var lo = 0
        var hi = points.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if points[mid].timestamp < date { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 {
            let dPrev = abs(points[lo - 1].timestamp.timeIntervalSince(date))
            let dCurr = abs(points[lo].timestamp.timeIntervalSince(date))
            return dPrev <= dCurr ? points[lo - 1] : points[lo]
        }
        return points[lo]
    }

    static func splitSegments(
        points: [HistoryPoint],
        gaps: [HistoryGapBand],
        gapBreakSeconds: TimeInterval
    ) -> [[HistoryPoint]] {
        var result: [[HistoryPoint]] = []
        var current: [HistoryPoint] = []
        for pt in points {
            if let prev = current.last {
                let dt = pt.timestamp.timeIntervalSince(prev.timestamp)
                let crossesGap = gaps.contains { prev.timestamp <= $0.end && pt.timestamp >= $0.start }
                if dt > gapBreakSeconds || crossesGap {
                    result.append(current)
                    current = [pt]
                    continue
                }
            }
            current.append(pt)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func formatAxisValue(_ value: Double, track: HistoryTrack?) -> String {
        if let custom = track?.formatValue { return custom(value) }
        let unit = track?.unit ?? ""
        return abs(value) >= 100 ? "\(Int(value.rounded()))\(unit)" : String(format: "%.1f%@", value, unit)
    }

    static let tooltipFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm:ss"
        return f
    }()
}
