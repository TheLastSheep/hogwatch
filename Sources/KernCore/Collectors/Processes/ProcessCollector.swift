import AppKit
import CKernDarwin
import CoreGraphics
import Foundation

public struct ProcessDetailInfo: Sendable, Equatable {
    public let pid: Int32
    public let cmdline: String?
    public let openFiles: [ProcessOpenFile]
    public let totalOpenFds: Int

    public init(
        pid: Int32,
        cmdline: String?,
        openFiles: [ProcessOpenFile],
        totalOpenFds: Int
    ) {
        self.pid = pid
        self.cmdline = cmdline
        self.openFiles = openFiles
        self.totalOpenFds = totalOpenFds
    }
}

public final class ProcessCollector: ProcessSamplingProvider, @unchecked Sendable {
    private struct PreviousSample {
        let cpuNs: UInt64
        let diskReadBytes: UInt64
        let diskWriteBytes: UInt64
    }

    private struct RunningAppMeta {
        let bundleId: String?
        let localizedName: String?
        let activationPolicy: NSApplication.ActivationPolicy
    }

    private let lock = NSLock()
    private var previousSamples: [LeakSampleKey: PreviousSample] = [:]
    private var appBundleIdCache: [String: String] = [:]
    private let leakDetector: LeakDetector
    private let logicalCoreCount: Int

    public init(leakDetector: LeakDetector = LeakDetector()) {
        self.leakDetector = leakDetector
        self.logicalCoreCount = max(1, ProcessInfo.processInfo.activeProcessorCount)
    }

    public func sampleProcesses(
        now: Date,
        elapsedSeconds: Double,
        totalCpuTicks: Int
    ) -> ProcessSampleBatch {
        let runningApps = collectRunningApps()
        let windowTitlesByPid = collectOnScreenWindowTitles()
        let pids = DarwinProcessProbe.listAllPids()

        var items: [ProcessInfoItem] = []
        items.reserveCapacity(pids.count)

        var nextSamples: [LeakSampleKey: PreviousSample] = [:]
        nextSamples.reserveCapacity(pids.count)
        var activeKeys = Set<LeakSampleKey>()
        activeKeys.reserveCapacity(pids.count)

        var totalThreads = 0
        var totalOpenFds = 0

        lock.lock()
        let prevSnapshot = previousSamples
        lock.unlock()

        for pid in pids {
            guard let item = buildProcessItem(
                pid: pid,
                now: now,
                elapsedSeconds: elapsedSeconds,
                runningApps: runningApps,
                windowTitlesByPid: windowTitlesByPid,
                previousSamples: prevSnapshot,
                nextSamples: &nextSamples,
                activeKeys: &activeKeys
            ) else {
                continue
            }
            totalThreads += item.threads
            totalOpenFds += item.openFds
            items.append(item)
        }

        lock.lock()
        previousSamples = nextSamples
        lock.unlock()

        leakDetector.prune(keepingKeys: activeKeys)

        return ProcessSampleBatch(
            processes: items,
            totalThreads: totalThreads,
            totalOpenFds: totalOpenFds
        )
    }

    public func inspectProcessDetail(pid: Int32) -> ProcessDetailInfo {
        let cmdline = DarwinProcessProbe.cmdline(pid: pid)
        let fds = DarwinProcessProbe.openFds(pid: pid, maxCount: 4096)

        let mapped: [ProcessOpenFile] = fds.items.map { fd in
            switch fd.kind {
            case Int32(KD_FD_VNODE.rawValue):
                let path = DarwinProcessProbe.string(fromCCharTuple: fd.path)
                return ProcessOpenFile(fd: fd.fd, kind: .file, path: path)

            case Int32(KD_FD_SOCKET.rawValue):
                return mapSocketOpenFile(fd)

            default:
                let path = DarwinProcessProbe.string(fromCCharTuple: fd.path)
                return ProcessOpenFile(
                    fd: fd.fd,
                    kind: .other,
                    path: path.isEmpty ? "fd \(fd.fd)" : path
                )
            }
        }

        return ProcessDetailInfo(
            pid: pid,
            cmdline: cmdline,
            openFiles: mapped,
            totalOpenFds: fds.totalCount
        )
    }

