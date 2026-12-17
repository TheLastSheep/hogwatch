import CKernDarwin
import Darwin
import Foundation

public struct ProcessSubprocessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func set(_ data: Data) {
        lock.lock()
        storage = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func set() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}

public enum ProcessSubprocessRunner {
    public static func run(
        executablePath: String,
        arguments: [String] = [],
        timeout: TimeInterval = 3.0,
        maxOutputBytes: Int = 8 * 1024 * 1024,
        captureStderr: Bool = true
    ) -> ProcessSubprocessResult {
        let res = runData(
            executablePath: executablePath,
            arguments: arguments,
            timeout: timeout,
            maxOutputBytes: maxOutputBytes,
            captureStderr: captureStderr
        )
        let outStr = String(data: res.stdout, encoding: .utf8) ?? ""
        let errStr = String(data: res.stderr, encoding: .utf8) ?? ""
        return ProcessSubprocessResult(exitCode: res.exitCode, stdout: outStr, stderr: errStr, timedOut: res.timedOut)
    }

    /// Blocking: may wait up to `timeout` + 2s while draining pipes; never call from the main thread.
    public static func runData(
        executablePath: String,
        arguments: [String] = [],
        timeout: TimeInterval = 3.0,
        maxOutputBytes: Int = 8 * 1024 * 1024,
        captureStderr: Bool = true
    ) -> (exitCode: Int32, stdout: Data, stderr: Data, timedOut: Bool) {
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            return (127, Data(), Data("Executable not found: \(executablePath)".utf8), false)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe: Pipe? = captureStderr ? Pipe() : nil
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe ?? FileHandle.nullDevice

        let doneSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            doneSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            try? stdoutPipe.fileHandleForReading.close()
            try? stdoutPipe.fileHandleForWriting.close()
            if let stderrPipe {
                try? stderrPipe.fileHandleForReading.close()
                try? stderrPipe.fileHandleForWriting.close()
            }
            return (-1, Data(), Data(error.localizedDescription.utf8), false)
        }

        try? stdoutPipe.fileHandleForWriting.close()
        if let stderrPipe {
            try? stderrPipe.fileHandleForWriting.close()
        }

        let stopFlag = StopFlag()
        let ioGroup = DispatchGroup()
        let stdoutBox = LockedDataBox()
        let stderrBox = LockedDataBox()

        ioGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBox.set(readAllBytesSafely(stdoutPipe.fileHandleForReading, stopFlag: stopFlag, maxBytes: maxOutputBytes))
            ioGroup.leave()
        }

        if let stderrPipe {
            ioGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                stderrBox.set(readAllBytesSafely(stderrPipe.fileHandleForReading, stopFlag: stopFlag, maxBytes: maxOutputBytes))
                ioGroup.leave()
            }
        }

        let waitResult = doneSemaphore.wait(timeout: .now() + max(0.1, timeout))
        var timedOut = false
        if waitResult == .timedOut {
            timedOut = true
            process.terminate()
            if doneSemaphore.wait(timeout: .now() + 0.15) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = doneSemaphore.wait(timeout: .now() + 0.15)
            }
        }

        let ioDrainTimeout: TimeInterval = timedOut ? 0.5 : 2.0
        if ioGroup.wait(timeout: .now() + ioDrainTimeout) != .success {
            stopFlag.set()
            _ = ioGroup.wait(timeout: .now() + 0.25)
        }

        let code = timedOut ? -1 : process.terminationStatus
        return (code, stdoutBox.get(), stderrBox.get(), timedOut)
    }

    private static func readAllBytesSafely(_ handle: FileHandle, stopFlag: StopFlag, maxBytes: Int) -> Data {
        defer { try? handle.close() }
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return Data() }

        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        let cap = max(1024, maxBytes)

        while !stopFlag.isSet {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN | POLLHUP), revents: 0)
            let pr = Darwin.poll(&pfd, 1, 50)
            if pr < 0 {
                if errno == EINTR { continue }
                break
            }
            if pr == 0 { continue }

            let count = buffer.withUnsafeMutableBytes { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return -1 }
                return Darwin.read(fd, base, ptr.count)
            }
            if count > 0 {
                let remaining = cap - result.count
                if remaining > 0 {
                    result.append(buffer, count: min(count, remaining))
                }
                if result.count >= cap {
                    break
                }
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
        return result
    }
}

enum DarwinProcessProbe {
    private static let uidLock = NSLock()
    private static var uidNameCache: [UInt32: String] = [:]

    static func listAllPids() -> [Int32] {
        let estimated = max(Int(kd_list_pids(nil, 0)), 256)
        let capacity = estimated + 128
        var buffer = [pid_t](repeating: 0, count: capacity)
        let actual = Int(kd_list_pids(&buffer, Int32(capacity)))
        guard actual > 0 else { return [] }

        var seen = Set<Int32>()
        seen.reserveCapacity(actual)
        var result: [Int32] = []
        result.reserveCapacity(actual)
        for i in 0..<min(actual, buffer.count) {
            let pid = Int32(buffer[i])
            if pid >= 0 && seen.insert(pid).inserted {
                result.append(pid)
            }
        }
        return result
    }

