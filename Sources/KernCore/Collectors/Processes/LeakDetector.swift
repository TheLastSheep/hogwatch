import Foundation

public struct LeakDetectorConfig: Sendable, Equatable {
    public let windowSize: Int
    public let minSamples: Int
    public let fdGrowthThreshold: Int
    public let minFdFloor: Int
    public let highFdThreshold: Int
    public let memoryGrowthBytesThreshold: UInt64
    public let minMemoryFloorBytes: UInt64
    public let minMemoryGrowthRatio: Double

    public init(
        windowSize: Int = 12,
        minSamples: Int = 5,
        fdGrowthThreshold: Int = 64,
        minFdFloor: Int = 64,
        highFdThreshold: Int = 2048,
        memoryGrowthBytesThreshold: UInt64 = 128 * 1024 * 1024,
        minMemoryFloorBytes: UInt64 = 64 * 1024 * 1024,
        minMemoryGrowthRatio: Double = 1.20
    ) {
        self.windowSize = max(3, windowSize)
        self.minSamples = max(3, min(minSamples, self.windowSize))
        self.fdGrowthThreshold = max(1, fdGrowthThreshold)
        self.minFdFloor = max(0, minFdFloor)
        self.highFdThreshold = max(1, highFdThreshold)
        self.memoryGrowthBytesThreshold = memoryGrowthBytesThreshold
        self.minMemoryFloorBytes = minMemoryFloorBytes
        self.minMemoryGrowthRatio = max(1.0, minMemoryGrowthRatio)
    }
}

public struct LeakSampleKey: Hashable, Sendable {
    public let pid: Int32
    public let startTimestampMs: Int64

    public init(pid: Int32, startTime: Date?) {
        self.pid = pid
        if let startTime {
            self.startTimestampMs = Int64((startTime.timeIntervalSince1970 * 1000.0).rounded())
        } else {
            self.startTimestampMs = 0
        }
    }
}

public final class LeakDetector: @unchecked Sendable {
    private struct SamplePoint {
        let timestamp: Date
        let openFds: Int
        let memoryBytes: UInt64
    }

    private struct TrendMetrics {
        let count: Int
        let first: Double
        let last: Double
        let netGain: Double
        let nonDecreasingSteps: Int
        let strictlyIncreasingSteps: Int
        let maxDropFraction: Double
        let slopePerStep: Double

        var steps: Int { max(1, count - 1) }
        var isSustainedUpward: Bool {
            guard count >= 3 else { return false }
            let monotonicRatio = Double(nonDecreasingSteps) / Double(steps)
            return monotonicRatio >= 0.75
                && strictlyIncreasingSteps >= max(2, steps / 2)
                && maxDropFraction < 0.10
                && slopePerStep > 0
        }
    }

    private let config: LeakDetectorConfig
    private let lock = NSLock()
    private var history: [LeakSampleKey: [SamplePoint]] = [:]

    public init(config: LeakDetectorConfig = LeakDetectorConfig()) {
        self.config = config
    }

