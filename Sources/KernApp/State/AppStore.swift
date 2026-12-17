import AppKit
import Combine
import Darwin
import Foundation
import KernCore
import KernViewLogic
import SwiftUI

@MainActor
public final class AppStore: ObservableObject, McpLiveDataProvider {
    public static let appVersion = "0.1.0"
    public static let liveWindowCapacity = 60

    public let settingsStore: SettingsStore
    public let historyDatabase: HistoryStore?
    public let liveMetricsBuffer: LiveMetricsBuffer
    public let sampler: SystemSampler
    public let processCollector: ProcessCollector
    public let ruleEngine: ProcessRuleEngine
    public let servicesCollector: ServicesCollector
    public let startupCollector: StartupCollector
    public let connectionsCollector: ConnectionsCollector
    public let fileLockInspector: FileLockInspector
    public let hostSpecsCollector: HostSpecsCollector
    public private(set) var mcpBridge: McpSocketBridge?

    // Core app state
    @Published public var snapshot: SystemSnapshot?
    @Published public var settings: AppSettings
    @Published public var selectedPage: AppPage = .processes
    @Published public var searchText: String = "" {
        didSet {
            if selectedPage == .processes {
                rebuildProcessRows()
            }
        }
    }
    @Published public var isSearchFocused: Bool = false
    @Published public var isPaused: Bool = false
    @Published public var isAlwaysOnTop: Bool = false
    @Published public var isMainWindowFullScreen: Bool = false
    @Published public var effectiveColorScheme: ColorScheme?
    @Published public var lastUpdated: Date = Date()
    @Published public var hostMemoryType: String?
    @Published public var sidebarCollapsed: Bool = false
    @Published public var sidebarWidth: CGFloat = 204
    @Published public var mcpActivity: McpBridgeActivity = McpBridgeActivity()
    @Published public var historyDbSizeBytes: UInt64 = 0

    // Process page state
    @Published public var processViewMode: ProcessViewMode = .groupedByApp
    @Published public var hideSystemProcesses: Bool = false
    @Published public var showInspectorPanel: Bool = true
    @Published public var selectedProcessPids: Set<Int32> = []
    @Published public var primarySelectedPid: Int32?
    @Published public var selectedProcessDetail: ProcessDetailInfo?
    @Published public var expandedKeys: Set<String> = []
    @Published public var collapsedCategories: Set<ProcessCategory> = []
    @Published public var processSort: ProcessSortDescriptor = ProcessSortDescriptor(column: .name, ascending: true)
    @Published public var isOrderFrozen: Bool = false
    @Published public var hoveredRowId: String?
    @Published public var processRows: [ProcessRowNode] = []
    @Published public var processTotals: ProcessColumnTotals = .zero
    @Published public var heatProfile: ProcessHeatProfile = .zero
    @Published public var visibleProcessCount: Int = 0
    @Published public var totalProcessCount: Int = 0
    @Published public var processSparkCpu: [Int32: [Double]] = [:]
    @Published public var processSparkMem: [Int32: [Double]] = [:]

    // Overview & Performance live ring buffers (last 60 samples)
    @Published public var cpuHistory: [Double] = []
    @Published public var kernelCpuHistory: [Double] = []
    @Published public var memoryHistory: [Double] = []
    @Published public var diskReadHistory: [Double] = []
    @Published public var diskWriteHistory: [Double] = []
    @Published public var diskCombinedHistory: [Double] = []
    @Published public var netRxHistory: [Double] = []
    @Published public var netTxHistory: [Double] = []
    @Published public var netCombinedHistory: [Double] = []
    @Published public var gpuHistory: [Double] = []
    @Published public var batteryHistory: [Double] = []
    @Published public var batteryPowerHistory: [Double] = []
    @Published public var perCoreHistory: [Int: [Double]] = [:]
    @Published public var perDiskReadHistory: [String: [Double]] = [:]
    @Published public var perDiskWriteHistory: [String: [Double]] = [:]
    @Published public var perNetRxHistory: [String: [Double]] = [:]
    @Published public var perNetTxHistory: [String: [Double]] = [:]
    @Published public var selectedPerformanceDevice: PerformanceDeviceSelection = .cpu

    // Services / Startup / Connections state
    @Published public var services: [ServiceItem] = []
    @Published public var isLoadingServices: Bool = false
    @Published public var startupItems: [StartupItem] = []
    @Published public var isLoadingStartup: Bool = false
    @Published public var connections: [ConnectionItem] = []
    @Published public var isLoadingConnections: Bool = false

