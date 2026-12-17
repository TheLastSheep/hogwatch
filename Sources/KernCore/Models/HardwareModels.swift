import Foundation

public struct CoreLoadItem: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: Int
    public let index: Int
    public let isPerformanceCore: Bool
    public let percent: Double

    public init(id: Int? = nil, index: Int, isPerformanceCore: Bool, percent: Double) {
        self.id = id ?? index
        self.index = index
        self.isPerformanceCore = isPerformanceCore
        self.percent = percent
    }
}

public struct CpuSnapshot: Sendable, Codable, Equatable {
    public let totalPercent: Double
    public let userPercent: Double
    public let systemPercent: Double
    public let idlePercent: Double
    public let frequencyGHz: Double?
    public let isFrequencyEstimated: Bool
    public let packageWatts: Double?
    public let temperatureCelsius: Double?
    public let pCoreCount: Int
    public let eCoreCount: Int
    public let coreLoads: [CoreLoadItem]

    public static let empty = CpuSnapshot()

    public init(
        totalPercent: Double = 0,
        userPercent: Double = 0,
        systemPercent: Double = 0,
        idlePercent: Double = 100,
        frequencyGHz: Double? = nil,
        isFrequencyEstimated: Bool = false,
        packageWatts: Double? = nil,
        temperatureCelsius: Double? = nil,
        pCoreCount: Int = 0,
        eCoreCount: Int = 0,
        coreLoads: [CoreLoadItem] = []
    ) {
        self.totalPercent = totalPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
        self.idlePercent = idlePercent
        self.frequencyGHz = frequencyGHz
        self.isFrequencyEstimated = isFrequencyEstimated
        self.packageWatts = packageWatts
        self.temperatureCelsius = temperatureCelsius
        self.pCoreCount = pCoreCount
        self.eCoreCount = eCoreCount
        self.coreLoads = coreLoads
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.totalPercent = try c.decode(Double.self, forKey: .totalPercent)
        self.userPercent = try c.decode(Double.self, forKey: .userPercent)
        self.systemPercent = try c.decode(Double.self, forKey: .systemPercent)
        self.idlePercent = try c.decode(Double.self, forKey: .idlePercent)
        self.frequencyGHz = try c.decodeIfPresent(Double.self, forKey: .frequencyGHz)
        self.isFrequencyEstimated = try c.decodeIfPresent(Bool.self, forKey: .isFrequencyEstimated) ?? false
        self.packageWatts = try c.decodeIfPresent(Double.self, forKey: .packageWatts)
        self.temperatureCelsius = try c.decodeIfPresent(Double.self, forKey: .temperatureCelsius)
        self.pCoreCount = try c.decode(Int.self, forKey: .pCoreCount)
        self.eCoreCount = try c.decode(Int.self, forKey: .eCoreCount)
        self.coreLoads = try c.decode([CoreLoadItem].self, forKey: .coreLoads)
    }
}

public enum MemoryPressureLevel: String, Sendable, Codable, CaseIterable, Hashable {
    case normal
    case warning
    case critical
}

public struct MemorySnapshot: Sendable, Codable, Equatable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let activeBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let compressedSavingsBytes: UInt64
    public let modifiedBytes: UInt64
    public let cachedBytes: UInt64
    public let freeBytes: UInt64
    public let swapUsedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let pressureLevel: MemoryPressureLevel

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return (Double(usedBytes) / Double(totalBytes)) * 100.0
    }

    public static let empty = MemorySnapshot()

    public init(
        totalBytes: UInt64 = 0,
        usedBytes: UInt64 = 0,
        activeBytes: UInt64 = 0,
        wiredBytes: UInt64 = 0,
        compressedBytes: UInt64 = 0,
        compressedSavingsBytes: UInt64 = 0,
        modifiedBytes: UInt64 = 0,
        cachedBytes: UInt64 = 0,
        freeBytes: UInt64 = 0,
        swapUsedBytes: UInt64 = 0,
        swapTotalBytes: UInt64 = 0,
        pressureLevel: MemoryPressureLevel = .normal
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.activeBytes = activeBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.compressedSavingsBytes = compressedSavingsBytes
        self.modifiedBytes = modifiedBytes
        self.cachedBytes = cachedBytes
        self.freeBytes = freeBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressureLevel = pressureLevel
    }
}

public struct DiskVolumeInfo: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let mountPoint: String
    public let fileSystem: String
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let availableBytes: UInt64
    public let isInternal: Bool
    public let isRemovable: Bool
    public let isBootVolume: Bool

    public init(
        id: String? = nil,
        name: String,
        mountPoint: String,
        fileSystem: String = "apfs",
        totalBytes: UInt64 = 0,
        usedBytes: UInt64 = 0,
        availableBytes: UInt64 = 0,
        isInternal: Bool = true,
        isRemovable: Bool = false,
        isBootVolume: Bool = false
    ) {
        self.id = id ?? mountPoint
        self.name = name
        self.mountPoint = mountPoint
        self.fileSystem = fileSystem
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.availableBytes = availableBytes
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isBootVolume = isBootVolume
    }
}

