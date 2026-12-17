import AppKit
import SwiftUI

// MARK: - Theme Style & Surface Material Tokens

/// Visual design system style independent of Light/Dark mode.
public enum KernThemeStyle: String, Sendable, Equatable, CaseIterable {
    case obsidianDeck
    case appleVibrancy
    case auroraGlass
    case carbonPrecision
    case materialTonal
    case swissEditorial
    case neoBrutal
}

/// Surface materiality mode controlling window backdrop and card rendering.
public enum KernSurfaceMaterial: String, Sendable, Equatable {
    case solid
    case appleVibrancy
    case auroraGlass
    case flatGrid
    case brutalHard
}

/// Shadow descriptor supporting soft elevation, zero shadows, and hard Neo-Brutal offsets.
public struct KernShadowToken: Sendable, Equatable {
    public let color: Color
    public let radius: CGFloat
    public let x: CGFloat
    public let y: CGFloat

    public init(color: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }

    public static let none = KernShadowToken(color: .clear, radius: 0, x: 0, y: 0)
}

// MARK: - Theme Style Environment Key

private struct KernThemeStyleKey: EnvironmentKey {
    static let defaultValue: KernThemeStyle = .appleVibrancy
}

public extension EnvironmentValues {
    /// Active visual theme style propagated across the view hierarchy.
    var kernThemeStyle: KernThemeStyle {
        get { self[KernThemeStyleKey.self] }
        set { self[KernThemeStyleKey.self] = newValue }
    }
}

public extension View {
    /// Injects an explicit `KernThemeStyle` into the SwiftUI environment.
    func kernThemeStyle(_ style: KernThemeStyle) -> some View {
        environment(\.kernThemeStyle, style)
    }
}

// MARK: - Window Backdrop Renderer

/// Renders the full-window background tailored to the active theme style's materiality.
public struct KernWindowBackdropView: View {
    public let palette: KernPalette

    public init(palette: KernPalette) {
        self.palette = palette
    }

    public var body: some View {
        switch palette.surfaceMaterial {
        case .appleVibrancy:
            ZStack {
                palette.windowBg
                VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
                    .opacity(0.82)
                LinearGradient(
                    colors: [
                        palette.cpuCyan.opacity(palette.isDark ? 0.05 : 0.04),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .ignoresSafeArea()

        case .auroraGlass:
            let orbs = palette.ambientColors
            let c0 = orbs.indices.contains(0) ? orbs[0] : palette.cpuCyan
            let c1 = orbs.indices.contains(1) ? orbs[1] : palette.memoryPurple
            let c2 = orbs.indices.contains(2) ? orbs[2] : palette.networkEmerald

            ZStack {
                palette.windowBg
                RadialGradient(
                    colors: [c0.opacity(palette.isDark ? 0.24 : 0.16), .clear],
                    center: UnitPoint(x: 0.15, y: 0.14),
                    startRadius: 20,
                    endRadius: 560
                )
                RadialGradient(
                    colors: [c1.opacity(palette.isDark ? 0.22 : 0.14), .clear],
                    center: UnitPoint(x: 0.85, y: 0.22),
                    startRadius: 20,
                    endRadius: 520
                )
                RadialGradient(
                    colors: [c2.opacity(palette.isDark ? 0.16 : 0.11), .clear],
                    center: UnitPoint(x: 0.52, y: 0.92),
                    startRadius: 20,
                    endRadius: 500
                )
            }
            .ignoresSafeArea()

        case .solid, .flatGrid, .brutalHard:
            palette.windowBg
                .ignoresSafeArea()
        }
    }
}
