import SwiftUI

// MARK: - Card & Surface Modifiers

public struct KernCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let cornerRadius: CGFloat
    public let padding: CGFloat?
    public let elevated: Bool
    public let isHighlighted: Bool
    public let accentBorder: Color?

    public init(
        cornerRadius: CGFloat = 8,
        padding: CGFloat? = nil,
        elevated: Bool = false,
        isHighlighted: Bool = false,
        accentBorder: Color? = nil
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.elevated = elevated
        self.isHighlighted = isHighlighted
        self.accentBorder = accentBorder
    }

    public func body(content: Content) -> some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let resolvedRadius = palette.resolveCardRadius(cornerRadius)
        let fillColor = elevated ? palette.elevated : palette.surfaceCard
        let strokeColor: Color = {
            if isHighlighted {
                return accentBorder ?? palette.cpuCyan.opacity(palette.style == .neoBrutal ? 1.0 : 0.72)
            }
            return palette.border
        }()
        let lineWidth = isHighlighted ? max(palette.cardBorderWidth, 1.5) : palette.cardBorderWidth

        Group {
            if let padding {
                content.padding(padding)
            } else {
                content
            }
        }
        .background(
            ZStack {
                if palette.surfaceMaterial == .auroraGlass || palette.surfaceMaterial == .appleVibrancy {
                    RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                        .fill(palette.isDark ? .ultraThinMaterial : .regularMaterial)
                        .opacity(palette.surfaceMaterial == .auroraGlass ? 0.65 : 0.55)
                }
                RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                    .fill(fillColor)
                    .shadow(
                        color: palette.cardShadow.color,
                        radius: palette.cardShadow.radius,
                        x: palette.cardShadow.x,
                        y: palette.cardShadow.y
                    )
                if palette.usesTopSpecularRim {
                    RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(palette.isDark ? 0.07 : 0.35), .clear],
                                startPoint: .topLeading,
                                endPoint: .center
                            )
                        )
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                .strokeBorder(strokeColor, lineWidth: lineWidth)
        )
    }
}

public extension View {
    /// Styles a view as a HogWatch bordered surface card matching the active theme style.
    func kernCard(
        cornerRadius: CGFloat = 8,
        padding: CGFloat? = nil,
        elevated: Bool = false,
        isHighlighted: Bool = false,
        accentBorder: Color? = nil
    ) -> some View {
        modifier(
            KernCardModifier(
                cornerRadius: cornerRadius,
                padding: padding,
                elevated: elevated,
                isHighlighted: isHighlighted,
                accentBorder: accentBorder
            )
        )
    }
}

// MARK: - Reusable Indicators & Badge Pills

/// Small colored dot indicator matching overview cards and status bar telemetry indicators.
public struct KernStatusDot: View {
    public let color: Color
    public let size: CGFloat
    public let glowing: Bool

    public init(color: Color, size: CGFloat = 6, glowing: Bool = false) {
        self.color = color
        self.size = size
        self.glowing = glowing
    }

    public var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: glowing ? color.opacity(0.55) : .clear, radius: 3)
    }
}

/// Compact pill badge adapting corner geometry and border physics to the active theme style.
public struct KernBadgePill: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public enum Style: Sendable {
        case tinted(Color)
        case neutral
        case keycap
        case outline(Color)
    }

    public let text: String
    public let style: Style
    public let leadingDot: Color?
    public let fontSize: CGFloat

    public init(
        _ text: String,
        style: Style = .neutral,
        leadingDot: Color? = nil,
        fontSize: CGFloat = 10
    ) {
        self.text = text
        self.style = style
        self.leadingDot = leadingDot
        self.fontSize = fontSize
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let resolved = colors(for: palette)
        let pillRadius = palette.badgeCornerRadius
        let pillBorderWidth = min(1.5, palette.cardBorderWidth)

        HStack(spacing: 4) {
            if let leadingDot {
                KernStatusDot(color: leadingDot, size: 5)
            }
            Text(text)
                .font(KernFont.badge(size: fontSize, weight: .medium))
                .foregroundStyle(resolved.foreground)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                .fill(resolved.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                .strokeBorder(resolved.border, lineWidth: pillBorderWidth)
        )
    }

    private func colors(for palette: KernPalette) -> (background: Color, border: Color, foreground: Color) {
        switch style {
        case .tinted(let accent):
            return (
                accent.opacity(palette.isDark ? 0.16 : 0.12),
                accent.opacity(palette.isDark ? 0.35 : 0.28),
                accent
            )
        case .neutral:
            return (
                palette.elevated,
                palette.border,
                palette.textSecondary
            )
        case .keycap:
            return (
                palette.elevated,
                palette.border,
                palette.textMuted
            )
        case .outline(let accent):
            return (
                Color.clear,
                accent.opacity(0.55),
                accent
            )
        }
    }
}

/// Compact section header with optional trailing accessory content.
public struct KernSectionHeader<Trailing: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let title: String
    public let dotColor: Color?
    @ViewBuilder public let trailing: () -> Trailing

    public init(
        _ title: String,
        dotColor: Color? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.dotColor = dotColor
        self.trailing = trailing
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        HStack(spacing: 6) {
            if let dotColor {
                KernStatusDot(color: dotColor, size: 6)
            }
            Text(title)
                .font(KernFont.cardTitle(size: 12))
                .foregroundStyle(palette.textSecondary)
            Spacer(minLength: 4)
            trailing()
        }
    }
}

public extension KernSectionHeader where Trailing == EmptyView {
    init(_ title: String, dotColor: Color? = nil) {
        self.init(title, dotColor: dotColor) { EmptyView() }
    }
}
