import Foundation

public enum AppLanguage: String, Sendable, Codable, CaseIterable, Hashable {
    case zhHans = "zh-Hans"
    case en = "en"
}

public enum AppThemeMode: String, Sendable, Codable, CaseIterable, Hashable {
    case system
    case dark
    case light
}

public enum AppThemeStyle: String, Sendable, Codable, CaseIterable, Hashable {
    case obsidianDeck
    case appleVibrancy
    case auroraGlass
    case carbonPrecision
    case materialTonal
    case swissEditorial
    case neoBrutal
}

public enum NavPosition: String, Sendable, Codable, CaseIterable, Hashable {
    case top
    case sidebar
}

public enum OverviewStripMode: String, Sendable, Codable, CaseIterable, Hashable {
    case auto
    case always
    case hidden
}

public enum ByteUnitMode: String, Sendable, Codable, CaseIterable, Hashable {
    case binary
    case iec
    case decimal
}

public enum NetRateUnitMode: String, Sendable, Codable, CaseIterable, Hashable {
    case bytesPerSec
    case bitsPerSec
}

public enum TrayStyle: String, Sendable, Codable, CaseIterable, Hashable {
    case appIcon
    case sparkColumns
    case ringGauge
    case percentNumber
    case runningCat

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let matched = TrayStyle(rawValue: raw) {
            self = matched
        } else {
            self = .sparkColumns
        }
    }
}

public enum TrayClickMode: String, Sendable, Codable, CaseIterable, Hashable {
    case popover
    case menu
}

public struct DesktopHudConfig: Sendable, Codable, Equatable {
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
    public var originX: Double?
    public var originY: Double?

    public init(
        enabled: Bool = false,
        alwaysOnTop: Bool = true,
        compactMode: Bool = false,
        opacity: Double = 0.88,
        showCpu: Bool = true,
        showMemory: Bool = true,
        showDisk: Bool = true,
        showNetwork: Bool = true,
        showGpu: Bool = false,
        showBattery: Bool = false,
        showTempPower: Bool = true,
        warningThreshold: Double = 75,
        criticalThreshold: Double = 90,
        originX: Double? = nil,
        originY: Double? = nil
    ) {
        self.enabled = enabled
        self.alwaysOnTop = alwaysOnTop
        self.compactMode = compactMode
        self.opacity = opacity
        self.showCpu = showCpu
        self.showMemory = showMemory
        self.showDisk = showDisk
        self.showNetwork = showNetwork
        self.showGpu = showGpu
        self.showBattery = showBattery
        self.showTempPower = showTempPower
        self.warningThreshold = warningThreshold
        self.criticalThreshold = criticalThreshold
        self.originX = originX
        self.originY = originY
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DesktopHudConfig()
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        self.alwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? defaults.alwaysOnTop
        self.compactMode = try container.decodeIfPresent(Bool.self, forKey: .compactMode) ?? defaults.compactMode
        self.opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? defaults.opacity
        self.showCpu = try container.decodeIfPresent(Bool.self, forKey: .showCpu) ?? defaults.showCpu
        self.showMemory = try container.decodeIfPresent(Bool.self, forKey: .showMemory) ?? defaults.showMemory
        self.showDisk = try container.decodeIfPresent(Bool.self, forKey: .showDisk) ?? defaults.showDisk
        self.showNetwork = try container.decodeIfPresent(Bool.self, forKey: .showNetwork) ?? defaults.showNetwork
        self.showGpu = try container.decodeIfPresent(Bool.self, forKey: .showGpu) ?? defaults.showGpu
        self.showBattery = try container.decodeIfPresent(Bool.self, forKey: .showBattery) ?? defaults.showBattery
        self.showTempPower = try container.decodeIfPresent(Bool.self, forKey: .showTempPower) ?? defaults.showTempPower
        self.warningThreshold = try container.decodeIfPresent(Double.self, forKey: .warningThreshold) ?? defaults.warningThreshold
        self.criticalThreshold = try container.decodeIfPresent(Double.self, forKey: .criticalThreshold) ?? defaults.criticalThreshold
        self.originX = try container.decodeIfPresent(Double.self, forKey: .originX)
        self.originY = try container.decodeIfPresent(Double.self, forKey: .originY)
    }
}

public struct WindowFrameRect: Sendable, Codable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct AppSettings: Sendable, Codable, Equatable {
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
    public var launchAtLogin: Bool
    public var globalHotkeyEnabled: Bool
    public var aiAccessEnabled: Bool
    public var historyEnabled: Bool
    public var historyRetentionDays: Int
    public var historyFolder: String?
    public var processRules: [ProcessRule]
    public var hiddenDevices: [String]
    public var deviceOrder: [String]
    public var desktopHud: DesktopHudConfig
    public var windowFrame: WindowFrameRect?
    public var showKernelCpuOverlay: Bool
    public var compactProcessRows: Bool
    public var confirmProcessTermination: Bool

