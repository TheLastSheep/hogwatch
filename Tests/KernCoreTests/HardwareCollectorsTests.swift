import Foundation
import Testing
@testable import KernCore

private struct MockProcessProvider: ProcessSamplingProvider {
    func sampleProcesses(now: Date, elapsedSeconds: Double, totalCpuTicks: Int) -> ProcessSampleBatch {
        let item = ProcessInfoItem(
            pid: getpid(),
            ppid: getppid(),
            uid: getuid(),
            username: "tester",
            name: "KernCoreTests",
            category: .background,
            cpuPercent: 1.5,
            memoryBytes: 16 * 1024 * 1024,
            threads: 4,
            openFds: 12
        )
        return ProcessSampleBatch(processes: [item], totalThreads: 4, totalOpenFds: 12)
    }
}

@Suite("Hardware Collectors Real Integration Tests")
struct HardwareCollectorsTests {
    @Test func cpuCollectorSamplesValidAppleSiliconCoresAndUsage() async throws {
        let collector = CpuCollector()

        // Generate brief CPU work so the second delta has non-zero ticks.
        var sink: UInt64 = 0
        for i in 1..<200_000 {
            sink &+= UInt64(i * 3)
        }
        _ = sink
        try await Task.sleep(nanoseconds: 150_000_000)

        let first = collector.sample()
        try await Task.sleep(nanoseconds: 150_000_000)
        let second = collector.sample()

        #expect(!second.coreLoads.isEmpty)
        #expect(second.pCoreCount > 0)
        #expect(second.pCoreCount + second.eCoreCount == second.coreLoads.count)
        #expect(second.coreLoads.filter(\.isPerformanceCore).count == second.pCoreCount)
        #expect(second.coreLoads.filter { !$0.isPerformanceCore }.count == second.eCoreCount)

        for snapshot in [first, second] {
            #expect((0.0...100.0).contains(snapshot.totalPercent))
            #expect((0.0...100.0).contains(snapshot.userPercent))
            #expect((0.0...100.0).contains(snapshot.systemPercent))
            #expect((0.0...100.0).contains(snapshot.idlePercent))
            let sum = snapshot.userPercent + snapshot.systemPercent + snapshot.idlePercent
            #expect(abs(sum - 100.0) < 1.5)
            for core in snapshot.coreLoads {
                #expect((0.0...100.0).contains(core.percent))
            }
        }
        #expect(second.frequencyGHz != nil)
        #expect((second.frequencyGHz ?? 0) > 0.5)
    }

    @Test func memoryCollectorReturnsValidBreakdown() {
        let collector = MemoryCollector()
        let mem = collector.sample()

        #expect(mem.totalBytes > 0)
        #expect(mem.usedBytes > 0)
        #expect(mem.usedBytes <= mem.totalBytes)
        #expect(mem.activeBytes > 0)
        #expect(mem.wiredBytes > 0)
        #expect(mem.usedPercent > 0 && mem.usedPercent <= 100.0)
        #expect(mem.swapTotalBytes >= mem.swapUsedBytes)
    }

    @Test func gpuCollectorDetectsAppleGpu() {
        let thermals = ThermalBatteryCollector().sampleThermals()
        let gpus = GpuCollector().sample(thermals: thermals)

        #expect(!gpus.isEmpty)
        let primary = gpus[0]
        #expect(!primary.name.isEmpty)
        #expect((0.0...100.0).contains(primary.utilizationPercent))
        #expect((primary.coreCount ?? 0) > 0)
        #expect(primary.vendor == "Apple")
    }

    @Test func thermalAndBatteryCollectorReadsSensors() {
        let collector = ThermalBatteryCollector()
        let thermals = collector.sampleThermals()

        #expect(!thermals.isEmpty)
        for sensor in thermals {
            #expect(!sensor.name.isEmpty)
            #expect(sensor.celsius.isFinite)
            #expect((-20.0...140.0).contains(sensor.celsius))
        }

        if let battery = collector.sampleBattery(thermals: thermals) {
            #expect(battery.isPresent)
            #expect((0.0...100.0).contains(battery.chargePercent))
            #expect((battery.cycleCount ?? 0) >= 0)
            #expect((battery.voltageMv ?? 0) > 0)
            if let health = battery.healthPercent {
                #expect((0.0...100.0).contains(health))
            }
        }
    }

    @Test func diskCollectorDetectsPhysicalDisksAndVolumes() async throws {
        let collector = DiskCollector()
        let thermals = ThermalBatteryCollector().sampleThermals()
        let first = collector.sample(thermals: thermals)
        try await Task.sleep(nanoseconds: 120_000_000)
        let second = collector.sample(thermals: thermals)

        #expect(!first.isEmpty)
        #expect(!second.isEmpty)

        let primary = second[0]
        #expect(!primary.bsdName.isEmpty)
        #expect(!primary.model.isEmpty)
        #expect(primary.capacityBytes > 0)
        #expect((0.0...100.0).contains(primary.activePercent))

        let allVolumes = second.flatMap(\.volumes)
        let bootVolume = allVolumes.first { $0.isBootVolume }
        #expect(bootVolume != nil)
        if let boot = bootVolume {
            #expect(boot.mountPoint == "/")
            #expect(boot.totalBytes > 0)
            #expect(boot.availableBytes <= boot.totalBytes)
        }
    }

