import Darwin
import Foundation
import Testing
@testable import KernCore

private final class TestMcpProvider: McpLiveDataProvider, @unchecked Sendable {
    var snapshot: SystemSnapshot?
    var store: HistoryStore?

    func currentSnapshot() async -> SystemSnapshot? { snapshot }
    func listServices() async -> [ServiceItem] { [] }
    func listStartupItems() async -> [StartupItem] { [] }
    func historyStore() async -> HistoryStore? { store }
}

@Suite("Security and Reliability Regressions")
struct SecurityAndReliabilityTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hogwatch-sec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func jsonValueAndToolExecutorRejectOverflowAndInvalidPids() async {
        #expect(JsonValue.double(1e20).intValue == nil)
        #expect(JsonValue.double(.nan).intValue == nil)
        #expect(JsonValue.double(.infinity).intValue == nil)
        #expect(JsonValue.double(3.5).intValue == nil)
        #expect(JsonValue.double(42.0).intValue == 42)

        let provider = TestMcpProvider()
        provider.snapshot = SystemSnapshot()
        let executor = McpToolExecutor(provider: provider)

        let overflowRes = await executor.execute(
            toolName: "inspect_process",
            arguments: ["pid": .int(5_000_000_000)]
        )
        #expect(overflowRes.isError)

        let hugeDoubleRes = await executor.execute(
            toolName: "inspect_process",
            arguments: ["pid": .double(1e20)]
        )
        #expect(hugeDoubleRes.isError)

