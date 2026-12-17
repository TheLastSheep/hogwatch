import Darwin
import Foundation

public enum ServiceActionError: LocalizedError, Sendable, Equatable {
    case sipProtected(label: String)
    case requiresRootPrivileges(label: String, domain: ServiceDomain)
    case missingPlist(label: String)
    case commandFailed(label: String, code: Int32, detail: String)

    public var errorDescription: String? {
        switch self {
        case .sipProtected(let label):
            return "Service '\(label)' is protected by macOS System Integrity Protection (SIP) and cannot be modified."
        case .requiresRootPrivileges(let label, let domain):
            return "Service '\(label)' in \(domain.rawValue) requires administrator (root) privileges to control."
        case .missingPlist(let label):
            return "Cannot start '\(label)' because its launchd plist path is unknown."
        case .commandFailed(let label, let code, let detail):
            return "launchctl failed for '\(label)' (exit \(code)): \(detail)"
        }
    }
}

public final class ServicesCollector: @unchecked Sendable {
    struct CachedPlistMeta {
        let modificationDate: Date
        let label: String
        let programPath: String?
        let runAtLoad: Bool
        let keepAlive: Bool
        let disabledInPlist: Bool
    }

    struct LiveLaunchdEntry: Equatable {
        let pid: Int32?
        let lastExitStatus: Int32?
    }

    private let lock = NSLock()
    private var plistCache: [String: CachedPlistMeta] = [:]

    public init() {}

    public func collect(includeSystemDomain: Bool = true) -> [ServiceItem] {
        let uid = getuid()
        let liveUser = Self.parseLaunchctlList(
            ProcessSubprocessRunner.run(executablePath: "/bin/launchctl", arguments: ["list"], timeout: 2.5).stdout
        )
        var disabledMap = LaunchdStateReader.disabledServices(uid: uid)

        var liveSystem: [String: LiveLaunchdEntry] = [:]
        if includeSystemDomain {
            let sysRes = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["print", "system"],
                timeout: 2.5
            )
            if sysRes.exitCode == 0 && !sysRes.stdout.isEmpty {
                let parsed = Self.parseLaunchctlPrintDomain(sysRes.stdout)
                liveSystem = parsed.services
                for (label, isDisabled) in parsed.disabled {
                    if disabledMap[label] == nil {
                        disabledMap[label] = isDisabled
                    }
                }
            }
        }

        let scanDirs: [(path: String, domain: ServiceDomain)] = [
            ((("~/Library/LaunchAgents" as NSString).expandingTildeInPath), .userAgent),
            ("/Library/LaunchAgents", .globalAgent),
            ("/System/Library/LaunchAgents", .systemAgent),
            ("/Library/LaunchDaemons", .systemDaemon),
            ("/System/Library/LaunchDaemons", .systemDaemon)
        ]

        var items: [ServiceItem] = []
        var seenLabels = Set<String>()

