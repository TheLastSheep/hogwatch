import Foundation

public struct McpPrivacyRedactor: Sendable {
    public let homeDirectory: String

    public init(homeDirectory: String = NSHomeDirectory()) {
        if homeDirectory.count > 1 && homeDirectory.hasSuffix("/") {
            self.homeDirectory = String(homeDirectory.dropLast())
        } else {
            self.homeDirectory = homeDirectory
        }
    }

    public func redactPath(_ path: String) -> String {
        guard !path.isEmpty else { return path }

        var result = path
        if !homeDirectory.isEmpty {
            if result.compare(homeDirectory, options: .caseInsensitive) == .orderedSame {
                return "~"
            }
            result = result.replacingOccurrences(of: homeDirectory + "/", with: "~/", options: .caseInsensitive)
        }

        // Replace any remaining /Users/<other> segments case-insensitively with /Users/<user>
        result = Self.replaceOtherUserHomeSegments(in: result)
        return result
    }

    public func redactOptionalPath(_ path: String?) -> String? {
        path.map { redactPath($0) }
    }

    private static func replaceOtherUserHomeSegments(in input: String) -> String {
        let marker = "/Users/"
        var output = ""
        var index = input.startIndex

        while index < input.endIndex {
            if let range = input.range(of: marker, options: .caseInsensitive, range: index..<input.endIndex) {
                output.append(contentsOf: input[index..<range.lowerBound])
                output.append(marker)
                let afterMarker = range.upperBound
                if afterMarker < input.endIndex {
                    let nextSlash = input[afterMarker...].firstIndex(of: "/") ?? input.endIndex
                    let username = input[afterMarker..<nextSlash]
                    if !username.isEmpty {
                        output.append("<user>")
                    }
                    index = nextSlash
                } else {
                    index = afterMarker
                }
            } else {
                output.append(contentsOf: input[index..<input.endIndex])
                break
            }
        }
        return output
    }
}

public struct RedactedProcessSummary: Sendable, Codable, Equatable {
    public let pid: Int32
    public let ppid: Int32
    public let name: String
    public let displayName: String
    public let bundleId: String?
    public let executablePath: String?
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
    public let statusBadge: String?
    public let leakSuspected: Bool
    public let leakReason: String?

    public init(from item: ProcessInfoItem, redactor: McpPrivacyRedactor) {
        self.pid = item.pid
        self.ppid = item.ppid
        self.name = item.name
        self.displayName = item.displayName
        self.bundleId = item.bundleId
        self.executablePath = redactor.redactOptionalPath(item.executablePath)
        self.category = item.category
        self.cpuPercent = item.cpuPercent
        self.cpuUserSeconds = item.cpuUserSeconds
        self.cpuSystemSeconds = item.cpuSystemSeconds
        self.memoryBytes = item.memoryBytes
        self.diskReadBytesPerSec = item.diskReadBytesPerSec
        self.diskWriteBytesPerSec = item.diskWriteBytesPerSec
        self.networkBytesPerSec = item.networkBytesPerSec
        self.gpuPercent = item.gpuPercent
        self.threads = item.threads
        self.openFds = item.openFds
        self.nice = item.nice
        self.isEfficiencyMode = item.isEfficiencyMode
        self.isSuspended = item.isSuspended
        self.isTranslated = item.isTranslated
        self.startTime = item.startTime
        self.statusBadge = item.statusBadge
        self.leakSuspected = item.leakSuspected
        self.leakReason = item.leakReason
    }
}

public struct RedactedServiceItem: Sendable, Codable, Equatable {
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

    public init(from item: ServiceItem, redactor: McpPrivacyRedactor) {
        self.label = item.label
        self.domain = item.domain
        self.status = item.status
        self.pid = item.pid
        self.lastExitStatus = item.lastExitStatus
        self.programPath = redactor.redactOptionalPath(item.programPath)
        self.plistPath = redactor.redactOptionalPath(item.plistPath)
        self.runAtLoad = item.runAtLoad
        self.keepAlive = item.keepAlive
        self.isAppleSystem = item.isAppleSystem
    }
}

public struct RedactedStartupItem: Sendable, Codable, Equatable {
    public let name: String
    public let location: StartupLocation
    public let executablePath: String?
    public let plistOrSourcePath: String?
    public let isEnabled: Bool
    public let vendor: String?
    public let isRunning: Bool
    public let pid: Int32?

    public init(from item: StartupItem, redactor: McpPrivacyRedactor) {
        self.name = item.name
        self.location = item.location
        self.executablePath = redactor.redactOptionalPath(item.executablePath)
        self.plistOrSourcePath = redactor.redactOptionalPath(item.plistOrSourcePath)
        self.isEnabled = item.isEnabled
        self.vendor = item.vendor
        self.isRunning = item.isRunning
        self.pid = item.pid
    }
}

