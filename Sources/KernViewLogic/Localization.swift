import KernCore
import Foundation

/// Centralized bilingual localization lookup for HogWatch (`zh-Hans` and `en`).
public enum L10n {
    /// Returns the localized string for `key` in the requested language.
    public static func text(_ key: L10nKey, lang: AppLanguage = .zhHans) -> String {
        switch lang {
        case .zhHans:
            return LocalizationZhHans.text(for: key)
        case .en:
            return LocalizationEn.text(for: key)
        }
    }

    /// Formats a localized process count label, e.g. `"111 个进程"` or `"111 processes"`.
    public static func processCount(_ count: Int, lang: AppLanguage) -> String {
        "\(Formatters.formatCount(count)) \(text(.processCountSuffix, lang: lang))"
    }

    public static func category(_ category: ProcessCategory, lang: AppLanguage) -> String {
        switch category {
        case .application: return text(.processCatApplication, lang: lang)
        case .background: return text(.processCatBackground, lang: lang)
        case .system: return text(.processCatSystem, lang: lang)
        }
    }

    public static func memoryPressure(_ level: MemoryPressureLevel, lang: AppLanguage) -> String {
        switch level {
        case .normal: return text(.perfMemPressureNormal, lang: lang)
        case .warning: return text(.perfMemPressureWarning, lang: lang)
        case .critical: return text(.perfMemPressureCritical, lang: lang)
        }
    }

    public static func smartStatus(_ status: SmartHealthStatus, lang: AppLanguage) -> String {
        switch status {
        case .verified: return text(.perfDiskSmartVerified, lang: lang)
        case .warning: return text(.perfDiskSmartWarning, lang: lang)
        case .failing: return text(.perfDiskSmartFailing, lang: lang)
        case .unknown: return text(.perfDiskSmartUnknown, lang: lang)
        }
    }

    public static func serviceDomain(_ domain: ServiceDomain, lang: AppLanguage) -> String {
        switch domain {
        case .userAgent: return text(.servicesDomainUserAgent, lang: lang)
        case .globalAgent: return text(.servicesDomainGlobalAgent, lang: lang)
        case .systemAgent: return text(.servicesDomainSystemAgent, lang: lang)
        case .systemDaemon: return text(.servicesDomainSystemDaemon, lang: lang)
        }
    }

    public static func serviceStatus(_ status: ServiceStatus, lang: AppLanguage) -> String {
        switch status {
        case .running: return text(.servicesStatusRunning, lang: lang)
        case .stopped: return text(.servicesStatusStopped, lang: lang)
        case .error: return text(.servicesStatusError, lang: lang)
        case .disabled: return text(.servicesStatusDisabled, lang: lang)
        case .unknown: return text(.servicesStatusUnknown, lang: lang)
        }
    }

    public static func startupLocation(_ location: StartupLocation, lang: AppLanguage) -> String {
        switch location {
        case .loginItem: return text(.startupLocLoginItem, lang: lang)
        case .userLaunchAgent: return text(.startupLocUserAgent, lang: lang)
        case .globalLaunchAgent: return text(.startupLocGlobalAgent, lang: lang)
        case .globalLaunchDaemon: return text(.startupLocGlobalDaemon, lang: lang)
        case .cronJob: return text(.startupLocCronJob, lang: lang)
        case .shellProfile: return text(.startupLocShellProfile, lang: lang)
        }
    }

    public static func historyRange(_ preset: HistoryRangePreset, lang: AppLanguage) -> String {
        switch preset {
        case .lastHour: return text(.historyRange1h, lang: lang)
        case .last6Hours: return text(.historyRange6h, lang: lang)
        case .last24Hours: return text(.historyRange24h, lang: lang)
        case .last7Days: return text(.historyRange7d, lang: lang)
        case .last30Days: return text(.historyRange30d, lang: lang)
        case .custom: return text(.historyRangeCustom, lang: lang)
        }
    }

    public static func historyEventSeverity(_ severity: HistoryEventSeverity, lang: AppLanguage) -> String {
        switch severity {
        case .info: return text(.historyEventInfo, lang: lang)
        case .elevated: return text(.historyEventElevated, lang: lang)
        case .critical: return text(.historyEventCritical, lang: lang)
        }
    }

