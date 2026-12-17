import Combine
import Darwin
import Foundation

public enum SettingsStoreError: Error, LocalizedError, Sendable, Equatable {
    case fileTooLarge(Int)
    case unsupportedSchemaVersion(Int)
    case invalidFormat(String)

    public var errorDescription: String? {
        switch self {
        case .fileTooLarge(let bytes):
            return "Settings file exceeds the 4 MiB limit (\(bytes) bytes)."
        case .unsupportedSchemaVersion(let version):
            return "Unsupported settings schema version: \(version)."
        case .invalidFormat(let detail):
            return "Invalid settings JSON: \(detail)"
        }
    }
}

public struct ExportedDesktopHudConfig: Sendable, Codable, Equatable {
    public var enabled: Bool
    public var alwaysOnTop: Bool
    public var compactMode: Bool
    public var opacity: Double
    public var showCpu: Bool
    public var showMemory: Bool
    public var showDisk: Bool
    public var showNetwork: Bool
    public var showGpu: Bool
    public var showBattery: Bool
    public var showTempPower: Bool
    public var warningThreshold: Double
    public var criticalThreshold: Double

    public init(from config: DesktopHudConfig) {
        self.enabled = config.enabled
        self.alwaysOnTop = config.alwaysOnTop
        self.compactMode = config.compactMode
        self.opacity = config.opacity
        self.showCpu = config.showCpu
        self.showMemory = config.showMemory
        self.showDisk = config.showDisk
        self.showNetwork = config.showNetwork
        self.showGpu = config.showGpu
        self.showBattery = config.showBattery
        self.showTempPower = config.showTempPower
        self.warningThreshold = config.warningThreshold
        self.criticalThreshold = config.criticalThreshold
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DesktopHudConfig()
        self.enabled = try container.decode(Bool.self, forKey: .enabled)
        self.alwaysOnTop = try container.decode(Bool.self, forKey: .alwaysOnTop)
        self.compactMode = try container.decode(Bool.self, forKey: .compactMode)
        self.opacity = try container.decode(Double.self, forKey: .opacity)
        self.showCpu = try container.decode(Bool.self, forKey: .showCpu)
        self.showMemory = try container.decode(Bool.self, forKey: .showMemory)
        self.showDisk = try container.decode(Bool.self, forKey: .showDisk)
        self.showNetwork = try container.decode(Bool.self, forKey: .showNetwork)
        self.showGpu = try container.decode(Bool.self, forKey: .showGpu)
        self.showBattery = try container.decode(Bool.self, forKey: .showBattery)
        self.showTempPower = try container.decodeIfPresent(Bool.self, forKey: .showTempPower) ?? defaults.showTempPower
        self.warningThreshold = try container.decodeIfPresent(Double.self, forKey: .warningThreshold) ?? defaults.warningThreshold
        self.criticalThreshold = try container.decodeIfPresent(Double.self, forKey: .criticalThreshold) ?? defaults.criticalThreshold
    }
}

public struct ExportableSettings: Sendable, Codable, Equatable {
    public var language: AppLanguage
    public var themeMode: AppThemeMode
    public var themeStyle: AppThemeStyle
    public var navPosition: NavPosition
    public var overviewStripMode: OverviewStripMode
    public var sampleIntervalSeconds: Double
    public var backgroundSampleIntervalSeconds: Double
    public var byteUnitMode: ByteUnitMode
    public var netRateUnitMode: NetRateUnitMode
    public var temperatureFahrenheit: Bool
    public var trayStyle: TrayStyle
    public var trayClickMode: TrayClickMode
    public var showMenuBarExtra: Bool
    public var keepInMenuBarOnClose: Bool
    public var globalHotkeyEnabled: Bool
    public var historyEnabled: Bool
    public var historyRetentionDays: Int
    public var processRules: [ProcessRule]
    public var hiddenDevices: [String]
    public var deviceOrder: [String]
    public var desktopHud: ExportedDesktopHudConfig
    public var showKernelCpuOverlay: Bool
    public var compactProcessRows: Bool
    public var confirmProcessTermination: Bool

