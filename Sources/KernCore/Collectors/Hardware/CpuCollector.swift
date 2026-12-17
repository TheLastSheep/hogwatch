import Foundation
import IOKit
import CKernDarwin

public final class CpuCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var previousTicks: [KdCpuCoreTicks]
    private let coreIsPerformance: [Int: Bool]
    private let pCoreCount: Int
    private let eCoreCount: Int
    private let chipBrand: String
    private let hardwareClockHz: UInt64?

    public init() {
        let initial = Self.readRawTicks()
        self.previousTicks = initial
        let topology = Self.detectCoreTopology(coreCount: initial.count)
        self.coreIsPerformance = topology.coreMap
        self.pCoreCount = topology.pCores
        self.eCoreCount = topology.eCores
        self.chipBrand = SysctlReader.string("machdep.cpu.brand_string") ?? "Apple Silicon"
        self.hardwareClockHz = SysctlReader.uint64("hw.cpufrequency") ?? SysctlReader.uint64("hw.cpufrequency_max")
    }

    public func sample(
        thermals: [ThermalSensorReading]? = nil,
        packageWatts: Double? = nil
    ) -> CpuSnapshot {
        sampleWithTickDelta(thermals: thermals, packageWatts: packageWatts).snapshot
    }

    func sampleWithTickDelta(
        thermals: [ThermalSensorReading]? = nil,
        packageWatts: Double? = nil
    ) -> (snapshot: CpuSnapshot, totalDeltaTicks: Int) {
        let current = Self.readRawTicks()

        lock.lock()
        let prev = previousTicks
        previousTicks = current
        lock.unlock()

        let result = computeSnapshot(
            previous: prev,
            current: current,
            thermals: thermals,
            packageWatts: packageWatts
        )
        return result
    }

    private func computeSnapshot(
        previous: [KdCpuCoreTicks],
        current: [KdCpuCoreTicks],
        thermals: [ThermalSensorReading]?,
        packageWatts: Double?
    ) -> (snapshot: CpuSnapshot, totalDeltaTicks: Int) {
        var totalUserDelta: UInt64 = 0
        var totalSysDelta: UInt64 = 0
        var totalIdleDelta: UInt64 = 0
        var loads: [CoreLoadItem] = []
        loads.reserveCapacity(current.count)

        let hasMatchingPrev = previous.count == current.count
        for idx in current.indices {
            let cur = current[idx]
            let isPerf = coreIsPerformance[Int(cur.core_index)] ?? true
            var corePct = 0.0

            if hasMatchingPrev {
                let prv = previous[idx]
                let dUser = safeDelta(cur.user_ticks, prv.user_ticks) + safeDelta(cur.nice_ticks, prv.nice_ticks)
                let dSys = safeDelta(cur.system_ticks, prv.system_ticks)
                let dIdle = safeDelta(cur.idle_ticks, prv.idle_ticks)
                let dTot = dUser + dSys + dIdle

                totalUserDelta += dUser
                totalSysDelta += dSys
                totalIdleDelta += dIdle

                if dTot > 0 {
                    corePct = clampPercent((Double(dUser + dSys) / Double(dTot)) * 100.0)
                }
            }

            loads.append(
                CoreLoadItem(
                    id: Int(cur.core_index),
                    index: Int(cur.core_index),
                    isPerformanceCore: isPerf,
                    percent: corePct
                )
            )
        }

        let grandTotal = totalUserDelta + totalSysDelta + totalIdleDelta
        let userPct: Double
        let sysPct: Double
        let idlePct: Double
        let totalPct: Double

        if grandTotal > 0 {
            let denom = Double(grandTotal)
            userPct = clampPercent((Double(totalUserDelta) / denom) * 100.0)
            sysPct = clampPercent((Double(totalSysDelta) / denom) * 100.0)
            idlePct = clampPercent((Double(totalIdleDelta) / denom) * 100.0)
            totalPct = clampPercent(userPct + sysPct)
        } else {
            userPct = 0
            sysPct = 0
            idlePct = 100
            totalPct = 0
        }

        let freqInfo = resolveFrequencyGHz(totalPercent: totalPct)
        let resolvedThermals = thermals ?? ThermalBatteryCollector.readThermalSensors()
        let dieTemp = pickCpuDieTemperature(from: resolvedThermals)
        let resolvedP = pCoreCount > 0 ? pCoreCount : loads.filter(\.isPerformanceCore).count
        let resolvedE = eCoreCount > 0 ? eCoreCount : loads.filter { !$0.isPerformanceCore }.count

        let snapshot = CpuSnapshot(
            totalPercent: totalPct,
            userPercent: userPct,
            systemPercent: sysPct,
            idlePercent: idlePct,
            frequencyGHz: freqInfo.ghz,
            isFrequencyEstimated: freqInfo.isEstimated,
            packageWatts: packageWatts,
            temperatureCelsius: dieTemp,
            pCoreCount: resolvedP,
            eCoreCount: resolvedE,
            coreLoads: loads
        )
        let deltaInt = Int(min(grandTotal, UInt64(Int.max)))
        return (snapshot, deltaInt)
    }

    private func safeDelta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }

    private func clampPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(100.0, max(0.0, value))
    }

    private func resolveFrequencyGHz(totalPercent: Double) -> (ghz: Double?, isEstimated: Bool) {
        if let hz = hardwareClockHz, hz > 0 {
            return (Double(hz) / 1_000_000_000.0, false)
        }
        let lower = chipBrand.lowercased()
        let range: (minGHz: Double, maxGHz: Double)
        if lower.contains("m5") {
            range = (1.10, 4.60)
        } else if lower.contains("m4") {
            range = (1.05, 4.40)
        } else if lower.contains("m3") {
            range = (1.00, 4.05)
        } else if lower.contains("m2") {
            range = (0.90, 3.50)
        } else if lower.contains("m1") {
            range = (0.90, 3.20)
        } else if lower.contains("apple") {
            range = (1.00, 3.50)
        } else {
            return (nil, false)
        }
        let ratio = min(1.0, max(0.0, totalPercent / 100.0))
        return (range.minGHz + (range.maxGHz - range.minGHz) * ratio, true)
    }

    private func pickCpuDieTemperature(from thermals: [ThermalSensorReading]) -> Double? {
        let cpuTemps = thermals.compactMap { sensor -> Double? in
            let name = sensor.name.lowercased()
            if sensor.category == "CPU"
                || name.contains("tdie")
                || name.contains("soc mtr")
                || name.contains("pacc")
                || name.contains("eacc")
                || name.contains("cpu") {
                return sensor.celsius
            }
            return nil
        }
        if !cpuTemps.isEmpty {
            return cpuTemps.max()
        }
        return thermals.first(where: { $0.category == "System" })?.celsius
    }

    private static func readRawTicks() -> [KdCpuCoreTicks] {
        let capacity = max(64, SysctlReader.int("hw.logicalcpu_max") ?? 64)
        var buffer = [KdCpuCoreTicks](repeating: KdCpuCoreTicks(), count: capacity)
        let count = Int(kd_cpu_ticks(&buffer, Int32(capacity)))
        guard count > 0 else { return [] }
        return Array(buffer.prefix(min(count, buffer.count)))
    }

    static func detectCoreTopology(coreCount: Int) -> (coreMap: [Int: Bool], pCores: Int, eCores: Int) {
        let tiers = readPerfLevelTiers()
        var map = readDeviceTreeCpuClusters()

        if map.count < coreCount {
            // Fallback using sysctl hw.perflevel*; Apple Silicon places E-cores before P-cores.
            let pCount = tiers.pCores
            let eCount = tiers.eCores
            if eCount > 0, pCount > 0, eCount + pCount == coreCount {
                for idx in 0..<coreCount where map[idx] == nil {
                    map[idx] = idx >= eCount
                }
            } else {
                for idx in 0..<coreCount where map[idx] == nil {
                    map[idx] = true
                }
            }
        }

        let resolvedP = tiers.pCores > 0 ? tiers.pCores : (0..<coreCount).filter { map[$0] ?? true }.count
        let resolvedE = tiers.eCores > 0 ? tiers.eCores : max(0, coreCount - resolvedP)
        return (map, resolvedP, resolvedE)
    }

    private static func readPerfLevelTiers() -> (pCores: Int, eCores: Int) {
        let levelCount = SysctlReader.int("hw.nperflevels") ?? 0
        guard levelCount > 0 else {
            let total = SysctlReader.int("hw.physicalcpu") ?? SysctlReader.int("hw.logicalcpu") ?? 0
            return (total, 0)
        }

        var pCores = 0
        var eCores = 0
        for level in 0..<levelCount {
            let name = SysctlReader.string("hw.perflevel\(level).name")?.lowercased() ?? ""
            let count = SysctlReader.int("hw.perflevel\(level).logicalcpu")
                ?? SysctlReader.int("hw.perflevel\(level).physicalcpu")
                ?? 0
            if name.contains("efficien") {
                eCores += count
            } else {
                pCores += count
            }
        }
        return (pCores, eCores)
    }

    private static func readDeviceTreeCpuClusters() -> [Int: Bool] {
        let cpusEntry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpusEntry != IO_OBJECT_NULL else { return [:] }
        defer { IOObjectRelease(cpusEntry) }

        var iter: io_iterator_t = IO_OBJECT_NULL
        guard IORegistryEntryGetChildIterator(cpusEntry, "IODeviceTree", &iter) == KERN_SUCCESS,
              iter != IO_OBJECT_NULL else {
            return [:]
        }
        defer { IOObjectRelease(iter) }

        var result: [Int: Bool] = [:]
        while true {
            let child = IOIteratorNext(iter)
            if child == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(child) }

            guard let props = IORegistryHelper.properties(for: child),
                  let cpuId = IORegistryHelper.intValue(props["logical-cpu-id"]) else {
                continue
            }
            if let cluster = IORegistryHelper.stringValue(props["cluster-type"])?.uppercased() {
                result[cpuId] = !cluster.hasPrefix("E")
            }
        }
        return result
    }
}
