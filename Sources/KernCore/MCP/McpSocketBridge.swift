import Darwin
import Foundation

public struct McpBridgeActivity: Sendable, Equatable {
    public let isRunning: Bool
    public let lastQueryAt: Date?
    public let lastClientName: String?
    public let totalQueries: Int

    public init(isRunning: Bool = false, lastQueryAt: Date? = nil, lastClientName: String? = nil, totalQueries: Int = 0) {
        self.isRunning = isRunning
        self.lastQueryAt = lastQueryAt
        self.lastClientName = lastClientName
        self.totalQueries = totalQueries
    }
}

public struct McpBridgeWireRequest: Sendable, Codable, Equatable {
    public let clientName: String?
    public let request: McpJsonRpcRequest

    public init(clientName: String? = nil, request: McpJsonRpcRequest) {
        self.clientName = clientName
        self.request = request
    }
}

public enum McpSocketBridgeError: Error, LocalizedError, Sendable {
    case socketPathTooLong(String)
    case socketCreationFailed(Int32)
    case bindFailed(Int32)
    case listenFailed(Int32)
    case connectFailed(Int32)
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .socketPathTooLong(let path): return "Unix socket path exceeds sun_path limit: \(path)"
        case .socketCreationFailed(let err): return "Socket creation failed: \(String(cString: strerror(err)))"
        case .bindFailed(let err): return "Socket bind failed: \(String(cString: strerror(err)))"
        case .listenFailed(let err): return "Socket listen failed: \(String(cString: strerror(err)))"
        case .connectFailed(let err): return "Socket connect failed: \(String(cString: strerror(err)))"
        case .ioFailed(let msg): return "Socket I/O error: \(msg)"
        }
    }
}