    // History state
    @Published public var historyRangePreset: HistoryRangePreset = .lastHour
    @Published public var historyCustomRange: ClosedRange<Date>?
    @Published public var historyFrames: [HistoryFrame] = []
    @Published public var historyGaps: [HistoryGap] = []
    @Published public var historyEvents: [HistoryEvent] = []
    @Published public var historySelectedTimestamp: Date?
    @Published public var selectedMomentFrame: HistoryFrame?
    @Published public var selectedMomentProcesses: [HistoryProcessSample] = []
    @Published public var historyAggregateProcesses: [HistoryProcessSample] = []
    @Published public var heatmap30dCells: [HourlyHeatmapCell] = []
    @Published public var historyIsLive: Bool = true
    @Published public var historySelectedMetrics: [HistoryMetricKind] = HistoryTrackDefaults.initialTracks
    @Published public var isLoadingHistory: Bool = false

    // Resident / Dialog / Toast state
    @Published public var pendingKillConfirm: PendingKillConfirmation?
    @Published public var pendingStartupDelete: PendingStartupDelete?
    @Published public var runTaskDialogPresented: Bool = false
    @Published public var fileLockDialogPresented: Bool = false
    @Published public var fileLockResults: [FileLockEntry] = []
    @Published public var fileLockTargetPath: String = ""
    @Published public var isInspectingFileLocks: Bool = false
    @Published public var shortcutsDialogPresented: Bool = false
    @Published public var toastMessage: String?
    @Published public var toastIsError: Bool = false
    @Published public var hudResetToken: UUID = UUID()

    internal var frozenRowOrder: [String]?
    internal var isTableHovered: Bool = false
    internal var isOptionKeyPressed: Bool = false
    internal var toastDismissTask: Task<Void, Never>?
    internal var historyLoadGeneration: Int = 0
    internal var momentInspectGeneration: Int = 0
    public private(set) var isMainWindowVisible: Bool = true
    private var detailRefreshTick: Int = 0
    private var dbSizeRefreshTick: Int = 0
    private var isStarted: Bool = false
    private typealias TelemetryWorkItem = (snapshot: SystemSnapshot, rules: [ProcessRule], historyEnabled: Bool, retentionDays: Int)
    private var persistenceContinuation: AsyncStream<TelemetryWorkItem>.Continuation?
    private var persistenceTask: Task<Void, Never>?

    public var lang: AppLanguage { settings.language }

    public var showOverviewStrip: Bool {
        switch settings.overviewStripMode {
        case .auto: return selectedPage.showsOverviewStripInAutoMode
        case .always: return true
        case .hidden: return false
        }
    }

    public init(
        settingsStore: SettingsStore = SettingsStore(),
        historyDatabase: HistoryStore? = nil,
        processCollector: ProcessCollector = ProcessCollector(),
        enableMcpBridge: Bool = true,
        autoStart: Bool = true
    ) {
        self.settingsStore = settingsStore
        let initialSettings = settingsStore.settings
        if let historyDatabase {
            self.historyDatabase = historyDatabase
        } else {
            let dbURL = Self.resolveHistoryDatabaseURL(folder: initialSettings.historyFolder)
            do {
                self.historyDatabase = try HistoryStore(
                    databaseURL: dbURL,
                    retentionDays: initialSettings.historyRetentionDays
                )
            } catch {
                fputs("[HogWatch AppStore] Failed to open HistoryStore at \(dbURL.path): \(error.localizedDescription)\n", stderr)
                self.historyDatabase = nil
            }
        }
        self.liveMetricsBuffer = LiveMetricsBuffer(capacity: 600, coreSampleCapacity: 120)
        self.processCollector = processCollector
        self.sampler = SystemSampler(processProvider: processCollector)
        self.ruleEngine = ProcessRuleEngine()
        self.servicesCollector = ServicesCollector()
        self.startupCollector = StartupCollector()
        self.connectionsCollector = ConnectionsCollector()
        self.fileLockInspector = FileLockInspector()
        self.hostSpecsCollector = HostSpecsCollector()

        self.settings = initialSettings
        self.effectiveColorScheme = Self.resolveColorScheme(initialSettings.themeMode)

        if enableMcpBridge {
            let bridge = McpSocketBridge(
                executor: McpToolExecutor(provider: WeakMcpLiveDataProvider(store: self)),
                isAiEnabled: { [weak settingsStore] in
                    settingsStore?.settings.aiAccessEnabled ?? false
                }
            )
            self.mcpBridge = bridge
            try? bridge.syncEnabledState(initialSettings.aiAccessEnabled)
            self.mcpActivity = bridge.activity
        }

        let specsCollector = self.hostSpecsCollector
        Task { [weak self] in
            let memType = await Task.detached(priority: .utility) {
                specsCollector.memoryType()
            }.value
            self?.hostMemoryType = memType
        }

        if autoStart {
            start()
        }
    }

    internal var effectiveSampleIntervalSeconds: Double {
        isMainWindowVisible
            ? settings.sampleIntervalSeconds
            : max(settings.sampleIntervalSeconds, settings.backgroundSampleIntervalSeconds)
    }

