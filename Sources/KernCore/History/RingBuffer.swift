import Foundation

public struct RingBuffer<Element: Sendable>: Sendable {
    private var storage: [Element?]
    private var writeIndex: Int = 0
    public private(set) var count: Int = 0
    public let capacity: Int

    public init(capacity: Int) {
        precondition(capacity > 0, "RingBuffer capacity must be > 0")
        self.capacity = capacity
        self.storage = Array(repeating: nil, count: capacity)
    }

    public var isEmpty: Bool { count == 0 }
    public var isFull: Bool { count == capacity }

    public var latest: Element? {
        guard count > 0 else { return nil }
        let idx = (writeIndex - 1 + capacity) % capacity
        return storage[idx]
    }

    public mutating func append(_ element: Element) {
        storage[writeIndex] = element
        writeIndex = (writeIndex + 1) % capacity
        if count < capacity {
            count += 1
        }
    }

    public mutating func removeAll() {
        storage = Array(repeating: nil, count: capacity)
        writeIndex = 0
        count = 0
    }

    public func toArray() -> [Element] {
        guard count > 0 else { return [] }
        var result: [Element] = []
        result.reserveCapacity(count)
        let start = count < capacity ? 0 : writeIndex
        for offset in 0..<count {
            let idx = (start + offset) % capacity
            if let item = storage[idx] {
                result.append(item)
            }
        }
        return result
    }

    public func suffix(_ maxCount: Int) -> [Element] {
        guard maxCount > 0, count > 0 else { return [] }
        let take = min(maxCount, count)
        var result: [Element] = []
        result.reserveCapacity(take)
        let start = (writeIndex - take + capacity) % capacity
        for offset in 0..<take {
            let idx = (start + offset) % capacity
            if let item = storage[idx] {
                result.append(item)
            }
        }
        return result
    }
}

public final class LiveMetricsBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: RingBuffer<HistoryFrame>
    private var perCoreLoads: [Int: RingBuffer<Double>] = [:]
    private let coreSampleCapacity: Int

    public init(capacity: Int = 600, coreSampleCapacity: Int = 120) {
        self.frames = RingBuffer(capacity: max(1, capacity))
        self.coreSampleCapacity = max(1, coreSampleCapacity)
    }

    public var capacity: Int { frames.capacity }

    public func append(snapshot: SystemSnapshot) {
        let frame = Self.frame(from: snapshot)
        lock.lock()
        frames.append(frame)
        for core in snapshot.cpu.coreLoads {
            var buf = perCoreLoads[core.index] ?? RingBuffer<Double>(capacity: coreSampleCapacity)
            buf.append(core.percent)
            perCoreLoads[core.index] = buf
        }
        lock.unlock()
    }

    public func append(frame: HistoryFrame) {
        lock.lock()
        frames.append(frame)
        lock.unlock()
    }

    public func latestFrame() -> HistoryFrame? {
        lock.lock()
        defer { lock.unlock() }
        return frames.latest
    }

    public func allFrames() -> [HistoryFrame] {
        lock.lock()
        defer { lock.unlock() }
        return frames.toArray()
    }

    public func recentFrames(count: Int) -> [HistoryFrame] {
        lock.lock()
        defer { lock.unlock() }
        return frames.suffix(count)
    }

    public func frames(since cutoff: Date) -> [HistoryFrame] {
        lock.lock()
        let all = frames.toArray()
        lock.unlock()
        return all.filter { $0.timestamp >= cutoff }
    }

    public func series(for metric: HistoryMetricKind, count: Int = 60) -> [Double] {
        recentFrames(count: count).compactMap { $0.value(for: metric) }
    }

    public func coreHistory(coreIndex: Int, count: Int = 60) -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        return perCoreLoads[coreIndex]?.suffix(count) ?? []
    }

    public func clear() {
        lock.lock()
        frames.removeAll()
        perCoreLoads.removeAll()
        lock.unlock()
    }

    public static func frame(from snapshot: SystemSnapshot) -> HistoryFrame {
        let peakCore = snapshot.cpu.coreLoads.map(\.percent).max() ?? snapshot.cpu.totalPercent
        let diskRead = snapshot.disks.reduce(UInt64(0)) { $0 &+ $1.readBytesPerSec }
        let diskWrite = snapshot.disks.reduce(UInt64(0)) { $0 &+ $1.writeBytesPerSec }
        let netIfs = snapshot.networks.filter { $0.interfaceType.lowercased() != "loopback" && $0.bsdName != "lo0" }
        let netRx = netIfs.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec }
        let netTx = netIfs.reduce(UInt64(0)) { $0 &+ $1.txBytesPerSec }
        let primaryGpu = snapshot.gpus.first

        return HistoryFrame(
            timestamp: snapshot.timestamp,
            cpu: snapshot.cpu.totalPercent,
            cpuMax: peakCore,
            kernelCpu: snapshot.cpu.systemPercent,
            cpuTemp: snapshot.cpu.temperatureCelsius,
            cpuWatts: snapshot.cpu.packageWatts,
            memUsedPct: snapshot.memory.usedPercent,
            memUsedBytes: snapshot.memory.usedBytes,
            swapUsedBytes: snapshot.memory.swapUsedBytes,
            diskReadBps: diskRead,
            diskWriteBps: diskWrite,
            netRxBps: netRx,
            netTxBps: netTx,
            gpuPct: primaryGpu?.utilizationPercent,
            gpuTemp: primaryGpu?.temperatureCelsius,
            batteryPct: snapshot.battery?.chargePercent,
            batteryWatts: snapshot.battery?.powerWatts,
            processCount: snapshot.processes.count,
            threadCount: snapshot.totalThreads,
            fdCount: snapshot.totalOpenFds
        )
    }
}
