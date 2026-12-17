import KernCore
import KernViewLogic
import Foundation

extension AppStore {
    // MARK: - System Lists (Services / Startup / Connections)

    public func refreshSystemListsIfNeeded(for page: AppPage) {
        switch page {
        case .services:
            if services.isEmpty && !isLoadingServices { refreshServices() }
        case .startup:
            if startupItems.isEmpty && !isLoadingStartup { refreshStartupItems() }
        case .network:
            if connections.isEmpty && !isLoadingConnections { refreshConnections() }
        case .history:
            if historyFrames.isEmpty && !isLoadingHistory { reloadHistory() }
        default:
            break
        }
    }

    public func refreshServices() {
        guard !isLoadingServices else { return }
        isLoadingServices = true
        let collector = servicesCollector
        Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                collector.collect(includeSystemDomain: true)
            }.value
            self?.services = list
            self?.isLoadingServices = false
        }
    }

    public func refreshStartupItems() {
        guard !isLoadingStartup else { return }
        isLoadingStartup = true
        let collector = startupCollector
        Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                collector.collect()
            }.value
            self?.startupItems = list
            self?.isLoadingStartup = false
        }
    }

    public func refreshConnections() {
        guard !isLoadingConnections else { return }
        isLoadingConnections = true
        let collector = connectionsCollector
        Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                collector.collect(includeLsofFallback: true)
            }.value
            self?.connections = list
            self?.isLoadingConnections = false
        }
    }

    // MARK: - History Queries & Scrubbing

    public func selectHistoryPreset(_ preset: HistoryRangePreset) {
        historyRangePreset = preset
        if preset != .custom {
            historyCustomRange = nil
            historyIsLive = true
        }
        reloadHistory()
    }

    public func selectHistoryCustomRange(_ range: ClosedRange<Date>) {
        historyRangePreset = .custom
        historyCustomRange = range
        historyIsLive = false
        reloadHistory()
    }

    public func addHistoryTrack(_ metric: HistoryMetricKind) {
        if !historySelectedMetrics.contains(metric) {
            historySelectedMetrics.append(metric)
        }
    }

    public func removeHistoryTrack(_ metric: HistoryMetricKind) {
        guard historySelectedMetrics.count > 1 else { return }
        historySelectedMetrics.removeAll { $0 == metric }
    }

    public func resolvedHistoryRange(referenceDate: Date = Date()) -> ClosedRange<Date> {
        if historyRangePreset == .custom, let custom = historyCustomRange {
            return custom
        }
        let span = HistoryBucketer.durationSeconds(for: historyRangePreset)
        return referenceDate.addingTimeInterval(-span)...referenceDate
    }

    public func reloadHistory() {
        historyLoadGeneration += 1
        let gen = historyLoadGeneration
        isLoadingHistory = true
        let range = resolvedHistoryRange()
        let db = historyDatabase
        let liveFrames = liveMetricsBuffer.allFrames()
        let liveSnapshot = snapshot

        Task { [weak self] in
            let payload = await Task.detached(priority: .userInitiated) {
                var frames: [HistoryFrame] = []
                var gaps: [HistoryGap] = []
                var events: [HistoryEvent] = []
                var aggProcs: [HistoryProcessSample] = []
                var heatmap: [HourlyHeatmapCell] = []

                if let db {
                    frames = (try? await db.queryFrames(from: range.lowerBound, to: range.upperBound, limit: 4000)) ?? []
                    gaps = (try? await db.queryGaps(from: range.lowerBound, to: range.upperBound)) ?? []
                    events = (try? await db.findEvents(from: range.lowerBound, to: range.upperBound, metric: nil, limit: 30)) ?? []
                    aggProcs = (try? await db.queryTopProcesses(from: range.lowerBound, to: range.upperBound, sortBy: "cpu", limit: 30)) ?? []
                    heatmap = (try? await db.queryHourlyHeatmap(days: 30, endingAt: Date())) ?? []
                }

                let mergedFrames = Self.mergeFrames(dbFrames: frames, liveFrames: liveFrames, in: range)
                if heatmap.isEmpty && !mergedFrames.isEmpty {
                    heatmap = HistoryBucketer.buildHeatmap30d(from: mergedFrames)
                } else {
                    heatmap = HistoryBucketer.buildHeatmap30d(aggregates: heatmap)
                }
                if aggProcs.isEmpty, let snap = liveSnapshot {
                    aggProcs = Self.fallbackProcessSamples(from: snap)
                }
                return (mergedFrames, gaps, events, aggProcs, heatmap)
            }.value

            guard let self, self.historyLoadGeneration == gen else { return }
            self.historyFrames = payload.0
            self.historyGaps = payload.1
            self.historyEvents = payload.2
            self.historyAggregateProcesses = payload.3
            self.heatmap30dCells = payload.4
            self.isLoadingHistory = false
            if let selectedTs = self.historySelectedTimestamp {
                self.inspectHistoryMoment(at: selectedTs)
            } else if let latest = payload.0.last {
                self.selectedMomentFrame = latest
                if self.selectedMomentProcesses.isEmpty {
                    self.selectedMomentProcesses = payload.3
                }
            }
        }
    }

    public func inspectHistoryMoment(at timestamp: Date) {
        momentInspectGeneration += 1
        let gen = momentInspectGeneration
        historySelectedTimestamp = timestamp
        historyIsLive = false
        let db = historyDatabase
        let fallbackFrame = historyFrames.min(by: {
            abs($0.timestamp.timeIntervalSince(timestamp)) < abs($1.timestamp.timeIntervalSince(timestamp))
        })
        let fallbackProcs = historyAggregateProcesses

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                var frame = fallbackFrame
                var procs: [HistoryProcessSample] = []
                if let db {
                    if let dbFrame = try? await db.queryFrameAtMoment(near: timestamp, toleranceSeconds: 60) {
                        frame = dbFrame
                    }
                    procs = (try? await db.queryProcessesAtMoment(near: timestamp, toleranceSeconds: 60, limit: 20)) ?? []
                }
                if procs.isEmpty {
                    procs = fallbackProcs
                }
                return (frame, procs)
            }.value
            guard let self, self.momentInspectGeneration == gen else { return }
            self.selectedMomentFrame = result.0
            self.selectedMomentProcesses = result.1
        }
    }

    public func returnHistoryToLive() {
        historyIsLive = true
        historySelectedTimestamp = nil
        if historyRangePreset == .custom {
            historyRangePreset = .lastHour
            historyCustomRange = nil
        }
        reloadHistory()
    }

    public func clearHistory() {
        let db = historyDatabase
        Task { [weak self] in
            await Task.detached(priority: .userInitiated) {
                try? await db?.clearAll()
            }.value
            self?.historyFrames = []
            self?.historyGaps = []
            self?.historyEvents = []
            self?.selectedMomentFrame = nil
            self?.selectedMomentProcesses = []
            self?.historyAggregateProcesses = []
            self?.heatmap30dCells = []
            self?.refreshHistoryDbSize()
            self?.showToast("History cleared")
        }
    }

    public func refreshHistoryDbSize() {
        let db = historyDatabase
        Task { [weak self] in
            let size = await Task.detached(priority: .utility) {
                await db?.databaseSizeBytes() ?? 0
            }.value
            self?.historyDbSizeBytes = size
        }
    }

    internal func mergeLiveBufferIntoHistoryIfLive() {
        let range = resolvedHistoryRange()
        let liveFrames = liveMetricsBuffer.allFrames()
        let merged = Self.mergeFrames(dbFrames: historyFrames, liveFrames: liveFrames, in: range)
        historyFrames = merged
        if historySelectedTimestamp == nil {
            selectedMomentFrame = merged.last
            if let snap = snapshot {
                selectedMomentProcesses = Self.fallbackProcessSamples(from: snap)
            }
        }
    }

    private nonisolated static func mergeFrames(
        dbFrames: [HistoryFrame],
        liveFrames: [HistoryFrame],
        in range: ClosedRange<Date>
    ) -> [HistoryFrame] {
        let filteredDb = dbFrames.filter { $0.timestamp >= range.lowerBound && $0.timestamp <= range.upperBound }
        let lastDbTs = filteredDb.last?.timestamp ?? .distantPast
        let newerLive = liveFrames.filter {
            $0.timestamp > lastDbTs && $0.timestamp >= range.lowerBound && $0.timestamp <= range.upperBound
        }
        return filteredDb + newerLive
    }

    private nonisolated static func fallbackProcessSamples(from snap: SystemSnapshot) -> [HistoryProcessSample] {
        snap.processes.sorted {
            ($0.cpuPercent * 10.0 + Double($0.memoryBytes) / 104_857_600.0) >
            ($1.cpuPercent * 10.0 + Double($1.memoryBytes) / 104_857_600.0)
        }.prefix(20).map { p in
            HistoryProcessSample(
                timestamp: snap.timestamp,
                pid: p.pid,
                name: p.name,
                displayName: p.displayName,
                bundleId: p.bundleId,
                category: p.category,
                cpuPercent: p.cpuPercent,
                memoryBytes: p.memoryBytes,
                diskReadBps: p.diskReadBytesPerSec,
                diskWriteBps: p.diskWriteBytesPerSec,
                networkBps: p.networkBytesPerSec,
                gpuPercent: p.gpuPercent
            )
        }
    }
}