    static func bsdInfo(pid: Int32) -> KdProcBsdInfo? {
        var info = KdProcBsdInfo()
        if kd_proc_bsdinfo(pid, &info) {
            return info
        }
        guard pid >= 0 else { return nil }
        var kp = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &kp, &size, nil, 0) == 0,
              size >= MemoryLayout<kinfo_proc>.size else {
            return nil
        }
        info.pid = kp.kp_proc.p_pid
        info.ppid = kp.kp_eproc.e_ppid
        info.uid = kp.kp_eproc.e_ucred.cr_uid
        info.gid = kp.kp_eproc.e_pcred.p_rgid
        info.status = UInt32(kp.kp_proc.p_stat)
        info.flags = 0 // kp_proc.p_flag uses P_* flags, distinct from proc_bsdinfo.pbi_flags
        info.nice = Int32(kp.kp_proc.p_nice)
        info.start_sec = kp.kp_proc.p_starttime.tv_sec > 0 ? UInt64(kp.kp_proc.p_starttime.tv_sec) : 0
        info.start_usec = kp.kp_proc.p_starttime.tv_usec > 0 ? UInt64(kp.kp_proc.p_starttime.tv_usec) : 0

        let commStr = string(fromCCharTuple: kp.kp_proc.p_comm)
        let utf8 = Array(commStr.utf8)
        withUnsafeMutableBytes(of: &info.comm) { raw in
            let limit = min(utf8.count, max(0, raw.count - 1))
            for i in 0..<limit { raw[i] = utf8[i] }
        }
        withUnsafeMutableBytes(of: &info.name) { raw in
            let limit = min(utf8.count, max(0, raw.count - 1))
            for i in 0..<limit { raw[i] = utf8[i] }
        }
        return info
    }

    static func isEfficiencyMode(pid: Int32, bsd: KdProcBsdInfo?) -> Bool {
        // XNU sets PROC_FLAG_DARWINBG (0x10000) in proc_bsdinfo.pbi_flags;
        // getpriority(PRIO_DARWIN_PROCESS, pid) only reports self reliably on modern macOS.
        if let flags = bsd?.flags, (flags & 0x10000) != 0 {
            return true
        }
        return pid > 0 && kd_get_efficiency_mode(pid)
    }

    static func taskInfo(pid: Int32) -> KdProcTaskInfo? {
        var info = KdProcTaskInfo()
        guard kd_proc_taskinfo(pid, &info) else { return nil }
        return info
    }

    static func rusage(pid: Int32) -> KdProcRusage? {
        var info = KdProcRusage()
        guard kd_proc_rusage(pid, &info) else { return nil }
        return info
    }

    static func executablePath(pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 2)
        let len = kd_proc_path(pid, &buf, Int32(buf.count))
        guard len > 0 else { return nil }
        let path = String(cString: buf)
        return path.isEmpty ? nil : path
    }

    static func cmdline(pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 16384)
        let len = kd_proc_cmdline(pid, &buf, Int32(buf.count))
        guard len > 0 else { return nil }
        let cmd = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
        return cmd.isEmpty ? nil : cmd
    }

    static func openFdCount(pid: Int32) -> Int {
        guard pid > 0 else { return 0 }
        var total: Int32 = 0
        _ = kd_proc_open_fds(pid, nil, 0, &total)
        return max(0, Int(total))
    }

    static func openFds(pid: Int32, maxCount: Int32 = 4096) -> (items: [KdOpenFdInfo], totalCount: Int) {
        guard pid > 0 else { return ([], 0) }
        var total: Int32 = 0
        _ = kd_proc_open_fds(pid, nil, 0, &total)
        let cap = max(min(Int(total) + 16, Int(maxCount)), 64)
        var buffer = [KdOpenFdInfo](repeating: KdOpenFdInfo(), count: cap)
        let written = Int(kd_proc_open_fds(pid, &buffer, Int32(cap), &total))
        guard written > 0 else { return ([], max(0, Int(total))) }
        return (Array(buffer.prefix(written)), max(Int(total), written))
    }

    static func startTime(from bsd: KdProcBsdInfo) -> Date? {
        guard bsd.start_sec > 0 else { return nil }
        let seconds = Double(bsd.start_sec) + Double(bsd.start_usec) / 1_000_000.0
        return Date(timeIntervalSince1970: seconds)
    }

    static func processName(from bsd: KdProcBsdInfo, executablePath: String?) -> String {
        let longName = string(fromCCharTuple: bsd.name)
        if !longName.isEmpty { return longName }
        let comm = string(fromCCharTuple: bsd.comm)
        if !comm.isEmpty { return comm }
        if let executablePath, !executablePath.isEmpty {
            return URL(fileURLWithPath: executablePath).lastPathComponent
        }
        return bsd.pid == 0 ? "kernel_task" : "pid \(bsd.pid)"
    }

    static func username(forUid uid: UInt32) -> String {
        uidLock.lock()
        if let cached = uidNameCache[uid] {
            uidLock.unlock()
            return cached
        }
        uidLock.unlock()

        var pw = passwd()
        var ptr: UnsafeMutablePointer<passwd>?
        var buf = [CChar](repeating: 0, count: 1024)
        let rc = getpwuid_r(uid_t(uid), &pw, &buf, buf.count, &ptr)
        let name: String
        if rc == 0, let ptr, let cName = ptr.pointee.pw_name {
            name = String(cString: cName)
        } else if uid == 0 {
            name = "root"
        } else {
            name = String(uid)
        }

        uidLock.lock()
        uidNameCache[uid] = name
        uidLock.unlock()
        return name
    }

    static func string<T>(fromCCharTuple tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }
}

