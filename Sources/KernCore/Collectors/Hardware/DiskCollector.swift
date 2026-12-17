import Foundation
import IOKit

public final class DiskCollector: @unchecked Sendable {
    private struct RawDiskStats {
        let readBytes: UInt64
        let writeBytes: UInt64
        let readOps: UInt64
        let writeOps: UInt64
        let readTimeNs: UInt64
        let writeTimeNs: UInt64
    }

    private struct IoDiskEntry {
        let bsdName: String
        let model: String
        let revision: String?
        let mediaType: String
        let capacityBytes: UInt64
        let trimSupported: Bool
        let isInternal: Bool
        let stats: RawDiskStats
    }

    private let lock = NSLock()
    private var previousStats: [String: RawDiskStats] = [:]
    private var previousSampleTime: Date?
    private let smartCache = DiskSmartCache()

    public init() {}

    public func sample(
        now: Date = Date(),
        thermals: [ThermalSensorReading] = []
    ) -> [DiskSnapshot] {
        let entries = readIoBlockDevices()
        let cache = smartCache.snapshot(for: entries.map(\.bsdName), now: now)
        let mountedVolumes = readMountedVolumes(apfsContainerToDisk: cache.apfsContainerToDisk)

        lock.lock()
        let prevStatsMap = previousStats
        let prevTime = previousSampleTime
        var nextStatsMap: [String: RawDiskStats] = [:]
        for entry in entries {
            nextStatsMap[entry.bsdName] = entry.stats
        }
        previousStats = nextStatsMap
        previousSampleTime = now
        lock.unlock()

        let dt = prevTime.map { now.timeIntervalSince($0) } ?? 0
        let storageTemp = thermals.first(where: { $0.category == "Storage" })?.celsius

        return entries.map { entry in
            buildSnapshot(
                entry: entry,
                previous: prevStatsMap[entry.bsdName],
                elapsedSeconds: dt,
                smart: cache.perDiskInfo[entry.bsdName],
                fallbackTemp: entry.isInternal ? storageTemp : nil,
                volumes: (mountedVolumes[entry.bsdName] ?? []).sorted { lhs, rhs in
                    if lhs.isBootVolume != rhs.isBootVolume { return lhs.isBootVolume }
                    return lhs.name < rhs.name
                }
            )
        }
        .sorted { lhs, rhs in
            let lBoot = lhs.volumes.contains(where: \.isBootVolume)
            let rBoot = rhs.volumes.contains(where: \.isBootVolume)
            if lBoot != rBoot { return lBoot }
            return lhs.bsdName < rhs.bsdName
        }
    }

    private func buildSnapshot(
        entry: IoDiskEntry,
        previous: RawDiskStats?,
        elapsedSeconds: Double,
        smart: CachedDiskUtilInfo?,
        fallbackTemp: Double?,
        volumes: [DiskVolumeInfo]
    ) -> DiskSnapshot {
        var readBps: UInt64 = 0
        var writeBps: UInt64 = 0
        var readIops = 0.0
        var writeIops = 0.0
        var activePct = 0.0
        var avgLatencyMs: Double?

        if let prev = previous, elapsedSeconds >= 0.05 {
            let dReadBytes = safeDelta(entry.stats.readBytes, prev.readBytes)
            let dWriteBytes = safeDelta(entry.stats.writeBytes, prev.writeBytes)
            let dReadOps = safeDelta(entry.stats.readOps, prev.readOps)
            let dWriteOps = safeDelta(entry.stats.writeOps, prev.writeOps)
            let dReadTime = safeDelta(entry.stats.readTimeNs, prev.readTimeNs)
            let dWriteTime = safeDelta(entry.stats.writeTimeNs, prev.writeTimeNs)

            readBps = UInt64(Double(dReadBytes) / elapsedSeconds)
            writeBps = UInt64(Double(dWriteBytes) / elapsedSeconds)
            readIops = Double(dReadOps) / elapsedSeconds
            writeIops = Double(dWriteOps) / elapsedSeconds

            let busyNs = Double(dReadTime + dWriteTime)
            activePct = min(100.0, max(0.0, (busyNs / (elapsedSeconds * 1_000_000_000.0)) * 100.0))

            let totalOps = dReadOps + dWriteOps
            if totalOps > 0 {
                avgLatencyMs = busyNs / Double(totalOps) / 1_000_000.0
            }
        }

        return DiskSnapshot(
            id: entry.bsdName,
            bsdName: entry.bsdName,
            model: entry.model,
            revision: entry.revision,
            mediaType: entry.mediaType,
            capacityBytes: entry.capacityBytes,
            trimSupported: entry.trimSupported,
            readBytesPerSec: readBps,
            writeBytesPerSec: writeBps,
            readIops: readIops,
            writeIops: writeIops,
            activePercent: activePct,
            avgLatencyMs: avgLatencyMs,
            temperatureCelsius: smart?.temperatureCelsius ?? fallbackTemp,
            smartStatus: smart?.smartStatus ?? .unknown,
            healthPercent: smart?.healthPercent,
            powerOnHours: smart?.powerOnHours,
            dataReadBytes: smart?.dataReadBytes,
            dataWrittenBytes: smart?.dataWrittenBytes,
            unsafeShutdowns: smart?.unsafeShutdowns,
            mediaErrors: smart?.mediaErrors,
            volumes: volumes
        )
    }

