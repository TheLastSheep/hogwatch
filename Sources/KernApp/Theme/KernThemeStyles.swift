import KernCore
import SwiftUI

// MARK: - AppThemeStyle Bridge

public extension View {
    /// Injects an `AppThemeStyle` into the SwiftUI environment as its visual `KernThemeStyle`.
    func kernThemeStyle(_ style: AppThemeStyle) -> some View {
        environment(\.kernThemeStyle, style.visualStyle)
    }
}

public extension AppThemeStyle {
    var visualStyle: KernThemeStyle {
        switch self {
        case .obsidianDeck: return .obsidianDeck
        case .appleVibrancy: return .appleVibrancy
        case .auroraGlass: return .auroraGlass
        case .carbonPrecision: return .carbonPrecision
        case .materialTonal: return .materialTonal
        case .swissEditorial: return .swissEditorial
        case .neoBrutal: return .neoBrutal
        }
    }
}

// MARK: - Multi-Style Palette Catalog

public extension KernPalette {
    /// Resolves a complete `KernPalette` for the given SwiftUI `ColorScheme` and `AppThemeStyle`.
    static func resolve(_ colorScheme: ColorScheme, style: AppThemeStyle) -> KernPalette {
        resolve(colorScheme, visualStyle: style.visualStyle)
    }

    /// Resolves a complete `KernPalette` for the given SwiftUI `ColorScheme` and `KernThemeStyle`.
    static func resolve(_ colorScheme: ColorScheme, visualStyle: KernThemeStyle) -> KernPalette {
        let isDark = (colorScheme == .dark)
        switch visualStyle {
        case .obsidianDeck:
            return isDark ? .dark : .light
        case .appleVibrancy:
            return isDark ? .appleVibrancyDark : .appleVibrancyLight
        case .auroraGlass:
            return isDark ? .auroraGlassDark : .auroraGlassLight
        case .carbonPrecision:
            return isDark ? .carbonPrecisionDark : .carbonPrecisionLight
        case .materialTonal:
            return isDark ? .materialTonalDark : .materialTonalLight
        case .swissEditorial:
            return isDark ? .swissEditorialDark : .swissEditorialLight
        case .neoBrutal:
            return isDark ? .neoBrutalDark : .neoBrutalLight
        }
    }

    // MARK: Apple HIG Vibrancy

