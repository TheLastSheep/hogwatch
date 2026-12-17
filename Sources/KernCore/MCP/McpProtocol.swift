import Foundation

public enum JsonValue: Sendable, Codable, Equatable, Hashable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JsonValue])
    case object([String: JsonValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let intVal = try? container.decode(Int64.self) {
            self = .int(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            self = .double(doubleVal)
        } else if let strVal = try? container.decode(String.self) {
            self = .string(strVal)
        } else if let arrVal = try? container.decode([JsonValue].self) {
            self = .array(arrVal)
        } else if let objVal = try? container.decode([String: JsonValue].self) {
            self = .object(objVal)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let v):
            try container.encode(v)
        case .int(let v):
            try container.encode(v)
        case .double(let v):
            try container.encode(v)
        case .string(let v):
            try container.encode(v)
        case .array(let v):
            try container.encode(v)
        case .object(let v):
            try container.encode(v)
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let v):
            return Int(exactly: v)
        case .double(let d):
            guard d.isFinite, d.rounded(.towardZero) == d else { return nil }
            return Int(exactly: d)
        default:
            return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var objectValue: [String: JsonValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    public var arrayValue: [JsonValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public static func fromEncodable<T: Encodable>(_ value: T) throws -> JsonValue {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        return try JSONDecoder().decode(JsonValue.self, from: data)
    }
}

public struct McpJsonRpcRequest: Sendable, Codable, Equatable {
    public let jsonrpc: String
    public let id: JsonValue?
    public let method: String
    public let params: JsonValue?

    public init(jsonrpc: String = "2.0", id: JsonValue? = nil, method: String, params: JsonValue? = nil) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct McpJsonRpcError: Sendable, Codable, Equatable {
    public let code: Int
    public let message: String
    public let data: JsonValue?

    public init(code: Int, message: String, data: JsonValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }
}

public struct McpJsonRpcResponse: Sendable, Codable, Equatable {
    public let jsonrpc: String
    public let id: JsonValue?
    public let result: JsonValue?
    public let error: McpJsonRpcError?

    public init(jsonrpc: String = "2.0", id: JsonValue?, result: JsonValue? = nil, error: McpJsonRpcError? = nil) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.result = result
        self.error = error
    }

    public static func success(id: JsonValue?, result: JsonValue) -> McpJsonRpcResponse {
        McpJsonRpcResponse(id: id, result: result, error: nil)
    }

    public static func failure(id: JsonValue?, code: Int, message: String) -> McpJsonRpcResponse {
        McpJsonRpcResponse(id: id, result: nil, error: McpJsonRpcError(code: code, message: message))
    }
}

public struct McpToolDefinition: Sendable, Codable, Equatable {
    public let name: String
    public let description: String
    public let inputSchema: JsonValue

    public init(name: String, description: String, inputSchema: JsonValue) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}

public struct McpToolCallResult: Sendable, Equatable {
    public let isError: Bool
    public let text: String

    public init(isError: Bool = false, text: String) {
        self.isError = isError
        self.text = text
    }

    public func toJsonValue() -> JsonValue {
        .object([
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(text)
                ])
            ]),
            "isError": .bool(isError)
        ])
    }
}

public enum McpToolCatalog {
    public static let protocolVersion = "2024-11-05"

