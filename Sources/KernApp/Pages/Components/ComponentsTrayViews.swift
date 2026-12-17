import KernCore
import KernViewLogic
import SwiftUI

struct ComponentsTrayConfigView: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    var body: some View {
        let lang = store.lang

        VStack(alignment: .leading, spacing: 14) {
            KernSectionHeader(L10n.text(.compTrayTitle, lang: lang), dotColor: palette.cpuCyan) {
                KernBadgePill(
                    store.settings.showMenuBarExtra ? L10n.text(.commonEnabled, lang: lang) : L10n.text(.commonDisabled, lang: lang),
                    style: .tinted(store.settings.showMenuBarExtra ? palette.networkEmerald : palette.textMuted),
                    fontSize: 10
                )
            }

            VStack(spacing: 10) {
                toggleRow(
                    title: L10n.text(.compShowMenuBarExtra, lang: lang),
                    subtitle: lang == .zhHans ? "在 macOS 顶部菜单栏显示实时系统监控图标" : "Display live telemetry monitor in the macOS menu bar",
                    isOn: Binding(
                        get: { store.settings.showMenuBarExtra },
                        set: { val in store.updateSettings { $0.showMenuBarExtra = val } }
                    )
                )

                Divider().overlay(palette.subtleDivider)

                toggleRow(
                    title: L10n.text(.compKeepInMenuBarOnClose, lang: lang),
                    subtitle: lang == .zhHans ? "关闭主窗口后继续在后台采样并保留托盘图标" : "Continue sampling in background when main window closes",
                    isOn: Binding(
                        get: { store.settings.keepInMenuBarOnClose },
                        set: { val in store.updateSettings { $0.keepInMenuBarOnClose = val } }
                    )
                )

                Divider().overlay(palette.subtleDivider)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang == .zhHans ? "左键点击行为" : "Click Action")
                            .font(KernFont.tableCell(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang == .zhHans ? "选择点击托盘图标时打开悬浮面板或紧凑菜单" : "Open quick popover dashboard or compact menu on click")
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(palette.textMuted)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { store.settings.trayClickMode },
                        set: { mode in store.updateSettings { $0.trayClickMode = mode } }
                    )) {
                        Text(lang == .zhHans ? "弹出面板" : "Popover").tag(TrayClickMode.popover)
                        Text(lang == .zhHans ? "快捷菜单" : "Menu").tag(TrayClickMode.menu)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
            }
            .kernCard(cornerRadius: 8, padding: 14)

            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.text(.compTrayStyleLabel, lang: lang))
                    .font(KernFont.cardTitle(size: 12.5))
                    .foregroundStyle(palette.textPrimary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185, maximum: 240), spacing: 10)], spacing: 10) {
                    ForEach(TrayStyle.allCases, id: \.self) { style in
                        TrayStyleCard(
                            style: style,
                            isSelected: store.settings.trayStyle == style,
                            cpuPercent: store.snapshot?.cpu.totalPercent ?? 18,
                            memPercent: store.snapshot?.memory.usedPercent ?? 45,
                            cpuSeries: store.cpuHistory,
                            pressureLevel: store.snapshot?.memory.pressureLevel ?? .normal,
                            lang: lang,
                            palette: palette
                        ) {
                            store.updateSettings { $0.trayStyle = style }
                        }
                    }
                }
            }
            .kernCard(cornerRadius: 8, padding: 14)
        }
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(KernFont.tableCell(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text(subtitle)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(KernSwitchToggleStyle(palette: palette))
        }
    }
}

// MARK: - Live Tray Style Preview Card

