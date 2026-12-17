import KernCore
import KernViewLogic
import SwiftUI

public struct StatusBarView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride
    @State private var intervalPopoverPresented = false

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let snap = store.snapshot ?? .empty
        let lang = store.lang
        let byteUnit = store.settings.byteUnitMode

        GeometryReader { geo in
            let w = geo.size.width
            HStack(spacing: 14) {
                Text("v\(AppStore.appVersion)")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)

                if w >= 520 {
                    statusMetric(L10n.text(.statusThreads, lang: lang), Formatters.formatCount(snap.totalThreads), palette: palette)
                }
                if w >= 640 {
                    statusMetric(L10n.text(.statusOpenFds, lang: lang), Formatters.formatCount(snap.totalOpenFds), palette: palette)
                }
                if w >= 780 {
                    statusMetric(L10n.text(.statusCached, lang: lang), Formatters.formatBytes(snap.memory.cachedBytes, unit: byteUnit), palette: palette)
                }
                if w >= 920 {
                    statusMetric(L10n.text(.perfMemSwap, lang: lang), Formatters.formatBytes(snap.memory.swapUsedBytes, unit: byteUnit), palette: palette)
                }
                if w >= 1080 {
                    statusMetric(L10n.text(.statusUptimePrefix, lang: lang), Formatters.formatUptime(snap.uptimeSeconds, lang: lang), palette: palette)
                }

                Spacer(minLength: 8)

                if store.isOrderFrozen {
                    KernBadgePill(L10n.text(.processOrderFrozen, lang: lang), style: .tinted(palette.diskAmber), fontSize: 10)
                }

                // Refresh interval selector + Pause/Resume
                HStack(spacing: 6) {
                    Button {
                        intervalPopoverPresented.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            KernStatusDot(
                                color: store.isPaused ? palette.diskAmber : palette.cpuCyan,
                                size: 6,
                                glowing: !store.isPaused
                            )
                            Text(refreshLabel(lang: lang))
                                .font(KernFont.metricLabel(size: 11))
                                .foregroundStyle(palette.textSecondary)
                            Image(systemName: "chevron.up")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(palette.textMuted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.elevated))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $intervalPopoverPresented, arrowEdge: .top) {
                        intervalPickerPopover(palette: palette, lang: lang)
                    }

                    Button {
                        store.togglePause()
                    } label: {
                        Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(store.isPaused ? palette.diskAmber : palette.textSecondary)
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.elevated))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(store.isPaused ? (lang == .zhHans ? "恢复刷新" : "Resume") : (lang == .zhHans ? "暂停刷新" : "Pause"))
                }

                // Privilege badge
                HStack(spacing: 4) {
                    Image(systemName: snap.isElevated ? "checkmark.shield.fill" : "shield")
                        .font(.system(size: 10.5))
                        .foregroundStyle(snap.isElevated ? palette.networkEmerald : palette.textMuted)
                    Text(L10n.text(snap.isElevated ? .statusElevatedAdmin : .statusStandardUser, lang: lang))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(snap.isElevated ? palette.networkEmerald : palette.textSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.elevated))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 30)
        .background(palette.chromeBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.subtleDivider).frame(height: 1)
        }
    }

    @ViewBuilder
    private func statusMetric(_ label: String, _ value: String, palette: KernPalette) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textMuted)
            Text(value)
                .font(KernFont.monoDigit(size: 11, weight: .medium))
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private func intervalPickerPopover(palette: KernPalette, lang: AppLanguage) -> some View {
        let options: [(String, Double)] = [
            ("0.5s", 0.5),
            ("1s", 1.0),
            ("2s", 2.0),
            ("5s", 5.0)
        ]
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text(.settingsSampleInterval, lang: lang))
                .font(KernFont.cardTitle(size: 11))
                .foregroundStyle(palette.textMuted)
                .padding(.horizontal, 8)
                .padding(.top, 4)

            ForEach(options, id: \.1) { title, seconds in
                let selected = abs(store.settings.sampleIntervalSeconds - seconds) < 0.05
                Button {
                    store.setSampleInterval(seconds)
                    intervalPopoverPresented = false
                } label: {
                    HStack {
                        Text(title)
                            .font(KernFont.monoDigit(size: 12))
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(palette.cpuCyan)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(selected ? palette.rowSelected : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 148)
    }

    private func refreshLabel(lang: AppLanguage) -> String {
        if store.isPaused {
            return L10n.text(.statusPaused, lang: lang)
        }
        let sec = store.settings.sampleIntervalSeconds
        let num = sec == floor(sec) ? String(Int(sec)) : String(format: "%.1f", sec)
        return lang == .zhHans ? "每 \(num) 秒刷新" : "Every \(num)s"
    }
}
