import Foundation
import Darwin

public struct ProcessSampleBatch: Sendable, Equatable {
    public let processes: [ProcessInfoItem]
    public let totalThreads: Int
    public let totalOpenFds: Int

    public init(
        processes: [ProcessInfoItem] = [],
        totalThreads: Int = 0,
        totalOpenFds: Int = 0
    ) {
        self.processes = processes
        self.totalThreads = totalThreads
        self.totalOpenFds = totalOpenFds
    }
}

public protocol ProcessSamplingProvider: Sendable {
    func sampleProcesses(now: Date, elapsedSeconds: Double, totalCpuTicks: Int) -> ProcessSampleBatch
}

public actor SystemSampler {
    private let cpuCollector: CpuCollector
    private let memoryCollector: MemoryCollector
    private let gpuCollector: GpuCollector
    private let thermalBatteryCollector: ThermalBatteryCollector
    private let diskCollector: DiskCollector
    private let networkCollector: NetworkCollector
    private let hostSpecsCollector: HostSpecsCollector

    private var processProvider: (any ProcessSamplingProvider)?
    private var lastSampleDate: Date?
    private var timerTask: Task<Void, Never>?
    private var sampleIntervalSeconds: Double = 1.0
    private var continuations: [UUID: AsyncStream<SystemSnapshot>.Continuation] = [:]

    public private(set) var latestSnapshot: SystemSnapshot?
    public private(set) var hostSpecs: HostSpecs

    public init(processProvider: (any ProcessSamplingProvider)? = nil) {
        self.cpuCollector = CpuCollector()
        self.memoryCollector = MemoryCollector()
        self.gpuCollector = GpuCollector()
        self.thermalBatteryCollector = ThermalBatteryCollector()
        self.diskCollector = DiskCollector()
        self.networkCollector = NetworkCollector()
        let specsCollector = HostSpecsCollector()
        self.hostSpecsCollector = specsCollector
        self.hostSpecs = specsCollector.collect()
        self.processProvider = processProvider
    }

    public func currentSnapshot() -> SystemSnapshot? {
        latestSnapshot
    }

    public func setProcessProvider(_ provider: (any ProcessSamplingProvider)?) {
        self.processProvider = provider
    }

    public func setInterval(_ intervalSeconds: Double) {
        self.sampleIntervalSeconds = max(0.25, intervalSeconds)
    }

    @discardableResult
    public func sampleOnce() -> SystemSnapshot {
        let now = Date()
        let elapsedSeconds = lastSampleDate.map { max(0.0, now.timeIntervalSince($0)) } ?? 0.0

        let thermalBattery = thermalBatteryCollector.sample()
        let cpuResult = cpuCollector.sampleWithTickDelta(
            thermals: thermalBattery.thermals,
            packageWatts: thermalBattery.systemLoadWatts
        )
        let memory = memoryCollector.sample()
        let gpus = gpuCollector.sample(thermals: thermalBattery.thermals)
        let disks = diskCollector.sample(now: now, thermals: thermalBattery.thermals)
        let networks = networkCollector.sample(now: now)

        let processBatch: ProcessSampleBatch
        if let provider = processProvider {
            processBatch = provider.sampleProcesses(
                now: now,
                elapsedSeconds: elapsedSeconds,
                totalCpuTicks: cpuResult.totalDeltaTicks
            )
        } else {
            processBatch = ProcessSampleBatch()
        }

        let uptimeSeconds: TimeInterval
        if let boot = hostSpecs.bootTime ?? SysctlReader.bootTime() {
            uptimeSeconds = max(0.0, now.timeIntervalSince(boot))
        } else {
            uptimeSeconds = ProcessInfo.processInfo.systemUptime
        }

        let snapshot = SystemSnapshot(
            timestamp: now,
            uptimeSeconds: uptimeSeconds,
            cpu: cpuResult.snapshot,
            memory: memory,
            disks: disks,
            networks: networks,
            gpus: gpus,
            battery: thermalBattery.battery,
            thermals: thermalBattery.thermals,
            processes: processBatch.processes,
            totalThreads: processBatch.totalThreads,
            totalOpenFds: processBatch.totalOpenFds,
            isElevated: geteuid() == 0,
            hostSpecs: hostSpecs
        )

        lastSampleDate = now
        latestSnapshot = snapshot
        for continuation in continuations.values {
            continuation.yield(snapshot)
        }
        return snapshot
    }

    public func start(
        intervalSeconds: Double = 1.0,
        onSample: (@Sendable (SystemSnapshot) -> Void)? = nil
    ) {
        stop()
        sampleIntervalSeconds = max(0.25, intervalSeconds)

        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let snapshot = await self.sampleOnce()
                onSample?(snapshot)

                let interval = await self.currentInterval()
                let nanos = UInt64(max(0.25, interval) * 1_000_000_000.0)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    public func stop() {
        timerTask?.cancel()
        timerTask = nil
    }

    public func snapshotStream() -> AsyncStream<SystemSnapshot> {
        let id = UUID()
        return AsyncStream { continuation in
            continuations[id] = continuation
            if let latestSnapshot {
                continuation.yield(latestSnapshot)
            }
            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.removeContinuation(id: id)
                }
            }
        }
    }

    private func currentInterval() -> Double {
        sampleIntervalSeconds
    }

    private func removeContinuation(id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
