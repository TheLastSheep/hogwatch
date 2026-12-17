import KernCore
import KernViewLogic
import SwiftUI

public struct OverviewStripView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let snap = store.snapshot ?? .empty
        let lang = store.lang
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode

        HStack(spacing: 8) {
            cpuCard(snap: snap, palette: palette, lang: lang)
            memoryCard(snap: snap, palette: palette, lang: lang, byteUnit: byteUnit)
            diskCard(snap: snap, palette: palette, lang: lang, byteUnit: byteUnit)
            networkCard(snap: snap, palette: palette, lang: lang, byteUnit: byteUnit, netUnit: netUnit)
            gpuCard(snap: snap, palette: palette, lang: lang)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.chromeBackground)
    }

    // MARK: - 5 Cards

    @ViewBuilder
    private func cpuCard(snap: SystemSnapshot, palette: KernPalette, lang: AppLanguage) -> some View {
        let cpuVal = splitPercent(snap.cpu.totalPercent)
        let freq = snap.cpu.frequencyGHz.map { Formatters.formatCpuSpeed($0, estimated: snap.cpu.isFrequencyEstimated) }
        let watts = snap.cpu.packageWatts.map { Formatters.formatWatts($0) }
        let temp = snap.cpu.temperatureCelsius.map { Formatters.formatTemp($0, fahrenheit: store.settings.temperatureFahrenheit) }
        let subtitle = [freq, watts ?? temp].compactMap { $0 }.joined(separator: "  ")
        let fallbackSub = subtitle.isEmpty ? "\(snap.hostSpecs.pCoreCount)P+\(snap.hostSpecs.eCoreCount)E" : subtitle

        overviewCard(
            title: L10n.text(.overviewCpu, lang: lang),
            dotColor: palette.cpuCyan,
            scaleText: "100%",
            primaryNumber: cpuVal.number,
            primaryUnit: cpuVal.unit,
            subtitle: fallbackSub,
            values: store.cpuHistory,
            secondaryValues: store.settings.showKernelCpuOverlay ? store.kernelCpuHistory : nil,
            maxScale: 100.0,
            palette: palette
        ) {
            store.jumpToPerformance(.cpu)
        }
    }

    @ViewBuilder
    private func memoryCard(snap: SystemSnapshot, palette: KernPalette, lang: AppLanguage, byteUnit: ByteUnitMode) -> some View {
        let usedText = Formatters.formatBytes(snap.memory.usedBytes, unit: byteUnit)
        let totalText = Formatters.formatBytes(snap.memory.totalBytes, unit: byteUnit)
        let usedParts = splitValueAndUnit(usedText)
        let pctStr = Formatters.formatPercent(snap.memory.usedPercent)

        overviewCard(
            title: L10n.text(.overviewMemory, lang: lang),
            dotColor: palette.memoryPurple,
            scaleText: totalText,
            primaryNumber: usedParts.value,
            primaryUnit: "/ \(totalText)",
            subtitle: pctStr,
            values: store.memoryHistory,
            secondaryValues: nil,
            maxScale: 100.0,
            palette: palette
        ) {
            store.jumpToPerformance(.memory)
        }
    }

    @ViewBuilder
    private func diskCard(snap: SystemSnapshot, palette: KernPalette, lang: AppLanguage, byteUnit: ByteUnitMode) -> some View {
        let totalRead = snap.disks.reduce(UInt64(0)) { $0 &+ $1.readBytesPerSec }
        let totalWrite = snap.disks.reduce(UInt64(0)) { $0 &+ $1.writeBytesPerSec }
        let totalRate = Double(totalRead &+ totalWrite)
        let peakObserved = max(store.diskReadHistory.max() ?? 0, store.diskWriteHistory.max() ?? 0)
        let ceiling = Formatters.rateCeiling(for: peakObserved, unit: byteUnit)
        let rateParts = splitValueAndUnit(Formatters.formatByteRate(totalRate, unit: byteUnit))
        let activePct = snap.disks.map(\.activePercent).max() ?? 0
        let firstDiskId = snap.disks.first?.bsdName ?? "disk0"

        overviewCard(
            title: L10n.text(.overviewDisk, lang: lang),
            dotColor: palette.diskAmber,
            scaleText: Formatters.formatByteRate(ceiling, unit: byteUnit),
            primaryNumber: rateParts.value,
            primaryUnit: rateParts.unit,
            subtitle: "\(L10n.text(.overviewActive, lang: lang)) \(Formatters.formatPercent(activePct))",
            values: store.diskReadHistory,
            secondaryValues: store.diskWriteHistory,
            maxScale: ceiling,
            palette: palette
        ) {
            store.jumpToPerformance(.disk(firstDiskId))
        }
    }

    @ViewBuilder
    private func networkCard(
        snap: SystemSnapshot,
        palette: KernPalette,
        lang: AppLanguage,
        byteUnit: ByteUnitMode,
        netUnit: NetRateUnitMode
    ) -> some View {
        let ifs = snap.networks.filter { $0.interfaceType.lowercased() != "loopback" && $0.bsdName != "lo0" }
        let rx = Double(ifs.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec })
        let tx = Double(ifs.reduce(UInt64(0)) { $0 &+ $1.txBytesPerSec })
        let peakObserved = max(store.netRxHistory.max() ?? 0, store.netTxHistory.max() ?? 0)
        let ceiling = Formatters.rateCeiling(for: peakObserved, unit: byteUnit)
        let totalParts = splitValueAndUnit(Formatters.formatNetworkRate(rx + tx, byteUnit: byteUnit, netUnit: netUnit))
        let rxStr = Formatters.formatNetworkRate(rx, byteUnit: byteUnit, netUnit: netUnit)
        let txStr = Formatters.formatNetworkRate(tx, byteUnit: byteUnit, netUnit: netUnit)
        let primaryIf = ifs.first(where: \.isPrimary)?.bsdName ?? ifs.first?.bsdName ?? "en0"

        overviewCard(
            title: L10n.text(.overviewNetwork, lang: lang),
            dotColor: palette.networkEmerald,
            scaleText: Formatters.formatNetworkRate(ceiling, byteUnit: byteUnit, netUnit: netUnit),
            primaryNumber: totalParts.value,
            primaryUnit: totalParts.unit,
            subtitle: "\(L10n.text(.overviewRx, lang: lang)) \(rxStr)  \(L10n.text(.overviewTx, lang: lang)) \(txStr)",
            values: store.netRxHistory,
            secondaryValues: store.netTxHistory,
            maxScale: ceiling,
            palette: palette
        ) {
            store.jumpToPerformance(.network(primaryIf))
        }
    }

    @ViewBuilder
    private func gpuCard(snap: SystemSnapshot, palette: KernPalette, lang: AppLanguage) -> some View {
        let gpu = snap.gpus.first
        let utilParts = splitPercent(gpu?.utilizationPercent ?? 0)
        let temp = gpu?.temperatureCelsius.map { Formatters.formatTemp($0, fahrenheit: store.settings.temperatureFahrenheit) }
        let watts = gpu?.powerWatts.map { Formatters.formatWatts($0) }
        let detail = [temp, watts].compactMap { $0 }.joined(separator: "  ")
        let fallback = gpu.map { "\($0.name)\($0.coreCount.map { " · \($0)C" } ?? "")" } ?? "Apple GPU"

        overviewCard(
            title: L10n.text(.overviewGpu, lang: lang),
            dotColor: palette.gpuRose,
            scaleText: "100%",
            primaryNumber: utilParts.number,
            primaryUnit: utilParts.unit,
            subtitle: detail.isEmpty ? fallback : detail,
            values: store.gpuHistory,
            secondaryValues: nil,
            maxScale: 100.0,
            palette: palette
        ) {
            store.jumpToPerformance(.gpu)
        }
    }

    // MARK: - Shared Card Template

    @ViewBuilder
    private func overviewCard(
        title: String,
        dotColor: Color,
        scaleText: String,
        primaryNumber: String,
        primaryUnit: String,
        subtitle: String,
        values: [Double],
        secondaryValues: [Double]?,
        maxScale: Double,
        palette: KernPalette,
        onTap: @escaping () -> Void
    ) -> some View {
        Button(action: onTap) {
            ZStack(alignment: .bottomTrailing) {
                SparklineCanvas(
                    values: values,
                    secondaryValues: secondaryValues,
                    minScale: 0,
                    maxScale: maxScale,
                    accentColor: dotColor,
                    secondaryColor: dotColor.opacity(0.55),
                    scaleLabel: nil,
                    showCeilingHairline: true,
                    leftFadeMask: true,
                    lineWidth: 1.5,
                    fillOpacity: 0.22
                )
                .frame(height: 56)
                .padding(.top, 24)
                .padding(.leading, 10)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        KernStatusDot(color: dotColor, size: 6)
                        Text(title)
                            .font(KernFont.cardTitle(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                        Spacer(minLength: 4)
                        Text(scaleText)
                            .font(KernFont.metricLabel(size: 10))
                            .foregroundStyle(palette.textMuted)
                            .lineLimit(1)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(primaryNumber)
                            .font(KernFont.heroValue(size: 25, weight: .light))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Text(primaryUnit)
                            .font(KernFont.metricLabel(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }

                    Text(subtitle)
                        .font(KernFont.metricLabel(size: 10.5))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 88, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .kernCard(cornerRadius: 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func splitPercent(_ pct: Double) -> (number: String, unit: String) {
        let formatted = Formatters.formatPercent(pct)
        if formatted.hasSuffix("%") {
            return (String(formatted.dropLast()), "%")
        }
        return (formatted, "")
    }

    private func splitValueAndUnit(_ text: String) -> (value: String, unit: String) {
        let parts = text.split(separator: " ", maxSplits: 1)
        if parts.count == 2 {
            return (String(parts[0]), String(parts[1]))
        }
        return (text, "")
    }
}
