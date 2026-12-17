import KernCore
import Foundation

/// Monospace-friendly telemetry formatters respecting `ByteUnitMode` and `NetRateUnitMode`.
public enum Formatters {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let integerFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    // MARK: - Bytes & Rates

    /// Formats a byte count using the configured base/labels (`binary`, `iec`, `decimal`).
    public static func formatBytes(_ bytes: UInt64, unit: ByteUnitMode = .iec) -> String {
        if bytes == 0 { return "0 B" }
        return formatScaledMagnitude(Double(bytes), unit: unit, suffix: "")
    }

    /// Formats a byte count for compact process table cells (`0` when zero).
    public static func formatTableBytes(_ bytes: UInt64, unit: ByteUnitMode = .iec) -> String {
        if bytes == 0 { return "0" }
        return formatBytes(bytes, unit: unit)
    }

    /// Formats a byte throughput (`B/s`, `KB/s`, `KiB/s`, `MB/s`, `MiB/s`, ...).
    public static func formatByteRate(_ bytesPerSec: Double, unit: ByteUnitMode = .iec) -> String {
        guard bytesPerSec.isFinite, bytesPerSec > 0 else { return "0 B/s" }
        return formatScaledMagnitude(bytesPerSec, unit: unit, suffix: "/s")
    }

    /// Formats a network rate in bits per second using SI 1000-based prefixes (`bps`, `Kbps`, `Mbps`, `Gbps`).
    public static func formatBitRate(_ bytesPerSec: Double) -> String {
        guard bytesPerSec.isFinite, bytesPerSec > 0 else { return "0 bps" }
        let bits = bytesPerSec * 8.0
        let units = ["bps", "Kbps", "Mbps", "Gbps", "Tbps"]
        var value = bits
        var index = 0
        while value >= 1000.0 && index < units.count - 1 {
            value /= 1000.0
            index += 1
        }
        switch index {
        case 0, 1:
            return String(format: "%.0f %@", locale: posixLocale, value, units[index])
        case 2:
            return String(format: "%.1f %@", locale: posixLocale, value, units[index])
        default:
            let fmt = value < 10.0 ? "%.2f %@" : "%.1f %@"
            return String(format: fmt, locale: posixLocale, value, units[index])
        }
    }

    /// Formats a network rate honoring both `ByteUnitMode` and `NetRateUnitMode`.
    public static func formatNetworkRate(
        _ bytesPerSec: Double,
        byteUnit: ByteUnitMode = .iec,
        netUnit: NetRateUnitMode = .bytesPerSec
    ) -> String {
        switch netUnit {
        case .bytesPerSec:
            return formatByteRate(bytesPerSec, unit: byteUnit)
        case .bitsPerSec:
            return formatBitRate(bytesPerSec)
        }
    }

    /// Compact rate formatter for process table cells (`"0"` when zero).
    public static func formatTableRate(
        _ bytesPerSec: Double,
        byteUnit: ByteUnitMode = .iec,
        netUnit: NetRateUnitMode = .bytesPerSec
    ) -> String {
        guard bytesPerSec.isFinite, bytesPerSec > 0 else { return "0" }
        return formatNetworkRate(bytesPerSec, byteUnit: byteUnit, netUnit: netUnit)
    }

    // MARK: - Percentages & Hardware Sensors

    /// Formats percentages in `0...100+` matching HogWatch table precision (`0%`, `1.4%`, `41%`).
    public static func formatPercent(_ pct: Double) -> String {
        guard pct.isFinite, pct > 0 else { return "0%" }
        let rounded1 = (pct * 10.0).rounded() / 10.0
        if rounded1 <= 0 {
            return "0%"
        }
        if rounded1 < 10.0 {
            return String(format: "%.1f%%", locale: posixLocale, rounded1)
        }
        return String(format: "%.0f%%", locale: posixLocale, pct.rounded())
    }

    /// Formats CPU frequency in GHz (e.g. `"3.94 GHz"`, or `"~3.94 GHz"` when estimated).
    public static func formatCpuSpeed(_ ghz: Double, estimated: Bool = false) -> String {
        guard ghz.isFinite, ghz > 0 else { return "-- GHz" }
        let formatted = String(format: "%.2f GHz", locale: posixLocale, ghz)
        return estimated ? "~\(formatted)" : formatted
    }

