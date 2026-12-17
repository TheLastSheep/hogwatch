import SwiftUI
import AppKit

// MARK: - Hex Color Helpers

public extension Color {
    /// Creates a SwiftUI `Color` from a 24-bit RGB hex literal (e.g. `0x14161A`).
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    /// Creates a SwiftUI `Color` from a `#RRGGBB` or `RRGGBB` string.
    init?(hexString: String, alpha: Double = 1.0) {
        let trimmed = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.init(hex: value, alpha: alpha)
    }
}

public extension NSColor {
    /// Creates an `NSColor` in sRGB color space from a 24-bit hex literal.
    convenience init(kernHex hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - HogWatch Semantic Palette

/// Complete semantic color palette for HogWatch Dark and Light themes.
public struct KernPalette: Sendable, Equatable {
    public let isDark: Bool

    // Surfaces & Typography
    public let windowBg: Color
    public let surfaceCard: Color
    public let elevated: Color
    public let border: Color
    public let subtleDivider: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let textMuted: Color

    // Table / Row interaction tints
    public let rowHover: Color
    public let rowSelected: Color
    public let groupHeaderApp: Color
    public let groupHeaderBackground: Color

    // Resource & Accent Tokens
    public let cpuCyan: Color
    public let eCorePeriwinkle: Color
    public let lpECoreGreen: Color
    public let memoryPurple: Color
    public let diskAmber: Color
    public let networkEmerald: Color
    public let gpuRose: Color
    public let batteryLime: Color
    public let destructiveRed: Color

    // Style & Material Geometry
    public let style: KernThemeStyle
    public let surfaceMaterial: KernSurfaceMaterial
    public let badgeCornerRadius: CGFloat
    public let cardBorderWidth: CGFloat
    public let cardShadow: KernShadowToken
    public let usesTopSpecularRim: Bool
    public let ambientColors: [Color]

    public init(
        isDark: Bool, windowBg: Color, surfaceCard: Color, elevated: Color,
        border: Color, subtleDivider: Color, textPrimary: Color, textSecondary: Color,
        textMuted: Color, rowHover: Color, rowSelected: Color, groupHeaderApp: Color,
        groupHeaderBackground: Color, cpuCyan: Color, eCorePeriwinkle: Color,
        lpECoreGreen: Color, memoryPurple: Color, diskAmber: Color,
        networkEmerald: Color, gpuRose: Color, batteryLime: Color, destructiveRed: Color,
        style: KernThemeStyle = .obsidianDeck,
        surfaceMaterial: KernSurfaceMaterial = .solid,
        badgeCornerRadius: CGFloat = 4,
        cardBorderWidth: CGFloat = 1,
        cardShadow: KernShadowToken? = nil,
        usesTopSpecularRim: Bool = false,
        ambientColors: [Color] = []
    ) {
        self.isDark = isDark; self.windowBg = windowBg; self.surfaceCard = surfaceCard
        self.elevated = elevated; self.border = border; self.subtleDivider = subtleDivider
        self.textPrimary = textPrimary; self.textSecondary = textSecondary; self.textMuted = textMuted
        self.rowHover = rowHover; self.rowSelected = rowSelected; self.groupHeaderApp = groupHeaderApp
        self.groupHeaderBackground = groupHeaderBackground; self.cpuCyan = cpuCyan
        self.eCorePeriwinkle = eCorePeriwinkle; self.lpECoreGreen = lpECoreGreen
        self.memoryPurple = memoryPurple; self.diskAmber = diskAmber
        self.networkEmerald = networkEmerald; self.gpuRose = gpuRose
        self.batteryLime = batteryLime; self.destructiveRed = destructiveRed
        self.style = style
        self.surfaceMaterial = surfaceMaterial
        self.badgeCornerRadius = badgeCornerRadius
        self.cardBorderWidth = cardBorderWidth
        self.cardShadow = cardShadow ?? KernShadowToken(
            color: isDark ? Color.black.opacity(0.22) : Color(hex: 0x0F172A, alpha: 0.04),
            radius: isDark ? 4 : 3,
            x: 0,
            y: 1
        )
        self.usesTopSpecularRim = usesTopSpecularRim
        self.ambientColors = ambientColors
    }

    /// Maps a base corner radius to the active theme style's geometric curve.
    public func resolveCardRadius(_ base: CGFloat) -> CGFloat {
        switch style {
        case .obsidianDeck: return base
        case .appleVibrancy: return max(base, 11)
        case .auroraGlass: return max(base, 13)
        case .carbonPrecision: return min(base, 2)
        case .materialTonal: return max(base, 15)
        case .swissEditorial: return 0
        case .neoBrutal: return min(base, 4)
        }
    }

    /// Page/chrome backdrop color: transparent on translucent window styles so `KernWindowBackdropView` shines through.
    public var chromeBackground: Color {
        (surfaceMaterial == .auroraGlass || surfaceMaterial == .appleVibrancy) ? .clear : windowBg
    }

    public static let dark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x14161A),
        surfaceCard: Color(hex: 0x1B1E24),
        elevated: Color(hex: 0x22262E),
        border: Color(hex: 0x2A2E37),
        subtleDivider: Color(hex: 0x232730),
        textPrimary: Color(hex: 0xF1F5F9),
        textSecondary: Color(hex: 0x94A3B8),
        textMuted: Color(hex: 0x64748B),
        rowHover: Color.white.opacity(0.04),
        rowSelected: Color(hex: 0x38BDF8, alpha: 0.12),
        groupHeaderApp: Color(hex: 0x38BDF8, alpha: 0.065),
        groupHeaderBackground: Color(hex: 0xA78BFA, alpha: 0.065),
        cpuCyan: Color(hex: 0x38BDF8),
        eCorePeriwinkle: Color(hex: 0x818CF8),
        lpECoreGreen: Color(hex: 0x34D399),
        memoryPurple: Color(hex: 0xA78BFA),
        diskAmber: Color(hex: 0xF59E0B),
        networkEmerald: Color(hex: 0x34D399),
        gpuRose: Color(hex: 0xF472B6),
        batteryLime: Color(hex: 0x84CC16),
        destructiveRed: Color(hex: 0xF87171)
    )

