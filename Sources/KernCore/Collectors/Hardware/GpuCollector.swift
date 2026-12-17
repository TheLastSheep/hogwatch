import Foundation
import IOKit

public final class GpuCollector: Sendable {
    public init() {}

    public func sample(thermals: [ThermalSensorReading] = []) -> [GpuSnapshot] {
        var results = collectMatching(className: "AGXAccelerator", isAGX: true, thermals: thermals)
        if results.isEmpty {
            results = collectMatching(className: "IOAccelerator", isAGX: false, thermals: thermals)
        }
        return results
    }

    private func collectMatching(
        className: String,
        isAGX: Bool,
        thermals: [ThermalSensorReading]
    ) -> [GpuSnapshot] {
        var gpus: [GpuSnapshot] = []
        var index = 0

        IORegistryHelper.matchingServices(className: className) { service in
            guard let props = IORegistryHelper.properties(for: service) else { return }
            let perfStats = props["PerformanceStatistics"] as? [String: Any] ?? [:]

            let rawModel = IORegistryHelper.stringValue(props["model"])
                ?? IORegistryHelper.stringValue(props["IOClass"])
                ?? "Apple GPU"
            let vendor = resolveVendor(props: props, model: rawModel, isAGX: isAGX)
            let coreCount = IORegistryHelper.intValue(props["gpu-core-count"])
                ?? IORegistryHelper.intValue(props["gpu-cores"])

            let deviceUtil = readUtilization(perfStats["Device Utilization %"])
                ?? readUtilization(perfStats["GPU Activity(%)"])
                ?? 0.0
            let rendererUtil = readUtilization(perfStats["Renderer Utilization %"])
            let tilerUtil = readUtilization(perfStats["Tiler Utilization %"])

            let vramUsed = IORegistryHelper.uint64Value(perfStats["In use system memory"])
                ?? IORegistryHelper.uint64Value(perfStats["In use system memory (driver)"])
                ?? IORegistryHelper.uint64Value(perfStats["vramUsedBytes"])
            let vramTotal = resolveVramTotal(props: props, perfStats: perfStats)

            let metalFamily = IORegistryHelper.stringValue(props["MetalPluginName"])
                ?? IORegistryHelper.stringValue(props["MetalPluginClassName"])

            let isIntegrated = isAGX
                || vendor == "Apple"
                || (vendor == "Intel" && props["VRAM,totalMB"] == nil)

            let gpuTemp = pickGpuTemperature(from: thermals)

            gpus.append(
                GpuSnapshot(
                    id: "gpu-\(index)",
                    name: rawModel,
                    vendor: vendor,
                    coreCount: coreCount,
                    utilizationPercent: deviceUtil,
                    rendererPercent: rendererUtil,
                    tilerPercent: tilerUtil,
                    vramUsedBytes: vramUsed,
                    vramTotalBytes: vramTotal,
                    temperatureCelsius: gpuTemp,
                    powerWatts: nil,
                    isIntegrated: isIntegrated,
                    metalFamily: metalFamily
                )
            )
            index += 1
        }

        return gpus
    }

    private func readUtilization(_ raw: Any?) -> Double? {
        guard let value = IORegistryHelper.doubleValue(raw) else { return nil }
        return min(100.0, max(0.0, value))
    }

    private func resolveVramTotal(props: [String: Any], perfStats: [String: Any]) -> UInt64? {
        if let vramMB = IORegistryHelper.uint64Value(props["VRAM,totalMB"]), vramMB > 0 {
            return vramMB * 1024 * 1024
        }
        if let allocSys = IORegistryHelper.uint64Value(perfStats["Alloc system memory"]), allocSys > 0 {
            return allocSys
        }
        return nil
    }

    private func resolveVendor(props: [String: Any], model: String, isAGX: Bool) -> String {
        if let vendorData = props["vendor-id"] as? Data, vendorData.count >= 4 {
            let vendorId = vendorData.withUnsafeBytes {
                UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))
            }
            switch vendorId {
            case 0x106B: return "Apple"
            case 0x1002: return "AMD"
            case 0x8086: return "Intel"
            case 0x10DE: return "NVIDIA"
            default: break
            }
        }
        let lower = model.lowercased()
        if isAGX || lower.contains("apple") { return "Apple" }
        if lower.contains("amd") || lower.contains("radeon") { return "AMD" }
        if lower.contains("intel") { return "Intel" }
        if lower.contains("nvidia") { return "NVIDIA" }
        return "Unknown"
    }

    private func pickGpuTemperature(from thermals: [ThermalSensorReading]) -> Double? {
        let gpuTemps = thermals.compactMap { sensor -> Double? in
            let lower = sensor.name.lowercased()
            if sensor.category == "GPU" || lower.contains("gpu") || lower.contains("agx") {
                return sensor.celsius
            }
            return nil
        }
        return gpuTemps.max()
    }
}
