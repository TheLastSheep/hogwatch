import KernCore
import KernViewLogic
import SwiftUI

struct ThemeQuickPickerPopover: View {
    @ObservedObject var store: AppStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    var body: some View {
        let resolvedScheme = store.effectiveColorScheme ?? systemColorScheme
        let palette = paletteOverride ?? KernPalette.resolve(resolvedScheme, style: store.settings.themeStyle)
        let lang = store.lang

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.cpuCyan)
                Text(L10n.text(.quickThemeSwitcher, lang: lang))
                    .font(KernFont.cardTitle(size: 12.5))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
            }

            Picker("", selection: Binding(
                get: { store.settings.themeMode },
                set: { mode in store.updateSettings { $0.themeMode = mode } }
            )) {
                ForEach(AppThemeMode.allCases, id: \.self) { mode in
                    Text(L10n.themeMode(mode, lang: lang)).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            Divider().overlay(palette.subtleDivider)

            VStack(spacing: 4) {
                ForEach(AppThemeStyle.allCases, id: \.self) { style in
                    let preview = KernPalette.resolve(resolvedScheme, style: style)
                    let isSelected = store.settings.themeStyle == style
                    Button {
                        store.updateSettings { $0.themeStyle = style }
                    } label: {
                        HStack(spacing: 8) {
                            swatchChip(preview: preview)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L10n.themeStyle(style, lang: lang))
                                    .font(KernFont.tableCell(size: 12, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L10n.themeStyleBadge(style))
                                    .font(KernFont.metricLabel(size: 10))
                                    .foregroundStyle(palette.textMuted)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(palette.cpuCyan)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: palette.resolveCardRadius(6), style: .continuous)
                                .fill(isSelected ? palette.rowSelected : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 268)
        .background(KernWindowBackdropView(palette: palette))
        .kernPalette(palette)
        .preferredColorScheme(store.effectiveColorScheme)
    }

    private func swatchChip(preview: KernPalette) -> some View {
        HStack(spacing: 2) {
            Circle().fill(preview.cpuCyan).frame(width: 6, height: 6)
            Circle().fill(preview.memoryPurple).frame(width: 6, height: 6)
            Circle().fill(preview.diskAmber).frame(width: 6, height: 6)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: preview.resolveCardRadius(5), style: .continuous)
                .fill(preview.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: preview.resolveCardRadius(5), style: .continuous)
                .strokeBorder(preview.border, lineWidth: min(1.5, preview.cardBorderWidth))
        )
    }
}
