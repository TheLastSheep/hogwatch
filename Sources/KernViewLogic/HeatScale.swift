import KernCore
import Foundation

/// Normalized `0...1` heatmap intensity per telemetry column for a process row.
public struct ProcessHeatProfile: Sendable, Codable, Equatable, Hashable {
    public let cpu: Double
    public let memory: Double
    public let diskRead: Double
    public let diskWrite: Double
    public let network: Double
    public let gpu: Double

    public static let zero = ProcessHeatProfile(
        cpu: 0, memory: 0, diskRead: 0, diskWrite: 0, network: 0, gpu: 0
    )

    public init(
        cpu: Double,
        memory: Double,
        diskRead: Double,
        diskWrite: Double,
        network: Double,
        gpu: Double
    ) {
        self.cpu = cpu
        self.memory = memory
        self.diskRead = diskRead
        self.diskWrite = diskWrite
        self.network = network
        self.gpu = gpu
    }
}

/// Aggregated column metrics for headers, app groups, and the process table summary row.
public struct ProcessColumnTotals: Sendable, Codable, Equatable, Hashable {
    public let processCount: Int
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let diskReadBytesPerSec: UInt64
    public let diskWriteBytesPerSec: UInt64
    public let networkBytesPerSec: UInt64
    public let gpuPercent: Double
    public let threads: Int
    public let openFds: Int

    public static let zero = ProcessColumnTotals(
        processCount: 0,
        cpuPercent: 0,
        memoryBytes: 0,
        diskReadBytesPerSec: 0,
        diskWriteBytesPerSec: 0,
        networkBytesPerSec: 0,
        gpuPercent: 0,
        threads: 0,
        openFds: 0
    )

    public init(
        processCount: Int,
        cpuPercent: Double,
        memoryBytes: UInt64,
        diskReadBytesPerSec: UInt64,
        diskWriteBytesPerSec: UInt64,
        networkBytesPerSec: UInt64,
        gpuPercent: Double,
        threads: Int,
        openFds: Int
    ) {
        self.processCount = processCount
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.diskReadBytesPerSec = diskReadBytesPerSec
        self.diskWriteBytesPerSec = diskWriteBytesPerSec
        self.networkBytesPerSec = networkBytesPerSec
        self.gpuPercent = gpuPercent
        self.threads = threads
        self.openFds = openFds
    }

    public static func compute(from processes: [ProcessInfoItem]) -> ProcessColumnTotals {
        var cpu = 0.0
        var memory: UInt64 = 0
        var diskRead: UInt64 = 0
        var diskWrite: UInt64 = 0
        var network: UInt64 = 0
        var gpu = 0.0
        var threads = 0
        var fds = 0

        for item in processes {
            cpu += item.cpuPercent
            memory &+= item.memoryBytes
            diskRead &+= item.diskReadBytesPerSec
            diskWrite &+= item.diskWriteBytesPerSec
            network &+= item.networkBytesPerSec
            gpu += item.gpuPercent
            threads += item.threads
            fds += item.openFds
        }

        return ProcessColumnTotals(
            processCount: processes.count,
            cpuPercent: cpu,
            memoryBytes: memory,
            diskReadBytesPerSec: diskRead,
            diskWriteBytesPerSec: diskWrite,
            networkBytesPerSec: network,
            gpuPercent: gpu,
            threads: threads,
            openFds: fds
        )
    }
}

/// Sortable columns in the process table.
public enum ProcessSortColumn: String, Sendable, Codable, CaseIterable, Hashable {
    case name
    case pid
    case cpu
    case memory
    case diskRead
    case diskWrite
    case network
    case gpu
    case threads
    case fds
}

/// Deterministic sort specification with multi-level tie-breakers so equal rows stay stable.
public struct ProcessSortDescriptor: Sendable, Codable, Equatable, Hashable {
    public var column: ProcessSortColumn
    public var ascending: Bool

    public init(column: ProcessSortColumn = .name, ascending: Bool = true) {
        self.column = column
        self.ascending = ascending
    }

    public func areInIncreasingOrder(_ lhs: ProcessInfoItem, _ rhs: ProcessInfoItem) -> Bool {
        let primary = comparePrimary(lhs, rhs)
        if primary != .orderedSame {
            return ascending ? (primary == .orderedAscending) : (primary == .orderedDescending)
        }
        return compareTieBreakers(lhs, rhs) == .orderedAscending
    }