    /// Formats wattage (e.g. `"88 W"` or `"4.5 W"`), or `"--"` when unavailable.
    public static func formatWatts(_ watts: Double?) -> String {
        guard let watts, watts.isFinite, watts >= 0 else { return "--" }
        if watts == 0 { return "0 W" }
        if watts < 10.0 {
            return String(format: "%.1f W", locale: posixLocale, watts)
        }
        return String(format: "%.0f W", locale: posixLocale, watts)
    }

    /// Formats temperature in Celsius (default) or Fahrenheit, or `"--"` when unavailable.
    public static func formatTemp(_ c: Double?, fahrenheit: Bool = false) -> String {
        guard let c, c.isFinite else { return "--" }
        if fahrenheit {
            let f = c * 9.0 / 5.0 + 32.0
            return String(format: "%.0f °F", locale: posixLocale, f)
        }
        return String(format: "%.0f °C", locale: posixLocale, c)
    }

    /// Formats uptime duration concisely for the active language (`"5 天 14 小时"` / `"5d 14h"`).
    public static func formatUptime(_ seconds: TimeInterval, lang: AppLanguage = .zhHans) -> String {
        let clamped = max(0, seconds.isFinite ? Int(seconds) : 0)
        let days = clamped / 86_400
        let hours = (clamped % 86_400) / 3_600
        let minutes = (clamped % 3_600) / 60
        let secs = clamped % 60

        switch lang {
        case .zhHans:
            if days > 0 { return "\(days) 天 \(hours) 小时" }
            if hours > 0 { return "\(hours) 小时 \(minutes) 分钟" }
            if minutes > 0 { return "\(minutes) 分钟" }
            return "\(secs) 秒"
        case .en:
            if days > 0 { return "\(days)d \(hours)h" }
            if hours > 0 { return "\(hours)h \(minutes)m" }
            if minutes > 0 { return "\(minutes)m" }
            return "\(secs)s"
        }
    }

    /// Formats grouped integers (`2,536`, `101,267`).
    public static func formatCount(_ count: Int) -> String {
        integerFormatter.string(from: NSNumber(value: count)) ?? String(count)
    }

    // MARK: - Sparkline Adaptive Ceilings

    /// Chooses a clean round Y-axis ceiling in bytes/sec for sparkline charts
    /// (e.g. 1 MB/s, 5 MB/s, 10 MB/s, 50 MB/s, 100 MB/s, 500 MB/s, 1 GB/s).
    public static func rateCeiling(for maxObserved: Double, unit: ByteUnitMode = .iec) -> Double {
        let k = base(for: unit)
        let mb = k * k
        let gb = mb * k
        let ladder: [Double] = [
            1 * mb,
            5 * mb,
            10 * mb,
            50 * mb,
            100 * mb,
            500 * mb,
            1 * gb,
            5 * gb,
            10 * gb,
            50 * gb,
            100 * gb
        ]
        let observed = (maxObserved.isFinite && maxObserved > 0) ? maxObserved : 0
        let target = observed * 1.05
        for step in ladder where step >= target {
            return step
        }
        var ceiling = 100 * gb
        while ceiling < target {
            ceiling *= 10.0
        }
        return ceiling
    }

    // MARK: - Helpers

    private static func base(for unit: ByteUnitMode) -> Double {
        switch unit {
        case .binary, .iec: return 1024.0
        case .decimal: return 1000.0
        }
    }

    private static func unitLabels(for unit: ByteUnitMode) -> [String] {
        switch unit {
        case .binary, .decimal:
            return ["B", "KB", "MB", "GB", "TB", "PB"]
        case .iec:
            return ["B", "KiB", "MiB", "GiB", "TiB", "PiB"]
        }
    }

    private static func formatScaledMagnitude(
        _ bytes: Double,
        unit: ByteUnitMode,
        suffix: String
    ) -> String {
        let step = base(for: unit)
        let labels = unitLabels(for: unit)
        var value = bytes
        var index = 0
        while value >= step && index < labels.count - 1 {
            value /= step
            index += 1
        }
        let unitLabel = labels[index] + suffix
        switch index {
        case 0, 1:
            return String(format: "%.0f %@", locale: posixLocale, value, unitLabel)
        case 2:
            return String(format: "%.1f %@", locale: posixLocale, value, unitLabel)
        default:
            let fmt = value < 10.0 ? "%.2f %@" : "%.1f %@"
            return String(format: fmt, locale: posixLocale, value, unitLabel)
        }
    }
}

public typealias KernFormatter = Formatters
