import KernCore
import KernViewLogic
import Foundation

public enum PerformanceDeviceSelection: Hashable, Sendable {
    case cpu
    case memory
    case disk(String)
    case network(String)
    case gpu
    case battery
}

public struct PendingKillConfirmation: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let action: ProcessActionKind
    public let killTree: Bool
    public let pids: [Int32]
    public let processName: String
    public let startTimes: [Int32: Date]

    public init(
        id: UUID = UUID(),
        action: ProcessActionKind,
        killTree: Bool = false,
        pids: [Int32],
        processName: String,
        startTimes: [Int32: Date] = [:]
    ) {
        self.id = id
        self.action = action
        self.killTree = killTree
        self.pids = pids
        self.processName = processName
        self.startTimes = startTimes
    }
}

public struct PendingStartupDelete: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let item: StartupItem

    public init(id: UUID = UUID(), item: StartupItem) {
        self.id = id
        self.item = item
    }
}

public enum HistoryTrackDefaults {
    public static let initialTracks: [HistoryMetricKind] = [.cpu, .cpuTemp]
}

internal final class WeakMcpLiveDataProvider: McpLiveDataProvider, @unchecked Sendable {
    private weak var store: AppStore?

    init(store: AppStore) {
        self.store = store
    }

    func currentSnapshot() async -> SystemSnapshot? {
        await store?.currentSnapshot()
    }

    func listServices() async -> [ServiceItem] {
        await store?.listServices() ?? []
    }

    func listStartupItems() async -> [StartupItem] {
        await store?.listStartupItems() ?? []
    }

    func historyStore() async -> HistoryStore? {
        await store?.historyStore()
    }
}
