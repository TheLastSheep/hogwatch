import Foundation

public enum ProcessCategory: String, Sendable, Codable, CaseIterable, Hashable {
    case application
    case background
    case system
}

public struct ProcessInfoItem: Identifiable, Sendable, Codable, Equatable, Hashable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let ppid: Int32
    public let uid: UInt32
    public let username: String
    public let name: String
    public let displayName: String
    public let bundleId: String?
    public let executablePath: String?
    public let cmdline: String?
    public let category: ProcessCategory
    public let cpuPercent: Double
    public let cpuUserSeconds: Double
    public let cpuSystemSeconds: Double
    public let memoryBytes: UInt64
    public let diskReadBytesPerSec: UInt64
    public let diskWriteBytesPerSec: UInt64
    public let networkBytesPerSec: UInt64
    public let gpuPercent: Double
    public let threads: Int
    public let openFds: Int
    public let nice: Int
    public let isEfficiencyMode: Bool
    public let isSuspended: Bool
    public let isTranslated: Bool
    public let startTime: Date?
    public let windowTitles: [String]
    public let statusBadge: String?
    public let leakSuspected: Bool
    public let leakReason: String?

    public init(
        pid: Int32,
        ppid: Int32 = 0,
        uid: UInt32 = 0,
        username: String = "",
        name: String,
        displayName: String? = nil,
        bundleId: String? = nil,
        executablePath: String? = nil,
        cmdline: String? = nil,
        category: ProcessCategory = .background,
        cpuPercent: Double = 0,
        cpuUserSeconds: Double = 0,
        cpuSystemSeconds: Double = 0,
        memoryBytes: UInt64 = 0,
        diskReadBytesPerSec: UInt64 = 0,
        diskWriteBytesPerSec: UInt64 = 0,
        networkBytesPerSec: UInt64 = 0,
        gpuPercent: Double = 0,
        threads: Int = 0,
        openFds: Int = 0,
        nice: Int = 0,
        isEfficiencyMode: Bool = false,
        isSuspended: Bool = false,
        isTranslated: Bool = false,
        startTime: Date? = nil,
        windowTitles: [String] = [],
        statusBadge: String? = nil,
        leakSuspected: Bool = false,
        leakReason: String? = nil
    ) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.username = username
        self.name = name
        self.displayName = displayName ?? name
        self.bundleId = bundleId
        self.executablePath = executablePath
        self.cmdline = cmdline
        self.category = category
        self.cpuPercent = cpuPercent
        self.cpuUserSeconds = cpuUserSeconds
        self.cpuSystemSeconds = cpuSystemSeconds
        self.memoryBytes = memoryBytes
        self.diskReadBytesPerSec = diskReadBytesPerSec
        self.diskWriteBytesPerSec = diskWriteBytesPerSec
        self.networkBytesPerSec = networkBytesPerSec
        self.gpuPercent = gpuPercent
        self.threads = threads
        self.openFds = openFds
        self.nice = nice
        self.isEfficiencyMode = isEfficiencyMode
        self.isSuspended = isSuspended
        self.isTranslated = isTranslated
        self.startTime = startTime
        self.windowTitles = windowTitles
        self.statusBadge = statusBadge
        self.leakSuspected = leakSuspected
        self.leakReason = leakReason
    }
}

public enum OpenFileKind: String, Sendable, Codable, CaseIterable, Hashable {
    case file
    case socket
    case other
}

public struct ProcessOpenFile: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let fd: Int32
    public let kind: OpenFileKind
    public let path: String
    public let protocolName: String?
    public let localEndpoint: String?
    public let remoteEndpoint: String?
    public let state: String?

    public init(
        id: String? = nil,
        fd: Int32,
        kind: OpenFileKind,
        path: String,
        protocolName: String? = nil,
        localEndpoint: String? = nil,
        remoteEndpoint: String? = nil,
        state: String? = nil
    ) {
        self.id = id ?? "\(fd):\(kind.rawValue):\(path)"
        self.fd = fd
        self.kind = kind
        self.path = path
        self.protocolName = protocolName
        self.localEndpoint = localEndpoint
        self.remoteEndpoint = remoteEndpoint
        self.state = state
    }
}

public enum ProcessActionKind: String, Sendable, Codable, CaseIterable, Hashable {
    case terminate
    case forceTerminate
    case suspend
    case resume
    case setEfficiencyMode
    case clearEfficiencyMode
    case setNice
    case relaunch
}

public enum ProcessRuleMatchType: String, Sendable, Codable, CaseIterable, Hashable {
    case name
    case bundleId
    case pathPrefix
}

public struct ProcessRule: Identifiable, Sendable, Codable, Equatable, Hashable {
    public var id: UUID
    public var matchValue: String
    public var matchType: ProcessRuleMatchType
    public var targetNice: Int?
    public var efficiencyMode: Bool?
    public var isEnabled: Bool
    public var note: String?

    public init(
        id: UUID = UUID(),
        matchValue: String,
        matchType: ProcessRuleMatchType = .name,
        targetNice: Int? = nil,
        efficiencyMode: Bool? = nil,
        isEnabled: Bool = true,
        note: String? = nil
    ) {
        self.id = id
        self.matchValue = matchValue
        self.matchType = matchType
        self.targetNice = targetNice
        self.efficiencyMode = efficiencyMode
        self.isEnabled = isEnabled
        self.note = note
    }
}