    public func areGroupsInIncreasingOrder(
        lhsName: String,
        lhsPid: Int32,
        lhsTotals: ProcessColumnTotals,
        rhsName: String,
        rhsPid: Int32,
        rhsTotals: ProcessColumnTotals
    ) -> Bool {
        let primary = compareGroupTotals(
            lhsName: lhsName, lhsPid: lhsPid, lhsTotals: lhsTotals,
            rhsName: rhsName, rhsPid: rhsPid, rhsTotals: rhsTotals
        )
        if primary != .orderedSame {
            return ascending ? (primary == .orderedAscending) : (primary == .orderedDescending)
        }
        let nameCmp = lhsName.localizedCaseInsensitiveCompare(rhsName)
        if nameCmp != .orderedSame { return nameCmp == .orderedAscending }
        return lhsPid < rhsPid
    }

    private func comparePrimary(_ lhs: ProcessInfoItem, _ rhs: ProcessInfoItem) -> ComparisonResult {
        switch column {
        case .name:
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        case .pid:
            return compareScalar(lhs.pid, rhs.pid)
        case .cpu:
            return compareDouble(lhs.cpuPercent, rhs.cpuPercent)
        case .memory:
            return compareScalar(lhs.memoryBytes, rhs.memoryBytes)
        case .diskRead:
            return compareScalar(lhs.diskReadBytesPerSec, rhs.diskReadBytesPerSec)
        case .diskWrite:
            return compareScalar(lhs.diskWriteBytesPerSec, rhs.diskWriteBytesPerSec)
        case .network:
            return compareScalar(lhs.networkBytesPerSec, rhs.networkBytesPerSec)
        case .gpu:
            return compareDouble(lhs.gpuPercent, rhs.gpuPercent)
        case .threads:
            return compareScalar(lhs.threads, rhs.threads)
        case .fds:
            return compareScalar(lhs.openFds, rhs.openFds)
        }
    }

    private func compareGroupTotals(
        lhsName: String,
        lhsPid: Int32,
        lhsTotals: ProcessColumnTotals,
        rhsName: String,
        rhsPid: Int32,
        rhsTotals: ProcessColumnTotals
    ) -> ComparisonResult {
        switch column {
        case .name: return lhsName.localizedCaseInsensitiveCompare(rhsName)
        case .pid: return compareScalar(lhsPid, rhsPid)
        case .cpu: return compareDouble(lhsTotals.cpuPercent, rhsTotals.cpuPercent)
        case .memory: return compareScalar(lhsTotals.memoryBytes, rhsTotals.memoryBytes)
        case .diskRead: return compareScalar(lhsTotals.diskReadBytesPerSec, rhsTotals.diskReadBytesPerSec)
        case .diskWrite: return compareScalar(lhsTotals.diskWriteBytesPerSec, rhsTotals.diskWriteBytesPerSec)
        case .network: return compareScalar(lhsTotals.networkBytesPerSec, rhsTotals.networkBytesPerSec)
        case .gpu: return compareDouble(lhsTotals.gpuPercent, rhsTotals.gpuPercent)
        case .threads: return compareScalar(lhsTotals.threads, rhsTotals.threads)
        case .fds: return compareScalar(lhsTotals.openFds, rhsTotals.openFds)
        }
    }

    private func compareTieBreakers(_ lhs: ProcessInfoItem, _ rhs: ProcessInfoItem) -> ComparisonResult {
        let cpuCmp = compareDouble(rhs.cpuPercent, lhs.cpuPercent)
        if cpuCmp != .orderedSame { return cpuCmp }
        let memCmp = compareScalar(rhs.memoryBytes, lhs.memoryBytes)
        if memCmp != .orderedSame { return memCmp }
        let nameCmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        if nameCmp != .orderedSame { return nameCmp }
        return compareScalar(lhs.pid, rhs.pid)
    }

    private func compareScalar<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        if a < b { return .orderedAscending }
        if a > b { return .orderedDescending }
        return .orderedSame
    }

    private func compareDouble(_ a: Double, _ b: Double) -> ComparisonResult {
        let da = a.isFinite ? a : 0
        let db = b.isFinite ? b : 0
        if abs(da - db) < 0.0001 { return .orderedSame }
        return da < db ? .orderedAscending : .orderedDescending
    }
}