    public init(from settings: AppSettings) {
        self.language = settings.language
        self.themeMode = settings.themeMode
        self.themeStyle = settings.themeStyle
        self.navPosition = settings.navPosition
        self.overviewStripMode = settings.overviewStripMode
        self.sampleIntervalSeconds = settings.sampleIntervalSeconds
        self.backgroundSampleIntervalSeconds = settings.backgroundSampleIntervalSeconds
        self.byteUnitMode = settings.byteUnitMode
        self.netRateUnitMode = settings.netRateUnitMode
        self.temperatureFahrenheit = settings.temperatureFahrenheit
        self.trayStyle = settings.trayStyle
        self.trayClickMode = settings.trayClickMode
        self.showMenuBarExtra = settings.showMenuBarExtra
        self.keepInMenuBarOnClose = settings.keepInMenuBarOnClose
        self.globalHotkeyEnabled = settings.globalHotkeyEnabled
        self.historyEnabled = settings.historyEnabled
        self.historyRetentionDays = settings.historyRetentionDays
        self.processRules = settings.processRules
        self.hiddenDevices = settings.hiddenDevices
        self.deviceOrder = settings.deviceOrder
        self.desktopHud = ExportedDesktopHudConfig(from: settings.desktopHud)
        self.showKernelCpuOverlay = settings.showKernelCpuOverlay
        self.compactProcessRows = settings.compactProcessRows
        self.confirmProcessTermination = settings.confirmProcessTermination
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        self.language = try container.decode(AppLanguage.self, forKey: .language)
        self.themeMode = try container.decode(AppThemeMode.self, forKey: .themeMode)
        self.themeStyle = try container.decodeIfPresent(AppThemeStyle.self, forKey: .themeStyle) ?? defaults.themeStyle
        self.navPosition = try container.decode(NavPosition.self, forKey: .navPosition)
        self.overviewStripMode = try container.decode(OverviewStripMode.self, forKey: .overviewStripMode)
        self.sampleIntervalSeconds = try container.decode(Double.self, forKey: .sampleIntervalSeconds)
        self.backgroundSampleIntervalSeconds = try container.decodeIfPresent(Double.self, forKey: .backgroundSampleIntervalSeconds) ?? defaults.backgroundSampleIntervalSeconds
        self.byteUnitMode = try container.decode(ByteUnitMode.self, forKey: .byteUnitMode)
        self.netRateUnitMode = try container.decode(NetRateUnitMode.self, forKey: .netRateUnitMode)
        self.temperatureFahrenheit = try container.decode(Bool.self, forKey: .temperatureFahrenheit)
        self.trayStyle = try container.decode(TrayStyle.self, forKey: .trayStyle)
        self.trayClickMode = try container.decodeIfPresent(TrayClickMode.self, forKey: .trayClickMode) ?? defaults.trayClickMode
        self.showMenuBarExtra = try container.decode(Bool.self, forKey: .showMenuBarExtra)
        self.keepInMenuBarOnClose = try container.decode(Bool.self, forKey: .keepInMenuBarOnClose)
        self.globalHotkeyEnabled = try container.decode(Bool.self, forKey: .globalHotkeyEnabled)
        self.historyEnabled = try container.decode(Bool.self, forKey: .historyEnabled)
        self.historyRetentionDays = try container.decode(Int.self, forKey: .historyRetentionDays)
        self.processRules = try container.decode([ProcessRule].self, forKey: .processRules)
        self.hiddenDevices = try container.decode([String].self, forKey: .hiddenDevices)
        self.deviceOrder = try container.decode([String].self, forKey: .deviceOrder)
        self.desktopHud = try container.decode(ExportedDesktopHudConfig.self, forKey: .desktopHud)
        self.showKernelCpuOverlay = try container.decode(Bool.self, forKey: .showKernelCpuOverlay)
        self.compactProcessRows = try container.decode(Bool.self, forKey: .compactProcessRows)
        self.confirmProcessTermination = try container.decode(Bool.self, forKey: .confirmProcessTermination)
    }
}

public struct SettingsExportEnvelope: Sendable, Codable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let exportedAt: Date
    public let settings: ExportableSettings

    public init(schemaVersion: Int = SettingsExportEnvelope.currentSchemaVersion, exportedAt: Date = Date(), settings: ExportableSettings) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.settings = settings
    }
}