    private func readIoBlockDevices() -> [IoDiskEntry] {
        var entries: [IoDiskEntry] = []

        IORegistryHelper.matchingServices(className: "IOBlockStorageDriver") { driver in
            guard let driverProps = IORegistryHelper.properties(for: driver),
                  let statsDict = driverProps["Statistics"] as? [String: Any],
                  let wholeMedia = findWholeMediaChild(of: driver) else {
                return
            }

            let meta = readAncestorsMetadata(from: driver)
            if meta.isVirtualImage { return }

            let stats = RawDiskStats(
                readBytes: IORegistryHelper.uint64Value(statsDict["Bytes (Read)"]) ?? 0,
                writeBytes: IORegistryHelper.uint64Value(statsDict["Bytes (Write)"]) ?? 0,
                readOps: IORegistryHelper.uint64Value(statsDict["Operations (Read)"]) ?? 0,
                writeOps: IORegistryHelper.uint64Value(statsDict["Operations (Write)"]) ?? 0,
                readTimeNs: IORegistryHelper.uint64Value(statsDict["Total Time (Read)"]) ?? 0,
                writeTimeNs: IORegistryHelper.uint64Value(statsDict["Total Time (Write)"]) ?? 0
            )

            entries.append(
                IoDiskEntry(
                    bsdName: wholeMedia.bsdName,
                    model: meta.model ?? wholeMedia.mediaName,
                    revision: meta.revision,
                    mediaType: resolveMediaType(mediumType: meta.mediumType, interconnect: meta.interconnect),
                    capacityBytes: wholeMedia.sizeBytes,
                    trimSupported: meta.trimSupported,
                    isInternal: meta.isInternal,
                    stats: stats
                )
            )
        }

        return entries
    }