        for (dirPath, domain) in scanDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: dirPath) else {
                continue
            }
            for file in files where file.hasSuffix(".plist") {
                let fullPath = (dirPath as NSString).appendingPathComponent(file)
                guard let meta = cachedPlistMetadata(atPath: fullPath, fallbackFilename: file) else {
                    continue
                }
                let isSystemDomain = (domain == .systemDaemon)
                let live = isSystemDomain ? liveSystem[meta.label] : (liveUser[meta.label] ?? liveSystem[meta.label])
                let isDisabled = disabledMap[meta.label] ?? meta.disabledInPlist
                let status = Self.resolveStatus(
                    pid: live?.pid,
                    lastExitStatus: live?.lastExitStatus,
                    isDisabled: isDisabled,
                    isLoaded: live != nil
                )
                let isApple = meta.label.hasPrefix("com.apple.") || fullPath.hasPrefix("/System/")

                seenLabels.insert(meta.label)
                items.append(ServiceItem(
                    id: "\(domain.rawValue):\(meta.label):\(fullPath)",
                    label: meta.label,
                    domain: domain,
                    status: status,
                    pid: live?.pid,
                    lastExitStatus: live?.lastExitStatus,
                    programPath: meta.programPath,
                    plistPath: fullPath,
                    runAtLoad: meta.runAtLoad,
                    keepAlive: meta.keepAlive,
                    isAppleSystem: isApple
                ))
            }
        }

        // Include active/known launchd services from `launchctl list` without a matching plist in the 5 standard folders.
        for (label, live) in liveUser where !seenLabels.contains(label) {
            seenLabels.insert(label)
            let isApple = label.hasPrefix("com.apple.")
            let domain: ServiceDomain = isApple ? .systemAgent : .userAgent
            let isDisabled = disabledMap[label] ?? false
            let status = Self.resolveStatus(
                pid: live.pid,
                lastExitStatus: live.lastExitStatus,
                isDisabled: isDisabled,
                isLoaded: true
            )
            items.append(ServiceItem(
                label: label,
                domain: domain,
                status: status,
                pid: live.pid,
                lastExitStatus: live.lastExitStatus,
                programPath: nil,
                plistPath: nil,
                runAtLoad: false,
                keepAlive: false,
                isAppleSystem: isApple
            ))
        }

        return items.sorted {
            if $0.domain.sortOrder != $1.domain.sortOrder {
                return $0.domain.sortOrder < $1.domain.sortOrder
            }
            return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
        }
    }

    public func startService(_ service: ServiceItem) throws {
        try validateControlPermissions(for: service)
        let targetDomain = domainTarget(for: service)
        let serviceTarget = "\(targetDomain)/\(service.label)"

        _ = ProcessSubprocessRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["enable", serviceTarget],
            timeout: 3.0
        )

        if let plistPath = service.plistPath, FileManager.default.fileExists(atPath: plistPath) {
            let boot = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["bootstrap", targetDomain, plistPath],
                timeout: 4.0
            )
            if boot.exitCode == 0 {
                return
            }
            let kick = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["kickstart", serviceTarget],
                timeout: 4.0
            )
            if kick.exitCode == 0 {
                return
            }
            let detail = !boot.stderr.isEmpty ? boot.stderr : kick.stderr
            throw ServiceActionError.commandFailed(
                label: service.label,
                code: boot.exitCode,
                detail: detail.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        let kick = ProcessSubprocessRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["kickstart", serviceTarget],
            timeout: 4.0
        )
        if kick.exitCode != 0 {
            throw ServiceActionError.missingPlist(label: service.label)
        }
    }

    public func stopService(_ service: ServiceItem) throws {
        try validateControlPermissions(for: service)
        let targetDomain = domainTarget(for: service)
        let serviceTarget = "\(targetDomain)/\(service.label)"

        let res = ProcessSubprocessRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["bootout", serviceTarget],
            timeout: 4.0
        )
        if res.exitCode == 0 {
            return
        }

        if let plistPath = service.plistPath, FileManager.default.fileExists(atPath: plistPath) {
            let fallback = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["bootout", targetDomain, plistPath],
                timeout: 4.0
            )
            if fallback.exitCode == 0 {
                return
            }
        }

        throw ServiceActionError.commandFailed(
            label: service.label,
            code: res.exitCode,
            detail: res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    public func restartService(_ service: ServiceItem) throws {
        try validateControlPermissions(for: service)
        let targetDomain = domainTarget(for: service)
        let serviceTarget = "\(targetDomain)/\(service.label)"

        let kick = ProcessSubprocessRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["kickstart", "-k", serviceTarget],
            timeout: 4.0
        )
        if kick.exitCode == 0 {
            return
        }

        if let plistPath = service.plistPath, FileManager.default.fileExists(atPath: plistPath) {
            let boot = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["bootstrap", targetDomain, plistPath],
                timeout: 4.0
            )
            if boot.exitCode == 0 {
                let kick2 = ProcessSubprocessRunner.run(
                    executablePath: "/bin/launchctl",
                    arguments: ["kickstart", "-k", serviceTarget],
                    timeout: 4.0
                )
                if kick2.exitCode == 0 {
                    return
                }
            }
        }

        throw ServiceActionError.commandFailed(
            label: service.label,
            code: kick.exitCode,
            detail: kick.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func domainTarget(for service: ServiceItem) -> String {
        service.domain == .systemDaemon ? "system" : "gui/\(getuid())"
    }

    private func validateControlPermissions(for service: ServiceItem) throws {
        if service.plistPath?.hasPrefix("/System/") == true
            || (service.isAppleSystem && (service.domain == .systemAgent || service.domain == .systemDaemon)) {
            throw ServiceActionError.sipProtected(label: service.label)
        }
        if (service.domain == .systemDaemon || service.domain == .globalAgent) && geteuid() != 0 {
            throw ServiceActionError.requiresRootPrivileges(label: service.label, domain: service.domain)
        }
    }

    private func cachedPlistMetadata(atPath path: String, fallbackFilename: String) -> CachedPlistMeta? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let mtime = (attrs?[.modificationDate] as? Date) ?? .distantPast

        lock.lock()
        if let cached = plistCache[path], cached.modificationDate == mtime {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }

        let fallbackLabel = (fallbackFilename as NSString).deletingPathExtension
        let label = (dict["Label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackLabel
        let programPath = LaunchdStateReader.resolvePlistExecutable(dict: dict)
        let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
        let keepAlive: Bool
        if let boolVal = dict["KeepAlive"] as? Bool {
            keepAlive = boolVal
        } else if let dictVal = dict["KeepAlive"] as? [String: Any] {
            keepAlive = !dictVal.isEmpty
        } else {
            keepAlive = false
        }
        let disabledInPlist = (dict["Disabled"] as? Bool) ?? false

        let meta = CachedPlistMeta(
            modificationDate: mtime,
            label: label,
            programPath: programPath,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive,
            disabledInPlist: disabledInPlist
        )
        lock.lock()
        plistCache[path] = meta
        lock.unlock()
        return meta
    }

    static func parseLaunchctlList(_ output: String) -> [String: LiveLaunchdEntry] {
        var result: [String: LiveLaunchdEntry] = [:]
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = rawLine.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { continue }
            let pidStr = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let statusStr = String(parts[1]).trimmingCharacters(in: .whitespaces)
            let label = String(parts[2]).trimmingCharacters(in: .whitespaces)
            if pidStr == "PID" && label == "Label" { continue }
            guard !label.isEmpty else { continue }
            let pid = Int32(pidStr)
            let exitStatus = Int32(statusStr)
            result[label] = LiveLaunchdEntry(pid: pid, lastExitStatus: exitStatus)
        }
        return result
    }

    static func parseLaunchctlPrintDomain(_ output: String) -> (
        services: [String: LiveLaunchdEntry],
        disabled: [String: Bool]
    ) {
        var services: [String: LiveLaunchdEntry] = [:]
        var disabled: [String: Bool] = [:]

        enum Section { case none, services, disabled }
        var section: Section = .none

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed == "services = {" {
                section = .services
                continue
            } else if trimmed == "disabled services = {" {
                section = .disabled
                continue
            } else if trimmed == "}" {
                section = .none
                continue
            }

            switch section {
            case .services:
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
                guard parts.count >= 3 else { continue }
                let pidVal = Int32(parts[0])
                let pid = (pidVal ?? 0) > 0 ? pidVal : nil
                let exitVal = Int32(parts[1])
                let label = String(parts[2])
                if !label.isEmpty {
                    services[label] = LiveLaunchdEntry(pid: pid, lastExitStatus: exitVal)
                }
            case .disabled:
                guard trimmed.hasPrefix("\""),
                      let closeQuote = trimmed.dropFirst().firstIndex(of: "\"") else {
                    continue
                }
                let label = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeQuote])
                if trimmed.hasSuffix("=> disabled") {
                    disabled[label] = true
                } else if trimmed.hasSuffix("=> enabled") {
                    disabled[label] = false
                }
            case .none:
                break
            }
        }
        return (services, disabled)
    }

    static func resolveStatus(
        pid: Int32?,
        lastExitStatus: Int32?,
        isDisabled: Bool,
        isLoaded: Bool
    ) -> ServiceStatus {
        if pid != nil {
            return .running
        }
        if isDisabled {
            return .disabled
        }
        if let exit = lastExitStatus, exit != 0 {
            return .error
        }
        _ = isLoaded
        return .stopped
    }
}

private extension ServiceDomain {
    var sortOrder: Int {
        switch self {
        case .userAgent: return 0
        case .globalAgent: return 1
        case .systemAgent: return 2
        case .systemDaemon: return 3
        }
    }
}