public final class McpSocketBridge: @unchecked Sendable {
    public static var defaultSocketURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("HogWatch", isDirectory: true)
            .appendingPathComponent("mcp.sock", isDirectory: false)
    }

    public let socketURL: URL
    private let executor: McpToolExecutor
    private let isAiEnabled: @Sendable () -> Bool
    private let lock = NSLock()
    private let lifecycleLock = NSLock()
    private let acceptQueueKey = DispatchSpecificKey<UInt8>()
    private let acceptQueue = DispatchQueue(label: "com.hogwatch.mac.mcp.socket.accept", qos: .utility)
    private let clientQueue = DispatchQueue(label: "com.hogwatch.mac.mcp.socket.clients", qos: .userInitiated, attributes: .concurrent)
    private let connectionLimiter = DispatchSemaphore(value: 8)

    private var listenFd: Int32 = -1
    private var running = false
    private var lastQueryAt: Date?
    private var lastClientName: String?
    private var totalQueries: Int = 0

    public init(
        socketURL: URL = McpSocketBridge.defaultSocketURL,
        executor: McpToolExecutor,
        isAiEnabled: @escaping @Sendable () -> Bool = { true }
    ) {
        self.socketURL = socketURL
        self.executor = executor
        self.isAiEnabled = isAiEnabled
        self.acceptQueue.setSpecific(key: acceptQueueKey, value: 1)
    }

    deinit {
        stop()
    }

    public var activity: McpBridgeActivity {
        lock.lock()
        defer { lock.unlock() }
        return McpBridgeActivity(
            isRunning: running,
            lastQueryAt: lastQueryAt,
            lastClientName: lastClientName,
            totalQueries: totalQueries
        )
    }

    public func syncEnabledState(_ enabled: Bool) throws {
        if enabled {
            if !activity.isRunning {
                try start()
            }
        } else {
            stop()
        }
    }

    public func start() throws {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        lock.lock()
        let alreadyRunning = running
        lock.unlock()
        if alreadyRunning { return }

        let parent = socketURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = Darwin.chmod(parent.path, 0o700)
        Darwin.unlink(socketURL.path)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw McpSocketBridgeError.socketCreationFailed(errno)
        }

        do {
            try Self.bindUnixSocket(fd: fd, path: socketURL.path)
            guard Darwin.chmod(socketURL.path, 0o600) == 0 else {
                throw McpSocketBridgeError.ioFailed("chmod 0600 failed: \(errno)")
            }
            guard Darwin.listen(fd, 16) == 0 else {
                throw McpSocketBridgeError.listenFailed(errno)
            }
        } catch {
            Darwin.close(fd)
            Darwin.unlink(socketURL.path)
            throw error
        }

        lock.lock()
        self.listenFd = fd
        self.running = true
        lock.unlock()

        acceptQueue.async { [weak self] in
            self?.runAcceptLoop(serverFd: fd)
        }
    }

    public func stop() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        lock.lock()
        let fd = listenFd
        listenFd = -1
        running = false
        lock.unlock()

        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            if DispatchQueue.getSpecific(key: acceptQueueKey) == nil {
                acceptQueue.sync {}
            }
        }
        Darwin.unlink(socketURL.path)
    }

    private func runAcceptLoop(serverFd: Int32) {
        defer { Darwin.close(serverFd) }
        while true {
            lock.lock()
            let active = running && listenFd == serverFd
            lock.unlock()
            guard active else { break }

            var pfd = pollfd(fd: serverFd, events: Int16(POLLIN), revents: 0)
            let pr = Darwin.poll(&pfd, 1, 200)
            if pr < 0 {
                if errno == EINTR { continue }
                break
            }
            if pr == 0 { continue }
            if (pfd.revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 {
                break
            }

            let clientFd = Darwin.accept(serverFd, nil, nil)
            if clientFd < 0 {
                if errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK { continue }
                break
            }

            if connectionLimiter.wait(timeout: .now()) == .timedOut {
                Darwin.close(clientFd)
                continue
            }

            clientQueue.async { [weak self] in
                guard let self else {
                    Darwin.close(clientFd)
                    return
                }
                self.handleClientConnection(clientFd)
            }
        }
    }

    private func handleClientConnection(_ clientFd: Int32) {
        var noSigPipe: Int32 = 1
        Darwin.setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var euid: uid_t = 0
        var egid: gid_t = 0
        guard Darwin.getpeereid(clientFd, &euid, &egid) == 0, euid == Darwin.geteuid() else {
            finishClient(clientFd)
            return
        }

        Self.applySocketTimeouts(fd: clientFd, recvSeconds: 5, sendSeconds: 5)

        guard let lineData = Self.readLineData(from: clientFd) else {
            finishClient(clientFd)
            return
        }

        let decoder = JSONDecoder()
        let rpcRequest: McpJsonRpcRequest
        let clientName: String?

        if let wire = try? decoder.decode(McpBridgeWireRequest.self, from: lineData) {
            rpcRequest = wire.request
            clientName = wire.clientName
        } else if let direct = try? decoder.decode(McpJsonRpcRequest.self, from: lineData) {
            rpcRequest = direct
            clientName = nil
        } else {
            let errResp = McpJsonRpcResponse.failure(id: nil, code: -32700, message: "Parse error")
            Self.writeResponse(errResp, to: clientFd)
            finishClient(clientFd)
            return
        }

        Task(priority: .userInitiated) { [weak self] in
            guard let self else {
                Darwin.close(clientFd)
                return
            }
            let response = await self.dispatch(request: rpcRequest, clientName: clientName)
            self.clientQueue.async {
                defer { self.finishClient(clientFd) }
                Self.writeResponse(response, to: clientFd)
            }
        }
    }

    private func finishClient(_ clientFd: Int32) {
        Darwin.close(clientFd)
        connectionLimiter.signal()
    }

    private func dispatch(request: McpJsonRpcRequest, clientName: String?) async -> McpJsonRpcResponse {
        guard isAiEnabled() else {
            let result = McpToolCallResult(isError: true, text: McpErrorMessages.aiAccessOff)
            return .success(id: request.id, result: result.toJsonValue())
        }

        recordQueryActivity(clientName: clientName)

        switch request.method {
        case "tools/list":
            let toolsVal = (try? JsonValue.fromEncodable(["tools": McpToolCatalog.allTools])) ?? .object([:])
            return .success(id: request.id, result: toolsVal)
        case "tools/call":
            let paramsObj = request.params?.objectValue ?? [:]
            guard let name = paramsObj["name"]?.stringValue else {
                return .failure(id: request.id, code: -32602, message: "Missing tool name")
            }
            let args = paramsObj["arguments"]?.objectValue ?? [:]
            let result = await executor.execute(toolName: name, arguments: args)
            return .success(id: request.id, result: result.toJsonValue())
        default:
            return .failure(id: request.id, code: -32601, message: "Method not found: \(request.method)")
        }
    }

    private func recordQueryActivity(clientName: String?) {
        lock.lock()
        defer { lock.unlock() }
        lastQueryAt = Date()
        if let clientName, !clientName.isEmpty {
            lastClientName = clientName
        }
        totalQueries += 1
    }

    internal static func bindUnixSocket(fd: Int32, path: String) throws {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            throw McpSocketBridgeError.socketPathTooLong(path)
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (idx, byte) in pathBytes.enumerated() {
                raw[idx] = byte
            }
        }
        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, addrLen)
            }
        }
        guard rc == 0 else {
            throw McpSocketBridgeError.bindFailed(errno)
        }
    }

    internal static func applySocketTimeouts(fd: Int32, recvSeconds: Int, sendSeconds: Int) {
        var rcv = timeval(tv_sec: recvSeconds, tv_usec: 0)
        Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &rcv, socklen_t(MemoryLayout<timeval>.size))
        var snd = timeval(tv_sec: sendSeconds, tv_usec: 0)
        Darwin.setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &snd, socklen_t(MemoryLayout<timeval>.size))
    }

    internal static func readLineData(from fd: Int32, maxBytes: Int = 2 * 1024 * 1024) -> Data? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if n == 0 { break }
            if let newlineIdx = chunk[0..<n].firstIndex(of: UInt8(ascii: "\n")) {
                guard buffer.count + newlineIdx <= maxBytes else { return nil }
                buffer.append(contentsOf: chunk[0..<newlineIdx])
                return buffer
            }
            guard buffer.count + n <= maxBytes else { return nil }
            buffer.append(contentsOf: chunk[0..<n])
        }
        return buffer.isEmpty ? nil : buffer
    }

    internal static func writeResponse(_ response: McpJsonRpcResponse, to fd: Int32) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard var data = try? encoder.encode(response) else { return }
        data.append(UInt8(ascii: "\n"))
        writeAll(data, to: fd)
    }

    internal static func writeAll(_ data: Data, to fd: Int32) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(fd, base.advanced(by: sent), raw.count - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    break
                }
                sent += n
            }
        }
    }
}