    private func findWholeMediaChild(
        of driver: io_service_t
    ) -> (bsdName: String, sizeBytes: UInt64, mediaName: String)? {
        var iter: io_iterator_t = IO_OBJECT_NULL
        guard IORegistryEntryGetChildIterator(driver, kIOServicePlane, &iter) == KERN_SUCCESS,
              iter != IO_OBJECT_NULL else {
            return nil
        }
        defer { IOObjectRelease(iter) }

        while true {
            let child = IOIteratorNext(iter)
            if child == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(child) }

            guard let props = IORegistryHelper.properties(for: child),
                  IORegistryHelper.boolValue(props["Whole"]) == true,
                  let bsdName = IORegistryHelper.stringValue(props["BSD Name"]),
                  let size = IORegistryHelper.uint64Value(props["Size"]),
                  size > 0 else {
                continue
            }
            let name = IORegistryHelper.stringValue(props["IOMediaName"])
                ?? IORegistryHelper.stringValue(props["Content"])
                ?? bsdName
            return (bsdName, size, name)
        }
        return nil
    }

    private func readAncestorsMetadata(from service: io_service_t) -> (
        model: String?,
        revision: String?,
        mediumType: String?,
        interconnect: String?,
        trimSupported: Bool,
        isInternal: Bool,
        isVirtualImage: Bool
    ) {
        var model: String?
        var revision: String?
        var mediumType: String?
        var interconnect: String?
        var trimSupported = false
        var isInternal = true
        var isVirtualImage = false

        var current = service
        IOObjectRetain(current)

        for _ in 0..<4 {
            var parent: io_registry_entry_t = IO_OBJECT_NULL
            let kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            current = IO_OBJECT_NULL
            guard kr == KERN_SUCCESS, parent != IO_OBJECT_NULL else { break }
            current = parent

            guard let props = IORegistryHelper.properties(for: current) else { continue }

            if let devChars = props["Device Characteristics"] as? [String: Any] {
                model = model ?? IORegistryHelper.stringValue(devChars["Product Name"])
                revision = revision ?? IORegistryHelper.stringValue(devChars["Product Revision Level"])
                mediumType = mediumType ?? IORegistryHelper.stringValue(devChars["Medium Type"])
            }
            model = model ?? IORegistryHelper.stringValue(props["Model Number"])
            revision = revision ?? IORegistryHelper.stringValue(props["Firmware Revision"])

            if let protoChars = props["Protocol Characteristics"] as? [String: Any] {
                let bus = IORegistryHelper.stringValue(protoChars["Physical Interconnect"])
                let location = IORegistryHelper.stringValue(protoChars["Physical Interconnect Location"])
                interconnect = interconnect ?? bus
                if bus == "Virtual Interface" || location == "File" {
                    isVirtualImage = true
                }
                if location == "External" {
                    isInternal = false
                }
            }
            if props["DiskImageURL"] != nil {
                isVirtualImage = true
            }
            if let features = props["IOStorageFeatures"] as? [String: Any],
               IORegistryHelper.boolValue(features["Unmap"]) == true {
                trimSupported = true
            }
        }
        if current != IO_OBJECT_NULL {
            IOObjectRelease(current)
        }

        return (model, revision, mediumType, interconnect, trimSupported, isInternal, isVirtualImage)
    }

    private func resolveMediaType(mediumType: String?, interconnect: String?) -> String {
        let isSSD = mediumType?.lowercased().contains("solid") ?? false
        let bus = interconnect ?? ""
        if bus == "Apple Fabric" || bus.contains("NVMe") || bus.contains("PCI") {
            return isSSD ? "NVMe SSD" : "NVMe"
        }
        if isSSD {
            return bus.isEmpty ? "SSD" : "\(bus) SSD"
        }
        return bus.isEmpty ? "Disk" : bus
    }

    private func readMountedVolumes(apfsContainerToDisk: [String: String]) -> [String: [DiskVolumeInfo]] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return [:]
        }

        var byDisk: [String: [DiskVolumeInfo]] = [:]
        for url in urls {
            var fs = statfs()
            guard statfs(url.path, &fs) == 0 else { continue }

            let fsType = withUnsafePointer(to: &fs.f_fstypename) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) {
                    String(cString: $0)
                }
            }
            if ["devfs", "autofs", "nullfs"].contains(fsType) { continue }

            let mntFrom = withUnsafePointer(to: &fs.f_mntfromname) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                    String(cString: $0)
                }
            }
            guard mntFrom.hasPrefix("/dev/") else { continue }
            let devName = String(mntFrom.dropFirst("/dev/".count))
            let containerOrDisk = DiskSmartCache.stripPartitionSuffix(devName)
            let parentDisk = apfsContainerToDisk[containerOrDisk] ?? containerOrDisk

            let values = try? url.resourceValues(forKeys: Set(keys))
            let capFromValues = UInt64(max(0, values?.volumeTotalCapacity ?? 0))
            let totalBytes = capFromValues > 0 ? capFromValues : UInt64(fs.f_blocks) * UInt64(fs.f_bsize)
            guard totalBytes > 0 else { continue }

            let availableBytes: UInt64
            if let important = values?.volumeAvailableCapacityForImportantUsage, important >= 0 {
                availableBytes = UInt64(important)
            } else if let regular = values?.volumeAvailableCapacity, regular >= 0 {
                availableBytes = UInt64(regular)
            } else {
                availableBytes = UInt64(fs.f_bavail) * UInt64(fs.f_bsize)
            }

            let usedBytes = totalBytes > availableBytes ? totalBytes - availableBytes : 0
            let name = values?.volumeName ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)

            let volume = DiskVolumeInfo(
                id: url.path,
                name: name,
                mountPoint: url.path,
                fileSystem: fsType,
                totalBytes: totalBytes,
                usedBytes: usedBytes,
                availableBytes: availableBytes,
                isInternal: values?.volumeIsInternal ?? true,
                isRemovable: values?.volumeIsRemovable ?? false,
                isBootVolume: url.path == "/"
            )
            byDisk[parentDisk, default: []].append(volume)
        }
        return byDisk
    }

    private func safeDelta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }
}