    public init(
        language: AppLanguage = .zhHans,
        themeMode: AppThemeMode = .system,
        themeStyle: AppThemeStyle = .appleVibrancy,
        navPosition: NavPosition = .top,
        overviewStripMode: OverviewStripMode = .auto,
        sampleIntervalSeconds: Double = 1.0,
        backgroundSampleIntervalSeconds: Double = 5.0,
        byteUnitMode: ByteUnitMode = .iec,
        netRateUnitMode: NetRateUnitMode = .bytesPerSec,
        temperatureFahrenheit: Bool = false,
        trayStyle: TrayStyle = .sparkColumns,
        trayClickMode: TrayClickMode = .popover,
        showMenuBarExtra: Bool = true,
        keepInMenuBarOnClose: Bool = true,
        launchAtLogin: Bool = false,
        globalHotkeyEnabled: Bool = true,
        aiAccessEnabled: Bool = false,
        historyEnabled: Bool = true,
        historyRetentionDays: Int = 30,
        historyFolder: String? = nil,
        processRules: [ProcessRule] = [],
        hiddenDevices: [String] = [],
        deviceOrder: [String] = [],
        desktopHud: DesktopHudConfig = DesktopHudConfig(),
        windowFrame: WindowFrameRect? = nil,
        showKernelCpuOverlay: Bool = true,
        compactProcessRows: Bool = false,
        confirmProcessTermination: Bool = true
    ) {
        self.language = language
        self.themeMode = themeMode
        self.themeStyle = themeStyle
        self.navPosition = navPosition
        self.overviewStripMode = overviewStripMode
        self.sampleIntervalSeconds = sampleIntervalSeconds
        self.backgroundSampleIntervalSeconds = backgroundSampleIntervalSeconds
        self.byteUnitMode = byteUnitMode
        self.netRateUnitMode = netRateUnitMode
        self.temperatureFahrenheit = temperatureFahrenheit
        self.trayStyle = trayStyle
        self.trayClickMode = trayClickMode
        self.showMenuBarExtra = showMenuBarExtra
        self.keepInMenuBarOnClose = keepInMenuBarOnClose
        self.launchAtLogin = launchAtLogin
        self.globalHotkeyEnabled = globalHotkeyEnabled
        self.aiAccessEnabled = aiAccessEnabled
        self.historyEnabled = historyEnabled
        self.historyRetentionDays = historyRetentionDays
        self.historyFolder = historyFolder
        self.processRules = processRules
        self.hiddenDevices = hiddenDevices
        self.deviceOrder = deviceOrder
        self.desktopHud = desktopHud
        self.windowFrame = windowFrame
        self.showKernelCpuOverlay = showKernelCpuOverlay
        self.compactProcessRows = compactProcessRows
        self.confirmProcessTermination = confirmProcessTermination
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        self.language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? defaults.language
        self.themeMode = try container.decodeIfPresent(AppThemeMode.self, forKey: .themeMode) ?? defaults.themeMode
        self.themeStyle = try container.decodeIfPresent(AppThemeStyle.self, forKey: .themeStyle) ?? defaults.themeStyle
        self.navPosition = try container.decodeIfPresent(NavPosition.self, forKey: .navPosition) ?? defaults.navPosition
        self.overviewStripMode = try container.decodeIfPresent(OverviewStripMode.self, forKey: .overviewStripMode) ?? defaults.overviewStripMode
        self.sampleIntervalSeconds = try container.decodeIfPresent(Double.self, forKey: .sampleIntervalSeconds) ?? defaults.sampleIntervalSeconds
        self.backgroundSampleIntervalSeconds = try container.decodeIfPresent(Double.self, forKey: .backgroundSampleIntervalSeconds) ?? defaults.backgroundSampleIntervalSeconds
        self.byteUnitMode = try container.decodeIfPresent(ByteUnitMode.self, forKey: .byteUnitMode) ?? defaults.byteUnitMode
        self.netRateUnitMode = try container.decodeIfPresent(NetRateUnitMode.self, forKey: .netRateUnitMode) ?? defaults.netRateUnitMode
        self.temperatureFahrenheit = try container.decodeIfPresent(Bool.self, forKey: .temperatureFahrenheit) ?? defaults.temperatureFahrenheit
        self.trayStyle = try container.decodeIfPresent(TrayStyle.self, forKey: .trayStyle) ?? defaults.trayStyle
        self.trayClickMode = try container.decodeIfPresent(TrayClickMode.self, forKey: .trayClickMode) ?? defaults.trayClickMode
        self.showMenuBarExtra = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarExtra) ?? defaults.showMenuBarExtra
        self.keepInMenuBarOnClose = try container.decodeIfPresent(Bool.self, forKey: .keepInMenuBarOnClose) ?? defaults.keepInMenuBarOnClose
        self.launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        self.globalHotkeyEnabled = try container.decodeIfPresent(Bool.self, forKey: .globalHotkeyEnabled) ?? defaults.globalHotkeyEnabled
        self.aiAccessEnabled = try container.decodeIfPresent(Bool.self, forKey: .aiAccessEnabled) ?? defaults.aiAccessEnabled
        self.historyEnabled = try container.decodeIfPresent(Bool.self, forKey: .historyEnabled) ?? defaults.historyEnabled
        self.historyRetentionDays = try container.decodeIfPresent(Int.self, forKey: .historyRetentionDays) ?? defaults.historyRetentionDays
        self.historyFolder = try container.decodeIfPresent(String.self, forKey: .historyFolder)
        self.processRules = try container.decodeIfPresent([ProcessRule].self, forKey: .processRules) ?? defaults.processRules
        self.hiddenDevices = try container.decodeIfPresent([String].self, forKey: .hiddenDevices) ?? defaults.hiddenDevices
        self.deviceOrder = try container.decodeIfPresent([String].self, forKey: .deviceOrder) ?? defaults.deviceOrder
        self.desktopHud = try container.decodeIfPresent(DesktopHudConfig.self, forKey: .desktopHud) ?? defaults.desktopHud
        self.windowFrame = try container.decodeIfPresent(WindowFrameRect.self, forKey: .windowFrame)
        self.showKernelCpuOverlay = try container.decodeIfPresent(Bool.self, forKey: .showKernelCpuOverlay) ?? defaults.showKernelCpuOverlay
        self.compactProcessRows = try container.decodeIfPresent(Bool.self, forKey: .compactProcessRows) ?? defaults.compactProcessRows
        self.confirmProcessTermination = try container.decodeIfPresent(Bool.self, forKey: .confirmProcessTermination) ?? defaults.confirmProcessTermination
    }
}