    public func setMainWindowVisible(_ visible: Bool) {
        guard isMainWindowVisible != visible else { return }
        isMainWindowVisible = visible
        let interval = effectiveSampleIntervalSeconds
        let currentSampler = sampler
        Task {
            await currentSampler.setInterval(interval)
        }
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        startPersistenceWorkerIfNeeded()
        let interval = effectiveSampleIntervalSeconds
        let currentSampler = sampler
        Task { [weak self] in
            let initial = await currentSampler.sampleOnce()
            self?.ingestSnapshot(initial, force: true)
            await currentSampler.start(intervalSeconds: interval) { [weak self] snapshot in
                Task { @MainActor [weak self] in
                    self?.ingestSnapshot(snapshot)
                }
            }
        }
        refreshHistoryDbSize()
    }

    public func stop() {
        isStarted = false
        persistenceContinuation?.finish()
        persistenceContinuation = nil
        persistenceTask?.cancel()
        persistenceTask = nil
        let currentSampler = sampler
        Task {
            await currentSampler.stop()
        }
        mcpBridge?.stop()
    }

    public func flushHistorySync(timeoutSeconds: TimeInterval = 1.5) {
        persistenceContinuation?.finish()
        guard let db = historyDatabase else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            try? await db.flush()
            done.signal()
        }
        _ = done.wait(timeout: .now() + max(0.1, timeoutSeconds))
    }

    private func startPersistenceWorkerIfNeeded() {
        guard persistenceTask == nil else { return }
        let (stream, continuation) = AsyncStream<TelemetryWorkItem>.makeStream(bufferingPolicy: .bufferingNewest(128))
        self.persistenceContinuation = continuation
        let engine = ruleEngine
        let db = historyDatabase
        persistenceTask = Task.detached(priority: .utility) {
            for await item in stream {
                if !item.rules.isEmpty {
                    _ = await engine.evaluate(processes: item.snapshot.processes, rules: item.rules)
                }
                if let db {
                    await db.updateRetentionDays(item.retentionDays)
                    try? await db.recordSample(item.snapshot, enabled: item.historyEnabled)
                }
            }
        }
    }

    public func sampleNowAndIngest() async {
        let snap = await sampler.sampleOnce()
        ingestSnapshot(snap, force: true)
    }

    public func ingestSnapshot(_ snap: SystemSnapshot, force: Bool = false) {
        if isPaused && !force { return }
        snapshot = snap
        lastUpdated = snap.timestamp
        liveMetricsBuffer.append(snapshot: snap)
        appendLiveRingSamples(from: snap)
        rebuildProcessRows()

        persistenceContinuation?.yield((snap, settings.processRules, settings.historyEnabled, settings.historyRetentionDays))

        if let bridge = mcpBridge {
            let latestActivity = bridge.activity
            if latestActivity != mcpActivity {
                mcpActivity = latestActivity
            }
        }

        detailRefreshTick += 1
        if primarySelectedPid != nil && showInspectorPanel && detailRefreshTick >= 2 {
            detailRefreshTick = 0
            refreshSelectedProcessDetail()
        }

        dbSizeRefreshTick += 1
        if dbSizeRefreshTick >= 5 {
            dbSizeRefreshTick = 0
            refreshHistoryDbSize()
        }

        if selectedPage == .history && historyIsLive {
            mergeLiveBufferIntoHistoryIfLive()
        }
    }

    public func rebuildProcessRows() {
        let processes = snapshot?.processes ?? []
        let expansion = ProcessExpansionState(
            collapsedGroups: collapsedCategories,
            expandedRows: expandedKeys
        )
        let result = ProcessModelBuilder.build(
            processes: processes,
            viewMode: processViewMode,
            sort: processSort,
            searchQuery: searchText,
            hideSystemProcesses: hideSystemProcesses,
            expansion: expansion,
            frozenRowOrder: isOrderFrozen ? frozenRowOrder : nil,
            totalSystemMemoryBytes: snapshot?.memory.totalBytes ?? 0,
            lang: settings.language
        )
        processRows = result.rows
        processTotals = result.tableTotals
        heatProfile = HeatScale.profile(
            for: result.tableTotals,
            totalSystemMemoryBytes: snapshot?.memory.totalBytes ?? 0
        )
        visibleProcessCount = result.visibleProcessCount
        totalProcessCount = result.totalProcessCount
        if isOrderFrozen && frozenRowOrder == nil {
            frozenRowOrder = result.rowOrder
        }
    }

    private func appendLiveRingSamples(from snap: SystemSnapshot) {
        let cap = Self.liveWindowCapacity
        func push(_ array: inout [Double], _ value: Double) {
            array.append(value)
            if array.count > cap {
                array.removeFirst(array.count - cap)
            }
        }

        let diskRead = snap.disks.reduce(UInt64(0)) { $0 &+ $1.readBytesPerSec }
        let diskWrite = snap.disks.reduce(UInt64(0)) { $0 &+ $1.writeBytesPerSec }
        let netIfs = snap.networks.filter { $0.interfaceType.lowercased() != "loopback" && $0.bsdName != "lo0" }
        let netRx = netIfs.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec }
        let netTx = netIfs.reduce(UInt64(0)) { $0 &+ $1.txBytesPerSec }

        push(&cpuHistory, snap.cpu.totalPercent)
        push(&kernelCpuHistory, snap.cpu.systemPercent)
        push(&memoryHistory, snap.memory.usedPercent)
        push(&diskReadHistory, Double(diskRead))
        push(&diskWriteHistory, Double(diskWrite))
        push(&diskCombinedHistory, Double(diskRead &+ diskWrite))
        push(&netRxHistory, Double(netRx))
        push(&netTxHistory, Double(netTx))
        push(&netCombinedHistory, Double(netRx &+ netTx))
        push(&gpuHistory, snap.gpus.first?.utilizationPercent ?? 0)
        if let bat = snap.battery, bat.isPresent {
            push(&batteryHistory, bat.chargePercent)
            push(&batteryPowerHistory, bat.powerWatts ?? 0)
        }

        for core in snap.cpu.coreLoads {
            var list = perCoreHistory[core.index] ?? []
            push(&list, core.percent)
            perCoreHistory[core.index] = list
        }
        let activeDisks = Set(snap.disks.map(\.bsdName))
        for key in perDiskReadHistory.keys where !activeDisks.contains(key) {
            perDiskReadHistory.removeValue(forKey: key)
            perDiskWriteHistory.removeValue(forKey: key)
        }
        for disk in snap.disks {
            var r = perDiskReadHistory[disk.bsdName] ?? []
            push(&r, Double(disk.readBytesPerSec))
            perDiskReadHistory[disk.bsdName] = r
            var w = perDiskWriteHistory[disk.bsdName] ?? []
            push(&w, Double(disk.writeBytesPerSec))
            perDiskWriteHistory[disk.bsdName] = w
        }
        let activeNets = Set(snap.networks.map(\.bsdName))
        for key in perNetRxHistory.keys where !activeNets.contains(key) {
            perNetRxHistory.removeValue(forKey: key)
            perNetTxHistory.removeValue(forKey: key)
        }
        for net in snap.networks {
            var rx = perNetRxHistory[net.bsdName] ?? []
            push(&rx, Double(net.rxBytesPerSec))
            perNetRxHistory[net.bsdName] = rx
            var tx = perNetTxHistory[net.bsdName] ?? []
            push(&tx, Double(net.txBytesPerSec))
            perNetTxHistory[net.bsdName] = tx
        }

        var nextSparkCpu: [Int32: [Double]] = [:]
        var nextSparkMem: [Int32: [Double]] = [:]
        nextSparkCpu.reserveCapacity(snap.processes.count)
        nextSparkMem.reserveCapacity(snap.processes.count)
        for proc in snap.processes {
            var c = processSparkCpu[proc.pid] ?? []
            push(&c, proc.cpuPercent)
            nextSparkCpu[proc.pid] = c

            var m = processSparkMem[proc.pid] ?? []
            push(&m, Double(proc.memoryBytes))
            nextSparkMem[proc.pid] = m
        }
        processSparkCpu = nextSparkCpu
        processSparkMem = nextSparkMem
    }

    // MARK: - McpLiveDataProvider

    public func currentSnapshot() async -> SystemSnapshot? {
        snapshot
    }

    public func listServices() async -> [ServiceItem] {
        if !services.isEmpty {
            return services
        }
        let collector = servicesCollector
        return await Task.detached(priority: .utility) {
            collector.collect()
        }.value
    }

    public func listStartupItems() async -> [StartupItem] {
        if !startupItems.isEmpty {
            return startupItems
        }
        let collector = startupCollector
        return await Task.detached(priority: .utility) {
            collector.collect()
        }.value
    }

    public nonisolated func historyStore() async -> HistoryStore? {
        historyDatabase
    }

    internal static func resolveHistoryDatabaseURL(folder: String?) -> URL {
        guard let raw = folder?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return HistoryStore.defaultDatabaseURL
        }
        let expanded = raw.hasPrefix("~") ? (raw as NSString).expandingTildeInPath : raw
        return URL(fileURLWithPath: expanded, isDirectory: true).appendingPathComponent("history.sqlite", isDirectory: false)
    }

    internal static func resolveColorScheme(_ mode: AppThemeMode) -> ColorScheme? {
        switch mode {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}