public struct RedactedOverviewPayload: Sendable, Codable {
    public struct HostOverview: Sendable, Codable {
        public let modelName: String
        public let modelIdentifier: String
        public let chipName: String
        public let architecture: String
        public let osName: String
        public let osVersion: String
        public let osBuild: String
        public let kernelVersion: String
        public let physicalCores: Int
        public let logicalCores: Int
        public let pCoreCount: Int
        public let eCoreCount: Int
        public let totalMemoryBytes: UInt64
    }

    public struct VolumeOverview: Sendable, Codable {
        public let name: String
        public let mountPoint: String
        public let fileSystem: String
        public let totalBytes: UInt64
        public let usedBytes: UInt64
        public let availableBytes: UInt64
        public let isBootVolume: Bool
    }

    public struct DiskOverview: Sendable, Codable {
        public let bsdName: String
        public let model: String
        public let mediaType: String
        public let capacityBytes: UInt64
        public let readBytesPerSec: UInt64
        public let writeBytesPerSec: UInt64
        public let temperatureCelsius: Double?
        public let smartStatus: SmartHealthStatus
        public let healthPercent: Int?
        public let volumes: [VolumeOverview]
    }

    public struct NetworkOverview: Sendable, Codable {
        public let bsdName: String
        public let displayName: String
        public let interfaceType: String
        public let isUp: Bool
        public let isPrimary: Bool
        public let rxBytesPerSec: UInt64
        public let txBytesPerSec: UInt64
        public let linkSpeedMbps: Int?
    }

    public let timestamp: Date
    public let uptimeSeconds: TimeInterval
    public let cpu: CpuSnapshot
    public let memory: MemorySnapshot
    public let disks: [DiskOverview]
    public let networks: [NetworkOverview]
    public let gpus: [GpuSnapshot]
    public let battery: BatterySnapshot?
    public let thermals: [ThermalSensorReading]
    public let processCount: Int
    public let totalThreads: Int
    public let totalOpenFds: Int
    public let hostSpecs: HostOverview

    public init(from snap: SystemSnapshot, redactor: McpPrivacyRedactor) {
        self.timestamp = snap.timestamp
        self.uptimeSeconds = snap.uptimeSeconds
        self.cpu = snap.cpu
        self.memory = snap.memory
        self.disks = snap.disks.map { disk in
            DiskOverview(
                bsdName: disk.bsdName,
                model: disk.model,
                mediaType: disk.mediaType,
                capacityBytes: disk.capacityBytes,
                readBytesPerSec: disk.readBytesPerSec,
                writeBytesPerSec: disk.writeBytesPerSec,
                temperatureCelsius: disk.temperatureCelsius,
                smartStatus: disk.smartStatus,
                healthPercent: disk.healthPercent,
                volumes: disk.volumes.map { vol in
                    VolumeOverview(
                        name: vol.name,
                        mountPoint: redactor.redactPath(vol.mountPoint),
                        fileSystem: vol.fileSystem,
                        totalBytes: vol.totalBytes,
                        usedBytes: vol.usedBytes,
                        availableBytes: vol.availableBytes,
                        isBootVolume: vol.isBootVolume
                    )
                }
            )
        }
        self.networks = snap.networks.map { net in
            NetworkOverview(
                bsdName: net.bsdName,
                displayName: net.displayName,
                interfaceType: net.interfaceType,
                isUp: net.isUp,
                isPrimary: net.isPrimary,
                rxBytesPerSec: net.rxBytesPerSec,
                txBytesPerSec: net.txBytesPerSec,
                linkSpeedMbps: net.linkSpeedMbps
            )
        }
        self.gpus = snap.gpus
        self.battery = snap.battery
        self.thermals = snap.thermals
        self.processCount = snap.processes.count
        self.totalThreads = snap.totalThreads
        self.totalOpenFds = snap.totalOpenFds
        self.hostSpecs = HostOverview(
            modelName: snap.hostSpecs.modelName,
            modelIdentifier: snap.hostSpecs.modelIdentifier,
            chipName: snap.hostSpecs.chipName,
            architecture: snap.hostSpecs.architecture,
            osName: snap.hostSpecs.osName,
            osVersion: snap.hostSpecs.osVersion,
            osBuild: snap.hostSpecs.osBuild,
            kernelVersion: snap.hostSpecs.kernelVersion,
            physicalCores: snap.hostSpecs.physicalCores,
            logicalCores: snap.hostSpecs.logicalCores,
            pCoreCount: snap.hostSpecs.pCoreCount,
            eCoreCount: snap.hostSpecs.eCoreCount,
            totalMemoryBytes: snap.hostSpecs.totalMemoryBytes
        )
    }
}
