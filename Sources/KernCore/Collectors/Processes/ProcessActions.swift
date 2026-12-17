import AppKit
import CKernDarwin
import Darwin
import Foundation

public enum ProcessActionError: LocalizedError, Sendable, Equatable {
    case invalidPid(Int32)
    case processNotFound(Int32)
    case pidReused(pid: Int32)
    case permissionDenied(pid: Int32, action: String)
    case signalFailed(pid: Int32, signal: Int32, errno: Int32)
    case priorityFailed(pid: Int32, action: String, errno: Int32)
    case invalidArgument(String)
    case launchFailed(String)
    case finderNotRunning
    case diagnosticFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPid(let pid):
            return "Refusing operation on protected PID \(pid)."
        case .processNotFound(let pid):
            return "Process \(pid) no longer exists."
        case .pidReused(let pid):
            return "PID \(pid) was reused by a different process instance."
        case .permissionDenied(let pid, let action):
            return "Permission denied when trying to \(action) process \(pid)."
        case .signalFailed(let pid, let sig, let err):
            return "Failed to send signal \(sig) to PID \(pid) (errno \(err): \(String(cString: strerror(err))))."
        case .priorityFailed(let pid, let action, let err):
            return "Failed to \(action) for PID \(pid) (errno \(err): \(String(cString: strerror(err))))."
        case .invalidArgument(let msg):
            return msg
        case .launchFailed(let msg):
            return "Failed to launch command: \(msg)"
        case .finderNotRunning:
            return "Finder process is not currently running."
        case .diagnosticFailed(let msg):
            return "Failed to export diagnostic report: \(msg)"
        }
    }
}

public enum ProcessActions {
    public static func verifyProcessIdentity(pid: Int32, expectedStartTime: Date?) throws {
        guard pid > 1 else {
            throw ProcessActionError.invalidPid(pid)
        }
        guard let bsd = DarwinProcessProbe.bsdInfo(pid: pid) else {
            throw ProcessActionError.processNotFound(pid)
        }
        if let expectedStartTime, let actualStartTime = DarwinProcessProbe.startTime(from: bsd) {
            if abs(actualStartTime.timeIntervalSince(expectedStartTime)) > 1.5 {
                throw ProcessActionError.pidReused(pid: pid)
            }
        }
    }

    public static func terminate(pid: Int32, expectedStartTime: Date? = nil) throws {
        try sendSignal(SIGTERM, actionName: "terminate", pid: pid, expectedStartTime: expectedStartTime)
    }

    public static func forceQuit(pid: Int32, expectedStartTime: Date? = nil) throws {
        try sendSignal(SIGKILL, actionName: "force quit", pid: pid, expectedStartTime: expectedStartTime)
    }

    public static func suspend(pid: Int32, expectedStartTime: Date? = nil) throws {
        try sendSignal(SIGSTOP, actionName: "suspend", pid: pid, expectedStartTime: expectedStartTime)
    }

    public static func resume(pid: Int32, expectedStartTime: Date? = nil) throws {
        try sendSignal(SIGCONT, actionName: "resume", pid: pid, expectedStartTime: expectedStartTime)
    }

