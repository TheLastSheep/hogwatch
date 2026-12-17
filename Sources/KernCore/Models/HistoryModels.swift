import Foundation

public enum HistoryMetricKind: String, Sendable, Codable, CaseIterable, Hashable {
    case cpu
    case cpuMax
    case kernelCpu
    case cpuTemp
    case cpuWatts
    case memUsedPct
    case memUsedBytes
    case swapUsedBytes
    case diskReadBps
    case diskWriteBps
    case netRxBps
    case netTxBps
    case gpuPct
    case gpuTemp
    case batteryPct
    case batteryWatts
    case processCount
    case threadCount
    case fdCount

    public var displayName: String {
        switch self {
        case .cpu: return "CPU Usage"
        case .cpuMax: return "CPU Peak Core"
        case .kernelCpu: return "Kernel CPU"
        case .cpuTemp: return "CPU Temperature"
        case .cpuWatts: return "CPU Power"
        case .memUsedPct: return "Memory Usage (%)"
        case .memUsedBytes: return "Memory Used"
        case .swapUsedBytes: return "Swap Used"
        case .diskReadBps: return "Disk Read"
        case .diskWriteBps: return "Disk Write"
        case .netRxBps: return "Network Download"
        case .netTxBps: return "Network Upload"
        case .gpuPct: return "GPU Usage"
        case .gpuTemp: return "GPU Temperature"
        case .batteryPct: return "Battery Level"
        case .batteryWatts: return "Battery Power"
        case .processCount: return "Process Count"
        case .threadCount: return "Thread Count"
        case .fdCount: return "Open File Descriptors"
        }
    }

    public var unit: String {
        switch self {
        case .cpu, .cpuMax, .kernelCpu, .memUsedPct, .gpuPct, .batteryPct:
            return "%"
        case .cpuTemp, .gpuTemp:
            return "°C"
        case .cpuWatts, .batteryWatts:
            return "W"
        case .memUsedBytes, .swapUsedBytes:
            return "bytes"
        case .diskReadBps, .diskWriteBps, .netRxBps, .netTxBps:
            return "B/s"
        case .processCount, .threadCount, .fdCount:
            return "count"
        }
    }

    public var sqlColumn: String {
        switch self {
        case .cpu: return "cpu"
        case .cpuMax: return "cpu_max"
        case .kernelCpu: return "kernel_cpu"
        case .cpuTemp: return "cpu_temp"
        case .cpuWatts: return "cpu_watts"
        case .memUsedPct: return "mem_used_pct"
        case .memUsedBytes: return "mem_used_bytes"
        case .swapUsedBytes: return "swap_used_bytes"
        case .diskReadBps: return "disk_read_bps"
        case .diskWriteBps: return "disk_write_bps"
        case .netRxBps: return "net_rx_bps"
        case .netTxBps: return "net_tx_bps"
        case .gpuPct: return "gpu_pct"
        case .gpuTemp: return "gpu_temp"
        case .batteryPct: return "battery_pct"
        case .batteryWatts: return "battery_watts"
        case .processCount: return "process_count"
        case .threadCount: return "thread_count"
        case .fdCount: return "fd_count"
        }
    }
}

public struct HistoryFrame: Identifiable, Sendable, Codable, Equatable {
    public var id: Int64 { Int64(timestamp.timeIntervalSince1970 * 1000) }
    public let timestamp: Date
    public let cpu: Double
    public let cpuMax: Double
    public let kernelCpu: Double
    public let cpuTemp: Double?
    public let cpuWatts: Double?
    public let memUsedPct: Double
    public let memUsedBytes: UInt64
    public let swapUsedBytes: UInt64
    public let diskReadBps: UInt64
    public let diskWriteBps: UInt64
    public let netRxBps: UInt64
    public let netTxBps: UInt64
    public let gpuPct: Double?
    public let gpuTemp: Double?
    public let batteryPct: Double?
    public let batteryWatts: Double?
    public let processCount: Int
    public let threadCount: Int
    public let fdCount: Int

    public init(
        timestamp: Date,
        cpu: Double,
        cpuMax: Double,
        kernelCpu: Double,
        cpuTemp: Double? = nil,
        cpuWatts: Double? = nil,
        memUsedPct: Double,
        memUsedBytes: UInt64,
        swapUsedBytes: UInt64 = 0,
        diskReadBps: UInt64 = 0,
        diskWriteBps: UInt64 = 0,
        netRxBps: UInt64 = 0,
        netTxBps: UInt64 = 0,
        gpuPct: Double? = nil,
        gpuTemp: Double? = nil,
        batteryPct: Double? = nil,
        batteryWatts: Double? = nil,
        processCount: Int = 0,
        threadCount: Int = 0,
        fdCount: Int = 0
    ) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.cpuMax = cpuMax
        self.kernelCpu = kernelCpu
        self.cpuTemp = cpuTemp
        self.cpuWatts = cpuWatts
        self.memUsedPct = memUsedPct
        self.memUsedBytes = memUsedBytes
        self.swapUsedBytes = swapUsedBytes
        self.diskReadBps = diskReadBps
        self.diskWriteBps = diskWriteBps
        self.netRxBps = netRxBps
        self.netTxBps = netTxBps
        self.gpuPct = gpuPct
        self.gpuTemp = gpuTemp
        self.batteryPct = batteryPct
        self.batteryWatts = batteryWatts
        self.processCount = processCount
        self.threadCount = threadCount
        self.fdCount = fdCount
    }

    public func value(for metric: HistoryMetricKind) -> Double? {
        switch metric {
        case .cpu: return cpu
        case .cpuMax: return cpuMax
        case .kernelCpu: return kernelCpu
        case .cpuTemp: return cpuTemp
        case .cpuWatts: return cpuWatts
        case .memUsedPct: return memUsedPct
        case .memUsedBytes: return Double(memUsedBytes)
        case .swapUsedBytes: return Double(swapUsedBytes)
        case .diskReadBps: return Double(diskReadBps)
        case .diskWriteBps: return Double(diskWriteBps)
        case .netRxBps: return Double(netRxBps)
        case .netTxBps: return Double(netTxBps)
        case .gpuPct: return gpuPct
        case .gpuTemp: return gpuTemp
        case .batteryPct: return batteryPct
        case .batteryWatts: return batteryWatts
        case .processCount: return Double(processCount)
        case .threadCount: return Double(threadCount)
        case .fdCount: return Double(fdCount)
        }
    }
}

