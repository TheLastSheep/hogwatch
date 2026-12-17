import CKernDarwin
import Foundation

public struct ProcessRuleApplication: Sendable, Equatable {
    public let pid: Int32
    public let processName: String
    public let ruleId: UUID
    public let appliedNice: Int?
    public let appliedEfficiencyMode: Bool?

    public init(
        pid: Int32,
        processName: String,
        ruleId: UUID,
        appliedNice: Int?,
        appliedEfficiencyMode: Bool?
    ) {
        self.pid = pid
        self.processName = processName
        self.ruleId = ruleId
        self.appliedNice = appliedNice
        self.appliedEfficiencyMode = appliedEfficiencyMode
    }
}

public protocol ProcessControlApplier: Sendable {
    func setNice(pid: Int32, value: Int) -> Bool
    func setEfficiencyMode(pid: Int32, enabled: Bool) -> Bool
}

public struct DarwinProcessControlApplier: ProcessControlApplier {
    public init() {}

    public func setNice(pid: Int32, value: Int) -> Bool {
        let clamped = max(-20, min(20, value))
        return kd_set_nice(pid, Int32(clamped)) == 0
    }

    public func setEfficiencyMode(pid: Int32, enabled: Bool) -> Bool {
        return kd_set_efficiency_mode(pid, enabled) == 0
    }
}

public actor ProcessRuleEngine {
    private struct AppliedLaunchRecord: Equatable {
        let startTimestamp: TimeInterval?
        let ruleSignature: String
    }

    private let applier: any ProcessControlApplier
    private var appliedByPid: [Int32: AppliedLaunchRecord] = [:]

    public init(applier: any ProcessControlApplier = DarwinProcessControlApplier()) {
        self.applier = applier
    }

    @discardableResult
    public func evaluate(processes: [ProcessInfoItem], rules: [ProcessRule]) -> [ProcessRuleApplication] {
        let enabledRules = rules.filter(\.isEnabled)
        let activePids = Set(processes.map(\.pid))
        appliedByPid = appliedByPid.filter { activePids.contains($0.key) }

        guard !enabledRules.isEmpty else { return [] }

        var applications: [ProcessRuleApplication] = []
        for proc in processes {
            guard proc.pid > 0 else { continue }
            guard let rule = Self.matchingRule(for: proc, in: enabledRules) else { continue }

            let startTs = proc.startTime?.timeIntervalSince1970
            let signature = "\(rule.id.uuidString):\(rule.targetNice.map(String.init) ?? "-"):\(rule.efficiencyMode.map(String.init) ?? "-")"

            if let existing = appliedByPid[proc.pid],
               existing.startTimestamp == startTs,
               existing.ruleSignature == signature {
                continue
            }

            var appliedNice: Int?
            var appliedEff: Bool?

            if let targetNice = rule.targetNice, proc.nice != targetNice {
                if applier.setNice(pid: proc.pid, value: targetNice) {
                    appliedNice = targetNice
                }
            }
            if let eff = rule.efficiencyMode, proc.isEfficiencyMode != eff {
                if applier.setEfficiencyMode(pid: proc.pid, enabled: eff) {
                    appliedEff = eff
                }
            }

            appliedByPid[proc.pid] = AppliedLaunchRecord(startTimestamp: startTs, ruleSignature: signature)
            if appliedNice != nil || appliedEff != nil {
                applications.append(ProcessRuleApplication(
                    pid: proc.pid,
                    processName: proc.name,
                    ruleId: rule.id,
                    appliedNice: appliedNice,
                    appliedEfficiencyMode: appliedEff
                ))
            }
        }
        return applications
    }

    public func resetTracking() {
        appliedByPid.removeAll()
    }

    public static func matchingRule(for process: ProcessInfoItem, in rules: [ProcessRule]) -> ProcessRule? {
        for rule in rules where rule.isEnabled {
            let needle = rule.matchValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty else { continue }
            switch rule.matchType {
            case .name:
                if process.name.caseInsensitiveCompare(needle) == .orderedSame ||
                    process.displayName.caseInsensitiveCompare(needle) == .orderedSame {
                    return rule
                }
            case .bundleId:
                if let bundleId = process.bundleId,
                   bundleId.caseInsensitiveCompare(needle) == .orderedSame {
                    return rule
                }
            case .pathPrefix:
                if let execPath = process.executablePath,
                   execPath.hasPrefix(needle) {
                    return rule
                }
            }
        }
        return nil
    }
}