    public var trackedProcessCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return history.count
    }

    public func recordAndEvaluate(
        pid: Int32,
        startTime: Date?,
        openFds: Int,
        memoryBytes: UInt64,
        now: Date = Date()
    ) -> (suspected: Bool, reason: String?) {
        let key = LeakSampleKey(pid: pid, startTime: startTime)
        let point = SamplePoint(timestamp: now, openFds: max(0, openFds), memoryBytes: memoryBytes)

        lock.lock()
        var points = history[key] ?? []
        points.append(point)
        if points.count > config.windowSize {
            points.removeFirst(points.count - config.windowSize)
        }
        history[key] = points
        lock.unlock()

        return evaluate(points: points)
    }

    public func prune(activeProcesses: [(pid: Int32, startTime: Date?)]) {
        let activeKeys = Set(activeProcesses.map { LeakSampleKey(pid: $0.pid, startTime: $0.startTime) })
        prune(keepingKeys: activeKeys)
    }

    public func prune(keepingKeys activeKeys: Set<LeakSampleKey>) {
        lock.lock()
        history = history.filter { activeKeys.contains($0.key) }
        lock.unlock()
    }

    public func reset() {
        lock.lock()
        history.removeAll()
        lock.unlock()
    }

    private func evaluate(points: [SamplePoint]) -> (suspected: Bool, reason: String?) {
        guard points.count >= config.minSamples else {
            return (false, nil)
        }

        let fdValues = points.map { Double($0.openFds) }
        let memValues = points.map { Double($0.memoryBytes) }

        let fdTrend = Self.analyzeTrend(fdValues)
        let memTrend = Self.analyzeTrend(memValues)

        let fdSuspected = isFdLeak(trend: fdTrend, latestFds: points.last?.openFds ?? 0)
        let memSuspected = isMemoryLeak(trend: memTrend, latestMem: points.last?.memoryBytes ?? 0)

        var reasons: [String] = []
        if fdSuspected {
            let first = Int(fdTrend.first)
            let last = Int(fdTrend.last)
            let delta = last - first
            if last > config.highFdThreshold {
                reasons.append("High open FD count (\(last)) with upward trend (+\(delta))")
            } else {
                reasons.append("Sustained FD growth (\(first) -> \(last), +\(delta) over \(points.count) samples)")
            }
        }

        if memSuspected {
            let deltaMb = Int((memTrend.netGain / (1024.0 * 1024.0)).rounded())
            let currentMb = Int((Double(points.last?.memoryBytes ?? 0) / (1024.0 * 1024.0)).rounded())
            reasons.append("Sustained memory growth (+\(deltaMb) MiB to \(currentMb) MiB over \(points.count) samples)")
        }

        if reasons.isEmpty {
            return (false, nil)
        }
        return (true, reasons.joined(separator: "; "))
    }

    private func isFdLeak(trend: TrendMetrics, latestFds: Int) -> Bool {
        if latestFds > config.highFdThreshold && trend.netGain > 0 && trend.slopePerStep > 0 {
            return true
        }
        return latestFds >= config.minFdFloor
            && Int(trend.netGain) >= config.fdGrowthThreshold
            && trend.isSustainedUpward
    }

    private func isMemoryLeak(trend: TrendMetrics, latestMem: UInt64) -> Bool {
        guard latestMem >= config.minMemoryFloorBytes else { return false }
        guard trend.first > 0 else { return false }
        let ratio = trend.last / trend.first
        return trend.netGain >= Double(config.memoryGrowthBytesThreshold)
            && ratio >= config.minMemoryGrowthRatio
            && trend.isSustainedUpward
    }

    private static func analyzeTrend(_ values: [Double]) -> TrendMetrics {
        guard values.count >= 2, let first = values.first, let last = values.last else {
            return TrendMetrics(
                count: values.count,
                first: values.first ?? 0,
                last: values.last ?? 0,
                netGain: 0,
                nonDecreasingSteps: 0,
                strictlyIncreasingSteps: 0,
                maxDropFraction: 0,
                slopePerStep: 0
            )
        }

        var nonDecreasing = 0
        var strictlyIncreasing = 0
        var maxDropFraction = 0.0

        for i in 1..<values.count {
            let prev = values[i - 1]
            let curr = values[i]
            if curr >= prev {
                nonDecreasing += 1
                if curr > prev {
                    strictlyIncreasing += 1
                }
            } else if prev > 0 {
                let drop = (prev - curr) / prev
                if drop > maxDropFraction {
                    maxDropFraction = drop
                }
            }
        }

        let n = Double(values.count)
        let meanX = (n - 1.0) / 2.0
        let meanY = values.reduce(0, +) / n
        var num = 0.0
        var den = 0.0
        for (idx, y) in values.enumerated() {
            let dx = Double(idx) - meanX
            num += dx * (y - meanY)
            den += dx * dx
        }
        let slope = den > 0 ? (num / den) : 0

        return TrendMetrics(
            count: values.count,
            first: first,
            last: last,
            netGain: last - first,
            nonDecreasingSteps: nonDecreasing,
            strictlyIncreasingSteps: strictlyIncreasing,
            maxDropFraction: maxDropFraction,
            slopePerStep: slope
        )
    }
}
