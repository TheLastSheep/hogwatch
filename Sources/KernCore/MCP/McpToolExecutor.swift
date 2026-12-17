import Foundation

public protocol McpLiveDataProvider: Sendable {
    func currentSnapshot() async -> SystemSnapshot?
    func listServices() async -> [ServiceItem]
    func listStartupItems() async -> [StartupItem]
    func historyStore() async -> HistoryStore?
}

public enum McpErrorMessages {
    public static let notRunning = "HogWatch desktop app is currently offline. Launch HogWatch to query live telemetry."
    public static let aiAccessOff = "Local MCP bridge is disabled in HogWatch Settings (AI Access)."
    public static let noFirstSample = "HogWatch is initializing its first telemetry sample; retry shortly."
    public static let historyUnavailable = "Local SQLite history store is not initialized."
}

public final class McpToolExecutor: @unchecked Sendable {
    private let provider: any McpLiveDataProvider
    private let redactor: McpPrivacyRedactor

    public init(
        provider: any McpLiveDataProvider,
        redactor: McpPrivacyRedactor = McpPrivacyRedactor()
    ) {
        self.provider = provider
        self.redactor = redactor
    }

    public func execute(toolName: String, arguments: [String: JsonValue]) async -> McpToolCallResult {
        switch toolName {
        case "system_overview":
            return await handleGetOverview()
        case "query_processes":
            return await handleListProcesses(arguments)
        case "inspect_process":
            return await handleGetProcess(arguments)
        case "history_catalog":
            return await handleListHistoryMetrics(arguments)
        case "history_timeseries":
            return await handleGetHistorySeries(arguments)
        case "history_anomalies":
            return await handleFindHistoryEvents(arguments)
        case "history_top_processes":
            return await handleGetHistoryProcesses(arguments)
        case "history_snapshot_at":
            return await handleGetHistoryMoment(arguments)
        case "launchd_services":
            return await handleListServices(arguments)
        case "login_and_startup_items":
            return await handleListStartupItems(arguments)
        default:
            return McpToolCallResult(isError: true, text: "Unknown tool: \(toolName)")
        }
    }

