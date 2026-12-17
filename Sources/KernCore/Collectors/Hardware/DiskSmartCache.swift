import Foundation
import IOKit

struct CachedDiskUtilInfo {
    let smartStatus: SmartHealthStatus
    let healthPercent: Int?
    let powerOnHours: Int?
    let dataReadBytes: UInt64?
    let dataWrittenBytes: UInt64?
    let unsafeShutdowns: Int?
    let mediaErrors: Int?
    let temperatureCelsius: Double?
}

struct DiskUtilCacheSnapshot {
    let fetchedAt: Date
    let apfsContainerToDisk: [String: String]
    let perDiskInfo: [String: CachedDiskUtilInfo]
}

final class DiskSmartCache: @unchecked Sendable {
    private let condition = NSCondition()
    private let refreshQueue = DispatchQueue(label: "com.hogwatch.mac.disk.smart", qos: .utility)
    private var cache: DiskUtilCacheSnapshot?
    private var isRefreshing = false
    private var coldWaiters = 0
    private let ttl: TimeInterval
    private let emptyApfsRetryInterval: TimeInterval
    private let apfsFetcher: @Sendable () -> [String: String]
    private let diskInfoFetcher: @Sendable (String) -> CachedDiskUtilInfo?

    var coldWaiterCount: Int {
        condition.lock()
        defer { condition.unlock() }
        return coldWaiters
    }

    init(
        ttl: TimeInterval = 45.0,
        emptyApfsRetryInterval: TimeInterval = 5.0,
        apfsFetcher: (@Sendable () -> [String: String])? = nil,
        diskInfoFetcher: (@Sendable (String) -> CachedDiskUtilInfo?)? = nil
    ) {
        self.ttl = ttl
        self.emptyApfsRetryInterval = emptyApfsRetryInterval
        self.apfsFetcher = apfsFetcher ?? { Self.fetchApfsContainerMapping() }
        self.diskInfoFetcher = diskInfoFetcher ?? { Self.fetchDiskUtilInfo(bsdName: $0) }
    }

    func snapshot(for bsdNames: [String], now: Date) -> DiskUtilCacheSnapshot {
        condition.lock()
        if cache == nil && isRefreshing {
            coldWaiters += 1
            while cache == nil && isRefreshing {
                condition.wait()
            }
            coldWaiters -= 1
        }
        if let existing = cache {
            let age = now.timeIntervalSince(existing.fetchedAt)
            let expired = age >= ttl
            let missing = bsdNames.contains { existing.perDiskInfo[$0] == nil }
            let apfsNeedsRetry = !bsdNames.isEmpty && existing.apfsContainerToDisk.isEmpty && age >= emptyApfsRetryInterval
            if !expired && !missing && !apfsNeedsRetry {
                condition.unlock()
                return existing
            }
            if !isRefreshing {
                isRefreshing = true
                condition.unlock()
                scheduleBackgroundRefresh(bsdNames: bsdNames, now: now, fallback: existing)
                return existing
            }
            condition.unlock()
            return existing
        }

        isRefreshing = true
        condition.unlock()

        let fresh = fetchSnapshot(bsdNames: bsdNames, now: now, fallback: nil)
        condition.lock()
        cache = fresh
        isRefreshing = false
        condition.broadcast()
        condition.unlock()
        return fresh
    }

    private func scheduleBackgroundRefresh(bsdNames: [String], now: Date, fallback: DiskUtilCacheSnapshot?) {
        refreshQueue.async { [weak self] in
            guard let self else { return }
            let fresh = self.fetchSnapshot(bsdNames: bsdNames, now: now, fallback: fallback)
            self.condition.lock()
            self.cache = fresh
            self.isRefreshing = false
            self.condition.broadcast()
            self.condition.unlock()
        }
    }

    private func fetchSnapshot(bsdNames: [String], now: Date, fallback: DiskUtilCacheSnapshot?) -> DiskUtilCacheSnapshot {
        let fetchedApfs = apfsFetcher()
        let apfsMap = fetchedApfs.isEmpty ? (fallback?.apfsContainerToDisk ?? [:]) : fetchedApfs
        var infoMap: [String: CachedDiskUtilInfo] = [:]
        for bsd in bsdNames {
            if let info = diskInfoFetcher(bsd) ?? fallback?.perDiskInfo[bsd] {
                infoMap[bsd] = info
            }
        }
        return DiskUtilCacheSnapshot(
            fetchedAt: now,
            apfsContainerToDisk: apfsMap,
            perDiskInfo: infoMap
        )
    }

    static func stripPartitionSuffix(_ bsdName: String) -> String {
        guard let diskRange = bsdName.range(of: #"^disk\d+"#, options: .regularExpression) else {
            return bsdName
        }
        return String(bsdName[diskRange])
    }