    public static func killProcessTree(
        rootPid: Int32,
        processes: [ProcessInfoItem],
        force: Bool = false,
        expectedStartTime: Date? = nil
    ) throws {
        guard rootPid > 1 else {
            throw ProcessActionError.invalidPid(rootPid)
        }

        let rootStart = expectedStartTime ?? processes.first(where: { $0.pid == rootPid })?.startTime
        try verifyProcessIdentity(pid: rootPid, expectedStartTime: rootStart)

        var startTimes: [Int32: Date] = [:]
        if let rootStart {
            startTimes[rootPid] = rootStart
        }
        var childrenByParent: [Int32: [Int32]] = [:]

        for proc in processes where proc.pid > 1 && proc.pid != rootPid {
            if let st = proc.startTime {
                startTimes[proc.pid] = st
            }
            var list = childrenByParent[proc.ppid, default: []]
            if !list.contains(proc.pid) {
                list.append(proc.pid)
                childrenByParent[proc.ppid] = list
            }
        }

        // Merge live BSD parent relationships so newly forked children are included.
        for pid in DarwinProcessProbe.listAllPids() where pid > 1 {
            if let bsd = DarwinProcessProbe.bsdInfo(pid: pid) {
                if pid != rootPid, startTimes[pid] == nil, let liveStart = DarwinProcessProbe.startTime(from: bsd) {
                    startTimes[pid] = liveStart
                }
                var list = childrenByParent[bsd.ppid, default: []]
                if !list.contains(pid) {
                    list.append(pid)
                    childrenByParent[bsd.ppid] = list
                }
            }
        }

        var orderedDescendants: [Int32] = []
        var visited = Set<Int32>()

        func collectPostOrder(_ current: Int32) {
            guard visited.insert(current).inserted else { return }
            for child in childrenByParent[current] ?? [] where child > 1 {
                collectPostOrder(child)
            }
            orderedDescendants.append(current)
        }

        collectPostOrder(rootPid)
        let sig = force ? SIGKILL : SIGTERM
        let action = force ? "force quit" : "terminate"

        var firstChildError: Error?
        for pid in orderedDescendants {
            do {
                try sendSignal(sig, actionName: action, pid: pid, expectedStartTime: startTimes[pid])
            } catch ProcessActionError.processNotFound where pid != rootPid {
                continue
            } catch ProcessActionError.pidReused where pid != rootPid {
                continue
            } catch {
                if pid == rootPid {
                    throw error
                }
                if firstChildError == nil {
                    firstChildError = error
                }
            }
        }
        if let firstChildError {
            throw firstChildError
        }
    }

    public static func setNice(pid: Int32, nice: Int, expectedStartTime: Date? = nil) throws {
        try verifyProcessIdentity(pid: pid, expectedStartTime: expectedStartTime)
        let clamped = Int32(max(-20, min(20, nice)))
        let rc = kd_set_nice(pid, clamped)
        if rc != 0 {
            let err = -rc
            if err == EPERM || err == EACCES {
                throw ProcessActionError.permissionDenied(pid: pid, action: "set nice priority")
            }
            if err == ESRCH {
                throw ProcessActionError.processNotFound(pid)
            }
            throw ProcessActionError.priorityFailed(pid: pid, action: "set nice priority", errno: err)
        }
    }

    public static func setEfficiencyMode(pid: Int32, enabled: Bool, expectedStartTime: Date? = nil) throws {
        try verifyProcessIdentity(pid: pid, expectedStartTime: expectedStartTime)
        let rc = kd_set_efficiency_mode(pid, enabled)
        if rc != 0 {
            let err = -rc
            if err == EPERM || err == EACCES {
                throw ProcessActionError.permissionDenied(pid: pid, action: "set efficiency mode")
            }
            if err == ESRCH {
                throw ProcessActionError.processNotFound(pid)
            }
            throw ProcessActionError.priorityFailed(pid: pid, action: "set efficiency mode", errno: err)
        }
    }

