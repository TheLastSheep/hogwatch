import CKernDarwin
import Darwin
import Foundation
import Testing
@testable import KernCore

@Suite("Process and System Collectors")
struct ProcessAndSystemTests {
    @Test func leakDetectorDetectsFdAndMemoryLeaksAndPrunes() {
        let detector = LeakDetector(config: LeakDetectorConfig(
            windowSize: 8,
            minSamples: 5,
            fdGrowthThreshold: 50,
            minFdFloor: 60,
            highFdThreshold: 2048,
            memoryGrowthBytesThreshold: 100 * 1024 * 1024,
            minMemoryFloorBytes: 64 * 1024 * 1024,
            minMemoryGrowthRatio: 1.2
        ))

        let startA = Date(timeIntervalSince1970: 1_700_000_000)
        let startB = Date(timeIntervalSince1970: 1_700_000_100)

        var lastEval: (suspected: Bool, reason: String?) = (false, nil)
        for i in 0..<6 {
            lastEval = detector.recordAndEvaluate(
                pid: 4242,
                startTime: startA,
                openFds: 80 + i * 15,
                memoryBytes: UInt64(100 + i * 30) * 1024 * 1024
            )
        }
        #expect(lastEval.suspected)
        #expect(lastEval.reason?.contains("FD") == true)
        #expect(lastEval.reason?.contains("memory") == true)

        // High FD threshold (>2048) with positive slope
        var highFdEval: (suspected: Bool, reason: String?) = (false, nil)
        for i in 0..<5 {
            highFdEval = detector.recordAndEvaluate(
                pid: 4243,
                startTime: startA,
                openFds: 2050 + i * 2,
                memoryBytes: 20 * 1024 * 1024
            )
        }
        #expect(highFdEval.suspected)

        // Stable process must not trigger
        var stableEval: (suspected: Bool, reason: String?) = (false, nil)
        for i in 0..<6 {
            stableEval = detector.recordAndEvaluate(
                pid: 4244,
                startTime: startA,
                openFds: 40 + (i % 2),
                memoryBytes: 120 * 1024 * 1024
            )
        }
        #expect(!stableEval.suspected)

        // Same PID with new startTime gets isolated window, and prune drops exited processes
        let reusedEval = detector.recordAndEvaluate(
            pid: 4242,
            startTime: startB,
            openFds: 10,
            memoryBytes: 10 * 1024 * 1024
        )
        #expect(!reusedEval.suspected)
        #expect(detector.trackedProcessCount == 4)

        detector.prune(activeProcesses: [(pid: 4242, startTime: startB)])
        #expect(detector.trackedProcessCount == 1)
    }

    @Test func processCollectorAndSystemSamplerIntegration() async throws {
        // Hold an open temp file so detail.openFiles is guaranteed non-empty for getpid()
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("hogwatch-proc-detail-\(UUID().uuidString).txt")
        try Data("detail test".utf8).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }
        let handle = try FileHandle(forReadingFrom: tempFile)
        defer { try? handle.close() }

        let collector = ProcessCollector()
        let first = collector.sampleProcesses(now: Date(), elapsedSeconds: 0, totalCpuTicks: 0)
        #expect(!first.processes.isEmpty)
        #expect(first.totalThreads > 0)
        #expect(first.totalOpenFds > 0)

        let myPid = getpid()
        let me = first.processes.first { $0.pid == myPid }
        #expect(me != nil)
        #expect(me?.uid == getuid())
        #expect((me?.memoryBytes ?? 0) > 0)
        #expect((me?.openFds ?? 0) > 0)

        let launchd = first.processes.first { $0.pid == 1 }
        #expect(launchd != nil)
        #expect(launchd?.category == .system)

        try? await Task.sleep(nanoseconds: 120_000_000)
        let second = collector.sampleProcesses(now: Date(), elapsedSeconds: 0.12, totalCpuTicks: 100)
        #expect(!second.processes.isEmpty)
        if let me2 = second.processes.first(where: { $0.pid == myPid }) {
            #expect(me2.cpuPercent >= 0)
        }

        let detail = collector.inspectProcessDetail(pid: myPid)
        #expect(detail.pid == myPid)
        #expect(detail.totalOpenFds > 0)
        #expect(!detail.openFiles.isEmpty)