    private func buildProcessItem(
        pid: Int32,
        now: Date,
        elapsedSeconds: Double,
        runningApps: [Int32: RunningAppMeta],
        windowTitlesByPid: [Int32: [String]],
        previousSamples: [LeakSampleKey: PreviousSample],
        nextSamples: inout [LeakSampleKey: PreviousSample],
        activeKeys: inout Set<LeakSampleKey>
    ) -> ProcessInfoItem? {
        let bsd = DarwinProcessProbe.bsdInfo(pid: pid)
        if bsd == nil && pid != 0 {
            return nil
        }

        let ppid = bsd?.ppid ?? 0
        let uid = bsd?.uid ?? 0
        let username = DarwinProcessProbe.username(forUid: uid)
        let execPath = DarwinProcessProbe.executablePath(pid: pid)
        let name = bsd.map { DarwinProcessProbe.processName(from: $0, executablePath: execPath) } ?? "kernel_task"

        let task = DarwinProcessProbe.taskInfo(pid: pid)
        let rusage = DarwinProcessProbe.rusage(pid: pid)

        let runningApp = runningApps[pid]
        let windowTitles = windowTitlesByPid[pid] ?? []
        let bundleId = runningApp?.bundleId ?? cachedBundleId(forExecutablePath: execPath)
        let displayName: String
        if let loc = runningApp?.localizedName, !loc.isEmpty {
            displayName = loc
        } else {
            displayName = name
        }

        let category = categorizeProcess(
            pid: pid,
            uid: uid,
            username: username,
            execPath: execPath,
            runningApp: runningApp,
            windowTitles: windowTitles
        )

        let startTime = bsd.flatMap { DarwinProcessProbe.startTime(from: $0) }
        let key = LeakSampleKey(pid: pid, startTime: startTime)
        activeKeys.insert(key)

        let userNs = rusage?.user_ns ?? task?.total_user_ns ?? 0
        let sysNs = rusage?.system_ns ?? task?.total_system_ns ?? 0
        let totalCpuNs = userNs &+ sysNs
        let diskReadTotal = rusage?.disk_read_bytes ?? 0
        let diskWriteTotal = rusage?.disk_write_bytes ?? 0
        let memoryBytes = rusage?.phys_footprint ?? task?.resident_size ?? 0

        nextSamples[key] = PreviousSample(
            cpuNs: totalCpuNs,
            diskReadBytes: diskReadTotal,
            diskWriteBytes: diskWriteTotal
        )

        var cpuPercent = 0.0
        var diskReadBps: UInt64 = 0
        var diskWriteBps: UInt64 = 0
        if elapsedSeconds > 0.001, let prev = previousSamples[key] {
            let deltaCpu = totalCpuNs >= prev.cpuNs ? (totalCpuNs - prev.cpuNs) : 0
            let rawPct = (Double(deltaCpu) / 1_000_000_000.0) / elapsedSeconds * 100.0
            let maxPct = Double(logicalCoreCount) * 100.0
            cpuPercent = min(maxPct, max(0.0, rawPct))

            let deltaRead = diskReadTotal >= prev.diskReadBytes ? (diskReadTotal - prev.diskReadBytes) : 0
            let deltaWrite = diskWriteTotal >= prev.diskWriteBytes ? (diskWriteTotal - prev.diskWriteBytes) : 0
            diskReadBps = UInt64((Double(deltaRead) / elapsedSeconds).rounded())
            diskWriteBps = UInt64((Double(deltaWrite) / elapsedSeconds).rounded())
        }

        let threads = max(0, Int(task?.thread_count ?? 0))
        let openFds = DarwinProcessProbe.openFdCount(pid: pid)

        var niceVal: Int32 = bsd?.nice ?? 0
        if pid > 0 {
            _ = kd_get_nice(pid, &niceVal)
        }
        let isEfficiency = DarwinProcessProbe.isEfficiencyMode(pid: pid, bsd: bsd)
        let isTranslated = pid > 0 ? kd_proc_is_translated(pid) : false
        let isSuspended = (bsd?.status == 4) // SSTOP

        let leak = leakDetector.recordAndEvaluate(
            pid: pid,
            startTime: startTime,
            openFds: openFds,
            memoryBytes: memoryBytes,
            now: now
        )

        let badge: String?
        if isSuspended {
            badge = "Suspended"
        } else if leak.suspected {
            badge = "Leak"
        } else if isEfficiency {
            badge = "Efficiency"
        } else if isTranslated {
            badge = "Rosetta"
        } else {
            badge = nil
        }

        return ProcessInfoItem(
            pid: pid,
            ppid: ppid,
            uid: uid,
            username: username,
            name: name,
            displayName: displayName,
            bundleId: bundleId,
            executablePath: execPath,
            cmdline: nil,
            category: category,
            cpuPercent: cpuPercent,
            cpuUserSeconds: Double(userNs) / 1_000_000_000.0,
            cpuSystemSeconds: Double(sysNs) / 1_000_000_000.0,
            memoryBytes: memoryBytes,
            diskReadBytesPerSec: diskReadBps,
            diskWriteBytesPerSec: diskWriteBps,
            networkBytesPerSec: 0,
            gpuPercent: 0,
            threads: threads,
            openFds: openFds,
            nice: Int(niceVal),
            isEfficiencyMode: isEfficiency,
            isSuspended: isSuspended,
            isTranslated: isTranslated,
            startTime: startTime,
            windowTitles: windowTitles,
            statusBadge: badge,
            leakSuspected: leak.suspected,
            leakReason: leak.reason
        )
    }

