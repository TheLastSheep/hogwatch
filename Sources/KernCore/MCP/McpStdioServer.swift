import AppKit
import Darwin
import Foundation

public struct McpAppAvailability: Sendable {
    public let isAppRunning: @Sendable () -> Bool
    public let isAiAccessEnabled: @Sendable () -> Bool

    public init(
        isAppRunning: @escaping @Sendable () -> Bool,
        isAiAccessEnabled: @escaping @Sendable () -> Bool
    ) {
        self.isAppRunning = isAppRunning
        self.isAiAccessEnabled = isAiAccessEnabled
    }

    public static func live(
        settingsURL: URL = SettingsStore.defaultFileURL,
        pidFileURL: URL = McpStdioServer.defaultPidFileURL
    ) -> McpAppAvailability {
        McpAppAvailability(
            isAppRunning: {
                if let text = try? String(contentsOf: pidFileURL, encoding: .utf8),
                   let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
                   pid > 0,
                   Darwin.kill(pid, 0) == 0 {
                    return true
                }
                let running = NSWorkspace.shared.runningApplications
                return running.contains { $0.bundleIdentifier == "com.hogwatch.mac" }
            },
            isAiAccessEnabled: {
                let store = SettingsStore(fileURL: settingsURL)
                return store.settings.aiAccessEnabled
            }
        )
    }
}

public final class McpStdioServer: @unchecked Sendable {
    public static var defaultPidFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("HogWatch", isDirectory: true)
            .appendingPathComponent("hogwatch.pid", isDirectory: false)
    }

    private let socketClient: McpSocketClient
    private let availability: McpAppAvailability
    private var negotiatedClientName: String?

    public init(
        socketURL: URL = McpSocketBridge.defaultSocketURL,
        availability: McpAppAvailability = .live()
    ) {
        self.socketClient = McpSocketClient(socketURL: socketURL)
        self.availability = availability
    }

    public func runStdioLoop(
        input: FileHandle = .standardInput,
        output: FileHandle = .standardOutput,
        maxLineBytes: Int = 2 * 1024 * 1024
    ) async {
        var buffer = Data()
        let lineLimit = max(1024, maxLineBytes)
        while true {
            let chunk: Data
            do {
                guard let readData = try input.read(upToCount: 4096), !readData.isEmpty else { break }
                chunk = readData
            } catch {
                break
            }
            buffer.append(chunk)

            if buffer.count > lineLimit, !buffer.contains(UInt8(ascii: "\n")) {
                let err = McpJsonRpcResponse.failure(id: nil, code: -32600, message: "Request exceeds maximum line size")
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                if var errOut = try? encoder.encode(err) {
                    errOut.append(UInt8(ascii: "\n"))
                    do { try output.write(contentsOf: errOut) } catch { break }
                }
                buffer.removeAll(keepingCapacity: false)
                while true {
                    guard let drain = try? input.read(upToCount: 4096), !drain.isEmpty else { return }
                    if let nl = drain.firstIndex(of: UInt8(ascii: "\n")) {
                        let tailStart = drain.index(after: nl)
                        if tailStart < drain.endIndex {
                            buffer.append(drain[tailStart...])
                        }
                        break
                    }
                }
                continue
            }

            while let newlineIdx = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let lineData = buffer[..<newlineIdx]
                buffer.removeSubrange(...newlineIdx)
                guard lineData.count <= lineLimit else {
                    let err = McpJsonRpcResponse.failure(id: nil, code: -32600, message: "Request exceeds maximum line size")
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .iso8601
                    if var errOut = try? encoder.encode(err) {
                        errOut.append(UInt8(ascii: "\n"))
                        do { try output.write(contentsOf: errOut) } catch { return }
                    }
                    continue
                }
                let trimmed = String(data: lineData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !trimmed.isEmpty, let reqData = trimmed.data(using: .utf8) else { continue }

                if let responseData = await handleLine(reqData) {
                    var out = responseData
                    out.append(UInt8(ascii: "\n"))
                    do {
                        try output.write(contentsOf: out)
                    } catch {
                        return
                    }
                }
            }
        }
    }

    public func handleLine(_ data: Data) async -> Data? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let request: McpJsonRpcRequest
        do {
            request = try decoder.decode(McpJsonRpcRequest.self, from: data)
        } catch {
            let err = McpJsonRpcResponse.failure(id: nil, code: -32700, message: "Parse error")
            return try? encoder.encode(err)
        }

        guard let response = await processRequest(request) else {
            return nil
        }
        return try? encoder.encode(response)
    }

    public func processRequest(_ request: McpJsonRpcRequest) async -> McpJsonRpcResponse? {
        if request.method == "notifications/initialized" {
            return nil
        }

        switch request.method {
        case "initialize":
            if let clientName = request.params?.objectValue?["clientInfo"]?.objectValue?["name"]?.stringValue {
                negotiatedClientName = clientName
            }
            let result: JsonValue = .object([
                "protocolVersion": .string(McpToolCatalog.protocolVersion),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(false)])
                ]),
                "serverInfo": .object([
                    "name": .string("HogWatch"),
                    "version": .string("0.1.0")
                ])
            ])
            return .success(id: request.id, result: result)

        case "ping":
            return .success(id: request.id, result: .object([:]))

        case "tools/list":
            let toolsVal = (try? JsonValue.fromEncodable(["tools": McpToolCatalog.allTools])) ?? .object([:])
            return .success(id: request.id, result: toolsVal)

        case "tools/call":
            return forwardToolCall(request)

        default:
            if request.id == nil {
                return nil
            }
            return .failure(id: request.id, code: -32601, message: "Method not found: \(request.method)")
        }
    }

    private func forwardToolCall(_ request: McpJsonRpcRequest) -> McpJsonRpcResponse {
        do {
            return try socketClient.send(request: request, clientName: negotiatedClientName)
        } catch {
            if !availability.isAppRunning() {
                let errResult = McpToolCallResult(isError: true, text: McpErrorMessages.notRunning)
                return .success(id: request.id, result: errResult.toJsonValue())
            }
            if !availability.isAiAccessEnabled() {
                let errResult = McpToolCallResult(isError: true, text: McpErrorMessages.aiAccessOff)
                return .success(id: request.id, result: errResult.toJsonValue())
            }
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            let errResult = McpToolCallResult(isError: true, text: "HogWatch MCP socket request failed: \(detail)")
            return .success(id: request.id, result: errResult.toJsonValue())
        }
    }

    public static func writePidFile(at url: URL = McpStdioServer.defaultPidFileURL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pidStr = "\(getpid())"
        try? pidStr.write(to: url, atomically: true, encoding: .utf8)
    }

    public static func removePidFile(at url: URL = McpStdioServer.defaultPidFileURL) {
        try? FileManager.default.removeItem(at: url)
    }
}