public struct McpSocketClient: Sendable {
    public let socketURL: URL

    public init(socketURL: URL = McpSocketBridge.defaultSocketURL) {
        self.socketURL = socketURL
    }

    public func send(request: McpJsonRpcRequest, clientName: String? = nil) throws -> McpJsonRpcResponse {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw McpSocketBridgeError.socketCreationFailed(errno)
        }
        defer { Darwin.close(fd) }
        var noSigPipe: Int32 = 1
        Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        McpSocketBridge.applySocketTimeouts(fd: fd, recvSeconds: 10, sendSeconds: 5)

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketURL.path.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            throw McpSocketBridgeError.socketPathTooLong(socketURL.path)
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (idx, byte) in pathBytes.enumerated() {
                raw[idx] = byte
            }
        }
        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, addrLen)
            }
        }
        guard rc == 0 else {
            throw McpSocketBridgeError.connectFailed(errno)
        }

        let wire = McpBridgeWireRequest(clientName: clientName, request: request)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var data = try encoder.encode(wire)
        data.append(UInt8(ascii: "\n"))
        McpSocketBridge.writeAll(data, to: fd)

        guard let respData = McpSocketBridge.readLineData(from: fd) else {
            throw McpSocketBridgeError.ioFailed("Empty response from HogWatch socket")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(McpJsonRpcResponse.self, from: respData)
    }
}
