import KernCore
import KernViewLogic
import SwiftUI

struct SettingsThemeStyleGallery: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette
    @Environment(\.colorScheme) private var systemColorScheme

    private let columns = [
        GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 10)
    ]

    var body: some View {
        let lang = store.lang
        let resolvedScheme = store.effectiveColorScheme ?? systemColorScheme

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text(.settingsThemeStyle, lang: lang))
                        .font(KernFont.tableCell(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(L10n.text(.settingsThemeStyleHint, lang: lang))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textMuted)
                }
                Spacer()
                KernBadgePill(
                    L10n.themeStyle(store.settings.themeStyle, lang: lang),
                    style: .tinted(palette.cpuCyan),
                    fontSize: 10
                )
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(AppThemeStyle.allCases, id: \.self) { style in
                    ThemeStylePreviewCard(
                        style: style,
                        previewPalette: KernPalette.resolve(resolvedScheme, style: style),
                        activePalette: palette,
                        isSelected: store.settings.themeStyle == style,
                        lang: lang
                    ) {
                        store.updateSettings { $0.themeStyle = style }
                    }
                }
            }
        }
    }
}

private struct ThemeStylePreviewCard: View {
    let style: AppThemeStyle
    let previewPalette: KernPalette
    let activePalette: KernPalette
    let isSelected: Bool
    let lang: AppLanguage
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                miniatureMockup

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(L10n.themeStyle(style, lang: lang))
                            .font(KernFont.tableCell(size: 12, weight: .semibold))
                            .foregroundStyle(activePalette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(activePalette.cpuCyan)
                        }
                    }

                    HStack(spacing: 4) {
                        Text(L10n.themeStyleBadge(style))
                            .font(KernFont.badge(size: 9.5, weight: .medium))
                            .foregroundStyle(previewPalette.cpuCyan)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: previewPalette.badgeCornerRadius, style: .continuous)
                                    .fill(previewPalette.cpuCyan.opacity(activePalette.isDark ? 0.16 : 0.12))
                            )
                        Spacer(minLength: 0)
                    }

                    Text(L10n.themeStyleDescription(style, lang: lang))
                        .font(KernFont.metricLabel(size: 10.5))
                        .foregroundStyle(activePalette.textMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 26, alignment: .topLeading)
                }
            }
            .padding(10)
            .kernCard(
                cornerRadius: 8,
                isHighlighted: isSelected,
                accentBorder: activePalette.cpuCyan
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var miniatureMockup: some View {
        let cardRadius = previewPalette.resolveCardRadius(6)
        return ZStack {
            previewBackdrop

            VStack(spacing: 5) {
                // Mini header bar + accent dots
                HStack(spacing: 4) {
                    Circle().fill(previewPalette.cpuCyan).frame(width: 5, height: 5)
                    Circle().fill(previewPalette.memoryPurple).frame(width: 5, height: 5)
                    Circle().fill(previewPalette.networkEmerald).frame(width: 5, height: 5)
                    Spacer()
                    RoundedRectangle(cornerRadius: previewPalette.badgeCornerRadius, style: .continuous)
                        .fill(previewPalette.elevated)
                        .frame(width: 24, height: 6)
                }

                // Mini 2-card telemetry row demonstrating actual border, radius & shadow physics
                HStack(spacing: 6) {
                    miniTile(accent: previewPalette.cpuCyan, fillFraction: 0.72, cardRadius: cardRadius)
                    miniTile(accent: previewPalette.gpuRose, fillFraction: 0.48, cardRadius: cardRadius)
                }
            }
            .padding(8)
        }
        .frame(height: 62)
        .clipShape(RoundedRectangle(cornerRadius: previewPalette.resolveCardRadius(6), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: previewPalette.resolveCardRadius(6), style: .continuous)
                .strokeBorder(previewPalette.border, lineWidth: min(previewPalette.cardBorderWidth, 1.5))
        )
    }

    private var previewBackdrop: some View {
        ZStack {
            previewPalette.windowBg
            if previewPalette.surfaceMaterial == .auroraGlass {
                let orbs = previewPalette.ambientColors
                RadialGradient(
                    colors: [(orbs.first ?? previewPalette.cpuCyan).opacity(0.35), .clear],
                    center: .topLeading,
                    startRadius: 2,
                    endRadius: 90
                )
                RadialGradient(
                    colors: [(orbs.dropFirst().first ?? previewPalette.memoryPurple).opacity(0.30), .clear],
                    center: .bottomTrailing,
                    startRadius: 2,
                    endRadius: 90
                )
            } else if previewPalette.surfaceMaterial == .appleVibrancy {
                LinearGradient(
                    colors: [previewPalette.cpuCyan.opacity(0.14), previewPalette.memoryPurple.opacity(0.10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private func miniTile(accent: Color, fillFraction: CGFloat, cardRadius: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(previewPalette.textPrimary.opacity(0.75))
                .frame(width: 26, height: 4)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(previewPalette.subtleDivider)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(accent)
                        .frame(width: max(6, geo.size.width * fillFraction))
                }
            }
            .frame(height: 4)
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .fill(previewPalette.surfaceCard)
                .shadow(
                    color: previewPalette.cardShadow.color,
                    radius: min(previewPalette.cardShadow.radius, 3),
                    x: min(previewPalette.cardShadow.x, 2),
                    y: min(previewPalette.cardShadow.y, 2)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .strokeBorder(previewPalette.border, lineWidth: previewPalette.cardBorderWidth)
        )
    }
}