    public static let light = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xF4F6F9),
        surfaceCard: Color(hex: 0xFFFFFF),
        elevated: Color(hex: 0xF8FAFC),
        border: Color(hex: 0xE2E8F0),
        subtleDivider: Color(hex: 0xE9EEF5),
        textPrimary: Color(hex: 0x0F172A),
        textSecondary: Color(hex: 0x475569),
        textMuted: Color(hex: 0x64748B),
        rowHover: Color(hex: 0x0F172A, alpha: 0.035),
        rowSelected: Color(hex: 0x0284C7, alpha: 0.10),
        groupHeaderApp: Color(hex: 0x0284C7, alpha: 0.055),
        groupHeaderBackground: Color(hex: 0xDB2777, alpha: 0.05),
        cpuCyan: Color(hex: 0x0284C7),
        eCorePeriwinkle: Color(hex: 0x6366F1),
        lpECoreGreen: Color(hex: 0x059669),
        memoryPurple: Color(hex: 0x7C3AED),
        diskAmber: Color(hex: 0xD97706),
        networkEmerald: Color(hex: 0x10B981),
        gpuRose: Color(hex: 0xDB2777),
        batteryLime: Color(hex: 0x65A30D),
        destructiveRed: Color(hex: 0xDC2626)
    )

    /// Resolves the palette matching a SwiftUI `ColorScheme`.
    public static func resolve(_ colorScheme: ColorScheme) -> KernPalette {
        colorScheme == .dark ? .dark : .light
    }

    /// Translucent amber/orange heatmap cell tint matching the HogWatch process table.
    /// - Parameter intensity: Normalized intensity in `0...1`.
    public func heatColor(intensity: Double) -> Color {
        Self.heatColor(intensity: intensity, isDark: isDark)
    }

    /// Static helper for translucent amber/orange heatmap cell shading.
    public static func heatColor(intensity: Double, isDark: Bool) -> Color {
        let clamped = min(max(intensity, 0.0), 1.0)
        guard clamped > 0.015 else { return .clear }

        if isDark {
            if clamped < 0.22 {
                return Color(hex: 0xF59E0B, alpha: 0.08 + clamped * 0.22)
            } else if clamped < 0.55 {
                return Color(hex: 0xF59E0B, alpha: 0.14 + (clamped - 0.22) * 0.30)
            } else {
                return Color(hex: 0xEA580C, alpha: 0.24 + (clamped - 0.55) * 0.30)
            }
        } else {
            if clamped < 0.22 {
                return Color(hex: 0xF59E0B, alpha: 0.09 + clamped * 0.22)
            } else if clamped < 0.55 {
                return Color(hex: 0xF59E0B, alpha: 0.16 + (clamped - 0.22) * 0.30)
            } else {
                return Color(hex: 0xEA580C, alpha: 0.26 + (clamped - 0.55) * 0.28)
            }
        }
    }
}

/// Top-level convenience helper for process-table heatmap cell coloring.
public func heatColor(intensity: Double, colorScheme: ColorScheme = .dark) -> Color {
    KernPalette.heatColor(intensity: intensity, isDark: colorScheme == .dark)
}

// MARK: - Environment Support

private struct KernPaletteKey: EnvironmentKey {
    static let defaultValue: KernPalette? = nil
}

public extension EnvironmentValues {
    /// Explicit palette override; nil means follow `@Environment(\.colorScheme)`.
    var kernPaletteOverride: KernPalette? {
        get { self[KernPaletteKey.self] }
        set { self[KernPaletteKey.self] = newValue }
    }
}

public extension View {
    /// Injects an explicit `KernPalette` override down the view hierarchy.
    func kernPalette(_ palette: KernPalette?) -> some View {
        environment(\.kernPaletteOverride, palette)
    }
}

// MARK: - Typography Helpers

public enum KernFont {
    public static func monoDigit(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font.system(size: size, weight: weight, design: .default).monospacedDigit()
    }

    public static func heroValue(size: CGFloat = 26, weight: Font.Weight = .light) -> Font {
        Font.system(size: size, weight: weight, design: .default).monospacedDigit()
    }

    public static func cardTitle(size: CGFloat = 12) -> Font {
        Font.system(size: size, weight: .medium, design: .default)
    }

    public static func metricLabel(size: CGFloat = 11) -> Font {
        Font.system(size: size, weight: .regular, design: .default).monospacedDigit()
    }

    public static func tableCell(size: CGFloat = 12, weight: Font.Weight = .regular) -> Font {
        Font.system(size: size, weight: weight, design: .default).monospacedDigit()
    }

    public static func badge(size: CGFloat = 10, weight: Font.Weight = .semibold) -> Font {
        Font.system(size: size, weight: weight, design: .default).monospacedDigit()
    }

    public static func monoCode(size: CGFloat = 11, weight: Font.Weight = .regular) -> Font {
        Font.system(size: size, weight: weight, design: .monospaced)
    }
}

public extension View {
    /// Applies tabular monospaced digits for numeric stability during live refreshes.
    func kernMonoDigits() -> some View {
        self.monospacedDigit()
    }
}