        let nanTimeRes = await executor.execute(
            toolName: "history_snapshot_at",
            arguments: ["timestamp": .double(.nan)]
        )
        #expect(nanTimeRes.isError)
    }

    @Test func privacyRedactorHandlesCaseInsensitivePaths() {
        let redactor = McpPrivacyRedactor(homeDirectory: "/Users/Harris")
        #expect(redactor.redactPath("/users/harris/Projects/App") == "~/Projects/App")
        #expect(redactor.redactPath("/USERS/HARRIS") == "~")
        #expect(redactor.redactPath("/users/Alice/Desktop/secret.txt") == "/Users/<user>/Desktop/secret.txt")
    }

    @Test func mcpSocketBridgeStalledClientDoesNotStarveValidRequests() async throws {
        let shortSock = URL(fileURLWithPath: "/tmp/hogwatch-stall-\(UUID().uuidString.prefix(8)).sock")
        defer { Darwin.unlink(shortSock.path) }

        let provider = TestMcpProvider()
        provider.snapshot = SystemSnapshot()
        let bridge = McpSocketBridge(
            socketURL: shortSock,
            executor: McpToolExecutor(provider: provider),
            isAiEnabled: { true }
        )
        try bridge.start()
        defer { bridge.stop() }
        try await Task.sleep(nanoseconds: 50_000_000)

        // Open a slow client socket that sends nothing
        let slowFd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(slowFd >= 0)
        defer { if slowFd >= 0 { Darwin.close(slowFd) } }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(shortSock.path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (i, b) in bytes.enumerated() { raw[i] = b }
        }
        let connRc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(slowFd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connRc == 0)

        // Concurrent valid request must still succeed promptly
        let client = McpSocketClient(socketURL: shortSock)
        let resp = try client.send(request: McpJsonRpcRequest(id: .int(1), method: "tools/list"))
        #expect(resp.error == nil)
        #expect(resp.result?.objectValue?["tools"]?.arrayValue?.count == 10)
    }

    @Test func killProcessTreeVerifiesRootBeforeKillingChildren() throws {
        let rootPid = try ProcessActions.launchCommand(
            command: "/bin/sh",
            arguments: ["-c", "/bin/sleep 30 & wait"]
        )
        defer {
            _ = Darwin.kill(rootPid, SIGKILL)
            waitpid(rootPid, nil, WNOHANG)
        }

        Thread.sleep(forTimeInterval: 0.15)
        let childPid = DarwinProcessProbe.listAllPids().first { pid in
            pid > 1 && DarwinProcessProbe.bsdInfo(pid: pid)?.ppid == rootPid
        }
        #expect(childPid != nil)

        // Wrong expectedStartTime on rootPid must fail BEFORE touching child
        #expect(throws: ProcessActionError.pidReused(pid: rootPid)) {
            try ProcessActions.killProcessTree(
                rootPid: rootPid,
                processes: [],
                force: true,
                expectedStartTime: Date(timeIntervalSince1970: 1)
            )
        }

        if let childPid {
            Thread.sleep(forTimeInterval: 0.05)
            #expect(DarwinProcessProbe.bsdInfo(pid: childPid) != nil)
        }

        // Now clean up with nil/real startTime
        try ProcessActions.killProcessTree(rootPid: rootPid, processes: [], force: true)
        let deadline = Date().addingTimeInterval(2.0)
        while Date() < deadline {
            if waitpid(rootPid, nil, WNOHANG) == rootPid { break }
            Thread.sleep(forTimeInterval: 0.03)
        }
        if let childPid {
            Thread.sleep(forTimeInterval: 0.05)
            #expect(DarwinProcessProbe.bsdInfo(pid: childPid) == nil)
        }
    }

    @Test func subprocessRunnerCapsOutputAndHandlesStderrSafely() {
        let res = ProcessSubprocessRunner.runData(
            executablePath: "/bin/sh",
            arguments: ["-c", "yes x | head -c 4096; yes y >&2 | head -c 2048"],
            timeout: 3.0,
            maxOutputBytes: 1024,
            captureStderr: true
        )
        #expect(!res.timedOut)
        #expect(res.stdout.count <= 1024)
        #expect(res.stderr.count <= 1024)

        let noErrRes = ProcessSubprocessRunner.runData(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo ok; echo ignored >&2"],
            timeout: 3.0,
            captureStderr: false
        )
        #expect(!noErrRes.timedOut)
        #expect(noErrRes.exitCode == 0)
        #expect(String(data: noErrRes.stdout, encoding: .utf8)?.contains("ok") == true)
        #expect(noErrRes.stderr.isEmpty)
    }

    @Test func diagnosticReportUses0600Permissions() throws {
        let reportUrl = try ProcessActions.sampleCrashReport(pid: getpid())
        defer { try? FileManager.default.removeItem(at: reportUrl) }
        let attrs = try FileManager.default.attributesOfItem(atPath: reportUrl.path)
        let perms = attrs[.posixPermissions] as? Int
        #expect(perms == 0o600)
    }

    @Test func historyStoreSqlHeatmapSummaryAndClearAllWork() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try HistoryStore(
            databaseURL: dir.appendingPathComponent("hist.sqlite"),
            aggregationIntervalSeconds: 5,
            retentionDays: 30
        )
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let t1 = today.addingTimeInterval(3600)
        let t2 = today.addingTimeInterval(3700)
        let t3 = today.addingTimeInterval(7200)

        try await store.insertDirect(frame: HistoryFrame(timestamp: t1, cpu: 20, cpuMax: 30, kernelCpu: 5, cpuTemp: 55, memUsedPct: 40, memUsedBytes: 1000))
        try await store.insertDirect(frame: HistoryFrame(timestamp: t2, cpu: 60, cpuMax: 80, kernelCpu: 10, memUsedPct: 50, memUsedBytes: 2000))
        try await store.insertDirect(frame: HistoryFrame(timestamp: t3, cpu: 30, cpuMax: 35, kernelCpu: 6, memUsedPct: 45, memUsedBytes: 1500))

        let summary = try await store.metricsSummary(from: today, to: today.addingTimeInterval(10000))
        #expect(summary.frameCount == 3)
        #expect(summary.availableMetrics.contains(.cpu))
        #expect(summary.availableMetrics.contains(.cpuTemp))
        #expect(!summary.availableMetrics.contains(.gpuPct))

        let heatmap = try await store.queryHourlyHeatmap(days: 30, endingAt: today.addingTimeInterval(10000))
        #expect(heatmap.count == 2)
        let hour1 = heatmap.first { $0.hour == 1 }
        #expect(hour1?.sampleCount == 2)
        #expect(hour1?.maxCpu == 60)

        try await store.clearAll()
        let emptySummary = try await store.metricsSummary(from: today, to: today.addingTimeInterval(10000))
        #expect(emptySummary.frameCount == 0)
    }

    @Test func settingsStoreBacksUpCorruptFileAndHandlesConcurrentUpdates() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let settingsURL = dir.appendingPathComponent("settings.json")
        try Data("{not valid json".utf8).write(to: settingsURL)

        let recovered = SettingsStore(fileURL: settingsURL)
        #expect(recovered.settings.sampleIntervalSeconds == 1.0)
        #expect(FileManager.default.fileExists(atPath: settingsURL.appendingPathExtension("corrupt").path))

        DispatchQueue.concurrentPerform(iterations: 20) { idx in
            recovered.update { s in
                s.historyRetentionDays = 10 + idx
            }
        }
        recovered.flushSync()

        let reloaded = SettingsStore(fileURL: settingsURL)
        #expect((10...29).contains(reloaded.settings.historyRetentionDays))
    }

    @Test func diskCollectorRepeatedSamplingStaysStable() {
        let collector = DiskCollector()
        for _ in 0..<5 {
            let disks = collector.sample()
            #expect(!disks.isEmpty)
        }
    }
}
