import AppKit
import CKernDarwin
import Foundation

public struct FileLockInspector: Sendable {
    private struct LockKey: Hashable {
        let pid: Int32
        let fd: Int32
        let filePath: String
    }

    public init() {}

    public func inspect(url: URL, includeLsofFallback: Bool = true) -> [FileLockEntry] {
        inspect(path: url.path, includeLsofFallback: includeLsofFallback)
    }

    public func inspect(path: String, includeLsofFallback: Bool = true) -> [FileLockEntry] {
        let expanded = LaunchdStateReader.expandTilde(path.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !expanded.isEmpty else { return [] }

        let standardPath = URL(fileURLWithPath: expanded).standardizedFileURL.path
        let realPath = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().path

        var isDirObj: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: realPath, isDirectory: &isDirObj)
        let isDirectory = exists && isDirObj.boolValue

        var targetCandidates = [realPath]
        if standardPath != realPath {
            targetCandidates.append(standardPath)
        }

        var entriesByKey: [LockKey: FileLockEntry] = [:]
        var appBundleCache: [Int32: String?] = [:]

        func bundleId(for pid: Int32) -> String? {
            if let cached = appBundleCache[pid] {
                return cached
            }
            let bid = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            appBundleCache[pid] = bid
            return bid
        }

        for pid in DarwinProcessProbe.listAllPids() where pid > 0 {
            let fds = DarwinProcessProbe.openFds(pid: pid, maxCount: 4096)
            guard !fds.items.isEmpty else { continue }

            var matchingFds: [(Int32, String)] = []
            for fd in fds.items where fd.kind == Int32(KD_FD_VNODE.rawValue) {
                let fdPath = DarwinProcessProbe.string(fromCCharTuple: fd.path)
                guard !fdPath.isEmpty else { continue }
                if Self.matchesTarget(candidate: fdPath, targets: targetCandidates, isDirectory: isDirectory) {
                    matchingFds.append((fd.fd, fdPath))
                }
            }

            guard !matchingFds.isEmpty else { continue }
            let procName: String
            if let bsd = DarwinProcessProbe.bsdInfo(pid: pid) {
                let execPath = DarwinProcessProbe.executablePath(pid: pid)
                procName = DarwinProcessProbe.processName(from: bsd, executablePath: execPath)
            } else {
                procName = "pid \(pid)"
            }
            let bid = bundleId(for: pid)

            for (fdNum, fdPath) in matchingFds {
                let key = LockKey(pid: pid, fd: fdNum, filePath: fdPath)
                entriesByKey[key] = FileLockEntry(
                    pid: pid,
                    processName: procName,
                    bundleId: bid,
                    fd: fdNum,
                    filePath: fdPath,
                    accessMode: nil
                )
            }
        }

        if includeLsofFallback && exists {
            let args = isDirectory
                ? ["-n", "+D", realPath, "-F", "pcfna"]
                : ["-n", "-F", "pcfna", "--", realPath]
            let res = ProcessSubprocessRunner.run(executablePath: "/usr/sbin/lsof", arguments: args, timeout: 2.5)
            if !res.timedOut && !res.stdout.isEmpty {
                let lsofEntries = Self.parseLsofFileOutput(res.stdout)
                for entry in lsofEntries {
                    guard Self.matchesTarget(candidate: entry.filePath, targets: targetCandidates, isDirectory: isDirectory) else {
                        continue
                    }
                    let key = LockKey(pid: entry.pid, fd: entry.fd, filePath: entry.filePath)
                    if let existing = entriesByKey[key] {
                        if existing.accessMode == nil, let mode = entry.accessMode {
                            entriesByKey[key] = FileLockEntry(
                                id: existing.id,
                                pid: existing.pid,
                                processName: existing.processName,
                                bundleId: existing.bundleId,
                                fd: existing.fd,
                                filePath: existing.filePath,
                                accessMode: mode
                            )
                        }
                    } else {
                        entriesByKey[key] = FileLockEntry(
                            pid: entry.pid,
                            processName: entry.processName,
                            bundleId: bundleId(for: entry.pid),
                            fd: entry.fd,
                            filePath: entry.filePath,
                            accessMode: entry.accessMode
                        )
                    }
                }
            }
        }

        return entriesByKey.values.sorted {
            if $0.pid != $1.pid { return $0.pid < $1.pid }
            if $0.fd != $1.fd { return $0.fd < $1.fd }
            return $0.filePath < $1.filePath
        }
    }

    static func matchesTarget(candidate: String, targets: [String], isDirectory: Bool) -> Bool {
        let standardizedCandidate = URL(fileURLWithPath: candidate).standardizedFileURL.path
        for target in targets {
            if candidate == target || standardizedCandidate == target {
                return true
            }
            if isDirectory {
                let prefix = target.hasSuffix("/") ? target : target + "/"
                if candidate.hasPrefix(prefix) || standardizedCandidate.hasPrefix(prefix) {
                    return true
                }
            }
        }
        return false
    }

    static func parseLsofFileOutput(_ output: String) -> [FileLockEntry] {
        var entries: [FileLockEntry] = []

        var pid: Int32 = 0
        var procName = ""
        var fd: Int32 = -1
        var accessMode: String?
        var filePath = ""

        func flushEntry() {
            guard pid > 0, !filePath.isEmpty else {
                fd = -1
                accessMode = nil
                filePath = ""
                return
            }
            entries.append(FileLockEntry(
                pid: pid,
                processName: procName.isEmpty ? "pid \(pid)" : procName,
                bundleId: nil,
                fd: fd,
                filePath: filePath,
                accessMode: accessMode
            ))
            fd = -1
            accessMode = nil
            filePath = ""
        }

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let tag = rawLine.first else { continue }
            let val = String(rawLine.dropFirst())
            switch tag {
            case "p":
                flushEntry()
                pid = Int32(val) ?? 0
                procName = ""
            case "c":
                procName = val
            case "f":
                flushEntry()
                let digits = val.prefix { $0.isNumber }
                fd = Int32(digits) ?? -1
                if fd < 0 {
                    // Special descriptors like txt / cwd / mem
                    fd = -1
                }
            case "a":
                accessMode = val.isEmpty ? nil : val
            case "n":
                filePath = val
            default:
                break
            }
        }
        flushEntry()
        return entries
    }
}
