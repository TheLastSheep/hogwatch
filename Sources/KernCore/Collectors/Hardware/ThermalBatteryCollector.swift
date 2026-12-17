import Foundation
import IOKit
import CKernDarwin

public final class ThermalBatteryCollector: Sendable {
    public init() {}

    public func sampleThermals() -> [ThermalSensorReading] {
        Self.readThermalSensors()
    }

    public func sampleBattery(thermals: [ThermalSensorReading]? = nil) -> BatterySnapshot? {
        let resolvedThermals = thermals ?? Self.readThermalSensors()
        return readBattery(thermals: resolvedThermals).battery
    }

    func sample() -> (
        thermals: [ThermalSensorReading],
        battery: BatterySnapshot?,
        systemLoadWatts: Double?
    ) {
        let thermals = Self.readThermalSensors()
        let batteryResult = readBattery(thermals: thermals)
        return (thermals, batteryResult.battery, batteryResult.systemLoadWatts)
    }

    static func readThermalSensors() -> [ThermalSensorReading] {
        let capacity = 128
        var buffer = [KdThermalSensor](repeating: KdThermalSensor(), count: capacity)
        let count = Int(kd_hid_thermal_sensors(&buffer, Int32(capacity)))
        guard count > 0 else { return [] }

        var seenIds: [String: Int] = [:]
        var readings: [ThermalSensorReading] = []
        readings.reserveCapacity(count)

        for index in 0..<min(count, buffer.count) {
            var rawSensor = buffer[index]
            let celsius = rawSensor.celsius
            guard celsius.isFinite, celsius >= -20.0, celsius <= 140.0 else { continue }

            let name = withUnsafePointer(to: &rawSensor.name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: 128) { cStr in
                    String(cString: cStr).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            let displayName = name.isEmpty ? "Thermal Sensor \(index + 1)" : name
            let occurrence = seenIds[displayName, default: 0]
            seenIds[displayName] = occurrence + 1
            let uniqueId = occurrence == 0 ? displayName : "\(displayName)#\(occurrence)"

            readings.append(
                ThermalSensorReading(
                    id: uniqueId,
                    name: displayName,
                    category: categorizeSensor(displayName),
                    celsius: celsius
                )
            )
        }

        return readings.sorted { lhs, rhs in
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            return lhs.name < rhs.name
        }
    }

    private func readBattery(
        thermals: [ThermalSensorReading]
    ) -> (battery: BatterySnapshot?, systemLoadWatts: Double?) {
        var props: [String: Any]?
        IORegistryHelper.matchingServices(className: "AppleSmartBattery") { service in
            if props == nil {
                props = IORegistryHelper.properties(for: service)
            }
        }
        guard let props else { return (nil, nil) }

        let telemetry = props["PowerTelemetryData"] as? [String: Any] ?? [:]
        let systemLoadWatts = signedMilliwattsToWatts(telemetry["SystemLoad"])

        let isInstalled = IORegistryHelper.boolValue(props["BatteryInstalled"]) ?? true
        guard isInstalled else { return (nil, systemLoadWatts) }

        let batteryData = props["BatteryData"] as? [String: Any] ?? [:]
        let adapterDetails = props["AdapterDetails"] as? [String: Any] ?? [:]

        let isCharging = IORegistryHelper.boolValue(props["IsCharging"]) ?? false
        let isPluggedIn = IORegistryHelper.boolValue(props["ExternalConnected"]) ?? false
        let isFullyCharged = IORegistryHelper.boolValue(props["FullyCharged"]) ?? false

        let rawCurrent = IORegistryHelper.intValue(props["CurrentCapacity"]) ?? 0
        let rawMax = IORegistryHelper.intValue(props["MaxCapacity"]) ?? 100
        let chargePercent = rawMax > 0
            ? min(100.0, max(0.0, (Double(rawCurrent) / Double(rawMax)) * 100.0))
            : 0.0

        let designMah = IORegistryHelper.intValue(props["DesignCapacity"])
            ?? IORegistryHelper.intValue(batteryData["DesignCapacity"])
        let fullChargeMah = IORegistryHelper.intValue(props["AppleRawMaxCapacity"])
            ?? IORegistryHelper.intValue(batteryData["FullChargeCapacity"])
            ?? IORegistryHelper.intValue(props["NominalChargeCapacity"])
            ?? IORegistryHelper.intValue(batteryData["NominalChargeCapacity"])
            ?? (rawMax > 100 ? rawMax : nil)
        let nominalMah = IORegistryHelper.intValue(props["NominalChargeCapacity"])
            ?? IORegistryHelper.intValue(batteryData["NominalChargeCapacity"])
            ?? fullChargeMah
        let currentMah = IORegistryHelper.intValue(props["AppleRawCurrentCapacity"])
            ?? IORegistryHelper.intValue(batteryData["RemainingCapacity"])
            ?? (rawMax > 100 ? rawCurrent : nil)

        var healthPercent: Double?
        if let design = designMah, design > 0, let cap = nominalMah ?? fullChargeMah, cap > 0 {
            healthPercent = min(100.0, max(0.0, (Double(cap) / Double(design)) * 100.0))
        }

        let cycleCount = IORegistryHelper.intValue(props["CycleCount"])
        let voltageMv = IORegistryHelper.intValue(props["Voltage"])
            ?? IORegistryHelper.intValue(props["AppleRawBatteryVoltage"])
        let amperageMa = signedInt(props["Amperage"] ?? props["InstantAmperage"])

        var batteryWatts = signedMilliwattsToWatts(telemetry["BatteryPower"])
            ?? signedMilliwattsToWatts(batteryData["BatteryPower"])
        if batteryWatts == nil, let mv = voltageMv, let ma = amperageMa {
            batteryWatts = (Double(mv) * Double(ma)) / 1_000_000.0
        }

        let adapterWatts = IORegistryHelper.intValue(adapterDetails["Watts"]).flatMap { $0 > 0 ? $0 : nil }
        let timeRemainingRaw = IORegistryHelper.intValue(props["TimeRemaining"])
            ?? IORegistryHelper.intValue(props["AvgTimeToEmpty"])
        let timeRemaining = timeRemainingRaw.flatMap { ($0 >= 0 && $0 < 65535) ? $0 : nil }

        let temperature = resolveBatteryTemp(props: props, thermals: thermals)
        let condition = resolveCondition(props: props, healthPercent: healthPercent)

        let snapshot = BatterySnapshot(
            isPresent: true,
            isCharging: isCharging,
            isPluggedIn: isPluggedIn,
            isFullyCharged: isFullyCharged,
            chargePercent: chargePercent,
            healthPercent: healthPercent,
            cycleCount: cycleCount,
            designCapacityMah: designMah,
            maxCapacityMah: fullChargeMah,
            currentCapacityMah: currentMah,
            voltageMv: voltageMv,
            amperageMa: amperageMa,
            powerWatts: batteryWatts,
            temperatureCelsius: temperature,
            timeRemainingMinutes: timeRemaining,
            adapterWatts: adapterWatts,
            condition: condition
        )
        return (snapshot, systemLoadWatts)
    }

    private func signedInt(_ raw: Any?) -> Int? {
        guard let val = IORegistryHelper.int64Value(raw) else { return nil }
        return Int(clamping: val)
    }

    private func signedMilliwattsToWatts(_ raw: Any?) -> Double? {
        guard let mw = IORegistryHelper.int64Value(raw) else { return nil }
        return Double(mw) / 1000.0
    }

    private func resolveBatteryTemp(props: [String: Any], thermals: [ThermalSensorReading]) -> Double? {
        if let rawTemp = IORegistryHelper.intValue(props["Temperature"]), rawTemp > 0 {
            if rawTemp > 2000 {
                return (Double(rawTemp) / 10.0) - 273.15
            }
            if rawTemp > 100 {
                return Double(rawTemp) / 100.0
            }
            return Double(rawTemp)
        }
        return thermals.first(where: { $0.category == "Battery" })?.celsius
    }

    private func resolveCondition(props: [String: Any], healthPercent: Double?) -> String {
        if let fail = IORegistryHelper.intValue(props["PermanentFailureStatus"]), fail != 0 {
            return "Service Recommended"
        }
        if let explicit = IORegistryHelper.stringValue(props["BatteryHealth"]) {
            return explicit
        }
        if let health = healthPercent, health < 80.0 {
            return "Service Recommended"
        }
        return "Normal"
    }

    private static func categorizeSensor(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("nand") || lower.contains("ssd") || lower.contains("nvme") {
            return "Storage"
        }
        if lower.contains("battery") || lower.contains("gas gauge") || lower.contains("charger") {
            return "Battery"
        }
        if lower.contains("gpu") || lower.contains("agx") {
            return "GPU"
        }
        if lower.contains("tdie") || lower.contains("cpu") || lower.contains("pacc")
            || lower.contains("eacc") || lower.contains("soc") {
            return "CPU"
        }
        if lower.contains("dram") || lower.contains("mem") {
            return "Memory"
        }
        return "System"
    }
}
