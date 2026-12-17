import Foundation
import IOKit

public final class HostSpecsCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var cachedSpecs: HostSpecs?
    private var cachedMemoryType: String?

    public init() {}

    public func collect() -> HostSpecs {
        lock.lock()
        if let cached = cachedSpecs {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let specs = buildHostSpecs()

        lock.lock()
        cachedSpecs = specs
        lock.unlock()
        return specs
    }

    public func memoryType() -> String? {
        lock.lock()
        if let cached = cachedMemoryType {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let resolved = readMemoryType()

        lock.lock()
        cachedMemoryType = resolved
        lock.unlock()
        return resolved
    }

    private func buildHostSpecs() -> HostSpecs {
        let hostname = SysctlReader.string("kern.hostname")
            ?? ProcessInfo.processInfo.hostName
        let modelIdentifier = SysctlReader.string("hw.model") ?? "Mac"
        let modelName = readProductModelName() ?? fallbackModelName(from: modelIdentifier)
        let chipName = SysctlReader.string("machdep.cpu.brand_string")
            ?? readSocName()
            ?? "Apple Silicon"
        let architecture = SysctlReader.string("hw.machine") ?? readUnameMachine() ?? "arm64"

        let osInfo = readOperatingSystemInfo()
        let kernelVersion = SysctlReader.string("kern.osrelease") ?? ""
        let osBuild = SysctlReader.string("kern.osversion") ?? ""

        let physicalCores = SysctlReader.int("hw.physicalcpu") ?? 0
        let logicalCores = SysctlReader.int("hw.logicalcpu") ?? physicalCores
        let topology = CpuCollector.detectCoreTopology(coreCount: logicalCores)
        let totalMemory = SysctlReader.uint64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory
        let serialNumber = readPlatformSerialNumber()
        let bootTime = SysctlReader.bootTime()

        return HostSpecs(
            hostname: hostname,
            modelName: modelName,
            modelIdentifier: modelIdentifier,
            chipName: chipName,
            architecture: architecture,
            osName: osInfo.name,
            osVersion: osInfo.version,
            osBuild: osBuild,
            kernelVersion: kernelVersion,
            physicalCores: physicalCores,
            logicalCores: logicalCores,
            pCoreCount: topology.pCores,
            eCoreCount: topology.eCores,
            totalMemoryBytes: totalMemory,
            serialNumber: serialNumber,
            bootTime: bootTime
        )
    }

    private func readProductModelName() -> String? {
        if let props = IORegistryHelper.properties(atPath: "IODeviceTree:/product") {
            if let name = IORegistryHelper.stringValue(props["product-name"]) {
                return name
            }
            if let desc = IORegistryHelper.stringValue(props["product-description"]) {
                return desc
            }
        }
        return nil
    }

    private func readSocName() -> String? {
        if let props = IORegistryHelper.properties(atPath: "IODeviceTree:/product") {
            return IORegistryHelper.stringValue(props["product-soc-name"])
        }
        return nil
    }

    private func readPlatformSerialNumber() -> String? {
        var serial: String?
        IORegistryHelper.matchingServices(className: "IOPlatformExpertDevice") { service in
            if serial == nil, let props = IORegistryHelper.properties(for: service) {
                serial = IORegistryHelper.stringValue(props["IOPlatformSerialNumber"])
            }
        }
        return serial
    }

    private func readMemoryType() -> String? {
        if let props = IORegistryHelper.properties(atPath: "IODeviceTree:/chosen"),
           let dramType = IORegistryHelper.stringValue(props["dram-type"]) {
            return dramType
        }
        let res = ProcessSubprocessRunner.runData(
            executablePath: "/usr/sbin/system_profiler",
            arguments: ["SPMemoryDataType", "-json"],
            timeout: 3.0,
            captureStderr: false
        )
        guard !res.timedOut, res.exitCode == 0,
              let json = try? JSONSerialization.jsonObject(with: res.stdout) as? [String: Any],
              let entries = json["SPMemoryDataType"] as? [[String: Any]] else {
            return nil
        }
        return entries.first?["dimm_type"] as? String
    }

    private func readOperatingSystemInfo() -> (name: String, version: String) {
        let sysVerPath = "/System/Library/CoreServices/SystemVersion.plist"
        if let dict = NSDictionary(contentsOfFile: sysVerPath) as? [String: Any] {
            let name = (dict["ProductName"] as? String) ?? "macOS"
            if let ver = dict["ProductVersion"] as? String, !ver.isEmpty {
                return (name, ver)
            }
        }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let versionStr = v.patchVersion > 0
            ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
            : "\(v.majorVersion).\(v.minorVersion)"
        return ("macOS", versionStr)
    }

    private func readUnameMachine() -> String? {
        var info = utsname()
        guard uname(&info) == 0 else { return nil }
        return withUnsafePointer(to: &info.machine) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
    }

    private func fallbackModelName(from identifier: String) -> String {
        let lower = identifier.lowercased()
        if lower.contains("macbookpro") { return "MacBook Pro" }
        if lower.contains("macbookair") { return "MacBook Air" }
        if lower.contains("macmini") { return "Mac mini" }
        if lower.contains("macstudio") { return "Mac Studio" }
        if lower.contains("macpro") { return "Mac Pro" }
        if lower.contains("imac") { return "iMac" }
        return identifier
    }
}