public enum SmartHealthStatus: String, Sendable, Codable, CaseIterable, Hashable {
    case verified
    case warning
    case failing
    case unknown
}

public struct DiskSnapshot: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let bsdName: String
    public let model: String
    public let revision: String?
    public let mediaType: String
    public let capacityBytes: UInt64
    public let trimSupported: Bool
    public let readBytesPerSec: UInt64
    public let writeBytesPerSec: UInt64
    public let readIops: Double
    public let writeIops: Double
    public let activePercent: Double
    public let avgLatencyMs: Double?
    public let temperatureCelsius: Double?
    public let smartStatus: SmartHealthStatus
    public let healthPercent: Int?
    public let powerOnHours: Int?
    public let dataReadBytes: UInt64?
    public let dataWrittenBytes: UInt64?
    public let unsafeShutdowns: Int?
    public let mediaErrors: Int?
    public let volumes: [DiskVolumeInfo]

    public init(
        id: String? = nil,
        bsdName: String,
        model: String,
        revision: String? = nil,
        mediaType: String = "NVMe SSD",
        capacityBytes: UInt64 = 0,
        trimSupported: Bool = true,
        readBytesPerSec: UInt64 = 0,
        writeBytesPerSec: UInt64 = 0,
        readIops: Double = 0,
        writeIops: Double = 0,
        activePercent: Double = 0,
        avgLatencyMs: Double? = nil,
        temperatureCelsius: Double? = nil,
        smartStatus: SmartHealthStatus = .unknown,
        healthPercent: Int? = nil,
        powerOnHours: Int? = nil,
        dataReadBytes: UInt64? = nil,
        dataWrittenBytes: UInt64? = nil,
        unsafeShutdowns: Int? = nil,
        mediaErrors: Int? = nil,
        volumes: [DiskVolumeInfo] = []
    ) {
        self.id = id ?? bsdName
        self.bsdName = bsdName
        self.model = model
        self.revision = revision
        self.mediaType = mediaType
        self.capacityBytes = capacityBytes
        self.trimSupported = trimSupported
        self.readBytesPerSec = readBytesPerSec
        self.writeBytesPerSec = writeBytesPerSec
        self.readIops = readIops
        self.writeIops = writeIops
        self.activePercent = activePercent
        self.avgLatencyMs = avgLatencyMs
        self.temperatureCelsius = temperatureCelsius
        self.smartStatus = smartStatus
        self.healthPercent = healthPercent
        self.powerOnHours = powerOnHours
        self.dataReadBytes = dataReadBytes
        self.dataWrittenBytes = dataWrittenBytes
        self.unsafeShutdowns = unsafeShutdowns
        self.mediaErrors = mediaErrors
        self.volumes = volumes
    }
}

public struct NetworkInterfaceSnapshot: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let bsdName: String
    public let displayName: String
    public let interfaceType: String
    public let isUp: Bool
    public let isPrimary: Bool
    public let rxBytesPerSec: UInt64
    public let txBytesPerSec: UInt64
    public let totalRxBytes: UInt64
    public let totalTxBytes: UInt64
    public let linkSpeedMbps: Int?
    public let ipv4Addresses: [String]
    public let ipv6Addresses: [String]
    public let macAddress: String?
    public let ssid: String?
    public let rssiDbm: Int?

    public init(
        id: String? = nil,
        bsdName: String,
        displayName: String,
        interfaceType: String = "Other",
        isUp: Bool = false,
        isPrimary: Bool = false,
        rxBytesPerSec: UInt64 = 0,
        txBytesPerSec: UInt64 = 0,
        totalRxBytes: UInt64 = 0,
        totalTxBytes: UInt64 = 0,
        linkSpeedMbps: Int? = nil,
        ipv4Addresses: [String] = [],
        ipv6Addresses: [String] = [],
        macAddress: String? = nil,
        ssid: String? = nil,
        rssiDbm: Int? = nil
    ) {
        self.id = id ?? bsdName
        self.bsdName = bsdName
        self.displayName = displayName
        self.interfaceType = interfaceType
        self.isUp = isUp
        self.isPrimary = isPrimary
        self.rxBytesPerSec = rxBytesPerSec
        self.txBytesPerSec = txBytesPerSec
        self.totalRxBytes = totalRxBytes
        self.totalTxBytes = totalTxBytes
        self.linkSpeedMbps = linkSpeedMbps
        self.ipv4Addresses = ipv4Addresses
        self.ipv6Addresses = ipv6Addresses
        self.macAddress = macAddress
        self.ssid = ssid
        self.rssiDbm = rssiDbm
    }
}