public final class SettingsStore: ObservableObject, @unchecked Sendable {
    public static let maxImportBytes = 4 * 1024 * 1024

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("HogWatch", isDirectory: true)
            .appendingPathComponent("settings.json", isDirectory: false)
    }

    public let objectWillChange = ObservableObjectPublisher()
    public let fileURL: URL

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.hogwatch.mac.settings.io", qos: .utility)
    private var storedSettings: AppSettings

    public init(fileURL: URL = SettingsStore.defaultFileURL) {
        self.fileURL = fileURL
        self.storedSettings = Self.loadFromDisk(at: fileURL) ?? AppSettings()
    }

    public var settings: AppSettings {
        lock.lock()
        defer { lock.unlock() }
        return storedSettings
    }

    public func reloadFromDisk() {
        guard let loaded = Self.loadFromDisk(at: fileURL) else { return }
        if Thread.isMainThread {
            objectWillChange.send()
        }
        lock.lock()
        storedSettings = Self.sanitized(loaded)
        lock.unlock()
        if !Thread.isMainThread {
            notifyObservers()
        }
    }

    @discardableResult
    public func update(_ transform: (inout AppSettings) -> Void) -> AppSettings {
        if Thread.isMainThread {
            objectWillChange.send()
        }
        lock.lock()
        var next = storedSettings
        transform(&next)
        next = Self.sanitized(next)
        storedSettings = next
        lock.unlock()

        persistLatestAsync()
        if !Thread.isMainThread {
            notifyObservers()
        }
        return next
    }

    public func replace(_ newSettings: AppSettings) {
        let clean = Self.sanitized(newSettings)
        if Thread.isMainThread {
            objectWillChange.send()
        }
        lock.lock()
        storedSettings = clean
        lock.unlock()
        persistLatestAsync()
        if !Thread.isMainThread {
            notifyObservers()
        }
    }

    public func exportJSONData() throws -> Data {
        let current = settings
        let envelope = SettingsExportEnvelope(settings: ExportableSettings(from: current))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(envelope)
    }

    @discardableResult
    public func importJSONData(_ data: Data) throws -> AppSettings {
        guard data.count <= Self.maxImportBytes else {
            throw SettingsStoreError.fileTooLarge(data.count)
        }
        struct SchemaHeader: Decodable {
            let schemaVersion: Int
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let header: SchemaHeader
        do {
            header = try decoder.decode(SchemaHeader.self, from: data)
        } catch {
            throw SettingsStoreError.invalidFormat(error.localizedDescription)
        }
        guard header.schemaVersion == SettingsExportEnvelope.currentSchemaVersion else {
            throw SettingsStoreError.unsupportedSchemaVersion(header.schemaVersion)
        }
        let envelope: SettingsExportEnvelope
        do {
            envelope = try decoder.decode(SettingsExportEnvelope.self, from: data)
        } catch {
            throw SettingsStoreError.invalidFormat(error.localizedDescription)
        }

        return update { local in
            let imported = envelope.settings
            local.language = imported.language
            local.themeMode = imported.themeMode
            local.themeStyle = imported.themeStyle
            local.navPosition = imported.navPosition
            local.overviewStripMode = imported.overviewStripMode
            local.sampleIntervalSeconds = imported.sampleIntervalSeconds
            local.backgroundSampleIntervalSeconds = imported.backgroundSampleIntervalSeconds
            local.byteUnitMode = imported.byteUnitMode
            local.netRateUnitMode = imported.netRateUnitMode
            local.temperatureFahrenheit = imported.temperatureFahrenheit
            local.trayStyle = imported.trayStyle
            local.trayClickMode = imported.trayClickMode
            local.showMenuBarExtra = imported.showMenuBarExtra
            local.keepInMenuBarOnClose = imported.keepInMenuBarOnClose
            local.globalHotkeyEnabled = imported.globalHotkeyEnabled
            local.historyEnabled = imported.historyEnabled
            local.historyRetentionDays = imported.historyRetentionDays
            local.processRules = imported.processRules
            local.hiddenDevices = imported.hiddenDevices
            local.deviceOrder = imported.deviceOrder
            local.showKernelCpuOverlay = imported.showKernelCpuOverlay
            local.compactProcessRows = imported.compactProcessRows
            local.confirmProcessTermination = imported.confirmProcessTermination

            // Preserve local HUD origin while applying imported HUD display preferences
            local.desktopHud = DesktopHudConfig(
                enabled: imported.desktopHud.enabled,
                alwaysOnTop: imported.desktopHud.alwaysOnTop,
                compactMode: imported.desktopHud.compactMode,
                opacity: imported.desktopHud.opacity,
                showCpu: imported.desktopHud.showCpu,
                showMemory: imported.desktopHud.showMemory,
                showDisk: imported.desktopHud.showDisk,
                showNetwork: imported.desktopHud.showNetwork,
                showGpu: imported.desktopHud.showGpu,
                showBattery: imported.desktopHud.showBattery,
                showTempPower: imported.desktopHud.showTempPower,
                warningThreshold: imported.desktopHud.warningThreshold,
                criticalThreshold: imported.desktopHud.criticalThreshold,
                originX: local.desktopHud.originX,
                originY: local.desktopHud.originY
            )
            // Machine-local/privacy fields deliberately preserved:
            // historyFolder, launchAtLogin, aiAccessEnabled, windowFrame, desktopHud.originX/Y
        }
    }

    public static func mcpConfigJSON(executablePath: String? = nil) -> String {
        let cmd = executablePath ?? Bundle.main.executablePath ?? "/Applications/HogWatch.app/Contents/MacOS/HogWatch"
        let payload: [String: Any] = [
            "mcpServers": [
                "hogwatch": [
                    "command": cmd,
                    "args": ["--mcp"]
                ]
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    public static func aiInstructionString() -> String {
        """
        You have read-only access to local macOS telemetry and historical performance metrics via the HogWatch MCP server.
        Use `system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, and `login_and_startup_items` to diagnose CPU, memory, thermal, disk, network, or launch-agent bottlenecks.
        Note: HogWatch redacts command lines, usernames, IP addresses, serial numbers, and open file lists for privacy.
        """
    }

    private func notifyObservers() {
        if Thread.isMainThread {
            objectWillChange.send()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.objectWillChange.send()
            }
        }
    }

    private func persistLatestAsync() {
        let url = fileURL
        ioQueue.async { [weak self] in
            guard let self else { return }
            Self.writeToDisk(self.settings, at: url)
        }
    }

    public func flushSync() {
        let url = fileURL
        ioQueue.sync {
            Self.writeToDisk(self.settings, at: url)
        }
    }

    private static func sanitized(_ input: AppSettings) -> AppSettings {
        var copy = input
        copy.sampleIntervalSeconds = min(60.0, max(0.25, copy.sampleIntervalSeconds))
        copy.backgroundSampleIntervalSeconds = min(60.0, max(1.0, copy.backgroundSampleIntervalSeconds))
        copy.historyRetentionDays = min(365, max(1, copy.historyRetentionDays))
        copy.desktopHud.opacity = min(1.0, max(0.2, copy.desktopHud.opacity))
        copy.desktopHud.warningThreshold = min(90.0, max(40.0, copy.desktopHud.warningThreshold))
        copy.desktopHud.criticalThreshold = min(99.0, max(max(copy.desktopHud.warningThreshold + 5.0, 50.0), copy.desktopHud.criticalThreshold))
        return copy
    }

    private static func loadFromDisk(at url: URL) -> AppSettings? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            fputs("[HogWatch SettingsStore] Failed to read settings at \(url.path): \(error.localizedDescription)\n", stderr)
            return nil
        }
        guard !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(AppSettings.self, from: data)
        } catch {
            fputs("[HogWatch SettingsStore] Corrupt settings JSON at \(url.path): \(error.localizedDescription)\n", stderr)
            let backupURL = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: backupURL)
            try? FileManager.default.copyItem(at: url, to: backupURL)
            return nil
        }
    }

    private static func writeToDisk(_ settings: AppSettings, at url: URL) {
        let dir = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(settings)
            try data.write(to: url, options: .atomic)
        } catch {
            fputs("[HogWatch SettingsStore] Failed to write settings at \(url.path): \(error.localizedDescription)\n", stderr)
        }
    }
}
