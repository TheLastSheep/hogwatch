import AppKit
import Darwin
import Foundation

public enum StartupActionError: LocalizedError, Sendable, Equatable {
    case unsupportedLocation(StartupLocation, reason: String)
    case missingPlist(String)
    case outsideUserLaunchAgents(String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedLocation(let loc, let reason):
            return "Cannot modify \(loc.rawValue) item: \(reason)"
        case .missingPlist(let name):
            return "No plist path recorded for startup item '\(name)'."
        case .outsideUserLaunchAgents(let path):
            return "Refusing to delete '\(path)' because it is outside ~/Library/LaunchAgents."
        case .commandFailed(let detail):
            return "Startup item command failed: \(detail)"
        }
    }
}

public extension StartupItem {
    var targetExists: Bool {
        guard let executablePath, !executablePath.isEmpty else { return false }
        return LaunchdStateReader.executableExists(executablePath)
    }
}

public struct StartupCollector: Sendable {
    public init() {}

    public func collect() -> [StartupItem] {
        let uid = getuid()
        let disabledMap = LaunchdStateReader.disabledServices(uid: uid)
        let runningByPathAndName = buildRunningProcessIndex()

        var items: [StartupItem] = []

        let launchDirs: [(path: String, location: StartupLocation)] = [
            ((("~/Library/LaunchAgents" as NSString).expandingTildeInPath), .userLaunchAgent),
            ("/Library/LaunchAgents", .globalLaunchAgent),
            ("/Library/LaunchDaemons", .globalLaunchDaemon)
        ]

        var seenPlistPaths = Set<String>()
        for (dir, location) in launchDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else {
                continue
            }
            for file in files where file.hasSuffix(".plist") {
                let fullPath = (dir as NSString).appendingPathComponent(file)
                seenPlistPaths.insert(fullPath)
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: fullPath)),
                      let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                    continue
                }
                let fallbackLabel = (file as NSString).deletingPathExtension
                let label = (dict["Label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackLabel
                let execPath = LaunchdStateReader.resolvePlistExecutable(dict: dict)
                let disabledInPlist = (dict["Disabled"] as? Bool) ?? false
                let isEnabled = !(disabledMap[label] ?? disabledInPlist)
                let vendor = LaunchdStateReader.inferVendor(label: label, path: fullPath)
                let match = matchRunningPid(execPath: execPath, label: label, index: runningByPathAndName)

                items.append(StartupItem(
                    id: "\(location.rawValue):\(fullPath)",
                    name: label,
                    location: location,
                    executablePath: execPath,
                    plistOrSourcePath: fullPath,
                    isEnabled: isEnabled,
                    vendor: vendor,
                    isRunning: match != nil,
                    pid: match
                ))
            }
        }

        let btmRes = ProcessSubprocessRunner.run(executablePath: "/usr/bin/sfltool", arguments: ["dumpbtm"], timeout: 2.5)
        if btmRes.exitCode == 0 && !btmRes.stdout.isEmpty {
            let btmItems = Self.parseBtmLoginItems(
                btmRes.stdout,
                uid: uid,
                homeDirectory: NSHomeDirectory(),
                seenPlistPaths: seenPlistPaths,
                runningIndex: runningByPathAndName
            )
            items.append(contentsOf: btmItems)
        }

        let cronRes = ProcessSubprocessRunner.run(executablePath: "/usr/bin/crontab", arguments: ["-l"], timeout: 2.0)
        if cronRes.exitCode == 0 && !cronRes.stdout.isEmpty {
            items.append(contentsOf: Self.parseCrontab(cronRes.stdout))
        }

        return items.sorted {
            if $0.location.sortOrder != $1.location.sortOrder {
                return $0.location.sortOrder < $1.location.sortOrder
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public func setEnabled(item: StartupItem, enabled: Bool) throws {
        guard item.location == .userLaunchAgent else {
            let reason: String
            switch item.location {
            case .globalLaunchAgent, .globalLaunchDaemon:
                reason = "requires administrator privileges."
            case .loginItem:
                reason = "managed via macOS System Settings -> General -> Login Items."
            case .cronJob, .shellProfile:
                reason = "managed directly in user crontab or shell profile."
            case .userLaunchAgent:
                reason = ""
            }
            throw StartupActionError.unsupportedLocation(item.location, reason: reason)
        }

        guard let plistPath = item.plistOrSourcePath, !plistPath.isEmpty else {
            throw StartupActionError.missingPlist(item.name)
        }

        let uid = getuid()
        let domainTarget = "gui/\(uid)"
        let serviceTarget = "\(domainTarget)/\(item.name)"

        if enabled {
            let enRes = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["enable", serviceTarget],
                timeout: 3.0
            )
            let bootRes = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["bootstrap", domainTarget, plistPath],
                timeout: 4.0
            )
            if enRes.exitCode != 0 && bootRes.exitCode != 0 {
                throw StartupActionError.commandFailed(bootRes.stderr.isEmpty ? enRes.stderr : bootRes.stderr)
            }
        } else {
            _ = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["bootout", serviceTarget],
                timeout: 4.0
            )
            let disRes = ProcessSubprocessRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["disable", serviceTarget],
                timeout: 3.0
            )
            if disRes.exitCode != 0 {
                throw StartupActionError.commandFailed(disRes.stderr)
            }
        }
    }

    public func deleteUserStartupItem(item: StartupItem) throws {
        guard item.location == .userLaunchAgent else {
            throw StartupActionError.unsupportedLocation(
                item.location,
                reason: "only user LaunchAgents in ~/Library/LaunchAgents can be trashed directly."
            )
        }
        guard let plistPath = item.plistOrSourcePath, !plistPath.isEmpty else {
            throw StartupActionError.missingPlist(item.name)
        }

        let userAgentsDir = URL(fileURLWithPath: ("~/Library/LaunchAgents" as NSString).expandingTildeInPath)
            .resolvingSymlinksInPath().path
        let targetURL = URL(fileURLWithPath: LaunchdStateReader.expandTilde(plistPath))
        let resolvedTarget = targetURL.resolvingSymlinksInPath().path

        guard resolvedTarget.hasPrefix(userAgentsDir + "/") else {
            throw StartupActionError.outsideUserLaunchAgents(resolvedTarget)
        }

        let serviceTarget = "gui/\(getuid())/\(item.name)"
        _ = ProcessSubprocessRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["bootout", serviceTarget],
            timeout: 3.0
        )

        do {
            try FileManager.default.trashItem(at: targetURL, resultingItemURL: nil)
        } catch {
            throw StartupActionError.commandFailed(error.localizedDescription)
        }
    }

    private func buildRunningProcessIndex() -> [String: Int32] {
        var index: [String: Int32] = [:]
        for pid in DarwinProcessProbe.listAllPids() where pid > 0 {
            if let path = DarwinProcessProbe.executablePath(pid: pid) {
                index[path] = pid
                let base = URL(fileURLWithPath: path).lastPathComponent
                if index[base] == nil {
                    index[base] = pid
                }
            }
        }
        return index
    }

    private func matchRunningPid(execPath: String?, label: String, index: [String: Int32]) -> Int32? {
        if let execPath {
            if let exact = index[execPath] {
                return exact
            }
            let base = URL(fileURLWithPath: execPath).lastPathComponent
            let genericShells = Set(["sh", "bash", "zsh", "python3", "python", "osascript", "env"])
            if !genericShells.contains(base), let byBase = index[base] {
                return byBase
            }
        }
        return index[label]
    }

    static func parseBtmLoginItems(
        _ output: String,
        uid: UInt32,
        homeDirectory: String,
        seenPlistPaths: Set<String> = [],
        runningIndex: [String: Int32] = [:]
    ) -> [StartupItem] {
        struct BtmRecord {
            var name: String = ""
            var developer: String?
            var typeRaw: String = ""
            var dispositionRaw: String = ""
            var identifier: String = ""
            var parentIdentifier: String?
            var bundleIdentifier: String?
            var urlPath: String?
            var execPath: String?
        }

        var parsedRecords: [(uidSection: Int32?, record: BtmRecord)] = []
        var parentAppPaths: [String: String] = [:]
        var currentUidSection: Int32?
        var record: BtmRecord?

        func normalizeBtmPath(_ raw: String?) -> String? {
            guard var raw = raw?.trimmingCharacters(in: .whitespaces),
                  !raw.isEmpty,
                  raw != "(null)" else {
                return nil
            }
            if raw.hasPrefix("file://"), let url = URL(string: raw) {
                raw = url.path
            }
            let uidPrefix = "/Users/\(uid)/"
            if raw.hasPrefix(uidPrefix) {
                raw = homeDirectory + "/" + raw.dropFirst(uidPrefix.count)
            }
            return raw
        }

        func flushRecord() {
            guard let rec = record else { return }
            record = nil
            if let secUid = currentUidSection, secUid != Int32(uid) && secUid != -2 {
                return
            }
            if let normUrl = normalizeBtmPath(rec.urlPath), normUrl.hasSuffix(".app") {
                if !rec.identifier.isEmpty {
                    parentAppPaths[rec.identifier] = normUrl
                }
                if let bid = rec.bundleIdentifier, !bid.isEmpty {
                    parentAppPaths[bid] = normUrl
                }
            }
            parsedRecords.append((currentUidSection, rec))
        }

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Records for UID ") {
                flushRecord()
                let after = trimmed.dropFirst("Records for UID ".count)
                let numPart = after.split(separator: " ").first.map(String.init) ?? ""
                currentUidSection = Int32(numPart)
                continue
            }
            if trimmed.hasPrefix("#") && trimmed.hasSuffix(":") {
                flushRecord()
                record = BtmRecord()
                continue
            }
            guard record != nil, let colonIdx = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
            let val = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
            switch key {
            case "Name": record?.name = val
            case "Developer Name": record?.developer = val
            case "Type": record?.typeRaw = val
            case "Disposition": record?.dispositionRaw = val
            case "Identifier": record?.identifier = val
            case "Parent Identifier": record?.parentIdentifier = val
            case "Bundle Identifier": record?.bundleIdentifier = val
            case "URL": record?.urlPath = val
            case "Executable Path": record?.execPath = val
            default: break
            }
        }
        flushRecord()

        var items: [StartupItem] = []
        var seenIds = Set<String>()

        for (_, rec) in parsedRecords {
            let lowerType = rec.typeRaw.lowercased()
            let enabled = rec.dispositionRaw.lowercased().contains("enabled")
            let isLoginItem = lowerType.hasPrefix("login item")
            let isEnabledApp = lowerType.hasPrefix("app (") && enabled
            guard isLoginItem || isEnabledApp else { continue }

            var normUrl = normalizeBtmPath(rec.urlPath)
            if let u = normUrl, !u.hasPrefix("/") {
                if let parentId = rec.parentIdentifier, let parentPath = parentAppPaths[parentId] {
                    normUrl = (parentPath as NSString).appendingPathComponent(u)
                } else if let parentId = rec.parentIdentifier {
                    let stripped = parentId.replacingOccurrences(of: #"^\d+\."#, with: "", options: .regularExpression)
                    if let parentPath = parentAppPaths[stripped] {
                        normUrl = (parentPath as NSString).appendingPathComponent(u)
                    } else if let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: stripped) {
                        normUrl = appUrl.appendingPathComponent(u).path
                    }
                }
            }

            let normExec = normalizeBtmPath(rec.execPath) ?? normUrl
            if let normUrl, seenPlistPaths.contains(normUrl) {
                continue
            }

            let displayName = (!rec.name.isEmpty && rec.name != "(null)") ? rec.name : rec.identifier
            guard !displayName.isEmpty && displayName != "(null)" else { continue }

            let vendor = (rec.developer != nil && rec.developer != "(null)")
                ? rec.developer
                : LaunchdStateReader.inferVendor(label: rec.identifier, path: normUrl)
            let itemId = "loginItem:\(rec.identifier):\(normUrl ?? displayName)"
            guard seenIds.insert(itemId).inserted else { continue }

            let runningPid = normExec.flatMap { runningIndex[$0] }
            items.append(StartupItem(
                id: itemId,
                name: displayName,
                location: .loginItem,
                executablePath: normExec,
                plistOrSourcePath: normUrl,
                isEnabled: enabled,
                vendor: vendor,
                isRunning: runningPid != nil,
                pid: runningPid
            ))
        }
        return items
    }

    static func parseCrontab(_ output: String) -> [StartupItem] {
        var items: [StartupItem] = []
        for (idx, rawLine) in output.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }

            let commandBody: String
            let scheduleLabel: String
            if line.hasPrefix("@") {
                let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
                guard parts.count == 2 else { continue }
                scheduleLabel = String(parts[0])
                commandBody = String(parts[1]).trimmingCharacters(in: .whitespaces)
            } else {
                let parts = line.split(maxSplits: 5, whereSeparator: { $0.isWhitespace })
                guard parts.count == 6 else { continue }
                // Skip environment variable assignments like PATH=/usr/bin
                if parts[0].contains("=") { continue }
                scheduleLabel = parts[0..<5].joined(separator: " ")
                commandBody = String(parts[5]).trimmingCharacters(in: .whitespaces)
            }

            let execToken = extractFirstCommandToken(from: commandBody)
            let expandedExec = execToken.map { LaunchdStateReader.expandTilde($0) }
            let name = expandedExec.map { URL(fileURLWithPath: $0).lastPathComponent } ?? commandBody
            items.append(StartupItem(
                id: "cronJob:\(idx + 1):\(line)",
                name: "\(name) (\(scheduleLabel))",
                location: .cronJob,
                executablePath: expandedExec,
                plistOrSourcePath: "crontab:\(idx + 1)",
                isEnabled: true,
                vendor: "cron",
                isRunning: false,
                pid: nil
            ))
        }
        return items
    }

    private static func extractFirstCommandToken(from commandBody: String) -> String? {
        let tokens = commandBody.split(whereSeparator: { $0.isWhitespace })
        for token in tokens {
            let str = String(token)
            if str.contains("=") && !str.hasPrefix("/") {
                continue
            }
            return str.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return nil
    }
}

private extension StartupLocation {
    var sortOrder: Int {
        switch self {
        case .loginItem: return 0
        case .userLaunchAgent: return 1
        case .globalLaunchAgent: return 2
        case .globalLaunchDaemon: return 3
        case .cronJob: return 4
        case .shellProfile: return 5
        }
    }
}