/// Computes `0...1` heatmap intensities matching HogWatch's translucent amber table cell shading.
public enum HeatScale {
    private static let fallbackMemoryBytes: UInt64 = 16 * 1024 * 1024 * 1024

    /// Computes normalized CPU heat (`0` below `1.5%`, scaling smoothly up to `1.0` at `100%`).
    public static func cpuHeat(_ percent: Double) -> Double {
        guard percent.isFinite, percent > 1.5 else { return 0 }
        if percent < 10.0 {
            return clamp01(0.04 + (percent - 1.5) / 8.5 * 0.20)
        }
        if percent < 50.0 {
            return clamp01(0.24 + (percent - 10.0) / 40.0 * 0.36)
        }
        return clamp01(0.60 + (percent - 50.0) / 50.0 * 0.40)
    }

    /// Computes normalized Memory heat relative to system RAM (`0` below `200 MiB` and `< 1%`).
    public static func memoryHeat(_ bytes: UInt64, totalSystemBytes: UInt64) -> Double {
        let total = totalSystemBytes > 0 ? totalSystemBytes : fallbackMemoryBytes
        let ratio = Double(bytes) / Double(total)
        let thresholdBytes: UInt64 = 200 * 1024 * 1024
        if bytes < thresholdBytes && ratio < 0.01 {
            return 0
        }
        let normalized = sqrt(max(0, ratio) / 0.25)
        return clamp01(normalized)
    }

    /// Computes normalized Disk R/W heat (`0` below `1 MiB/s`, logarithmic up to `200 MiB/s`).
    public static func diskRateHeat(_ bytesPerSec: UInt64) -> Double {
        let threshold: Double = 1_048_576
        let value = Double(bytesPerSec)
        guard value >= threshold else { return 0 }
        let mbps = value / threshold
        let scaled = 0.08 + 0.92 * (log10(mbps) / log10(200.0))
        return clamp01(scaled)
    }

    /// Computes normalized Network rate heat (`0` below `512 KiB/s`, logarithmic up to `100 MiB/s`).
    public static func networkRateHeat(_ bytesPerSec: UInt64) -> Double {
        let threshold: Double = 524_288
        let value = Double(bytesPerSec)
        guard value >= threshold else { return 0 }
        let ratio = value / 1_048_576.0
        let scaled = 0.10 + 0.90 * (log10(max(1.0, ratio * 2.0)) / log10(200.0))
        return clamp01(scaled)
    }

    /// Computes normalized GPU heat (`0` below `1.5%`, scaling smoothly up to `100%`).
    public static func gpuHeat(_ percent: Double) -> Double {
        guard percent.isFinite, percent > 1.5 else { return 0 }
        return clamp01(0.05 + sqrt((percent - 1.5) / 98.5) * 0.95)
    }

    /// Builds a complete heat profile for an individual process.
    public static func profile(
        for process: ProcessInfoItem,
        totalSystemMemoryBytes: UInt64
    ) -> ProcessHeatProfile {
        ProcessHeatProfile(
            cpu: cpuHeat(process.cpuPercent),
            memory: memoryHeat(process.memoryBytes, totalSystemBytes: totalSystemMemoryBytes),
            diskRead: diskRateHeat(process.diskReadBytesPerSec),
            diskWrite: diskRateHeat(process.diskWriteBytesPerSec),
            network: networkRateHeat(process.networkBytesPerSec),
            gpu: gpuHeat(process.gpuPercent)
        )
    }

    /// Builds a complete heat profile from aggregated column totals (app groups or category headers).
    public static func profile(
        for totals: ProcessColumnTotals,
        totalSystemMemoryBytes: UInt64
    ) -> ProcessHeatProfile {
        ProcessHeatProfile(
            cpu: cpuHeat(totals.cpuPercent),
            memory: memoryHeat(totals.memoryBytes, totalSystemBytes: totalSystemMemoryBytes),
            diskRead: diskRateHeat(totals.diskReadBytesPerSec),
            diskWrite: diskRateHeat(totals.diskWriteBytesPerSec),
            network: networkRateHeat(totals.networkBytesPerSec),
            gpu: gpuHeat(totals.gpuPercent)
        )
    }

    private static func clamp01(_ value: Double) -> Double {
        min(1.0, max(0.0, value))
    }
}