    @Test func networkCollectorDetectsInterfacesAndDeltas() async throws {
        let collector = NetworkCollector()
        let first = collector.sample()
        try await Task.sleep(nanoseconds: 120_000_000)
        let second = collector.sample()

        #expect(!first.isEmpty)
        #expect(!second.isEmpty)

        let loopback = second.first { $0.bsdName == "lo0" }
        #expect(loopback != nil)
        #expect(loopback?.ipv4Addresses.contains("127.0.0.1") == true)
        #expect(loopback?.interfaceType == "Loopback")
        #expect(second.contains { $0.isUp })
        for iface in second {
            #expect(iface.macAddress != "02:00:00:00:00:00")
            if let speed = iface.linkSpeedMbps {
                #expect(speed > 0)
            }
        }
    }

    @Test func hostSpecsCollectorReturnsValidSpecs() {
        let collector = HostSpecsCollector()
        let specs = collector.collect()

        #expect(!specs.hostname.isEmpty)
        #expect(!specs.modelIdentifier.isEmpty)
        #expect(!specs.modelName.isEmpty)
        #expect(!specs.chipName.isEmpty)
        #expect(!specs.osVersion.isEmpty)
        #expect(specs.physicalCores > 0)
        #expect(specs.logicalCores >= specs.physicalCores)
        #expect(specs.pCoreCount + specs.eCoreCount == specs.logicalCores)
        #expect(specs.totalMemoryBytes > 0)
        #expect(specs.bootTime != nil)
        #expect(collector.memoryType() != nil)
    }

    @Test func systemSamplerEmitsCompleteSnapshotAndSupportsStreaming() async throws {
        let sampler = SystemSampler(processProvider: MockProcessProvider())
        let specs = await sampler.hostSpecs
        #expect(specs.totalMemoryBytes > 0)

        let first = await sampler.sampleOnce()
        try await Task.sleep(nanoseconds: 120_000_000)
        let second = await sampler.sampleOnce()

        #expect(first.uptimeSeconds > 0)
        #expect(second.uptimeSeconds >= first.uptimeSeconds)
        #expect(!second.gpus.isEmpty)
        #expect(!second.disks.isEmpty)
        #expect(!second.networks.isEmpty)
        #expect(!second.thermals.isEmpty)
        #expect(second.processes.count == 1)
        #expect(second.totalThreads == 4)
        #expect(second.totalOpenFds == 12)

        let stream = await sampler.snapshotStream()
        await sampler.start(intervalSeconds: 0.25)

        var collected: [SystemSnapshot] = []
        for await snap in stream {
            collected.append(snap)
            if collected.count >= 2 { break }
        }
        await sampler.stop()

        #expect(collected.count >= 2)
        let latest = await sampler.currentSnapshot()
        #expect(latest != nil)
    }
}

@Suite("DiskSmartCache Unit Tests")
struct DiskSmartCacheTests {
    private final class LockedBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: T

        init(_ value: T) {
            self.value = value
        }

