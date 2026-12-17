import KernCore
import KernViewLogic
import SwiftUI

struct MemoryPerformanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    let memory: MemorySnapshot
    let hostSpecs: HostSpecs
    let memoryHistory: [Double]
    let memoryType: String?
    let byteUnit: ByteUnitMode
    let lang: AppLanguage

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let usedStr = Formatters.formatBytes(memory.usedBytes, unit: byteUnit)
        let totalStr = Formatters.formatBytes(memory.totalBytes, unit: byteUnit)
        let subtitle = "\(totalStr) · \(memoryType ?? (lang == .zhHans ? "统一内存" : "Unified Memory"))"

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    PerfDetailHeaderView(
                        title: L10n.text(.perfMemTitle, lang: lang),
                        subtitle: subtitle,
                        accent: palette.memoryPurple,
                        heroValue: "\(usedStr) / \(totalStr)",
                        heroDetail: Formatters.formatPercent(memory.usedPercent),
                        palette: palette
                    )
                }

                chartSection(palette: palette)
                compositionSection(palette: palette)
                statsSection(palette: palette)
            }
            .padding(16)
        }
        .background(palette.chromeBackground)
    }

    private func chartSection(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(lang == .zhHans ? "60 秒内存占用率" : "60-Second Memory Usage")
                    .font(KernFont.cardTitle(size: 12))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                pressureBadge(palette: palette)
            }

            PerformanceChartCanvas(
                values: memoryHistory.isEmpty ? [memory.usedPercent] : memoryHistory,
                primaryLabel: L10n.text(.perfMemUsed, lang: lang),
                accentColor: palette.memoryPurple,
                minScale: 0,
                maxScale: 100,
                formatValue: { Formatters.formatPercent($0) }
            )
            .frame(height: 170)
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func compositionSection(palette: KernPalette) -> some View {
        let activeWired = memory.activeBytes &+ memory.wiredBytes
        let modifiedCached = memory.modifiedBytes &+ memory.cachedBytes
        let activeTitle = "\(L10n.text(.perfMemActive, lang: lang)) / \(L10n.text(.perfMemWired, lang: lang))"
        let cachedTitle = "\(L10n.text(.perfMemModified, lang: lang)) / \(L10n.text(.perfMemCached, lang: lang))"

        return VStack(alignment: .leading, spacing: 10) {
            KernSectionHeader(
                lang == .zhHans ? "物理内存分布" : "Physical Memory Composition",
                dotColor: palette.memoryPurple
            ) {
                Text(Formatters.formatBytes(memory.totalBytes, unit: byteUnit))
                    .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
            }

            MemoryCompositionBar(
                activeWiredBytes: activeWired,
                compressedBytes: memory.compressedBytes,
                compressedSavingsBytes: memory.compressedSavingsBytes,
                modifiedCachedBytes: modifiedCached,
                freeBytes: memory.freeBytes,
                totalBytes: max(memory.totalBytes, 1),
                palette: palette,
                barHeight: 20,
                activeTitle: activeTitle,
                compressedTitle: L10n.text(.perfMemCompressed, lang: lang),
                cachedTitle: cachedTitle,
                freeTitle: L10n.text(.perfMemFree, lang: lang),
                formatBytes: { Formatters.formatBytes($0, unit: byteUnit) }
            )
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func statsSection(palette: KernPalette) -> some View {
        let columns = [GridItem(.adaptive(minimum: 165), spacing: 8)]
        let swapText = memory.swapTotalBytes > 0
            ? "\(Formatters.formatBytes(memory.swapUsedBytes, unit: byteUnit)) / \(Formatters.formatBytes(memory.swapTotalBytes, unit: byteUnit))"
            : Formatters.formatBytes(memory.swapUsedBytes, unit: byteUnit)

        return LazyVGrid(columns: columns, spacing: 8) {
            PerfStatTile(label: L10n.text(.perfMemActive, lang: lang), value: Formatters.formatBytes(memory.activeBytes, unit: byteUnit), accent: palette.memoryPurple, palette: palette)
            PerfStatTile(label: L10n.text(.perfMemWired, lang: lang), value: Formatters.formatBytes(memory.wiredBytes, unit: byteUnit), palette: palette)
            PerfStatTile(label: L10n.text(.perfMemCompressed, lang: lang), value: Formatters.formatBytes(memory.compressedBytes, unit: byteUnit), accent: palette.eCorePeriwinkle, palette: palette)
            PerfStatTile(label: L10n.text(.perfMemCompressedSavings, lang: lang), value: Formatters.formatBytes(memory.compressedSavingsBytes, unit: byteUnit), palette: palette)
            PerfStatTile(label: L10n.text(.perfMemCached, lang: lang), value: Formatters.formatBytes(memory.cachedBytes, unit: byteUnit), accent: palette.cpuCyan, palette: palette)
            PerfStatTile(label: L10n.text(.perfMemModified, lang: lang), value: Formatters.formatBytes(memory.modifiedBytes, unit: byteUnit), palette: palette)
            PerfStatTile(label: L10n.text(.perfMemFree, lang: lang), value: Formatters.formatBytes(memory.freeBytes, unit: byteUnit), palette: palette)
            PerfStatTile(label: L10n.text(.perfMemSwap, lang: lang), value: swapText, accent: memory.swapUsedBytes > 0 ? palette.diskAmber : nil, palette: palette)
        }
    }

    private func pressureBadge(palette: KernPalette) -> some View {
        let color: Color = {
            switch memory.pressureLevel {
            case .normal: return palette.networkEmerald
            case .warning: return palette.diskAmber
            case .critical: return palette.destructiveRed
            }
        }()
        let text = "\(L10n.text(.perfMemPressure, lang: lang)): \(L10n.memoryPressure(memory.pressureLevel, lang: lang))"
        return KernBadgePill(text, style: .tinted(color), leadingDot: color, fontSize: 10.5)
    }
}