enum LaunchdStateReader {
    static func disabledServices(uid: UInt32 = getuid()) -> [String: Bool] {
        var result: [String: Bool] = [:]

        let plistPaths = [
            "/var/db/com.apple.xpc.launchd/disabled.plist",
            "/var/db/com.apple.xpc.launchd/disabled.\(uid).plist"
        ]
        for path in plistPaths {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
               let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                for (label, value) in dict {
                    if let disabled = value as? Bool {
                        result[label] = disabled
                    } else if let num = value as? NSNumber {
                        result[label] = num.boolValue
                    }
                }
            }
        }

        let cmd = ProcessSubprocessRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["print-disabled", "gui/\(uid)"],
            timeout: 2.0
        )
        if cmd.exitCode == 0 {
            for rawLine in cmd.stdout.split(separator: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard line.hasPrefix("\""),
                      let closeQuote = line.dropFirst().firstIndex(of: "\"") else {
                    continue
                }
                let label = String(line[line.index(after: line.startIndex)..<closeQuote])
                if line.hasSuffix("=> disabled") {
                    result[label] = true
                } else if line.hasSuffix("=> enabled") {
                    result[label] = false
                }
            }
        }
        return result
    }

    static func mapTcpState(_ raw: Int32) -> SocketState {
        switch raw {
        case 0: return .closed
        case 1: return .listen
        case 2: return .synSent
        case 3: return .synReceived
        case 4: return .established
        case 5: return .closeWait
        case 6: return .finWait1
        case 7: return .closing
        case 8: return .lastAck
        case 9: return .finWait2
        case 10: return .timeWait
        default: return .unknown
        }
    }

    static func mapLsofTcpState(_ raw: String) -> SocketState {
        switch raw.uppercased() {
        case "LISTEN": return .listen
        case "ESTABLISHED": return .established
        case "SYN_SENT": return .synSent
        case "SYN_RCVD", "SYN_RECEIVED": return .synReceived
        case "FIN_WAIT_1": return .finWait1
        case "FIN_WAIT_2": return .finWait2
        case "TIME_WAIT": return .timeWait
        case "CLOSE_WAIT": return .closeWait
        case "LAST_ACK": return .lastAck
        case "CLOSING": return .closing
        case "CLOSED": return .closed
        default: return .unknown
        }
    }

    static func resolvePlistExecutable(dict: [String: Any]) -> String? {
        if let program = dict["Program"] as? String, !program.isEmpty {
            return expandTilde(program)
        }
        if let args = dict["ProgramArguments"] as? [String], let first = args.first, !first.isEmpty {
            return expandTilde(first)
        }
        return nil
    }

    static func executableExists(_ pathOrCommand: String) -> Bool {
        let expanded = expandTilde(pathOrCommand.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !expanded.isEmpty else { return false }
        if expanded.contains("/") {
            return FileManager.default.fileExists(atPath: expanded)
        }
        let searchDirs = ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin", "/usr/local/bin"]
        return searchDirs.contains { FileManager.default.fileExists(atPath: "\($0)/\(expanded)") }
    }

    static func expandTilde(_ path: String) -> String {
        if path.hasPrefix("~/") || path == "~" {
            return (path as NSString).expandingTildeInPath
        }
        return path
    }

    static func inferVendor(label: String?, path: String?) -> String? {
        if let label, !label.isEmpty {
            let parts = label.split(separator: ".")
            if parts.count >= 2 {
                if parts[0] == "com" && parts[1] == "apple" { return "Apple" }
                if parts[0] == "com" || parts[0] == "org" || parts[0] == "io" || parts[0] == "net" || parts[0] == "app" {
                    return String(parts[1]).capitalized
                }
                return String(parts[0])
            }
            return label
        }
        if let path, path.hasPrefix("/System/") {
            return "Apple"
        }
        return nil
    }
}