    public static let allTools: [McpToolDefinition] = [
        tool(
            name: "system_overview",
            description: "Get a redacted live overview of CPU, memory, disks, networks, GPU, battery, thermal sensors, and host specs.",
            properties: [:],
            required: []
        ),
        tool(
            name: "query_processes",
            description: "Query active processes with CPU, memory, disk, thread, and FD metrics (command lines, usernames, and open files redacted; per-process network and gpu counters currently report 0 without privileged telemetry).",
            properties: [
                "category": strProp("Filter by category: application, background, or system"),
                "search": strProp("Case-insensitive substring match on process name or bundleId"),
                "sortBy": strProp("Sort field: cpu, memory, disk, network, gpu, threads, fds"),
                "limit": intProp("Maximum processes to return (default 50, max 200)")
            ],
            required: []
        ),
        tool(
            name: "inspect_process",
            description: "Inspect detailed redacted telemetry for a single process by PID.",
            properties: [
                "pid": intProp("Target process ID")
            ],
            required: ["pid"]
        ),
        tool(
            name: "history_catalog",
            description: "Return available persisted history metrics and coverage summary for a time range.",
            properties: [
                "from": strProp("Start timestamp (ISO8601 or Unix epoch seconds; default 24h ago)"),
                "to": strProp("End timestamp (ISO8601 or Unix epoch seconds; default now)")
            ],
            required: []
        ),
        tool(
            name: "history_timeseries",
            description: "Query bucketed min/avg/max historical time series for a specific metric plus recording gaps.",
            properties: [
                "metric": strProp("Metric key from history_catalog (e.g. cpu, memUsedPct, diskWriteBps, netRxBps, cpuTemp)"),
                "from": strProp("Start timestamp (ISO8601 or Unix epoch seconds; default 1h ago)"),
                "to": strProp("End timestamp (ISO8601 or Unix epoch seconds; default now)"),
                "buckets": intProp("Target number of time buckets (default 60, max 500)")
            ],
            required: ["metric"]
        ),
        tool(
            name: "history_anomalies",
            description: "Detect historical CPU, memory, thermal, disk, network, or GPU spike/anomaly events.",
            properties: [
                "metric": strProp("Optional metric filter"),
                "from": strProp("Start timestamp (ISO8601 or Unix epoch seconds; default 24h ago)"),
                "to": strProp("End timestamp (ISO8601 or Unix epoch seconds; default now)"),
                "limit": intProp("Maximum events to return (default 20)")
            ],
            required: []
        ),
        tool(
            name: "history_top_processes",
            description: "Get top resource-consuming processes aggregated across a historical time window (note: historical per-process network and gpu fields currently report 0 without privileged telemetry).",
            properties: [
                "from": strProp("Start timestamp (ISO8601 or Unix epoch seconds; default 1h ago)"),
                "to": strProp("End timestamp (ISO8601 or Unix epoch seconds; default now)"),
                "sortBy": strProp("Sort field: cpu, memory, disk, network, gpu"),
                "limit": intProp("Maximum processes to return (default 20)")
            ],
            required: []
        ),
        tool(
            name: "history_snapshot_at",
            description: "Inspect the system frame and top processes closest to a specific timestamp.",
            properties: [
                "timestamp": strProp("Target timestamp (ISO8601 or Unix epoch seconds)"),
                "toleranceSeconds": intProp("Search tolerance window in seconds (default 30)"),
                "processLimit": intProp("Maximum processes to return (default 15)")
            ],
            required: ["timestamp"]
        ),
        tool(
            name: "launchd_services",
            description: "Query macOS launchd agents and daemons (user paths redacted).",
            properties: [
                "domain": strProp("Filter by domain: userAgent, globalAgent, systemAgent, systemDaemon"),
                "status": strProp("Filter by status: running, stopped, error, disabled, unknown"),
                "onlyRunning": boolProp("Only return currently running services"),
                "limit": intProp("Maximum items to return (default 100)")
            ],
            required: []
        ),
        tool(
            name: "login_and_startup_items",
            description: "Query macOS login items, launch agents/daemons, cron jobs, and shell profile startup entries (paths redacted).",
            properties: [
                "location": strProp("Filter by location: loginItem, userLaunchAgent, globalLaunchAgent, globalLaunchDaemon, cronJob, shellProfile"),
                "onlyEnabled": boolProp("Only return enabled startup items"),
                "limit": intProp("Maximum items to return (default 100)")
            ],
            required: []
        )
    ]

    private static func tool(
        name: String,
        description: String,
        properties: [String: JsonValue],
        required: [String]
    ) -> McpToolDefinition {
        McpToolDefinition(
            name: name,
            description: description,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map { .string($0) }),
                "additionalProperties": .bool(false)
            ])
        )
    }

    private static func strProp(_ description: String) -> JsonValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func intProp(_ description: String) -> JsonValue {
        .object(["type": .string("integer"), "description": .string(description)])
    }

    private static func boolProp(_ description: String) -> JsonValue {
        .object(["type": .string("boolean"), "description": .string(description)])
    }
}