        func withLock<R>(_ body: (inout T) -> R) -> R {
            lock.lock()
            defer { lock.unlock() }
            return body(&value)
        }
    }

    private final class AsyncSignal: @unchecked Sendable {
        private let lock = NSLock()
        private var signaled = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func signal() {
            lock.lock()
            signaled = true
            let pending = waiters
            waiters.removeAll()
            lock.unlock()
            for cont in pending {
                cont.resume()
            }
        }

        func wait() async {
            await withCheckedContinuation { cont in
                lock.lock()
                if signaled {
                    lock.unlock()
                    cont.resume()
                } else {
                    waiters.append(cont)
                    lock.unlock()
                }
            }
        }
    }

    private final class SyncGate: @unchecked Sendable {
        private let sem = DispatchSemaphore(value: 0)
        func signal() { sem.signal() }
        func waitSync() { sem.wait() }
    }

    private static func makeDiskInfo(temp: Double) -> CachedDiskUtilInfo {
        CachedDiskUtilInfo(
            smartStatus: .verified,
            healthPercent: 99,
            powerOnHours: 120,
            dataReadBytes: 1_000_000,
            dataWrittenBytes: 500_000,
            unsafeShutdowns: 1,
            mediaErrors: 0,
            temperatureCelsius: temp
        )
    }

    @Test func cacheHitWithinTtlAndColdStartSingleFlight() async throws {
        let apfsCalls = LockedBox(0)
        let firstEntered = AsyncSignal()
        let releaseFirst = SyncGate()

        let cache = DiskSmartCache(
            ttl: 45.0,
            emptyApfsRetryInterval: 5.0,
            apfsFetcher: {
                let current = apfsCalls.withLock { count in
                    count += 1
                    return count
                }
                if current == 1 {
                    firstEntered.signal()
                    releaseFirst.waitSync()
                }
                return ["disk3s1": "disk0"]
            },
            diskInfoFetcher: { bsd in
                bsd == "disk0" ? Self.makeDiskInfo(temp: 37.0) : nil
            }
        )

        let t0 = Date(timeIntervalSince1970: 1_750_000_000)
        async let callA = Task.detached { cache.snapshot(for: ["disk0"], now: t0) }.value
        await firstEntered.wait()
        async let callB = Task.detached { cache.snapshot(for: ["disk0"], now: t0) }.value
        for _ in 0..<400 where cache.coldWaiterCount < 1 {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        #expect(cache.coldWaiterCount == 1)
        releaseFirst.signal()

        let (snapA, snapB) = await (callA, callB)
        #expect(snapA.apfsContainerToDisk["disk3s1"] == "disk0")
        #expect(snapB.apfsContainerToDisk["disk3s1"] == "disk0")
        #expect(snapA.perDiskInfo["disk0"]?.temperatureCelsius == 37.0)

        let cached = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(15.0))
        #expect(cached.apfsContainerToDisk["disk3s1"] == "disk0")
        #expect(apfsCalls.withLock { $0 } == 1)
    }

    @Test func emptyApfsRetriesEarlyAndExpiredRefreshPreservesFallback() async throws {
        let phase = LockedBox(0)
        let retryDone = AsyncSignal()
        let expiredDone = AsyncSignal()

        let cache = DiskSmartCache(
            ttl: 45.0,
            emptyApfsRetryInterval: 5.0,
            apfsFetcher: {
                let p = phase.withLock { cur in
                    cur += 1
                    return cur
                }
                switch p {
                case 1:
                    return [:] // cold transient timeout
                case 2:
                    return ["disk3s1": "disk0"] // recovered on early retry
                default:
                    return [:] // later background transient timeout
                }
            },
            diskInfoFetcher: { _ in
                let p = phase.withLock { $0 }
                switch p {
                case 1:
                    return Self.makeDiskInfo(temp: 38.0)
                case 2:
                    retryDone.signal()
                    return Self.makeDiskInfo(temp: 39.0)
                default:
                    expiredDone.signal()
                    return nil // transient failure should keep fallback disk info
                }
            }
        )

        let t0 = Date(timeIntervalSince1970: 1_750_000_100)
        let cold = cache.snapshot(for: ["disk0"], now: t0)
        #expect(cold.apfsContainerToDisk.isEmpty)
        #expect(cold.perDiskInfo["disk0"]?.temperatureCelsius == 38.0)

        // Before emptyApfsRetryInterval (5s): no background retry yet.
        _ = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(2.0))
        #expect(phase.withLock { $0 } == 1)

        // At +6s (well before 45s TTL): empty APFS map triggers early retry.
        _ = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(6.0))
        await retryDone.wait()

        var retried = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(7.0))
        for _ in 0..<40 where retried.apfsContainerToDisk.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
            retried = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(7.0))
        }
        #expect(retried.apfsContainerToDisk["disk3s1"] == "disk0")
        #expect(retried.perDiskInfo["disk0"]?.temperatureCelsius == 39.0)

        // After TTL expiry (+60s): fetcher returns empty/nil; fallback preserves existing APFS + SMART.
        let tExpired = t0.addingTimeInterval(60.0)
        _ = cache.snapshot(for: ["disk0"], now: tExpired)
        await expiredDone.wait()

        var refreshed = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(61.0))
        for _ in 0..<40 where refreshed.fetchedAt < tExpired {
            try await Task.sleep(nanoseconds: 10_000_000)
            refreshed = cache.snapshot(for: ["disk0"], now: t0.addingTimeInterval(61.0))
        }
        #expect(refreshed.fetchedAt >= tExpired)
        #expect(refreshed.apfsContainerToDisk["disk3s1"] == "disk0")
        #expect(refreshed.perDiskInfo["disk0"]?.temperatureCelsius == 39.0)
    }

    @Test func ioRegistryResolvesRootContainerToWholeDisk() {
        var fs = statfs()
        #expect(statfs("/", &fs) == 0)
        let mntFrom = withUnsafePointer(to: &fs.f_mntfromname) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                String(cString: $0)
            }
        }
        #expect(mntFrom.hasPrefix("/dev/"))
        let dev = String(mntFrom.dropFirst("/dev/".count))
        let container = DiskSmartCache.stripPartitionSuffix(dev)
        let map = DiskSmartCache.fetchApfsContainerMappingViaIORegistry()
        #expect(map[container] != nil)
        #expect(map[container] != container)
        #expect(map[container]?.range(of: #"^disk\d+$"#, options: .regularExpression) != nil)
    }
}