    static let appleVibrancyDark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x18191E),
        surfaceCard: Color(hex: 0x24262E, alpha: 0.78),
        elevated: Color(hex: 0x2F323C, alpha: 0.84),
        border: Color.white.opacity(0.14),
        subtleDivider: Color.white.opacity(0.08),
        textPrimary: Color(hex: 0xFFFFFF),
        textSecondary: Color(hex: 0xCBD5E1),
        textMuted: Color(hex: 0x8E8E93),
        rowHover: Color.white.opacity(0.06),
        rowSelected: Color(hex: 0x0A84FF, alpha: 0.22),
        groupHeaderApp: Color(hex: 0x0A84FF, alpha: 0.10),
        groupHeaderBackground: Color(hex: 0xBF5AF2, alpha: 0.09),
        cpuCyan: Color(hex: 0x5AC8FA),
        eCorePeriwinkle: Color(hex: 0x64D2FF),
        lpECoreGreen: Color(hex: 0x30D158),
        memoryPurple: Color(hex: 0xBF5AF2),
        diskAmber: Color(hex: 0xFF9F0A),
        networkEmerald: Color(hex: 0x30D158),
        gpuRose: Color(hex: 0xFF375F),
        batteryLime: Color(hex: 0x32D74B),
        destructiveRed: Color(hex: 0xFF453A),
        style: .appleVibrancy,
        surfaceMaterial: .appleVibrancy,
        badgeCornerRadius: 6,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken(color: .black.opacity(0.24), radius: 8, x: 0, y: 2),
        usesTopSpecularRim: true
    )

    static let appleVibrancyLight = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xECEEF2),
        surfaceCard: Color(hex: 0xFFFFFF, alpha: 0.78),
        elevated: Color(hex: 0xF5F6FA, alpha: 0.86),
        border: Color.black.opacity(0.09),
        subtleDivider: Color.black.opacity(0.06),
        textPrimary: Color(hex: 0x111827),
        textSecondary: Color(hex: 0x4B5563),
        textMuted: Color(hex: 0x6B7280),
        rowHover: Color.black.opacity(0.045),
        rowSelected: Color(hex: 0x007AFF, alpha: 0.14),
        groupHeaderApp: Color(hex: 0x007AFF, alpha: 0.08),
        groupHeaderBackground: Color(hex: 0xAF52DE, alpha: 0.07),
        cpuCyan: Color(hex: 0x007AFF),
        eCorePeriwinkle: Color(hex: 0x5856D6),
        lpECoreGreen: Color(hex: 0x248A3D),
        memoryPurple: Color(hex: 0xAF52DE),
        diskAmber: Color(hex: 0xFF9500),
        networkEmerald: Color(hex: 0x28CD41),
        gpuRose: Color(hex: 0xFF2D55),
        batteryLime: Color(hex: 0x34C759),
        destructiveRed: Color(hex: 0xFF3B30),
        style: .appleVibrancy,
        surfaceMaterial: .appleVibrancy,
        badgeCornerRadius: 6,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken(color: .black.opacity(0.08), radius: 6, x: 0, y: 2),
        usesTopSpecularRim: true
    )

    // MARK: Aurora Glassmorphism

    static let auroraGlassDark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x0C101C),
        surfaceCard: Color(hex: 0x171F34, alpha: 0.68),
        elevated: Color(hex: 0x212C47, alpha: 0.74),
        border: Color(hex: 0x93C5FD, alpha: 0.22),
        subtleDivider: Color(hex: 0x93C5FD, alpha: 0.12),
        textPrimary: Color(hex: 0xF8FAFC),
        textSecondary: Color(hex: 0xCBD5E1),
        textMuted: Color(hex: 0x8BA0C0),
        rowHover: Color(hex: 0x38BDF8, alpha: 0.08),
        rowSelected: Color(hex: 0x38E8FF, alpha: 0.18),
        groupHeaderApp: Color(hex: 0x38E8FF, alpha: 0.10),
        groupHeaderBackground: Color(hex: 0xC084FC, alpha: 0.10),
        cpuCyan: Color(hex: 0x38E8FF),
        eCorePeriwinkle: Color(hex: 0x818CF8),
        lpECoreGreen: Color(hex: 0x2DD4BF),
        memoryPurple: Color(hex: 0xC084FC),
        diskAmber: Color(hex: 0xFBBF24),
        networkEmerald: Color(hex: 0x2DD4BF),
        gpuRose: Color(hex: 0xFB7185),
        batteryLime: Color(hex: 0xA3E635),
        destructiveRed: Color(hex: 0xFB7185),
        style: .auroraGlass,
        surfaceMaterial: .auroraGlass,
        badgeCornerRadius: 8,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken(color: Color(hex: 0x020617, alpha: 0.45), radius: 14, x: 0, y: 4),
        usesTopSpecularRim: true,
        ambientColors: [Color(hex: 0x0EA5E9), Color(hex: 0x9333EA), Color(hex: 0x14B8A6)]
    )

    static let auroraGlassLight = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xEEF4FF),
        surfaceCard: Color(hex: 0xFFFFFF, alpha: 0.72),
        elevated: Color(hex: 0xF8FAFF, alpha: 0.82),
        border: Color(hex: 0x6366F1, alpha: 0.20),
        subtleDivider: Color(hex: 0x6366F1, alpha: 0.10),
        textPrimary: Color(hex: 0x0F172A),
        textSecondary: Color(hex: 0x334155),
        textMuted: Color(hex: 0x64748B),
        rowHover: Color(hex: 0x0284C7, alpha: 0.06),
        rowSelected: Color(hex: 0x0284C7, alpha: 0.14),
        groupHeaderApp: Color(hex: 0x0284C7, alpha: 0.08),
        groupHeaderBackground: Color(hex: 0x9333EA, alpha: 0.07),
        cpuCyan: Color(hex: 0x0284C7),
        eCorePeriwinkle: Color(hex: 0x4F46E5),
        lpECoreGreen: Color(hex: 0x0D9488),
        memoryPurple: Color(hex: 0x9333EA),
        diskAmber: Color(hex: 0xD97706),
        networkEmerald: Color(hex: 0x059669),
        gpuRose: Color(hex: 0xE11D48),
        batteryLime: Color(hex: 0x65A30D),
        destructiveRed: Color(hex: 0xDC2626),
        style: .auroraGlass,
        surfaceMaterial: .auroraGlass,
        badgeCornerRadius: 8,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken(color: Color(hex: 0x1E293B, alpha: 0.10), radius: 12, x: 0, y: 3),
        usesTopSpecularRim: true,
        ambientColors: [Color(hex: 0x38BDF8), Color(hex: 0xA78BFA), Color(hex: 0x34D399)]
    )

    // MARK: IBM Carbon Precision

    static let carbonPrecisionDark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x161616),
        surfaceCard: Color(hex: 0x262626),
        elevated: Color(hex: 0x333333),
        border: Color(hex: 0x393939),
        subtleDivider: Color(hex: 0x2E2E2E),
        textPrimary: Color(hex: 0xF4F4F4),
        textSecondary: Color(hex: 0xC6C6C6),
        textMuted: Color(hex: 0x8D8D8D),
        rowHover: Color(hex: 0x353535),
        rowSelected: Color(hex: 0x4589FF, alpha: 0.20),
        groupHeaderApp: Color(hex: 0x4589FF, alpha: 0.10),
        groupHeaderBackground: Color(hex: 0xBE95FF, alpha: 0.09),
        cpuCyan: Color(hex: 0x4589FF),
        eCorePeriwinkle: Color(hex: 0x78A9FF),
        lpECoreGreen: Color(hex: 0x42BE65),
        memoryPurple: Color(hex: 0xBE95FF),
        diskAmber: Color(hex: 0xF1C21B),
        networkEmerald: Color(hex: 0x42BE65),
        gpuRose: Color(hex: 0xFF7EB6),
        batteryLime: Color(hex: 0x6FDC8C),
        destructiveRed: Color(hex: 0xFA4D56),
        style: .carbonPrecision,
        surfaceMaterial: .flatGrid,
        badgeCornerRadius: 2,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken(color: .black.opacity(0.28), radius: 2, x: 0, y: 1)
    )

    static let carbonPrecisionLight = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xF4F4F4),
        surfaceCard: Color(hex: 0xFFFFFF),
        elevated: Color(hex: 0xEBEBEB),
        border: Color(hex: 0xC6C6C6),
        subtleDivider: Color(hex: 0xE0E0E0),
        textPrimary: Color(hex: 0x161616),
        textSecondary: Color(hex: 0x525252),
        textMuted: Color(hex: 0x6F6F6F),
        rowHover: Color(hex: 0xE8E8E8),
        rowSelected: Color(hex: 0x0F62FE, alpha: 0.12),
        groupHeaderApp: Color(hex: 0x0F62FE, alpha: 0.08),
        groupHeaderBackground: Color(hex: 0x8A3FFC, alpha: 0.07),
        cpuCyan: Color(hex: 0x0F62FE),
        eCorePeriwinkle: Color(hex: 0x0043CE),
        lpECoreGreen: Color(hex: 0x24A148),
        memoryPurple: Color(hex: 0x8A3FFC),
        diskAmber: Color(hex: 0xB28600),
        networkEmerald: Color(hex: 0x198038),
        gpuRose: Color(hex: 0xEE5396),
        batteryLime: Color(hex: 0x24A148),
        destructiveRed: Color(hex: 0xDA1E28),
        style: .carbonPrecision,
        surfaceMaterial: .flatGrid,
        badgeCornerRadius: 2,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
    )

    // MARK: Material You Tonal

    static let materialTonalDark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x141218),
        surfaceCard: Color(hex: 0x211F26),
        elevated: Color(hex: 0x2B2930),
        border: Color(hex: 0x49454F, alpha: 0.55),
        subtleDivider: Color(hex: 0x36343B),
        textPrimary: Color(hex: 0xE6E0E9),
        textSecondary: Color(hex: 0xCAC4D0),
        textMuted: Color(hex: 0x938F99),
        rowHover: Color(hex: 0xD0BCFF, alpha: 0.08),
        rowSelected: Color(hex: 0xD0BCFF, alpha: 0.16),
        groupHeaderApp: Color(hex: 0x7FCFFF, alpha: 0.10),
        groupHeaderBackground: Color(hex: 0xD0BCFF, alpha: 0.10),
        cpuCyan: Color(hex: 0x7FCFFF),
        eCorePeriwinkle: Color(hex: 0xB4C5FF),
        lpECoreGreen: Color(hex: 0x7DDBB2),
        memoryPurple: Color(hex: 0xD0BCFF),
        diskAmber: Color(hex: 0xF5B971),
        networkEmerald: Color(hex: 0x7DDBB2),
        gpuRose: Color(hex: 0xFFB1C8),
        batteryLime: Color(hex: 0xB8E08D),
        destructiveRed: Color(hex: 0xF2B8B5),
        style: .materialTonal,
        surfaceMaterial: .solid,
        badgeCornerRadius: 999,
        cardBorderWidth: 0.75,
        cardShadow: KernShadowToken.none
    )

    static let materialTonalLight = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xFEF7FF),
        surfaceCard: Color(hex: 0xF3EDF7),
        elevated: Color(hex: 0xE8DEF8),
        border: Color(hex: 0xCAC4D0, alpha: 0.75),
        subtleDivider: Color(hex: 0xE6E0E9),
        textPrimary: Color(hex: 0x1D1B20),
        textSecondary: Color(hex: 0x49454F),
        textMuted: Color(hex: 0x79747E),
        rowHover: Color(hex: 0x6750A4, alpha: 0.06),
        rowSelected: Color(hex: 0x6750A4, alpha: 0.13),
        groupHeaderApp: Color(hex: 0x006493, alpha: 0.08),
        groupHeaderBackground: Color(hex: 0x6750A4, alpha: 0.08),
        cpuCyan: Color(hex: 0x006493),
        eCorePeriwinkle: Color(hex: 0x4A5C92),
        lpECoreGreen: Color(hex: 0x006C4C),
        memoryPurple: Color(hex: 0x6750A4),
        diskAmber: Color(hex: 0x8B5000),
        networkEmerald: Color(hex: 0x006C4C),
        gpuRose: Color(hex: 0x984061),
        batteryLime: Color(hex: 0x4A6700),
        destructiveRed: Color(hex: 0xB3261E),
        style: .materialTonal,
        surfaceMaterial: .solid,
        badgeCornerRadius: 999,
        cardBorderWidth: 0.75,
        cardShadow: KernShadowToken.none
    )

    // MARK: Swiss Editorial

    static let swissEditorialDark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x0B0B0D),
        surfaceCard: Color(hex: 0x131317),
        elevated: Color(hex: 0x1B1B20),
        border: Color(hex: 0x32323A),
        subtleDivider: Color(hex: 0x24242B),
        textPrimary: Color(hex: 0xFAFAFA),
        textSecondary: Color(hex: 0xD4D4D8),
        textMuted: Color(hex: 0x8F8F99),
        rowHover: Color.white.opacity(0.05),
        rowSelected: Color(hex: 0xFF3B30, alpha: 0.16),
        groupHeaderApp: Color(hex: 0xFF3B30, alpha: 0.08),
        groupHeaderBackground: Color(hex: 0xFFFFFF, alpha: 0.05),
        cpuCyan: Color(hex: 0xFF3B30),
        eCorePeriwinkle: Color(hex: 0x60A5FA),
        lpECoreGreen: Color(hex: 0x34D399),
        memoryPurple: Color(hex: 0xE4E4E7),
        diskAmber: Color(hex: 0xFBBF24),
        networkEmerald: Color(hex: 0x22C55E),
        gpuRose: Color(hex: 0xFB7185),
        batteryLime: Color(hex: 0xA3E635),
        destructiveRed: Color(hex: 0xFF453A),
        style: .swissEditorial,
        surfaceMaterial: .flatGrid,
        badgeCornerRadius: 0,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken.none
    )

    static let swissEditorialLight = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xF7F7F5),
        surfaceCard: Color(hex: 0xFFFFFF),
        elevated: Color(hex: 0xEFECE6),
        border: Color(hex: 0x18181B),
        subtleDivider: Color(hex: 0xD4D4D0),
        textPrimary: Color(hex: 0x111111),
        textSecondary: Color(hex: 0x3F3F46),
        textMuted: Color(hex: 0x71717A),
        rowHover: Color.black.opacity(0.045),
        rowSelected: Color(hex: 0xE10600, alpha: 0.10),
        groupHeaderApp: Color(hex: 0xE10600, alpha: 0.06),
        groupHeaderBackground: Color(hex: 0x111111, alpha: 0.04),
        cpuCyan: Color(hex: 0xE10600),
        eCorePeriwinkle: Color(hex: 0x1D4ED8),
        lpECoreGreen: Color(hex: 0x047857),
        memoryPurple: Color(hex: 0x18181B),
        diskAmber: Color(hex: 0xB45309),
        networkEmerald: Color(hex: 0x15803D),
        gpuRose: Color(hex: 0xBE123C),
        batteryLime: Color(hex: 0x4D7C0F),
        destructiveRed: Color(hex: 0xDC2626),
        style: .swissEditorial,
        surfaceMaterial: .flatGrid,
        badgeCornerRadius: 0,
        cardBorderWidth: 1,
        cardShadow: KernShadowToken.none
    )

    // MARK: Neo-Brutalism

    static let neoBrutalDark = KernPalette(
        isDark: true,
        windowBg: Color(hex: 0x111116),
        surfaceCard: Color(hex: 0x1B1B23),
        elevated: Color(hex: 0x262632),
        border: Color(hex: 0xE4E4E7),
        subtleDivider: Color(hex: 0x3F3F4E),
        textPrimary: Color(hex: 0xFFFFFF),
        textSecondary: Color(hex: 0xE4E4E7),
        textMuted: Color(hex: 0xA1A1AA),
        rowHover: Color(hex: 0xFACC15, alpha: 0.10),
        rowSelected: Color(hex: 0x00D1FF, alpha: 0.22),
        groupHeaderApp: Color(hex: 0x00D1FF, alpha: 0.14),
        groupHeaderBackground: Color(hex: 0xFACC15, alpha: 0.12),
        cpuCyan: Color(hex: 0x00D1FF),
        eCorePeriwinkle: Color(hex: 0x818CF8),
        lpECoreGreen: Color(hex: 0x4ADE80),
        memoryPurple: Color(hex: 0xC084FC),
        diskAmber: Color(hex: 0xFACC15),
        networkEmerald: Color(hex: 0x4ADE80),
        gpuRose: Color(hex: 0xFF2E93),
        batteryLime: Color(hex: 0xA3E635),
        destructiveRed: Color(hex: 0xFF4757),
        style: .neoBrutal,
        surfaceMaterial: .brutalHard,
        badgeCornerRadius: 3,
        cardBorderWidth: 2,
        cardShadow: KernShadowToken(color: Color(hex: 0x00D1FF, alpha: 0.45), radius: 0, x: 3, y: 3)
    )

    static let neoBrutalLight = KernPalette(
        isDark: false,
        windowBg: Color(hex: 0xFFFDF2),
        surfaceCard: Color(hex: 0xFFFFFF),
        elevated: Color(hex: 0xFEF9C3),
        border: Color(hex: 0x111111),
        subtleDivider: Color(hex: 0xD4D4D8),
        textPrimary: Color(hex: 0x111111),
        textSecondary: Color(hex: 0x27272A),
        textMuted: Color(hex: 0x52525B),
        rowHover: Color(hex: 0xFDE047, alpha: 0.35),
        rowSelected: Color(hex: 0x38BDF8, alpha: 0.28),
        groupHeaderApp: Color(hex: 0x38BDF8, alpha: 0.22),
        groupHeaderBackground: Color(hex: 0xFDE047, alpha: 0.28),
        cpuCyan: Color(hex: 0x0284C7),
        eCorePeriwinkle: Color(hex: 0x4F46E5),
        lpECoreGreen: Color(hex: 0x15803D),
        memoryPurple: Color(hex: 0x7C3AED),
        diskAmber: Color(hex: 0xD97706),
        networkEmerald: Color(hex: 0x15803D),
        gpuRose: Color(hex: 0xE11D48),
        batteryLime: Color(hex: 0x4D7C0F),
        destructiveRed: Color(hex: 0xDC2626),
        style: .neoBrutal,
        surfaceMaterial: .brutalHard,
        badgeCornerRadius: 3,
        cardBorderWidth: 2,
        cardShadow: KernShadowToken(color: Color(hex: 0x111111), radius: 0, x: 3, y: 3)
    )
}
