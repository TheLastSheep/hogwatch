import Foundation

public enum SocketProtocol: String, Sendable, Codable, CaseIterable, Hashable {
    case tcp
    case tcp6
    case udp
    case udp6
}

public enum SocketState: String, Sendable, Codable, CaseIterable, Hashable {
    case listen
    case established
    case synSent
    case synReceived
    case finWait1
    case finWait2
    case timeWait
    case closeWait
    case lastAck
    case closing
    case closed
    case unknown
}

public struct ConnectionItem: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let pid: Int32
    public let processName: String
    public let protocolKind: SocketProtocol
    public let state: SocketState
    public let localAddress: String
    public let localPort: UInt16
    public let remoteAddress: String
    public let remotePort: UInt16
    public let fd: Int32

    public init(
        id: String? = nil,
        pid: Int32,
        processName: String,
        protocolKind: SocketProtocol,
        state: SocketState = .unknown,
        localAddress: String,
        localPort: UInt16,
        remoteAddress: String = "",
        remotePort: UInt16 = 0,
        fd: Int32 = -1
    ) {
        self.id = id ?? "\(pid):\(fd):\(protocolKind.rawValue):\(localAddress):\(localPort)->\(remoteAddress):\(remotePort)"
        self.pid = pid
        self.processName = processName
        self.protocolKind = protocolKind
        self.state = state
        self.localAddress = localAddress
        self.localPort = localPort
        self.remoteAddress = remoteAddress
        self.remotePort = remotePort
        self.fd = fd
    }
}

public enum ServiceDomain: String, Sendable, Codable, CaseIterable, Hashable {
    case userAgent
    case globalAgent
    case systemAgent
    case systemDaemon
}

public enum ServiceStatus: String, Sendable, Codable, CaseIterable, Hashable {
    case running
    case stopped
    case error
    case disabled
    case unknown
}

public struct ServiceItem: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let domain: ServiceDomain
    public let status: ServiceStatus
    public let pid: Int32?
    public let lastExitStatus: Int32?
    public let programPath: String?
    public let plistPath: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let isAppleSystem: Bool

    public init(
        id: String? = nil,
        label: String,
        domain: ServiceDomain,
        status: ServiceStatus = .unknown,
        pid: Int32? = nil,
        lastExitStatus: Int32? = nil,
        programPath: String? = nil,
        plistPath: String? = nil,
        runAtLoad: Bool = false,
        keepAlive: Bool = false,
        isAppleSystem: Bool = false
    ) {
        self.id = id ?? "\(domain.rawValue):\(label)"
        self.label = label
        self.domain = domain
        self.status = status
        self.pid = pid
        self.lastExitStatus = lastExitStatus
        self.programPath = programPath
        self.plistPath = plistPath
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.isAppleSystem = isAppleSystem
    }
}

public enum StartupLocation: String, Sendable, Codable, CaseIterable, Hashable {
    case loginItem
    case userLaunchAgent
    case globalLaunchAgent
    case globalLaunchDaemon
    case cronJob
    case shellProfile
}

public struct StartupItem: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let location: StartupLocation
    public let executablePath: String?
    public let plistOrSourcePath: String?
    public let isEnabled: Bool
    public let vendor: String?
    public let isRunning: Bool
    public let pid: Int32?

    public init(
        id: String? = nil,
        name: String,
        location: StartupLocation,
        executablePath: String? = nil,
        plistOrSourcePath: String? = nil,
        isEnabled: Bool = true,
        vendor: String? = nil,
        isRunning: Bool = false,
        pid: Int32? = nil
    ) {
        self.id = id ?? "\(location.rawValue):\(plistOrSourcePath ?? name)"
        self.name = name
        self.location = location
        self.executablePath = executablePath
        self.plistOrSourcePath = plistOrSourcePath
        self.isEnabled = isEnabled
        self.vendor = vendor
        self.isRunning = isRunning
        self.pid = pid
    }
}

public struct FileLockEntry: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let pid: Int32
    public let processName: String
    public let bundleId: String?
    public let fd: Int32
    public let filePath: String
    public let accessMode: String?

    public init(
        id: String? = nil,
        pid: Int32,
        processName: String,
        bundleId: String? = nil,
        fd: Int32,
        filePath: String,
        accessMode: String? = nil
    ) {
        self.id = id ?? "\(pid):\(fd):\(filePath)"
        self.pid = pid
        self.processName = processName
        self.bundleId = bundleId
        self.fd = fd
        self.filePath = filePath
        self.accessMode = accessMode
    }
}
