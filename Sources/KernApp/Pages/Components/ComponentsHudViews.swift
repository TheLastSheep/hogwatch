import KernCore
import KernViewLogic
import SwiftUI

struct ComponentsHudConfigView: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    var body: some View {
        let lang = store.lang
        let hud = store.settings.desktopHud

        VStack(alignment: .leading, spacing: 14) {
            KernSectionHeader(L10n.text(.compHudTitle, lang: lang), dotColor: palette.memoryPurple) {
                KernBadgePill(
                    hud.enabled ? L10n.text(.commonEnabled, lang: lang) : L10n.text(.commonDisabled, lang: lang),
                    style: .tinted(hud.enabled ? palette.networkEmerald : palette.textMuted),
                    fontSize: 10
                )
            }

            hudLivePreviewCard(hud: hud, lang: lang)

            VStack(spacing: 10) {
                toggleRow(L10n.text(.compHudEnable, lang: lang), isOn: hudBinding(\.enabled))
                Divider().overlay(palette.subtleDivider)
                toggleRow(L10n.text(.compHudAlwaysOnTop, lang: lang), isOn: hudBinding(\.alwaysOnTop))
                Divider().overlay(palette.subtleDivider)
                toggleRow(L10n.text(.compHudCompactMode, lang: lang), isOn: hudBinding(\.compactMode))
                Divider().overlay(palette.subtleDivider)

                HStack {
                    Text(L10n.text(.compHudOpacity, lang: lang))
                        .font(KernFont.tableCell(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { store.settings.desktopHud.opacity },
                            set: { v in store.updateSettings { $0.desktopHud.opacity = v } }
                        ),
                        in: 0.25...1.0,
                        step: 0.05
                    )
                    .frame(width: 180)
                    Text("\(Int((hud.opacity * 100).rounded()))%")
                        .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 42, alignment: .trailing)
                }

                Divider().overlay(palette.subtleDivider)

                thresholdSlider(
                    title: lang == .zhHans ? "警告阈值 (琥珀色)" : "Warning Threshold",
                    value: Binding(
                        get: { store.settings.desktopHud.warningThreshold },
                        set: { v in store.updateSettings { $0.desktopHud.warningThreshold = v } }
                    ),
                    range: 40...90,
                    step: 5,
                    color: palette.diskAmber
                )
                thresholdSlider(
                    title: lang == .zhHans ? "严重阈值 (红色)" : "Critical Threshold",
                    value: Binding(
                        get: { store.settings.desktopHud.criticalThreshold },
                        set: { v in store.updateSettings { $0.desktopHud.criticalThreshold = v } }
                    ),
                    range: max(hud.warningThreshold + 5, 50)...99,
                    step: 1,
                    color: palette.destructiveRed
                )

                Divider().overlay(palette.subtleDivider)

                HStack {
                    Text(lang == .zhHans ? "悬浮窗坐标重置" : "HUD Window Position")
                        .font(KernFont.tableCell(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Button(L10n.text(.compHudResetPosition, lang: lang)) {
                        store.resetDesktopHudPosition()
                        store.showToast(lang == .zhHans ? "悬浮窗位置已重置" : "HUD position reset")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .kernCard(cornerRadius: 8, padding: 14)

            metricsSelectionCard(lang: lang)
        }
    }

    private func hudLivePreviewCard(hud: DesktopHudConfig, lang: AppLanguage) -> some View {
        let snap = store.snapshot
        let cpuVal = snap?.cpu.totalPercent ?? 24
        let memVal = snap?.memory.usedPercent ?? 48
        let gpuVal = snap?.gpus.first?.utilizationPercent ?? 12
        let diskRate = Double((snap?.disks.first?.readBytesPerSec ?? 0) &+ (snap?.disks.first?.writeBytesPerSec ?? 0))
        let netIfs = snap?.networks.filter { $0.bsdName != "lo0" } ?? []
        let netRate = Double(netIfs.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec &+ $1.txBytesPerSec })

        return VStack(alignment: .leading, spacing: 8) {
            Text(lang == .zhHans ? "悬浮窗实时预览" : "Live HUD Preview")
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textMuted)

            HStack {
                Spacer()
                VStack(alignment: .leading, spacing: hud.compactMode ? 4 : 6) {
                    HStack(spacing: 6) {
                        KernLogoView(size: 14)
                        Text("HogWatch HUD")
                            .font(KernFont.cardTitle(size: 11))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if hud.showTempPower, let temp = snap?.cpu.temperatureCelsius {
                            Text(Formatters.formatTemp(temp, fahrenheit: store.settings.temperatureFahrenheit))
                                .font(KernFont.monoDigit(size: 10.5))
                                .foregroundStyle(palette.diskAmber)
                        }
                        if hud.showTempPower, let watts = snap?.cpu.packageWatts {
                            Text(Formatters.formatWatts(watts))
                                .font(KernFont.monoDigit(size: 10.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }

                    HStack(spacing: 12) {
                        if hud.showCpu {
                            hudStat("CPU", Formatters.formatPercent(cpuVal), color: thresholdColor(cpuVal, normal: palette.cpuCyan))
                        }
                        if hud.showMemory {
                            hudStat(L10n.text(.overviewMemory, lang: lang), Formatters.formatPercent(memVal), color: thresholdColor(memVal, normal: palette.memoryPurple))
                        }
                        if hud.showDisk {
                            hudStat(L10n.text(.overviewDisk, lang: lang), Formatters.formatByteRate(diskRate, unit: store.settings.byteUnitMode), color: palette.diskAmber)
                        }
                        if hud.showNetwork {
                            hudStat(L10n.text(.overviewNetwork, lang: lang), Formatters.formatNetworkRate(netRate, byteUnit: store.settings.byteUnitMode, netUnit: store.settings.netRateUnitMode), color: palette.networkEmerald)
                        }
                        if hud.showGpu {
                            hudStat("GPU", Formatters.formatPercent(gpuVal), color: thresholdColor(gpuVal, normal: palette.gpuRose))
                        }
                        if hud.showBattery, let bat = snap?.battery, bat.isPresent {
                            hudStat(lang == .zhHans ? "电池" : "Bat", Formatters.formatPercent(bat.chargePercent), color: palette.batteryLime)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, hud.compactMode ? 7 : 10)
                .frame(minWidth: 320, maxWidth: 480)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.surfaceCard.opacity(hud.opacity)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
                .shadow(color: Color.black.opacity(palette.isDark ? 0.40 : 0.12), radius: 10, y: 4)
                Spacer()
            }
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.elevated))
        }
        .kernCard(cornerRadius: 8, padding: 14)
    }

    private func metricsSelectionCard(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text(.compHudMetrics, lang: lang))
                .font(KernFont.cardTitle(size: 12.5))
                .foregroundStyle(palette.textPrimary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
                Toggle("CPU", isOn: hudBinding(\.showCpu))
                Toggle(L10n.text(.overviewMemory, lang: lang), isOn: hudBinding(\.showMemory))
                Toggle(L10n.text(.overviewDisk, lang: lang), isOn: hudBinding(\.showDisk))
                Toggle(L10n.text(.overviewNetwork, lang: lang), isOn: hudBinding(\.showNetwork))
                Toggle("GPU", isOn: hudBinding(\.showGpu))
                Toggle(lang == .zhHans ? "电池电量" : "Battery", isOn: hudBinding(\.showBattery))
                Toggle(lang == .zhHans ? "温度与功耗" : "Temp & Power", isOn: hudBinding(\.showTempPower))
            }
            .toggleStyle(.checkbox)
            .font(KernFont.metricLabel(size: 12))
        }
        .kernCard(cornerRadius: 8, padding: 14)
    }

    private func hudStat(_ title: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(KernFont.metricLabel(size: 9.5))
                .foregroundStyle(palette.textMuted)
            Text(value)
                .font(KernFont.monoDigit(size: 12, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private func thresholdColor(_ val: Double, normal: Color) -> Color {
        let hud = store.settings.desktopHud
        if val >= hud.criticalThreshold { return palette.destructiveRed }
        if val >= hud.warningThreshold { return palette.diskAmber }
        return normal
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(KernFont.tableCell(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(KernSwitchToggleStyle(palette: palette))
        }
    }

    private func thresholdSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double = 5, color: Color) -> some View {
        HStack {
            HStack(spacing: 5) {
                KernStatusDot(color: color, size: 6)
                Text(title)
                    .font(KernFont.tableCell(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
            }
            Spacer()
            Slider(value: value, in: range, step: step)
                .frame(width: 180)
            Text("\(Int(value.wrappedValue.rounded()))%")
                .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 42, alignment: .trailing)
        }
    }

    private func hudBinding(_ keyPath: WritableKeyPath<DesktopHudConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.settings.desktopHud[keyPath: keyPath] },
            set: { newVal in
                store.updateSettings { $0.desktopHud[keyPath: keyPath] = newVal }
            }
        )
    }
}