    public static func historyMetric(_ metric: HistoryMetricKind, lang: AppLanguage) -> String {
        switch lang {
        case .en:
            return metric.displayName
        case .zhHans:
            switch metric {
            case .cpu: return "CPU 总利用率"
            case .cpuMax: return "CPU 单核峰值"
            case .kernelCpu: return "内核态 CPU"
            case .cpuTemp: return "CPU 温度"
            case .cpuWatts: return "CPU 功耗"
            case .memUsedPct: return "内存占用率 (%)"
            case .memUsedBytes: return "已用内存"
            case .swapUsedBytes: return "交换内存"
            case .diskReadBps: return "磁盘读取"
            case .diskWriteBps: return "磁盘写入"
            case .netRxBps: return "网络下载"
            case .netTxBps: return "网络上传"
            case .gpuPct: return "GPU 利用率"
            case .gpuTemp: return "GPU 温度"
            case .batteryPct: return "电池电量"
            case .batteryWatts: return "电池功率"
            case .processCount: return "进程数量"
            case .threadCount: return "线程总数"
            case .fdCount: return "打开句柄数"
            }
        }
    }

    public static func byteUnit(_ mode: ByteUnitMode, lang: AppLanguage) -> String {
        switch mode {
        case .binary: return text(.settingsByteBinary, lang: lang)
        case .iec: return text(.settingsByteIec, lang: lang)
        case .decimal: return text(.settingsByteDecimal, lang: lang)
        }
    }

    public static func netRateUnit(_ mode: NetRateUnitMode, lang: AppLanguage) -> String {
        switch mode {
        case .bytesPerSec: return text(.settingsNetBytesPerSec, lang: lang)
        case .bitsPerSec: return text(.settingsNetBitsPerSec, lang: lang)
        }
    }

    public static func trayStyle(_ style: TrayStyle, lang: AppLanguage) -> String {
        switch style {
        case .appIcon: return text(.compTrayStyleAppIcon, lang: lang)
        case .sparkColumns: return text(.compTrayStyleSparkColumns, lang: lang)
        case .ringGauge: return text(.compTrayStyleRingGauge, lang: lang)
        case .percentNumber: return text(.compTrayStylePercentNumber, lang: lang)
        case .runningCat: return text(.compTrayStyleRunningCat, lang: lang)
        }
    }

    public static func themeMode(_ mode: AppThemeMode, lang: AppLanguage) -> String {
        switch mode {
        case .system: return text(.settingsThemeSystem, lang: lang)
        case .dark: return text(.settingsThemeDark, lang: lang)
        case .light: return text(.settingsThemeLight, lang: lang)
        }
    }

    public static func themeStyle(_ style: AppThemeStyle, lang: AppLanguage) -> String {
        switch style {
        case .obsidianDeck: return text(.themeStyleObsidianName, lang: lang)
        case .appleVibrancy: return text(.themeStyleAppleName, lang: lang)
        case .auroraGlass: return text(.themeStyleAuroraName, lang: lang)
        case .carbonPrecision: return text(.themeStyleCarbonName, lang: lang)
        case .materialTonal: return text(.themeStyleMaterialName, lang: lang)
        case .swissEditorial: return text(.themeStyleSwissName, lang: lang)
        case .neoBrutal: return text(.themeStyleBrutalName, lang: lang)
        }
    }

    public static func themeStyleDescription(_ style: AppThemeStyle, lang: AppLanguage) -> String {
        switch style {
        case .obsidianDeck: return text(.themeStyleObsidianDesc, lang: lang)
        case .appleVibrancy: return text(.themeStyleAppleDesc, lang: lang)
        case .auroraGlass: return text(.themeStyleAuroraDesc, lang: lang)
        case .carbonPrecision: return text(.themeStyleCarbonDesc, lang: lang)
        case .materialTonal: return text(.themeStyleMaterialDesc, lang: lang)
        case .swissEditorial: return text(.themeStyleSwissDesc, lang: lang)
        case .neoBrutal: return text(.themeStyleBrutalDesc, lang: lang)
        }
    }

    public static func themeStyleBadge(_ style: AppThemeStyle) -> String {
        switch style {
        case .obsidianDeck: return "Slate"
        case .appleVibrancy: return "Apple HIG"
        case .auroraGlass: return "Glass"
        case .carbonPrecision: return "Carbon"
        case .materialTonal: return "Material You"
        case .swissEditorial: return "Swiss"
        case .neoBrutal: return "Neo-Brutal"
        }
    }

    public static func navPosition(_ position: NavPosition, lang: AppLanguage) -> String {
        switch position {
        case .top: return text(.settingsNavTop, lang: lang)
        case .sidebar: return text(.settingsNavSidebar, lang: lang)
        }
    }

    public static func overviewStripMode(_ mode: OverviewStripMode, lang: AppLanguage) -> String {
        switch mode {
        case .auto: return text(.settingsOverviewAuto, lang: lang)
        case .always: return text(.settingsOverviewAlways, lang: lang)
        case .hidden: return text(.settingsOverviewHidden, lang: lang)
        }
    }
}