public struct HistorySeriesPoint: Identifiable, Sendable, Codable, Equatable {
    public var id: TimeInterval { timestamp.timeIntervalSince1970 }
    public let timestamp: Date
    public let minValue: Double
    public let avgValue: Double
    public let maxValue: Double
    public let sampleCount: Int

    public init(timestamp: Date, minValue: Double, avgValue: Double, maxValue: Double, sampleCount: Int) {
        self.timestamp = timestamp
        self.minValue = minValue
        self.avgValue = avgValue
        self.maxValue = maxValue
        self.sampleCount = sampleCount
    }
}

public struct HistoryProcessSample: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let timestamp: Date
    public let pid: Int32
    public let name: String
    public let displayName: String
    public let bundleId: String?
    public let category: ProcessCategory
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let diskReadBps: UInt64
    public let diskWriteBps: UInt64
    public let networkBps: UInt64
    public let gpuPercent: Double

    public init(
        id: String? = nil,
        timestamp: Date,
        pid: Int32,
        name: String,
        displayName: String? = nil,
        bundleId: String? = nil,
        category: ProcessCategory = .background,
        cpuPercent: Double = 0,
        memoryBytes: UInt64 = 0,
        diskReadBps: UInt64 = 0,
        diskWriteBps: UInt64 = 0,
        networkBps: UInt64 = 0,
        gpuPercent: Double = 0
    ) {
        self.id = id ?? "\(Int64(timestamp.timeIntervalSince1970)):\(pid)"
        self.timestamp = timestamp
        self.pid = pid
        self.name = name
        self.displayName = displayName ?? name
        self.bundleId = bundleId
        self.category = category
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.diskReadBps = diskReadBps
        self.diskWriteBps = diskWriteBps
        self.networkBps = networkBps
        self.gpuPercent = gpuPercent
    }
}

public enum HistoryEventSeverity: String, Sendable, Codable, CaseIterable, Hashable {
    case info
    case elevated
    case critical
}

public struct HistoryEvent: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let metric: HistoryMetricKind
    public let startTime: Date
    public let endTime: Date
    public let peakTime: Date
    public let peakValue: Double
    public let avgValue: Double
    public let baselineValue: Double
    public let severity: HistoryEventSeverity
    public let summary: String
    public let topProcessName: String?

    public init(
        id: String? = nil,
        metric: HistoryMetricKind,
        startTime: Date,
        endTime: Date,
        peakTime: Date,
        peakValue: Double,
        avgValue: Double,
        baselineValue: Double,
        severity: HistoryEventSeverity,
        summary: String,
        topProcessName: String? = nil
    ) {
        self.id = id ?? "\(metric.rawValue):\(Int64(startTime.timeIntervalSince1970))"
        self.metric = metric
        self.startTime = startTime
        self.endTime = endTime
        self.peakTime = peakTime
        self.peakValue = peakValue
        self.avgValue = avgValue
        self.baselineValue = baselineValue
        self.severity = severity
        self.summary = summary
        self.topProcessName = topProcessName
    }
}

public enum HistoryRangePreset: String, Sendable, Codable, CaseIterable, Hashable {
    case lastHour
    case last6Hours
    case last24Hours
    case last7Days
    case last30Days
    case custom
}

public struct HourlyHeatmapCell: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let dayStart: Date
    public let hour: Int
    public let avgCpu: Double
    public let maxCpu: Double
    public let avgMemoryPct: Double
    public let sampleCount: Int

    public init(
        id: String? = nil,
        dayStart: Date,
        hour: Int,
        avgCpu: Double,
        maxCpu: Double,
        avgMemoryPct: Double,
        sampleCount: Int
    ) {
        self.id = id ?? "\(Int64(dayStart.timeIntervalSince1970)):\(hour)"
        self.dayStart = dayStart
        self.hour = hour
        self.avgCpu = avgCpu
        self.maxCpu = maxCpu
        self.avgMemoryPct = avgMemoryPct
        self.sampleCount = sampleCount
    }
}

public struct HistoryGap: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let startTime: Date
    public let endTime: Date
    public let durationSeconds: TimeInterval
    public let reason: String

    public init(
        id: String? = nil,
        startTime: Date,
        endTime: Date,
        durationSeconds: TimeInterval? = nil,
        reason: String = "Sleep or App Inactive"
    ) {
        self.id = id ?? "\(Int64(startTime.timeIntervalSince1970))-\(Int64(endTime.timeIntervalSince1970))"
        self.startTime = startTime
        self.endTime = endTime
        self.durationSeconds = durationSeconds ?? max(0, endTime.timeIntervalSince(startTime))
        self.reason = reason
    }
}