    static func fetchApfsContainerMappingViaIORegistry() -> [String: String] {
        var map: [String: String] = [:]
        IORegistryHelper.matchingServices(className: "AppleAPFSMedia") { service in
            guard let containerProps = IORegistryHelper.properties(for: service),
                  let containerBsd = IORegistryHelper.stringValue(containerProps["BSD Name"]) else {
                return
            }
            let container = Self.stripPartitionSuffix(containerBsd)
            guard !container.isEmpty else { return }

            var resolvedDisk: String?
            var fallbackDisk: String?
            var current = service
            IOObjectRetain(current)

            for _ in 0..<6 {
                var parent: io_registry_entry_t = IO_OBJECT_NULL
                let kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
                IOObjectRelease(current)
                current = IO_OBJECT_NULL
                guard kr == KERN_SUCCESS, parent != IO_OBJECT_NULL else { break }
                current = parent

                guard let props = IORegistryHelper.properties(for: current),
                      let bsd = IORegistryHelper.stringValue(props["BSD Name"]) else {
                    continue
                }
                let candidate = Self.stripPartitionSuffix(bsd)
                guard !candidate.isEmpty, candidate != container else { continue }
                fallbackDisk = fallbackDisk ?? candidate
                if IORegistryHelper.boolValue(props["Whole"]) == true {
                    resolvedDisk = candidate
                    break
                }
            }
            if current != IO_OBJECT_NULL {
                IOObjectRelease(current)
            }

            if let physical = resolvedDisk ?? fallbackDisk {
                map[container] = physical
            }
        }
        return map
    }

    private static func fetchApfsContainerMapping() -> [String: String] {
        let ioMap = fetchApfsContainerMappingViaIORegistry()
        if !ioMap.isEmpty {
            return ioMap
        }
        // Fallback only: IORegistry normally resolves every container; keep diskutil in case the registry layout changes.
        let res = ProcessSubprocessRunner.runData(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["apfs", "list", "-plist"],
            timeout: 5.0,
            captureStderr: false
        )
        guard !res.timedOut, res.exitCode == 0,
              let plist = try? PropertyListSerialization.propertyList(from: res.stdout, format: nil) as? [String: Any],
              let containers = plist["Containers"] as? [[String: Any]] else {
            return [:]
        }

        var map: [String: String] = [:]
        for container in containers {
            guard let ref = container["ContainerReference"] as? String else { continue }
            var storeId = container["DesignatedPhysicalStore"] as? String
            if storeId == nil,
               let stores = container["PhysicalStores"] as? [[String: Any]] {
                storeId = stores.first?["DeviceIdentifier"] as? String
            }
            if let storeId {
                map[ref] = Self.stripPartitionSuffix(storeId)
            }
        }
        return map
    }

    private static func fetchDiskUtilInfo(bsdName: String) -> CachedDiskUtilInfo? {
        let res = ProcessSubprocessRunner.runData(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["info", "-plist", bsdName],
            timeout: 5.0,
            captureStderr: false
        )
        guard !res.timedOut, res.exitCode == 0,
              let plist = try? PropertyListSerialization.propertyList(from: res.stdout, format: nil) as? [String: Any] else {
            return nil
        }

        let rawSmart = (plist["SMARTStatus"] as? String ?? "").lowercased()
        let smartStatus: SmartHealthStatus
        if rawSmart.contains("verified") {
            smartStatus = .verified
        } else if rawSmart.contains("failing") || rawSmart.contains("fail") {
            smartStatus = .failing
        } else if rawSmart.contains("warn") {
            smartStatus = .warning
        } else {
            smartStatus = .unknown
        }

        let smartDict = plist["SMARTDeviceSpecificKeysMayVaryNotGuaranteed"] as? [String: Any] ?? [:]
        let pctUsed = IORegistryHelper.intValue(smartDict["PERCENTAGE_USED"])
        let healthPct = pctUsed.map { max(0, min(100, 100 - $0)) }
        let powerOnHours = IORegistryHelper.intValue(smartDict["POWER_ON_HOURS_0"])
        let unitsRead = IORegistryHelper.uint64Value(smartDict["DATA_UNITS_READ_0"])
        let unitsWritten = IORegistryHelper.uint64Value(smartDict["DATA_UNITS_WRITTEN_0"])
        let unsafeShutdowns = IORegistryHelper.intValue(smartDict["UNSAFE_SHUTDOWNS_0"])
        let mediaErrors = IORegistryHelper.intValue(smartDict["MEDIA_ERRORS_0"])

        var tempCelsius: Double?
        if let rawTemp = IORegistryHelper.intValue(smartDict["TEMPERATURE"]), rawTemp > 150, rawTemp < 450 {
            tempCelsius = Double(rawTemp) - 273.15
        }

        return CachedDiskUtilInfo(
            smartStatus: smartStatus,
            healthPercent: healthPct,
            powerOnHours: powerOnHours,
            dataReadBytes: unitsRead.map { $0 &* 512_000 },
            dataWrittenBytes: unitsWritten.map { $0 &* 512_000 },
            unsafeShutdowns: unsafeShutdowns,
            mediaErrors: mediaErrors,
            temperatureCelsius: tempCelsius
        )
    }
}