public struct GpuSnapshot: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public let name: String
    public let vendor: String
    public let coreCount: Int?
    public let utilizationPercent: Double
    public let rendererPercent: Double?
    public let tilerPercent: Double?
    public let vramUsedBytes: UInt64?
    public let vramTotalBytes: UInt64?
    public let temperatureCelsius: Double?
    public let powerWatts: Double?
    public let isIntegrated: Bool
    public let metalFamily: String?

    public init(
        id: String = "gpu-0",
        name: String,
        vendor: String = "Apple",
        coreCount: Int? = nil,
        utilizationPercent: Double = 0,
        rendererPercent: Double? = nil,
        tilerPercent: Double? = nil,
        vramUsedBytes: UInt64? = nil,
        vramTotalBytes: UInt64? = nil,
        temperatureCelsius: Double? = nil,
        powerWatts: Double? = nil,
        isIntegrated: Bool = true,
        metalFamily: String? = nil
    ) {
        self.id = id
        self.name = name
        self.vendor = vendor
        self.coreCount = coreCount
        self.utilizationPercent = utilizationPercent
        self.rendererPercent = rendererPercent
        self.tilerPercent = tilerPercent
        self.vramUsedBytes = vramUsedBytes
        self.vramTotalBytes = vramTotalBytes
        self.temperatureCelsius = temperatureCelsius
        self.powerWatts = powerWatts
        self.isIntegrated = isIntegrated
        self.metalFamily = metalFamily
    }
}

public struct BatterySnapshot: Sendable, Codable, Equatable {
    public let isPresent: Bool
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let isFullyCharged: Bool
    public let chargePercent: Double
    public let healthPercent: Double?
    public let cycleCount: Int?
    public let designCapacityMah: Int?
    public let maxCapacityMah: Int?
    public let currentCapacityMah: Int?
    public let voltageMv: Int?
    public let amperageMa: Int?
    public let powerWatts: Double?
    public let temperatureCelsius: Double?
    public let timeRemainingMinutes: Int?
    public let adapterWatts: Int?
    public let condition: String

    public init(
        isPresent: Bool = true,
        isCharging: Bool = false,
        isPluggedIn: Bool = false,
        isFullyCharged: Bool = false,
        chargePercent: Double = 0,
        healthPercent: Double? = nil,
        cycleCount: Int? = nil,
        designCapacityMah: Int? = nil,
        maxCapacityMah: Int? = nil,
        currentCapacityMah: Int? = nil,
        voltageMv: Int? = nil,
        amperageMa: Int? = nil,
        powerWatts: Double? = nil,
        temperatureCelsius: Double? = nil,
        timeRemainingMinutes: Int? = nil,
        adapterWatts: Int? = nil,
        condition: String = "Normal"
    ) {
        self.isPresent = isPresent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.isFullyCharged = isFullyCharged
        self.chargePercent = chargePercent
        self.healthPercent = healthPercent
        self.cycleCount = cycleCount
        self.designCapacityMah = designCapacityMah
        self.maxCapacityMah = maxCapacityMah
        self.currentCapacityMah = currentCapacityMah
        self.voltageMv = voltageMv
        self.amperageMa = amperageMa
        self.powerWatts = powerWatts
        self.temperatureCelsius = temperatureCelsius
        self.timeRemainingMinutes = timeRemainingMinutes
        self.adapterWatts = adapterWatts
        self.condition = condition
    }
}

public struct ThermalSensorReading: Identifiable, Sendable, Codable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let category: String
    public let celsius: Double

    public init(id: String? = nil, name: String, category: String = "System", celsius: Double) {
        self.id = id ?? name
        self.name = name
        self.category = category
        self.celsius = celsius
    }
}

public struct HostSpecs: Sendable, Codable, Equatable {
    public let hostname: String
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
    public let serialNumber: String?
    public let bootTime: Date?

    public static let empty = HostSpecs()

    public init(
        hostname: String = "Mac",
        modelName: String = "Mac",
        modelIdentifier: String = "Mac",
        chipName: String = "Apple Silicon",
        architecture: String = "arm64",
        osName: String = "macOS",
        osVersion: String = "",
        osBuild: String = "",
        kernelVersion: String = "",
        physicalCores: Int = 0,
        logicalCores: Int = 0,
        pCoreCount: Int = 0,
        eCoreCount: Int = 0,
        totalMemoryBytes: UInt64 = 0,
        serialNumber: String? = nil,
        bootTime: Date? = nil
    ) {
        self.hostname = hostname
        self.modelName = modelName
        self.modelIdentifier = modelIdentifier
        self.chipName = chipName
        self.architecture = architecture
        self.osName = osName
        self.osVersion = osVersion
        self.osBuild = osBuild
        self.kernelVersion = kernelVersion
        self.physicalCores = physicalCores
        self.logicalCores = logicalCores
        self.pCoreCount = pCoreCount
        self.eCoreCount = eCoreCount
        self.totalMemoryBytes = totalMemoryBytes
        self.serialNumber = serialNumber
        self.bootTime = bootTime
    }
}