    @discardableResult
    public static func revealInFinder(path: String) -> Bool {
        let expanded = LaunchdStateReader.expandTilde(path)
        guard FileManager.default.fileExists(atPath: expanded) else { return false }
        let url = URL(fileURLWithPath: expanded)
        if Thread.isMainThread {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
        return true
    }

    @discardableResult
    public static func focusWindow(pid: Int32) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return false
        }
        if Thread.isMainThread {
            return app.activate(options: [.activateAllWindows])
        }
        var activated = false
        DispatchQueue.main.sync {
            activated = app.activate(options: [.activateAllWindows])
        }
        return activated
    }

    @discardableResult
    public static func launchCommand(command: String, arguments: [String] = []) throws -> Int32 {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ProcessActionError.invalidArgument("Command cannot be empty.")
        }

        let expanded = LaunchdStateReader.expandTilde(trimmed)
        let process = Process()

        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir)

        if exists && isDir.boolValue && arguments.isEmpty {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["--", expanded]
        } else if !arguments.isEmpty {
            if expanded.contains("/") {
                guard exists, !isDir.boolValue, FileManager.default.isExecutableFile(atPath: expanded) else {
                    throw ProcessActionError.launchFailed("Executable not found at \(expanded)")
                }
                process.executableURL = URL(fileURLWithPath: expanded)
                process.arguments = arguments
            } else {
                process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                process.arguments = ["--", expanded] + arguments
            }
        } else if exists, !isDir.boolValue, FileManager.default.isExecutableFile(atPath: expanded) {
            process.executableURL = URL(fileURLWithPath: expanded)
            process.arguments = []
        } else {
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", expanded]
        }

        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            return process.processIdentifier
        } catch {
            throw ProcessActionError.launchFailed(error.localizedDescription)
        }
    }

    public static func restartFinder() throws {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        guard let finder = apps.first else {
            throw ProcessActionError.finderNotRunning
        }
        let pid = finder.processIdentifier
        if !finder.terminate() {
            try sendSignal(SIGTERM, actionName: "restart Finder", pid: pid, expectedStartTime: nil)
        }
    }

    public static func sampleCrashReport(pid: Int32) throws -> URL {
        try verifyProcessIdentity(pid: pid, expectedStartTime: nil)
        guard let bsd = DarwinProcessProbe.bsdInfo(pid: pid) else {
            throw ProcessActionError.processNotFound(pid)
        }
        let execPath = DarwinProcessProbe.executablePath(pid: pid)
        let procName = DarwinProcessProbe.processName(from: bsd, executablePath: execPath)
        let task = DarwinProcessProbe.taskInfo(pid: pid)
        let rusage = DarwinProcessProbe.rusage(pid: pid)
        let cmdline = DarwinProcessProbe.cmdline(pid: pid)
        let fds = DarwinProcessProbe.openFds(pid: pid, maxCount: 256)

        var lines: [String] = [
            "HogWatch Process Diagnostic Report",
            "Generated: \(ISO8601DateFormatter().string(from: Date()))",
            "PID: \(pid) (PPID: \(bsd.ppid))",
            "Name: \(procName)",
            "User: \(DarwinProcessProbe.username(forUid: bsd.uid)) (uid \(bsd.uid))",
            "Executable: \(execPath ?? "N/A")",
            "Command Line: \(cmdline ?? "N/A")",
            "Nice: \(bsd.nice), Efficiency Mode: \(kd_get_efficiency_mode(pid))",
            "Translated (Rosetta): \(kd_proc_is_translated(pid))"
        ]

        if let task {
            lines.append("Threads: \(task.thread_count) (running: \(task.running_threads)), Faults: \(task.faults), Context Switches: \(task.context_switches)")
        }
        if let rusage {
            let memMb = String(format: "%.2f", Double(rusage.phys_footprint) / (1024.0 * 1024.0))
            lines.append("Physical Footprint: \(memMb) MiB, Disk Read: \(rusage.disk_read_bytes) B, Disk Write: \(rusage.disk_write_bytes) B")
        }

        lines.append("Open File Descriptors (total \(fds.totalCount), shown \(fds.items.count)):")
        for fd in fds.items.prefix(100) {
            let path = DarwinProcessProbe.string(fromCCharTuple: fd.path)
            if !path.isEmpty {
                lines.append("  fd \(fd.fd): \(path)")
            } else if fd.kind == Int32(KD_FD_SOCKET.rawValue) {
                let laddr = DarwinProcessProbe.string(fromCCharTuple: fd.local_addr)
                let raddr = DarwinProcessProbe.string(fromCCharTuple: fd.remote_addr)
                lines.append("  fd \(fd.fd): socket \(laddr):\(fd.local_port) -> \(raddr):\(fd.remote_port)")
            }
        }

        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        let sanitized = String(procName.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
            .replacingOccurrences(of: "..", with: "_")
        let safeName = sanitized.isEmpty ? "process" : sanitized
        let stamp = Int(Date().timeIntervalSince1970)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("hogwatch-diagnostic-\(safeName)-\(pid)-\(stamp).txt")
        let body = lines.joined(separator: "\n") + "\n"
        guard FileManager.default.createFile(
            atPath: url.path,
            contents: Data(body.utf8),
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw ProcessActionError.diagnosticFailed("Unable to create diagnostic report file at \(url.path)")
        }
        return url
    }

    private static func sendSignal(
        _ signal: Int32,
        actionName: String,
        pid: Int32,
        expectedStartTime: Date?
    ) throws {
        try verifyProcessIdentity(pid: pid, expectedStartTime: expectedStartTime)
        if kill(pid, signal) != 0 {
            let err = errno
            if err == EPERM || err == EACCES {
                throw ProcessActionError.permissionDenied(pid: pid, action: actionName)
            }
            if err == ESRCH {
                throw ProcessActionError.processNotFound(pid)
            }
            throw ProcessActionError.signalFailed(pid: pid, signal: signal, errno: err)
        }
    }
}