        // Verify SystemSampler conformance works cleanly
        let sampler = SystemSampler(processProvider: collector)
        let snapshot = await sampler.sampleOnce()
        #expect(!snapshot.processes.isEmpty)
        #expect(snapshot.totalThreads > 0)
    }

    @Test func processActionsOnSpawnedSleepProcess() throws {
        // Non-root protection guards
        #expect(throws: ProcessActionError.invalidPid(1)) {
            try ProcessActions.terminate(pid: 1)
        }
        #expect(throws: ProcessActionError.processNotFound(999_999)) {
            try ProcessActions.terminate(pid: 999_999)
        }

        let childPid = try ProcessActions.launchCommand(command: "/bin/sleep", arguments: ["30"])
        defer {
            _ = Darwin.kill(childPid, SIGKILL)
            waitpid(childPid, nil, WNOHANG)
        }

        // Wait briefly for child BSD info to register
        Thread.sleep(forTimeInterval: 0.08)
        let bsd = DarwinProcessProbe.bsdInfo(pid: childPid)
        #expect(bsd != nil)
        let startTime = bsd.flatMap { DarwinProcessProbe.startTime(from: $0) }
        #expect(startTime != nil)

        // Wrong start time must reject (PID reuse protection)
        if let startTime {
            let wrongTime = startTime.addingTimeInterval(-600)
            #expect(throws: ProcessActionError.pidReused(pid: childPid)) {
                try ProcessActions.terminate(pid: childPid, expectedStartTime: wrongTime)
            }
        }

        // Nice priority (non-root can raise nice value >= 0)
        try ProcessActions.setNice(pid: childPid, nice: 5, expectedStartTime: startTime)
        var observedNice: Int32 = -1
        #expect(kd_get_nice(childPid, &observedNice) == 0)
        #expect(observedNice == 5)

        // Efficiency mode toggle (verified via Darwin pbi_flags + ProcessCollector)
        try ProcessActions.setEfficiencyMode(pid: childPid, enabled: true, expectedStartTime: startTime)
        let effBsd = DarwinProcessProbe.bsdInfo(pid: childPid)
        #expect(DarwinProcessProbe.isEfficiencyMode(pid: childPid, bsd: effBsd))
        let effBatch = ProcessCollector().sampleProcesses(now: Date(), elapsedSeconds: 0, totalCpuTicks: 0)
        #expect(effBatch.processes.first { $0.pid == childPid }?.isEfficiencyMode == true)

        try ProcessActions.setEfficiencyMode(pid: childPid, enabled: false, expectedStartTime: startTime)
        let normalBsd = DarwinProcessProbe.bsdInfo(pid: childPid)
        #expect(!DarwinProcessProbe.isEfficiencyMode(pid: childPid, bsd: normalBsd))

        // Suspend and resume
        try ProcessActions.suspend(pid: childPid, expectedStartTime: startTime)
        Thread.sleep(forTimeInterval: 0.05)
        let stoppedBsd = DarwinProcessProbe.bsdInfo(pid: childPid)
        #expect(stoppedBsd?.status == 4)

        try ProcessActions.resume(pid: childPid, expectedStartTime: startTime)
        Thread.sleep(forTimeInterval: 0.05)
        let resumedBsd = DarwinProcessProbe.bsdInfo(pid: childPid)
        #expect(resumedBsd != nil && resumedBsd?.status != 4)

        // Diagnostic report export
        let reportUrl = try ProcessActions.sampleCrashReport(pid: childPid)
        defer { try? FileManager.default.removeItem(at: reportUrl) }
        let reportText = try String(contentsOf: reportUrl, encoding: .utf8)
        #expect(reportText.contains("PID: \(childPid)"))

        // Clean termination
        try ProcessActions.terminate(pid: childPid, expectedStartTime: startTime)
        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(2.0)
        var exited = false
        while Date() < deadline {
            if waitpid(childPid, &status, WNOHANG) == childPid {
                exited = true
                break
            }
            if Darwin.kill(childPid, 0) != 0 && errno == ESRCH {
                exited = true
                break
            }
            Thread.sleep(forTimeInterval: 0.03)
        }
        #expect(exited)
    }

    @Test func killProcessTreeTerminatesParentAndChild() throws {
        let rootPid = try ProcessActions.launchCommand(
            command: "/bin/sh",
            arguments: ["-c", "/bin/sleep 30 & wait"]
        )
        defer {
            _ = Darwin.kill(rootPid, SIGKILL)
            waitpid(rootPid, nil, WNOHANG)
        }

        Thread.sleep(forTimeInterval: 0.15)
        let collector = ProcessCollector()
        let batch = collector.sampleProcesses(now: Date(), elapsedSeconds: 0, totalCpuTicks: 0)
        let childSleep = batch.processes.first { $0.ppid == rootPid }
        #expect(childSleep != nil)

        try ProcessActions.killProcessTree(rootPid: rootPid, processes: batch.processes, force: true)
        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(2.0)
        while Date() < deadline {
            if waitpid(rootPid, &status, WNOHANG) == rootPid {
                break
            }
            Thread.sleep(forTimeInterval: 0.03)
        }

        if let childPid = childSleep?.pid {
            Thread.sleep(forTimeInterval: 0.05)
            #expect(DarwinProcessProbe.bsdInfo(pid: childPid) == nil)
        }
    }

    @Test func connectionsCollectorDetectsLocalhostListenerAndParsesLsof() throws {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        #expect(sock >= 0)
        defer { Darwin.close(sock) }

        var yes: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.bind(sock, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        #expect(bindRes == 0)
        #expect(Darwin.listen(sock, 4) == 0)

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.getsockname(sock, saPtr, &addrLen)
            }
        }
        #expect(nameRes == 0)
        let port = UInt16(bigEndian: boundAddr.sin_port)
        #expect(port > 0)

        let collector = ConnectionsCollector()
        let items = collector.collect(includeLsofFallback: false)
        let found = items.first {
            $0.pid == getpid() && $0.localPort == port && $0.protocolKind == .tcp && $0.state == .listen
        }
        #expect(found != nil)

        let withLsof = collector.collect(includeLsofFallback: true)
        #expect(withLsof.contains { $0.pid == getpid() && $0.localPort == port })

        let sampleLsof = """
        p1234
        cnode
        f17
        tIPv4
        PTCP
        n127.0.0.1:62105->39.96.183.25:443
        TST=ESTABLISHED
        f18
        tIPv6
        PUDP
        n[::1]:5353
        """
        let parsed = ConnectionsCollector.parseLsofOutput(sampleLsof)
        #expect(parsed.count == 2)
        #expect(parsed[0].protocolKind == .tcp)
        #expect(parsed[0].state == .established)
        #expect(parsed[0].remotePort == 443)
        #expect(parsed[1].protocolKind == .udp6)
        #expect(parsed[1].localAddress == "::1")
        #expect(parsed[1].localPort == 5353)
    }

    @Test func fileLockInspectorDetectsOpenHandleInCurrentProcess() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hogwatch-lock-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("locked-sample.txt")
        try Data("hogwatch lock test".utf8).write(to: fileURL)

        let handle = try FileHandle(forUpdating: fileURL)
        defer { try? handle.close() }

        let inspector = FileLockInspector()
        let fileLocks = inspector.inspect(url: fileURL, includeLsofFallback: false)
        #expect(fileLocks.contains { $0.pid == getpid() })

        let fileLocksWithLsof = inspector.inspect(url: fileURL, includeLsofFallback: true)
        #expect(fileLocksWithLsof.contains { $0.pid == getpid() })

        let dirLocks = inspector.inspect(url: tempDir, includeLsofFallback: false)
        #expect(dirLocks.contains { $0.pid == getpid() && $0.filePath.hasSuffix("locked-sample.txt") })
    }

    @Test func servicesAndStartupCollectorsAndSafeErrors() {
        let servicesCollector = ServicesCollector()
        let services = servicesCollector.collect(includeSystemDomain: true)
        #expect(!services.isEmpty)
        #expect(services.contains { $0.isAppleSystem })

        let appleSystemSvc = services.first {
            $0.isAppleSystem && ($0.domain == .systemAgent || $0.domain == .systemDaemon)
        }
        if let appleSystemSvc {
            #expect(throws: ServiceActionError.sipProtected(label: appleSystemSvc.label)) {
                try servicesCollector.stopService(appleSystemSvc)
            }
        }

        let startupCollector = StartupCollector()
        let startupItems = startupCollector.collect()
        #expect(!startupItems.isEmpty)

        let missingTargetItem = StartupItem(
            name: "com.hogwatch.missing.agent",
            location: .userLaunchAgent,
            executablePath: "/nonexistent/hogwatch-missing-binary-\(UUID().uuidString)",
            plistOrSourcePath: "/tmp/not-in-launch-agents.plist",
            isEnabled: false
        )
        #expect(!missingTargetItem.targetExists)
        #expect(throws: StartupActionError.outsideUserLaunchAgents("/tmp/not-in-launch-agents.plist")) {
            try startupCollector.deleteUserStartupItem(item: missingTargetItem)
        }

        let validTargetItem = StartupItem(
            name: "com.hogwatch.valid.cron",
            location: .cronJob,
            executablePath: "/bin/sleep"
        )
        #expect(validTargetItem.targetExists)
        #expect(throws: StartupActionError.unsupportedLocation(.cronJob, reason: "managed directly in user crontab or shell profile.")) {
            try startupCollector.setEnabled(item: validTargetItem, enabled: false)
        }

        let cronParsed = StartupCollector.parseCrontab("""
        # comment line
        PATH=/usr/bin:/bin
        30 9 * * 1-5 /bin/sleep 1
        @reboot /nonexistent/missing-tool --flag
        """)
        #expect(cronParsed.count == 2)
        #expect(cronParsed[0].targetExists)
        #expect(!cronParsed[1].targetExists)
    }
}
