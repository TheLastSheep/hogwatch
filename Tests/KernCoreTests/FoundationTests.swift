import CKernDarwin
import Foundation
import Testing
@testable import KernCore

private final class MockMcpProvider: McpLiveDataProvider, @unchecked Sendable {
    var snapshot: SystemSnapshot?
    var services: [ServiceItem] = []
    var startupItems: [StartupItem] = []
    var store: HistoryStore?

    func currentSnapshot() async -> SystemSnapshot? { snapshot }
    func listServices() async -> [ServiceItem] { services }
    func listStartupItems() async -> [StartupItem] { startupItems }
    func historyStore() async -> HistoryStore? { store }
}

private final class MockProcessApplier: ProcessControlApplier, @unchecked Sendable {
    var niceCalls: [(Int32, Int)] = []
    var effCalls: [(Int32, Bool)] = []

    func setNice(pid: Int32, value: Int) -> Bool {
        niceCalls.append((pid, value))
        return true
    }

    func setEfficiencyMode(pid: Int32, enabled: Bool) -> Bool {
        effCalls.append((pid, enabled))
        return true
    }
}

@Suite("KernCore Foundation")
struct FoundationTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hogwatch-foundation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func darwinWrappersProbeCurrentProcessAndHost() {
        let pid = getpid()
        var bsd = KdProcBsdInfo()
        #expect(kd_proc_bsdinfo(pid, &bsd))
        #expect(bsd.pid == pid)

        var task = KdProcTaskInfo()
        #expect(kd_proc_taskinfo(pid, &task))
        #expect(task.thread_count >= 1)

        var rusage = KdProcRusage()
        #expect(kd_proc_rusage(pid, &rusage))
        #expect(rusage.phys_footprint > 0)

        var pathBuf = [CChar](repeating: 0, count: 1024)
        #expect(kd_proc_path(pid, &pathBuf, 1024) > 0)

        var vm = KdVmStats()
        #expect(kd_vm_stats(&vm))
        #expect(vm.total_ram_bytes > 0)

        var ticks = [KdCpuCoreTicks](repeating: KdCpuCoreTicks(), count: 128)
        #expect(kd_cpu_ticks(&ticks, 128) > 0)