    private func categorizeProcess(
        pid: Int32,
        uid: UInt32,
        username: String,
        execPath: String?,
        runningApp: RunningAppMeta?,
        windowTitles: [String]
    ) -> ProcessCategory {
        if pid <= 1 || uid == 0 || username.hasPrefix("_") {
            return .system
        }
        if runningApp?.activationPolicy == .regular || !windowTitles.isEmpty {
            return .application
        }
        if let execPath,
           execPath.contains(".app/Contents/MacOS/"),
           runningApp?.activationPolicy != .prohibited {
            return .application
        }
        return .background
    }

    private func collectRunningApps() -> [Int32: RunningAppMeta] {
        var map: [Int32: RunningAppMeta] = [:]
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard pid > 0 else { continue }
            map[pid] = RunningAppMeta(
                bundleId: app.bundleIdentifier,
                localizedName: app.localizedName,
                activationPolicy: app.activationPolicy
            )
        }
        return map
    }

    private func collectOnScreenWindowTitles() -> [Int32: [String]] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return [:]
        }

        var map: [Int32: [String]] = [:]
        for info in list {
            guard let ownerNum = info[kCGWindowOwnerPID as String] as? NSNumber else { continue }
            let pid = ownerNum.int32Value
            guard pid > 0 else { continue }
            guard let title = info[kCGWindowName as String] as? String else { continue }
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            var titles = map[pid] ?? []
            if !titles.contains(trimmed) {
                titles.append(trimmed)
                map[pid] = titles
            }
        }
        return map
    }

    private func cachedBundleId(forExecutablePath execPath: String?) -> String? {
        guard let execPath, let range = execPath.range(of: ".app/") else { return nil }
        let appBundlePath = String(execPath[..<range.upperBound].dropLast())

        lock.lock()
        if let cached = appBundleIdCache[appBundlePath] {
            lock.unlock()
            return cached.isEmpty ? nil : cached
        }
        lock.unlock()

        let bid = Bundle(path: appBundlePath)?.bundleIdentifier ?? ""
        lock.lock()
        appBundleIdCache[appBundlePath] = bid
        lock.unlock()
        return bid.isEmpty ? nil : bid
    }

    private func mapSocketOpenFile(_ fd: KdOpenFdInfo) -> ProcessOpenFile {
        if fd.socket_family == Int32(KD_SOCK_UNIX.rawValue) {
            let path = DarwinProcessProbe.string(fromCCharTuple: fd.path)
            return ProcessOpenFile(
                fd: fd.fd,
                kind: .socket,
                path: path.isEmpty ? "unix://\(fd.fd)" : path,
                protocolName: "UNIX"
            )
        }

        let proto: String
        switch fd.socket_family {
        case Int32(KD_SOCK_TCP4.rawValue): proto = "TCP"
        case Int32(KD_SOCK_TCP6.rawValue): proto = "TCP6"
        case Int32(KD_SOCK_UDP4.rawValue): proto = "UDP"
        case Int32(KD_SOCK_UDP6.rawValue): proto = "UDP6"
        default: proto = "SOCKET"
        }

        let laddr = DarwinProcessProbe.string(fromCCharTuple: fd.local_addr)
        let raddr = DarwinProcessProbe.string(fromCCharTuple: fd.remote_addr)
        let localEp = "\(laddr.isEmpty ? "*" : laddr):\(fd.local_port)"
        let remoteEp: String? = (fd.remote_port > 0 || !raddr.isEmpty)
            ? "\(raddr.isEmpty ? "*" : raddr):\(fd.remote_port)"
            : nil

        let stateStr: String?
        if fd.socket_family == Int32(KD_SOCK_TCP4.rawValue) || fd.socket_family == Int32(KD_SOCK_TCP6.rawValue) {
            stateStr = LaunchdStateReader.mapTcpState(fd.tcp_state).rawValue
        } else {
            stateStr = nil
        }

        let display = remoteEp.map { "\(proto) \(localEp) -> \($0)" } ?? "\(proto) \(localEp)"
        return ProcessOpenFile(
            fd: fd.fd,
            kind: .socket,
            path: display,
            protocolName: proto,
            localEndpoint: localEp,
            remoteEndpoint: remoteEp,
            state: stateStr
        )
    }
}
