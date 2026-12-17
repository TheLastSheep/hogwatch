import KernCore
import KernViewLogic
import SwiftUI

struct DiskPerformanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    enum Tab: String, Identifiable {
        case overview
        case detail
        var id: String { rawValue }
    }

    let disk: DiskSnapshot
    let readHistory: [Double]
    let writeHistory: [Double]
    let byteUnit: ByteUnitMode
    let fahrenheit: Bool
    let lang: AppLanguage
    let onRefreshSmart: (() -> Void)?

    @State private var selectedTab: Tab = .overview

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let totalRate = Double(disk.readBytesPerSec &+ disk.writeBytesPerSec)

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                PerfDetailHeaderView(
                    title: "\(disk.model) (\(disk.bsdName))",
                    subtitle: "\(Formatters.formatBytes(disk.capacityBytes, unit: byteUnit)) · \(disk.mediaType)",
                    accent: palette.diskAmber,
                    heroValue: Formatters.formatByteRate(totalRate, unit: byteUnit),
                    heroDetail: "\(L10n.text(.perfDiskActiveTime, lang: lang)) \(Formatters.formatPercent(disk.activePercent))",
                    palette: palette
                )

                HStack {
                    PerfSegmentedTabPicker(
                        tabs: [
                            (.overview, lang == .zhHans ? "概览" : "Overview"),
                            (.detail, lang == .zhHans ? "详情" : "Detail")
                        ],
                        selection: $selectedTab,
                        accent: palette.diskAmber,
                        palette: palette
                    )
                    Spacer()
                    if selectedTab == .detail, let onRefreshSmart {
                        Button(action: onRefreshSmart) {
                            Label(lang == .zhHans ? "刷新 SMART" : "Refresh", systemImage: "arrow.clockwise")
                                .font(KernFont.cardTitle(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .kernCard(cornerRadius: 6, elevated: true)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if selectedTab == .overview {
                    overviewContent(palette: palette)
                } else {
                    detailContent(palette: palette)
                }
            }
            .padding(16)
        }
        .background(palette.chromeBackground)
    }

    // MARK: - Overview

    private func overviewContent(palette: KernPalette) -> some View {
        let maxVal = max(readHistory.max() ?? 0, writeHistory.max() ?? 0, Double(disk.readBytesPerSec), Double(disk.writeBytesPerSec))
        let ceiling = Formatters.rateCeiling(for: maxVal, unit: byteUnit)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(lang == .zhHans ? "60 秒读写吞吐" : "60-Second Read / Write Throughput")
                        .font(KernFont.cardTitle(size: 12))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(Formatters.formatByteRate(ceiling, unit: byteUnit))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textMuted)
                }

                PerformanceChartCanvas(
                    values: readHistory.isEmpty ? [Double(disk.readBytesPerSec)] : readHistory,
                    secondaryValues: writeHistory.isEmpty ? [Double(disk.writeBytesPerSec)] : writeHistory,
                    primaryLabel: L10n.text(.perfDiskReadSpeed, lang: lang),
                    secondaryLabel: L10n.text(.perfDiskWriteSpeed, lang: lang),
                    accentColor: palette.diskAmber,
                    secondaryColor: palette.cpuCyan,
                    minScale: 0,
                    maxScale: ceiling,
                    formatValue: { Formatters.formatByteRate($0, unit: byteUnit) }
                )
                .frame(height: 170)

                HStack(spacing: 16) {
                    legendDot(color: palette.diskAmber, label: L10n.text(.perfDiskReadSpeed, lang: lang), value: Formatters.formatByteRate(Double(disk.readBytesPerSec), unit: byteUnit), palette: palette)
                    legendDot(color: palette.cpuCyan, label: L10n.text(.perfDiskWriteSpeed, lang: lang), value: Formatters.formatByteRate(Double(disk.writeBytesPerSec), unit: byteUnit), palette: palette)
                    Spacer()
                }
            }
            .padding(12)
            .kernCard(cornerRadius: 8)

            let columns = [GridItem(.adaptive(minimum: 155), spacing: 8)]
            LazyVGrid(columns: columns, spacing: 8) {
                PerfStatTile(label: L10n.text(.perfDiskReadSpeed, lang: lang), value: Formatters.formatByteRate(Double(disk.readBytesPerSec), unit: byteUnit), accent: palette.diskAmber, palette: palette)
                PerfStatTile(label: L10n.text(.perfDiskWriteSpeed, lang: lang), value: Formatters.formatByteRate(Double(disk.writeBytesPerSec), unit: byteUnit), accent: palette.cpuCyan, palette: palette)
                PerfStatTile(label: "Read / Write IOPS", value: "\(Int(disk.readIops.rounded())) / \(Int(disk.writeIops.rounded()))", palette: palette)
                PerfStatTile(label: L10n.text(.perfDiskActiveTime, lang: lang), value: Formatters.formatPercent(disk.activePercent), palette: palette)
                PerfStatTile(label: L10n.text(.perfDiskLatency, lang: lang), value: disk.avgLatencyMs.map { String(format: "%.2f ms", $0) } ?? "--", palette: palette)
                PerfStatTile(label: L10n.text(.perfDiskTemperature, lang: lang), value: Formatters.formatTemp(disk.temperatureCelsius, fahrenheit: fahrenheit), palette: palette)
            }

            if !disk.volumes.isEmpty {
                volumesSection(palette: palette)
            }
        }
    }

    private func volumesSection(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KernSectionHeader(L10n.text(.perfDiskVolumes, lang: lang), dotColor: palette.diskAmber)
            ForEach(disk.volumes) { vol in
                let ratio = vol.totalBytes > 0 ? min(1.0, Double(vol.usedBytes) / Double(vol.totalBytes)) : 0.0
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(vol.name)
                            .font(KernFont.cardTitle(size: 12))
                            .foregroundStyle(palette.textPrimary)
                        KernBadgePill(vol.fileSystem.uppercased(), style: .neutral, fontSize: 9.5)
                        if vol.isBootVolume {
                            KernBadgePill(lang == .zhHans ? "启动宗卷" : "Boot", style: .tinted(palette.diskAmber), fontSize: 9.5)
                        }
                        Spacer()
                        Text("\(Formatters.formatBytes(vol.usedBytes, unit: byteUnit)) / \(Formatters.formatBytes(vol.totalBytes, unit: byteUnit))")
                            .font(KernFont.monoDigit(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(palette.elevated)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(ratio > 0.9 ? palette.destructiveRed : palette.diskAmber)
                                .frame(width: max(4, geo.size.width * ratio))
                        }
                    }
                    .frame(height: 8)

                    HStack {
                        Text(vol.mountPoint)
                            .font(KernFont.monoCode(size: 10.5))
                            .foregroundStyle(palette.textMuted)
                        Spacer()
                        Text("\(lang == .zhHans ? "可用" : "Free") \(Formatters.formatBytes(vol.availableBytes, unit: byteUnit))")
                            .font(KernFont.metricLabel(size: 10.5))
                            .foregroundStyle(palette.textMuted)
                    }
                }
                .padding(10)
                .kernCard(cornerRadius: 7, elevated: true)
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    // MARK: - Detail (NVMe / SSD SMART Health)

    private func detailContent(palette: KernPalette) -> some View {
        let smartColor: Color = {
            switch disk.smartStatus {
            case .verified: return palette.networkEmerald
            case .warning: return palette.diskAmber
            case .failing: return palette.destructiveRed
            case .unknown: return palette.textMuted
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                KernSectionHeader("NVMe / SSD SMART", dotColor: palette.diskAmber) {
                    KernBadgePill(L10n.smartStatus(disk.smartStatus, lang: lang), style: .tinted(smartColor), leadingDot: smartColor)
                }
                Divider().background(palette.subtleDivider)

                PerfSpecRow(label: lang == .zhHans ? "型号" : "Model", value: disk.model, palette: palette)
                PerfSpecRow(label: "BSD Device", value: "/dev/\(disk.bsdName)", palette: palette)
                PerfSpecRow(label: lang == .zhHans ? "固件版本" : "Revision", value: disk.revision ?? "--", palette: palette)
                PerfSpecRow(label: lang == .zhHans ? "介质类型" : "Media Type", value: disk.mediaType, palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskCapacity, lang: lang), value: Formatters.formatBytes(disk.capacityBytes, unit: byteUnit), palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskTrim, lang: lang), value: L10n.text(disk.trimSupported ? .commonYes : .commonNo, lang: lang), palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskSmartStatus, lang: lang), value: L10n.smartStatus(disk.smartStatus, lang: lang), palette: palette, valueColor: smartColor)
                PerfSpecRow(label: L10n.text(.perfDiskHealth, lang: lang), value: disk.healthPercent.map { "\($0)%" } ?? "--", palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskTemperature, lang: lang), value: Formatters.formatTemp(disk.temperatureCelsius, fahrenheit: fahrenheit), palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskPowerOnHours, lang: lang), value: disk.powerOnHours.map { "\($0) h" } ?? "--", palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskDataRead, lang: lang), value: disk.dataReadBytes.map { Formatters.formatBytes($0, unit: byteUnit) } ?? "--", palette: palette)
                PerfSpecRow(label: L10n.text(.perfDiskDataWritten, lang: lang), value: disk.dataWrittenBytes.map { Formatters.formatBytes($0, unit: byteUnit) } ?? "--", palette: palette)
                PerfSpecRow(label: lang == .zhHans ? "非正常关机次数" : "Unsafe Shutdowns", value: disk.unsafeShutdowns.map(String.init) ?? "--", palette: palette)
                PerfSpecRow(label: lang == .zhHans ? "介质错误" : "Media Errors", value: disk.mediaErrors.map(String.init) ?? "--", palette: palette)
            }
            .padding(12)
            .kernCard(cornerRadius: 8)
        }
    }

    private func legendDot(color: Color, label: String, value: String, palette: KernPalette) -> some View {
        HStack(spacing: 6) {
            KernStatusDot(color: color, size: 6)
            Text(label)
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textSecondary)
            Text(value)
                .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
        }
    }
}