private struct TrayStyleCard: View {
    let style: TrayStyle
    let isSelected: Bool
    let cpuPercent: Double
    let memPercent: Double
    let cpuSeries: [Double]
    let pressureLevel: MemoryPressureLevel
    let lang: AppLanguage
    let palette: KernPalette
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer()
                    trayPreviewCapsule
                    Spacer()
                }
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.subtleDivider, lineWidth: 1))

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(styleDisplayTitle)
                            .font(KernFont.tableCell(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text(styleSubtitle)
                            .font(KernFont.metricLabel(size: 10.5))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.cpuCyan)
                    }
                }
            }
            .padding(10)
            .kernCard(
                cornerRadius: 8,
                isHighlighted: isSelected,
                accentBorder: palette.cpuCyan
            )
        }
        .buttonStyle(.plain)
    }

    private var styleDisplayTitle: String {
        switch style {
        case .appIcon: return lang == .zhHans ? "应用图标" : "App Icon"
        case .sparkColumns: return lang == .zhHans ? "走势" : "Spark Columns"
        case .ringGauge: return lang == .zhHans ? "双环仪表" : "Ring Gauge"
        case .percentNumber: return lang == .zhHans ? "数字" : "Percentage"
        case .runningCat: return lang == .zhHans ? "奔跑" : "Running Cat"
        }
    }

    private var styleSubtitle: String {
        switch style {
        case .appIcon: return lang == .zhHans ? "HogWatch 小猪侦探徽标" : "HogWatch cyber-hog emblem"
        case .sparkColumns: return lang == .zhHans ? "最近采样柱状趋势" : "Recent CPU bar trend"
        case .ringGauge: return lang == .zhHans ? "CPU 与内存双环表盘" : "Dual CPU & memory dial"
        case .percentNumber: return lang == .zhHans ? "实时 CPU 百分比数字" : "Live CPU% readout"
        case .runningCat: return lang == .zhHans ? "CPU 驱动奔跑小猫" : "CPU-paced running cat"
        }
    }

    private var trayPreviewCapsule: some View {
        HStack(spacing: 6) {
            switch style {
            case .appIcon:
                KernLogoView(size: 20)
            case .sparkColumns:
                sparkColumnsPreview
            case .ringGauge:
                ringGaugePreview
            case .percentNumber:
                Text(Formatters.formatPercent(cpuPercent))
                    .font(KernFont.monoDigit(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            case .runningCat:
                RunningCatPreview(cpuPercent: cpuPercent, pressureLevel: pressureLevel, palette: palette)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(palette.surfaceCard))
        .overlay(Capsule().strokeBorder(palette.border, lineWidth: 1))
    }

    private var sparkColumnsPreview: some View {
        let samples = Array(cpuSeries.suffix(6))
        let padded = Array(repeating: 15.0, count: max(0, 6 - samples.count)) + samples
        return HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(Array(padded.enumerated()), id: \.offset) { idx, val in
                let h = max(3, min(18, CGFloat(val / 100.0) * 18))
                RoundedRectangle(cornerRadius: 1)
                    .fill(idx == padded.count - 1 ? palette.cpuCyan : palette.textSecondary)
                    .frame(width: 3, height: h)
            }
        }
        .frame(height: 18, alignment: .bottom)
    }

    private var ringGaugePreview: some View {
        let cpuFrac = max(0.06, min(1.0, cpuPercent / 100.0))
        let memFrac = max(0.06, min(1.0, memPercent / 100.0))
        return ZStack {
            Circle()
                .stroke(palette.cpuCyan.opacity(0.22), lineWidth: 2.4)
                .frame(width: 20, height: 20)
            Circle()
                .trim(from: 0, to: cpuFrac)
                .stroke(palette.cpuCyan, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 20, height: 20)

            Circle()
                .stroke(palette.memoryPurple.opacity(0.22), lineWidth: 2.0)
                .frame(width: 11, height: 11)
            Circle()
                .trim(from: 0, to: memFrac)
                .stroke(palette.memoryPurple, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 11, height: 11)
        }
    }
}

private struct RunningCatPreview: View {
    let cpuPercent: Double
    let pressureLevel: MemoryPressureLevel
    let palette: KernPalette

    var body: some View {
        let interval = max(0.10, 0.36 - (min(max(cpuPercent, 0), 100) / 100.0) * 0.24)
        let catColor: Color = {
            switch pressureLevel {
            case .normal: return palette.textPrimary
            case .warning: return palette.diskAmber
            case .critical: return palette.destructiveRed
            }
        }()

        TimelineView(.periodic(from: .now, by: interval)) { context in
            let step = Int(context.date.timeIntervalSince1970 / interval) % 4
            let bounce: CGFloat = (step % 2 == 0) ? -1.0 : 1.0
            HStack(spacing: 4) {
                Image(systemName: "cat.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(catColor)
                    .offset(y: bounce)
                Text(Formatters.formatPercent(cpuPercent))
                    .font(KernFont.monoDigit(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}