    private func handleGetOverview() async -> McpToolCallResult {
        guard let snap = await provider.currentSnapshot() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.noFirstSample)
        }
        return encodeSuccess(RedactedOverviewPayload(from: snap, redactor: redactor))
    }

    private func handleListProcesses(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let snap = await provider.currentSnapshot() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.noFirstSample)
        }
        var items = snap.processes
        if let catStr = args["category"]?.stringValue, let cat = ProcessCategory(rawValue: catStr) {
            items = items.filter { $0.category == cat }
        }
        if let search = args["search"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            items = items.filter {
                $0.name.localizedCaseInsensitiveContains(search) ||
                $0.displayName.localizedCaseInsensitiveContains(search) ||
                ($0.bundleId?.localizedCaseInsensitiveContains(search) ?? false)
            }
        }
        let sortBy = args["sortBy"]?.stringValue?.lowercased() ?? "cpu"
        items.sort { lhs, rhs in
            switch sortBy {
            case "memory": return lhs.memoryBytes > rhs.memoryBytes
            case "disk": return (lhs.diskReadBytesPerSec + lhs.diskWriteBytesPerSec) > (rhs.diskReadBytesPerSec + rhs.diskWriteBytesPerSec)
            case "network": return lhs.networkBytesPerSec > rhs.networkBytesPerSec
            case "gpu": return lhs.gpuPercent > rhs.gpuPercent
            case "threads": return lhs.threads > rhs.threads
            case "fds": return lhs.openFds > rhs.openFds
            default: return lhs.cpuPercent > rhs.cpuPercent
            }
        }
        let limit = min(200, max(1, args["limit"]?.intValue ?? 50))
        let summaries = items.prefix(limit).map { RedactedProcessSummary(from: $0, redactor: redactor) }
        struct ListProcessesPayload: Codable {
            let totalMatched: Int
            let returned: Int
            let processes: [RedactedProcessSummary]
        }
        return encodeSuccess(ListProcessesPayload(
            totalMatched: items.count,
            returned: summaries.count,
            processes: summaries
        ))
    }

    private func handleGetProcess(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let pidInt = args["pid"]?.intValue,
              let pid = Int32(exactly: pidInt),
              pid >= 0 else {
            return McpToolCallResult(isError: true, text: "Missing or out-of-range integer parameter `pid`.")
        }
        guard let snap = await provider.currentSnapshot() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.noFirstSample)
        }
        guard let proc = snap.processes.first(where: { $0.pid == pid }) else {
            return McpToolCallResult(isError: true, text: "Process with PID \(pid) was not found.")
        }
        return encodeSuccess(RedactedProcessSummary(from: proc, redactor: redactor))
    }

    private func handleListHistoryMetrics(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let store = await provider.historyStore() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.historyUnavailable)
        }
        let (from, to) = parseRange(args, defaultLookbackSeconds: 86_400)
        do {
            let summary = try await store.metricsSummary(from: from, to: to)
            let metricInfos = summary.availableMetrics.map { kind in
                ["key": kind.rawValue, "displayName": kind.displayName, "unit": kind.unit]
            }
            struct Payload: Codable {
                let from: Date
                let to: Date
                let frameCount: Int
                let gapCount: Int
                let earliestTimestamp: Date?
                let latestTimestamp: Date?
                let availableMetrics: [[String: String]]
            }
            return encodeSuccess(Payload(
                from: from,
                to: to,
                frameCount: summary.frameCount,
                gapCount: summary.gapCount,
                earliestTimestamp: summary.earliestTimestamp,
                latestTimestamp: summary.latestTimestamp,
                availableMetrics: metricInfos
            ))
        } catch {
            return McpToolCallResult(isError: true, text: error.localizedDescription)
        }
    }

    private func handleGetHistorySeries(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let metricStr = args["metric"]?.stringValue,
              let metric = HistoryMetricKind(rawValue: metricStr) else {
            return McpToolCallResult(isError: true, text: "Invalid or missing `metric`.")
        }
        guard let store = await provider.historyStore() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.historyUnavailable)
        }
        let (from, to) = parseRange(args, defaultLookbackSeconds: 3_600)
        let buckets = min(500, max(1, args["buckets"]?.intValue ?? 60))
        do {
            let points = try await store.querySeries(metric: metric, from: from, to: to, targetBuckets: buckets)
            let gaps = try await store.queryGaps(from: from, to: to)
            struct Payload: Codable {
                let metric: String
                let unit: String
                let from: Date
                let to: Date
                let points: [HistorySeriesPoint]
                let gaps: [HistoryGap]
            }
            return encodeSuccess(Payload(metric: metric.rawValue, unit: metric.unit, from: from, to: to, points: points, gaps: gaps))
        } catch {
            return McpToolCallResult(isError: true, text: error.localizedDescription)
        }
    }

    private func handleFindHistoryEvents(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let store = await provider.historyStore() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.historyUnavailable)
        }
        let (from, to) = parseRange(args, defaultLookbackSeconds: 86_400)
        let metric = args["metric"]?.stringValue.flatMap(HistoryMetricKind.init(rawValue:))
        let limit = min(100, max(1, args["limit"]?.intValue ?? 20))
        do {
            let events = try await store.findEvents(from: from, to: to, metric: metric, limit: limit)
            return encodeSuccess(events)
        } catch {
            return McpToolCallResult(isError: true, text: error.localizedDescription)
        }
    }

    private func handleGetHistoryProcesses(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let store = await provider.historyStore() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.historyUnavailable)
        }
        let (from, to) = parseRange(args, defaultLookbackSeconds: 3_600)
        let sortBy = args["sortBy"]?.stringValue ?? "cpu"
        let limit = min(100, max(1, args["limit"]?.intValue ?? 20))
        do {
            let procs = try await store.queryTopProcesses(from: from, to: to, sortBy: sortBy, limit: limit)
            return encodeSuccess(procs)
        } catch {
            return McpToolCallResult(isError: true, text: error.localizedDescription)
        }
    }

    private func handleGetHistoryMoment(_ args: [String: JsonValue]) async -> McpToolCallResult {
        guard let tsVal = args["timestamp"], let moment = parseDate(tsVal) else {
            return McpToolCallResult(isError: true, text: "Missing or invalid `timestamp`.")
        }
        guard let store = await provider.historyStore() else {
            return McpToolCallResult(isError: true, text: McpErrorMessages.historyUnavailable)
        }
        let tolerance = TimeInterval(min(3600, max(1, args["toleranceSeconds"]?.intValue ?? 30)))
        let procLimit = min(100, max(1, args["processLimit"]?.intValue ?? 15))
        do {
            let frame = try await store.queryFrameAtMoment(near: moment, toleranceSeconds: tolerance)
            let procs = try await store.queryProcessesAtMoment(near: moment, toleranceSeconds: tolerance, limit: procLimit)
            struct Payload: Codable {
                let requestedTimestamp: Date
                let frame: HistoryFrame?
                let topProcesses: [HistoryProcessSample]
            }
            return encodeSuccess(Payload(requestedTimestamp: moment, frame: frame, topProcesses: procs))
        } catch {
            return McpToolCallResult(isError: true, text: error.localizedDescription)
        }
    }

    private func handleListServices(_ args: [String: JsonValue]) async -> McpToolCallResult {
        var services = await provider.listServices()
        if let domStr = args["domain"]?.stringValue, let dom = ServiceDomain(rawValue: domStr) {
            services = services.filter { $0.domain == dom }
        }
        if let stStr = args["status"]?.stringValue, let st = ServiceStatus(rawValue: stStr) {
            services = services.filter { $0.status == st }
        }
        if args["onlyRunning"]?.boolValue == true {
            services = services.filter { $0.status == .running }
        }
        let limit = min(500, max(1, args["limit"]?.intValue ?? 100))
        let redacted = services.prefix(limit).map { RedactedServiceItem(from: $0, redactor: redactor) }
        return encodeSuccess(redacted)
    }

    private func handleListStartupItems(_ args: [String: JsonValue]) async -> McpToolCallResult {
        var items = await provider.listStartupItems()
        if let locStr = args["location"]?.stringValue, let loc = StartupLocation(rawValue: locStr) {
            items = items.filter { $0.location == loc }
        }
        if args["onlyEnabled"]?.boolValue == true {
            items = items.filter(\.isEnabled)
        }
        let limit = min(500, max(1, args["limit"]?.intValue ?? 100))
        let redacted = items.prefix(limit).map { RedactedStartupItem(from: $0, redactor: redactor) }
        return encodeSuccess(redacted)
    }

    private func parseRange(_ args: [String: JsonValue], defaultLookbackSeconds: TimeInterval) -> (Date, Date) {
        let toDate = args["to"].flatMap(parseDate) ?? Date()
        let fromDate = args["from"].flatMap(parseDate) ?? toDate.addingTimeInterval(-defaultLookbackSeconds)
        return (min(fromDate, toDate), max(fromDate, toDate))
    }

    private func parseDate(_ value: JsonValue) -> Date? {
        switch value {
        case .int(let epoch):
            guard abs(epoch) < 10_000_000_000_000 else { return nil }
            return Date(timeIntervalSince1970: Double(epoch))
        case .double(let epoch):
            guard epoch.isFinite, abs(epoch) < 1e13 else { return nil }
            return Date(timeIntervalSince1970: epoch)
        case .string(let text):
            if let num = Double(text) {
                guard num.isFinite, abs(num) < 1e13 else { return nil }
                return Date(timeIntervalSince1970: num)
            }
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: text) { return d }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            return iso.date(from: text)
        default:
            return nil
        }
    }

    private func encodeSuccess<T: Encodable>(_ payload: T) -> McpToolCallResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) else {
            return McpToolCallResult(isError: true, text: "Failed to encode tool response.")
        }
        return McpToolCallResult(isError: false, text: text)
    }
}