        var sensors = [KdThermalSensor](repeating: KdThermalSensor(), count: 64)
        let sensorCount = kd_hid_thermal_sensors(&sensors, 64)
        #expect(sensorCount >= 0)
    }

    @Test func ringBufferAndLiveMetricsBufferWrapCleanly() {
        var ring = RingBuffer<Int>(capacity: 3)
        for v in 1...5 { ring.append(v) }
        #expect(ring.count == 3)
        #expect(ring.isFull)
        #expect(ring.latest == 5)
        #expect(ring.toArray() == [3, 4, 5])
        #expect(ring.suffix(2) == [4, 5])

        let live = LiveMetricsBuffer(capacity: 600)
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 0..<610 {
            let snap = SystemSnapshot(
                timestamp: base.addingTimeInterval(Double(i)),
                cpu: CpuSnapshot(totalPercent: Double(i % 100), coreLoads: [CoreLoadItem(index: 0, isPerformanceCore: true, percent: Double(i % 100))])
            )
            live.append(snapshot: snap)
        }
        let all = live.allFrames()
        #expect(all.count == 600)
        #expect(all.first?.timestamp == base.addingTimeInterval(10))
        #expect(live.coreHistory(coreIndex: 0, count: 5).count == 5)
    }

    @Test func historyStorePersistsQueriesPrunesAndTracksGaps() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try HistoryStore(
            databaseURL: dir.appendingPathComponent("history.sqlite"),
            aggregationIntervalSeconds: 5,
            gapThresholdSeconds: 20,
            retentionDays: 30
        )

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        // Old record (31 days ago) should be pruned
        try await store.insertDirect(frame: HistoryFrame(
            timestamp: base.addingTimeInterval(-31 * 86400),
            cpu: 12, cpuMax: 20, kernelCpu: 3, memUsedPct: 40, memUsedBytes: 4_000_000_000
        ))

        // Record 1s samples across a 6s span to trigger 5s aggregation
        for sec in 0...6 {
            let snap = SystemSnapshot(
                timestamp: base.addingTimeInterval(Double(sec)),
                cpu: CpuSnapshot(totalPercent: 15, userPercent: 10, systemPercent: 5, idlePercent: 85),
                memory: MemorySnapshot(totalBytes: 16_000_000_000, usedBytes: 8_000_000_000),
                processes: [ProcessInfoItem(pid: 42, name: "worker", cpuPercent: 14, memoryBytes: 500_000_000)]
            )
            try await store.recordSample(snap)
        }
        try await store.flush()

        // Jump forward 60s via recordSample to trigger automatic gap tracking + CPU spike
        for sec in 0...10 {
            let ts = base.addingTimeInterval(66 + Double(sec) * 5)
            let cpuVal = (sec == 4 || sec == 5) ? 95.0 : 12.0
            let frame = HistoryFrame(
                timestamp: ts,
                cpu: cpuVal,
                cpuMax: cpuVal,
                kernelCpu: 4,
                memUsedPct: 50,
                memUsedBytes: 8_000_000_000
            )
            let proc = HistoryProcessSample(timestamp: ts, pid: 77, name: "clang", displayName: "clang", cpuPercent: cpuVal, memoryBytes: 900_000_000)
            try await store.recordSample(frame: frame, processes: [proc])
        }
        try await store.flush()
        try await store.prune(olderThanDays: 30, referenceDate: base.addingTimeInterval(120))

        let series = try await store.querySeries(metric: .cpu, from: base.addingTimeInterval(-5), to: base.addingTimeInterval(200), targetBuckets: 10)
        #expect(!series.isEmpty)
        #expect(series.map(\.maxValue).max() == 95.0)

        let oldFrames = try await store.queryFrames(from: base.addingTimeInterval(-35 * 86400), to: base.addingTimeInterval(-20 * 86400))
        #expect(oldFrames.isEmpty)

        let gaps = try await store.queryGaps(from: base, to: base.addingTimeInterval(200))
        #expect(gaps.count == 1)

        let events = try await store.findEvents(from: base, to: base.addingTimeInterval(200), metric: .cpu)
        #expect(events.count == 1)
        #expect(events.first?.topProcessName == "clang")

        let momentProcs = try await store.queryProcessesAtMoment(near: base.addingTimeInterval(66 + 25), toleranceSeconds: 10)
        #expect(momentProcs.first?.name == "clang")

        let heatmap = try await store.queryHourlyHeatmap(days: 30, endingAt: base.addingTimeInterval(200))
        #expect(!heatmap.isEmpty)
    }

    @Test func settingsStoreRedactsExportEnforces4MiBLimitAndRuleEngineAppliesOnce() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(fileURL: dir.appendingPathComponent("settings.json"))
        store.update { s in
            s.language = .en
            s.themeStyle = .auroraGlass
            s.trayClickMode = .menu
            s.aiAccessEnabled = true
            s.launchAtLogin = true
            s.historyFolder = "/Users/harris/custom-history"
            s.windowFrame = WindowFrameRect(x: 10, y: 20, width: 1200, height: 800)
            s.desktopHud.showTempPower = false
            s.desktopHud.warningThreshold = 65
            s.desktopHud.criticalThreshold = 85
            s.desktopHud.originX = 99
            s.desktopHud.originY = 88
            s.processRules = [ProcessRule(matchValue: "xcodebuild", targetNice: 10, efficiencyMode: true)]
        }
        store.flushSync()

        let reloaded = SettingsStore(fileURL: dir.appendingPathComponent("settings.json"))
        #expect(reloaded.settings.language == .en)
        #expect(reloaded.settings.themeStyle == .auroraGlass)
        #expect(reloaded.settings.trayClickMode == .menu)
        #expect(reloaded.settings.desktopHud.showTempPower == false)
        #expect(reloaded.settings.desktopHud.warningThreshold == 65)
        #expect(reloaded.settings.desktopHud.criticalThreshold == 85)
        #expect(reloaded.settings.processRules.count == 1)

        let exportData = try store.exportJSONData()
        let exportText = String(data: exportData, encoding: .utf8) ?? ""
        #expect(!exportText.contains("aiAccessEnabled"))
        #expect(!exportText.contains("launchAtLogin"))
        #expect(!exportText.contains("historyFolder"))
        #expect(!exportText.contains("windowFrame"))
        #expect(!exportText.contains("originX"))

        let targetStore = SettingsStore(fileURL: dir.appendingPathComponent("target-settings.json"))
        targetStore.update { s in
            s.aiAccessEnabled = false
            s.launchAtLogin = false
            s.historyFolder = "/Volumes/Local"
            s.desktopHud.originX = 42
        }
        try targetStore.importJSONData(exportData)
        #expect(targetStore.settings.language == .en)
        #expect(targetStore.settings.themeStyle == .auroraGlass)
        #expect(targetStore.settings.trayClickMode == .menu)
        #expect(targetStore.settings.desktopHud.showTempPower == false)
        #expect(targetStore.settings.desktopHud.warningThreshold == 65)
        #expect(targetStore.settings.desktopHud.criticalThreshold == 85)
        #expect(targetStore.settings.aiAccessEnabled == false)
        #expect(targetStore.settings.launchAtLogin == false)
        #expect(targetStore.settings.historyFolder == "/Volumes/Local")
        #expect(targetStore.settings.desktopHud.originX == 42)

        targetStore.update { s in
            s.desktopHud.warningThreshold = 90
            s.desktopHud.criticalThreshold = 80
        }
        #expect(targetStore.settings.desktopHud.warningThreshold == 90)
        #expect(targetStore.settings.desktopHud.criticalThreshold == 95)

        targetStore.update { s in
            s.desktopHud.warningThreshold = 10
            s.desktopHud.criticalThreshold = 120
        }
        #expect(targetStore.settings.desktopHud.warningThreshold == 40)
        #expect(targetStore.settings.desktopHud.criticalThreshold == 99)

        let compatSettingsData = #"{"language":"en","themeMode":"dark","trayStyle":"unknownStyle"}"#.data(using: .utf8)!
        let decodedCompat = try JSONDecoder().decode(AppSettings.self, from: compatSettingsData)
        #expect(decodedCompat.language == .en)
        #expect(decodedCompat.themeStyle == .appleVibrancy)
        #expect(decodedCompat.trayStyle == .sparkColumns)
        #expect(decodedCompat.trayClickMode == .popover)
        #expect(decodedCompat.desktopHud.showTempPower == true)
        #expect(decodedCompat.desktopHud.warningThreshold == 75)
        #expect(decodedCompat.desktopHud.criticalThreshold == 90)

        let oversized = Data(count: SettingsStore.maxImportBytes + 1)
        #expect(throws: SettingsStoreError.fileTooLarge(oversized.count)) {
            try targetStore.importJSONData(oversized)
        }

        let badSchema = #"{"schemaVersion":99,"exportedAt":"2026-01-01T00:00:00Z","settings":{}}"#.data(using: .utf8)!
        #expect(throws: SettingsStoreError.unsupportedSchemaVersion(99)) {
            try targetStore.importJSONData(badSchema)
        }

        #expect(SettingsStore.mcpConfigJSON(executablePath: "/Applications/HogWatch.app/Contents/MacOS/HogWatch").contains("--mcp"))
        #expect(SettingsStore.aiInstructionString().contains("system_overview"))

        let applier = MockProcessApplier()
        let engine = ProcessRuleEngine(applier: applier)
        let rule = ProcessRule(matchValue: "xcodebuild", targetNice: 10, efficiencyMode: true)
        let startA = Date(timeIntervalSince1970: 1_700_000_000)
        let procA = ProcessInfoItem(pid: 555, name: "xcodebuild", nice: 0, isEfficiencyMode: false, startTime: startA)

        let first = await engine.evaluate(processes: [procA], rules: [rule])
        let second = await engine.evaluate(processes: [procA], rules: [rule])
        #expect(first.count == 1)
        #expect(second.isEmpty)

        // Same PID relaunched with a new startTime re-applies once
        let procB = ProcessInfoItem(pid: 555, name: "xcodebuild", nice: 0, isEfficiencyMode: false, startTime: startA.addingTimeInterval(30))
        let third = await engine.evaluate(processes: [procB], rules: [rule])
        #expect(third.count == 1)
        #expect(applier.niceCalls.count == 2)
    }

    @Test func mcpPrivacyRedactionToolsSocketAndStdioErrors() async throws {
        let shortSock = URL(fileURLWithPath: "/tmp/hogwatch-\(UUID().uuidString.prefix(8)).sock")
        defer { Darwin.unlink(shortSock.path) }

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let hist = try HistoryStore(databaseURL: dir.appendingPathComponent("mcp-hist.sqlite"))
        let now = Date(timeIntervalSince1970: 1_700_005_000)
        try await hist.insertDirect(
            frame: HistoryFrame(timestamp: now, cpu: 44, cpuMax: 72, kernelCpu: 11, memUsedPct: 62, memUsedBytes: 9_000_000_000),
            processes: [HistoryProcessSample(timestamp: now, pid: 101, name: "Swift", cpuPercent: 40, memoryBytes: 400_000_000)]
        )

        let provider = MockMcpProvider()
        provider.store = hist
        provider.services = [
            ServiceItem(label: "com.example.helper", domain: .userAgent, status: .running, pid: 101,
                        programPath: "/Users/harris/bin/helper", plistPath: "/Users/alice/Library/LaunchAgents/com.example.plist")
        ]
        provider.startupItems = [
            StartupItem(name: "Helper", location: .userLaunchAgent, executablePath: "/Users/harris/bin/helper", plistOrSourcePath: "/Users/harris/Library/LaunchAgents/h.plist")
        ]

        let redactor = McpPrivacyRedactor(homeDirectory: "/Users/harris")
        let executor = McpToolExecutor(provider: provider, redactor: redactor)

        // Missing first sample error
        let noSample = await executor.execute(toolName: "system_overview", arguments: [:])
        #expect(noSample.isError)
        #expect(noSample.text == McpErrorMessages.noFirstSample)

        provider.snapshot = SystemSnapshot(
            timestamp: now,
            uptimeSeconds: 3600,
            cpu: CpuSnapshot(totalPercent: 33, userPercent: 25, systemPercent: 8, idlePercent: 67),
            memory: MemorySnapshot(totalBytes: 16_000_000_000, usedBytes: 8_000_000_000),
            disks: [DiskSnapshot(bsdName: "disk3", model: "APPLE SSD", volumes: [DiskVolumeInfo(name: "Work", mountPoint: "/Users/harris/Work")])],
            networks: [NetworkInterfaceSnapshot(bsdName: "en0", displayName: "Wi-Fi", interfaceType: "Wi-Fi", isUp: true, rxBytesPerSec: 1200, ipv4Addresses: ["192.168.1.99"], macAddress: "aa:bb:cc:dd:ee:ff", ssid: "SecretWiFi")],
            processes: [
                ProcessInfoItem(pid: 101, uid: 501, username: "harris", name: "SwiftApp", executablePath: "/Users/harris/Applications/SwiftApp.app/Contents/MacOS/SwiftApp", cmdline: "SwiftApp --secret-token=xyz", category: .application, cpuPercent: 31, memoryBytes: 512_000_000)
            ],
            hostSpecs: HostSpecs(hostname: "Harris-Mac", serialNumber: "C02SECRET99")
        )

        let bridge = McpSocketBridge(socketURL: shortSock, executor: executor, isAiEnabled: { true })
        try bridge.start()
        try await Task.sleep(nanoseconds: 50_000_000)

        let stdio = McpStdioServer(
            socketURL: shortSock,
            availability: McpAppAvailability(isAppRunning: { true }, isAiAccessEnabled: { true })
        )
        _ = await stdio.processRequest(McpJsonRpcRequest(
            id: .int(1),
            method: "initialize",
            params: .object(["clientInfo": .object(["name": .string("ClaudeTest")])])
        ))

        let toolsResp = await stdio.processRequest(McpJsonRpcRequest(id: .int(2), method: "tools/list"))
        #expect(toolsResp?.result?.objectValue?["tools"]?.arrayValue?.count == 10)

        let procCall = await stdio.processRequest(McpJsonRpcRequest(
            id: .int(3),
            method: "tools/call",
            params: .object(["name": .string("inspect_process"), "arguments": .object(["pid": .int(101)])])
        ))
        let procText = procCall?.result?.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
        #expect(procText.contains("~/Applications/SwiftApp.app"))
        #expect(!procText.contains("--secret-token"))
        #expect(!procText.contains("cmdline"))
        #expect(!procText.contains("\"username\""))

        let overviewCall = await stdio.processRequest(McpJsonRpcRequest(
            id: .int(4),
            method: "tools/call",
            params: .object(["name": .string("system_overview"), "arguments": .object([:])])
        ))
        let ovText = overviewCall?.result?.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
        #expect(!ovText.contains("C02SECRET99"))
        #expect(!ovText.contains("192.168.1.99"))
        #expect(!ovText.contains("SecretWiFi"))
        #expect(ovText.contains("~/Work"))

        let svcCall = await stdio.processRequest(McpJsonRpcRequest(
            id: .int(5),
            method: "tools/call",
            params: .object(["name": .string("launchd_services"), "arguments": .object([:])])
        ))
        let svcText = svcCall?.result?.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
        #expect(svcText.contains("~/bin/helper"))
        #expect(svcText.contains("/Users/<user>/Library/LaunchAgents/com.example.plist"))

        // Exercise remaining read-only MCP tools
        for (idx, call) in [
            ("query_processes", ["category": JsonValue.string("application")]),
            ("history_catalog", [:]),
            ("history_timeseries", ["metric": JsonValue.string("cpu")]),
            ("history_anomalies", [:]),
            ("history_top_processes", [:]),
            ("history_snapshot_at", ["timestamp": JsonValue.double(now.timeIntervalSince1970)]),
            ("login_and_startup_items", [:])
        ].enumerated() {
            let res = await stdio.processRequest(McpJsonRpcRequest(
                id: .int(Int64(10 + idx)),
                method: "tools/call",
                params: .object(["name": .string(call.0), "arguments": .object(call.1)])
            ))
            #expect(res?.result?.objectValue?["isError"]?.boolValue == false)
        }

        // Verify activity tracked clientName & query time
        #expect(bridge.activity.lastClientName == "ClaudeTest")
        #expect(bridge.activity.totalQueries >= 10)

        // Verify disabling unlinks socket and stdio returns exact HogWatch error messages
        bridge.stop()
        #expect(!FileManager.default.fileExists(atPath: shortSock.path))

        let stdioAiOff = McpStdioServer(
            socketURL: shortSock,
            availability: McpAppAvailability(isAppRunning: { true }, isAiAccessEnabled: { false })
        )
        let offResp = await stdioAiOff.processRequest(McpJsonRpcRequest(
            id: .int(6),
            method: "tools/call",
            params: .object(["name": .string("system_overview"), "arguments": .object([:])])
        ))
        #expect(offResp?.result?.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue == McpErrorMessages.aiAccessOff)

        let stdioNotRunning = McpStdioServer(
            socketURL: shortSock,
            availability: McpAppAvailability(isAppRunning: { false }, isAiAccessEnabled: { false })
        )
        let notRunResp = await stdioNotRunning.processRequest(McpJsonRpcRequest(
            id: .int(7),
            method: "tools/call",
            params: .object(["name": .string("system_overview"), "arguments": .object([:])])
        ))
        #expect(notRunResp?.result?.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue == McpErrorMessages.notRunning)
    }
}
