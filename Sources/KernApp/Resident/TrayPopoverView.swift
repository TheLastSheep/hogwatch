import KernCore
import KernViewLogic
import SwiftUI

public struct TrayPopoverView: View {
    @ObservedObject public var store: AppStore
    public let onOpenMainWindow: () -> Void
    public let onOpenSettings: () -> Void
    public let onQuit: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    public init(
        store: AppStore,
        onOpenMainWindow: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.store = store
        self.onOpenMainWindow = onOpenMainWindow
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
    }

    public var body: some View {
        let resolvedScheme = store.effectiveColorScheme ?? colorScheme
        let palette = KernPalette.resolve(resolvedScheme, style: store.settings.themeStyle)
        let snap = store.snapshot ?? .empty
        let lang = store.lang
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode

        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 8) {
                KernLogoView(size: 20, paddedForDock: false)
                Text("HogWatch")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("v\(AppStore.appVersion)")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
                Spacer()
                KernBadgePill(
                    store.isPaused ? L10n.text(.statusPaused, lang: lang) : (lang == .zhHans ? "实时" : "Live"),
                    style: .tinted(store.isPaused ? palette.diskAmber : palette.networkEmerald),
                    leadingDot: store.isPaused ? palette.diskAmber : palette.networkEmerald,
                    fontSize: 10
                )
            }

            // 4 Live Mini-Charts
            let netIfs = snap.networks.filter { $0.interfaceType.lowercased() != "loopback" && $0.bsdName != "lo0" }
            let netTotal = Double(netIfs.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec &+ $1.txBytesPerSec })
            let primaryIf = netIfs.first(where: \.isPrimary)?.bsdName ?? netIfs.first?.bsdName ?? "en0"
            let netCeil = Formatters.rateCeiling(for: max(store.netRxHistory.max() ?? 0, store.netTxHistory.max() ?? 0), unit: byteUnit)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                miniCard(
                    title: L10n.text(.overviewCpu, lang: lang),
                    value: Formatters.formatPercent(snap.cpu.totalPercent),
                    values: store.cpuHistory,
                    maxScale: 100,
                    color: palette.cpuCyan,
                    palette: palette
                ) {
                    onOpenMainWindow()
                    store.jumpToPerformance(.cpu)
                }

                miniCard(
                    title: L10n.text(.overviewMemory, lang: lang),
                    value: Formatters.formatBytes(snap.memory.usedBytes, unit: byteUnit),
                    values: store.memoryHistory,
                    maxScale: 100,
                    color: palette.memoryPurple,
                    palette: palette
                ) {
                    onOpenMainWindow()
                    store.jumpToPerformance(.memory)
                }

                miniCard(
                    title: L10n.text(.overviewGpu, lang: lang),
                    value: Formatters.formatPercent(snap.gpus.first?.utilizationPercent ?? 0),
                    values: store.gpuHistory,
                    maxScale: 100,
                    color: palette.gpuRose,
                    palette: palette
                ) {
                    onOpenMainWindow()
                    store.jumpToPerformance(.gpu)
                }

                miniCard(
                    title: L10n.text(.overviewNetwork, lang: lang),
                    value: Formatters.formatNetworkRate(netTotal, byteUnit: byteUnit, netUnit: netUnit),
                    values: store.netRxHistory,
                    maxScale: netCeil,
                    color: palette.networkEmerald,
                    palette: palette
                ) {
                    onOpenMainWindow()
                    store.jumpToPerformance(.network(primaryIf))
                }
            }

            // Top 3 CPU Processes
            VStack(alignment: .leading, spacing: 5) {
                Text(lang == .zhHans ? "Top 进程" : "Top CPU Processes")
                    .font(KernFont.cardTitle(size: 11))
                    .foregroundStyle(palette.textSecondary)

                let top3 = Array(snap.processes.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(3))
                ForEach(top3) { proc in
                    Button {
                        onOpenMainWindow()
                        store.jumpToProcess(pid: proc.pid)
                    } label: {
                        HStack(spacing: 8) {
                            Text(proc.displayName)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(Formatters.formatPercent(proc.cpuPercent))
                                .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.cpuCyan)
                            Text(Formatters.formatBytes(proc.memoryBytes, unit: byteUnit))
                                .font(KernFont.monoDigit(size: 10.5))
                                .foregroundStyle(palette.textMuted)
                                .frame(width: 60, alignment: .trailing)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().overlay(palette.subtleDivider)

            // Action Buttons
            HStack(spacing: 8) {
                Button(lang == .zhHans ? "打开 HogWatch" : "Open HogWatch") {
                    onOpenMainWindow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(store.isPaused ? (lang == .zhHans ? "恢复" : "Resume") : (lang == .zhHans ? "暂停" : "Pause")) {
                    store.togglePause()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(lang == .zhHans ? "退出" : "Quit") {
                    onQuit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(palette.destructiveRed)
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(KernWindowBackdropView(palette: palette))
        .kernPalette(palette)
        .kernThemeStyle(store.settings.themeStyle)
        .preferredColorScheme(store.effectiveColorScheme)
    }

    @ViewBuilder
    private func miniCard(
        title: String,
        value: String,
        values: [Double],
        maxScale: Double,
        color: Color,
        palette: KernPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                SparklineCanvas(
                    values: values,
                    minScale: 0,
                    maxScale: maxScale,
                    accentColor: color,
                    showCeilingHairline: false,
                    leftFadeMask: true,
                    lineWidth: 1.3,
                    fillOpacity: 0.22
                )
                .frame(height: 28)
                .padding(.leading, 22)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        KernStatusDot(color: color, size: 5)
                        Text(title)
                            .font(KernFont.metricLabel(size: 10))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                    }
                    Text(value)
                        .font(KernFont.monoDigit(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                }
                .padding(8)
            }
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .kernCard(cornerRadius: 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
