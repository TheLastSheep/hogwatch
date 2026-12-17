import Foundation

public struct SystemSnapshot: Sendable, Codable, Equatable {
    public let timestamp: Date
    public let uptimeSeconds: TimeInterval
    public let cpu: CpuSnapshot
    public let memory: MemorySnapshot
    public let disks: [DiskSnapshot]
    public let networks: [NetworkInterfaceSnapshot]
    public let gpus: [GpuSnapshot]
    public let battery: BatterySnapshot?
    public let thermals: [ThermalSensorReading]
    public let processes: [ProcessInfoItem]
    public let totalThreads: Int
    public let totalOpenFds: Int
    public let isElevated: Bool
    public let hostSpecs: HostSpecs

    public static let empty = SystemSnapshot()

    public init(
        timestamp: Date = Date(),
        uptimeSeconds: TimeInterval = 0,
        cpu: CpuSnapshot = .empty,
        memory: MemorySnapshot = .empty,
        disks: [DiskSnapshot] = [],
        networks: [NetworkInterfaceSnapshot] = [],
        gpus: [GpuSnapshot] = [],
        battery: BatterySnapshot? = nil,
        thermals: [ThermalSensorReading] = [],
        processes: [ProcessInfoItem] = [],
        totalThreads: Int = 0,
        totalOpenFds: Int = 0,
        isElevated: Bool = false,
        hostSpecs: HostSpecs = .empty
    ) {
        self.timestamp = timestamp
        self.uptimeSeconds = uptimeSeconds
        self.cpu = cpu
        self.memory = memory
        self.disks = disks
        self.networks = networks
        self.gpus = gpus
        self.battery = battery
        self.thermals = thermals
        self.processes = processes
        self.totalThreads = totalThreads
        self.totalOpenFds = totalOpenFds
        self.isElevated = isElevated
        self.hostSpecs = hostSpecs
    }
}
