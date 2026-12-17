import KernCore
import KernViewLogic
import SwiftUI

struct CpuPerformanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    enum Tab: String, Identifiable {
        case overview
        case detail
        var id: String { rawValue }
    }

    enum ChartLayoutMode: String, Identifiable {
        case split
        case overall
        case multiCore
        var id: String { rawValue }
    }

    let cpu: CpuSnapshot
    let hostSpecs: HostSpecs
    let thermals: [ThermalSensorReading]
    let cpuHistory: [Double]
    let kernelHistory: [Double]
    let coreHistories: [Int: [Double]]
    let processCount: Int
    let threadCount: Int
    let openFdCount: Int
    let uptimeSeconds: TimeInterval
    let showKernelOverlay: Bool
    let fahrenheit: Bool
    let lang: AppLanguage
    let onToggleKernelOverlay: (Bool) -> Void

    @State private var selectedTab: Tab = .overview
    @State private var chartMode: ChartLayoutMode = .split

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                headerSection(palette: palette)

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

    // MARK: - Header

    private func headerSection(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            let pCount = cpu.pCoreCount > 0 ? cpu.pCoreCount : hostSpecs.pCoreCount
            let eCount = cpu.eCoreCount > 0 ? cpu.eCoreCount : hostSpecs.eCoreCount
            let totalCores = max(hostSpecs.physicalCores, cpu.coreLoads.count)
            let subtitle = "\(hostSpecs.chipName) · \(totalCores) \(lang == .zhHans ? "核" : "Cores") (\(pCount)P + \(eCount)E) · \(hostSpecs.architecture)"
            let speedStr = cpu.frequencyGHz.map { Formatters.formatCpuSpeed($0, estimated: cpu.isFrequencyEstimated) }
            let wattsStr = cpu.packageWatts.map { Formatters.formatWatts($0) }
            let detailStr = [speedStr, wattsStr].compactMap { $0 }.joined(separator: "  ·  ")

            PerfDetailHeaderView(
                title: L10n.text(.perfCpuTitle, lang: lang),
                subtitle: subtitle,
                accent: palette.cpuCyan,
                heroValue: Formatters.formatPercent(cpu.totalPercent),
                heroDetail: detailStr.isEmpty ? nil : detailStr,
                palette: palette
            )

            HStack {
                PerfSegmentedTabPicker(
                    tabs: [
                        (.overview, lang == .zhHans ? "概览" : "Overview"),
                        (.detail, lang == .zhHans ? "详情" : "Detail")
                    ],
                    selection: $selectedTab,
                    accent: palette.cpuCyan,
                    palette: palette
                )

                Spacer()

                if selectedTab == .overview {
                    PerfSegmentedTabPicker(
                        tabs: [
                            (.split, lang == .zhHans ? "综合+多核" : "Combined"),
                            (.overall, lang == .zhHans ? "整体曲线" : "Overall"),
                            (.multiCore, lang == .zhHans ? "分核视图" : "Multi-Core")
                        ],
                        selection: $chartMode,
                        accent: palette.cpuCyan,
                        palette: palette
                    )
                }
            }
        }
    }

    // MARK: - Overview Tab

    @ViewBuilder
    private func overviewContent(palette: KernPalette) -> some View {
        if chartMode == .split || chartMode == .overall {
            chartCard(palette: palette)
        }

        if chartMode == .split || chartMode == .multiCore {
            coreGridCard(palette: palette)
        }

        statsGrid(palette: palette)
        specsCard(palette: palette)
    }

    private func chartCard(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(lang == .zhHans ? "60 秒利用率走势" : "60-Second Utilization")
                    .font(KernFont.cardTitle(size: 12))
                    .foregroundStyle(palette.textSecondary)

                Spacer()

                Button {
                    onToggleKernelOverlay(!showKernelOverlay)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: showKernelOverlay ? "checkmark.square.fill" : "square")
                            .font(.system(size: 12))
                            .foregroundStyle(showKernelOverlay ? palette.eCorePeriwinkle : palette.textMuted)
                        Text(L10n.text(.perfCpuKernelOverlay, lang: lang))
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .buttonStyle(.plain)
            }

            PerformanceChartCanvas(
                values: cpuHistory.isEmpty ? [cpu.totalPercent] : cpuHistory,
                secondaryValues: showKernelOverlay ? (kernelHistory.isEmpty ? [cpu.systemPercent] : kernelHistory) : nil,
                primaryLabel: L10n.text(.perfCpuTotal, lang: lang),
                secondaryLabel: showKernelOverlay ? L10n.text(.perfCpuKernel, lang: lang) : nil,
                accentColor: palette.cpuCyan,
                secondaryColor: palette.eCorePeriwinkle,
                minScale: 0,
                maxScale: 100,
                formatValue: { Formatters.formatPercent($0) }
            )
            .frame(height: 170)

            HStack(spacing: 16) {
                legendItem(color: palette.cpuCyan, label: L10n.text(.perfCpuUser, lang: lang), value: Formatters.formatPercent(cpu.userPercent), palette: palette)
                legendItem(color: palette.eCorePeriwinkle, label: L10n.text(.perfCpuKernel, lang: lang), value: Formatters.formatPercent(cpu.systemPercent), palette: palette)
                legendItem(color: palette.textMuted, label: L10n.text(.perfCpuIdle, lang: lang), value: Formatters.formatPercent(cpu.idlePercent), palette: palette)
                Spacer()
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func coreGridCard(palette: KernPalette) -> some View {
        let items: [CoreSparkItem] = cpu.coreLoads.map { core in
            CoreSparkItem(
                id: core.id,
                index: core.index,
                isPerformanceCore: core.isPerformanceCore,
                currentPercent: core.percent,
                history: coreHistories[core.index] ?? [core.percent],
                frequencyGHz: cpu.frequencyGHz
            )
        }

        return VStack(alignment: .leading, spacing: 8) {
            KernSectionHeader(
                lang == .zhHans ? "核心实时负载 (P 性能核 / E 能效核)" : "Logical Core Activity (P / E Clusters)",
                dotColor: palette.cpuCyan
            )
            CoreGridView(cores: items, minTileWidth: 190, showClusterLegend: true)
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func statsGrid(palette: KernPalette) -> some View {
        let columns = [GridItem(.adaptive(minimum: 250), spacing: 8)]
        return LazyVGrid(columns: columns, spacing: 8) {
            PerfStatTile(label: L10n.text(.perfCpuTotal, lang: lang), value: Formatters.formatPercent(cpu.totalPercent), accent: palette.cpuCyan, palette: palette)
            PerfStatTile(label: L10n.text(.perfCpuFrequency, lang: lang), value: cpu.frequencyGHz.map { Formatters.formatCpuSpeed($0, estimated: cpu.isFrequencyEstimated) } ?? "--", palette: palette)
            PerfStatTile(label: L10n.text(.perfCpuTemperature, lang: lang), value: Formatters.formatTemp(cpu.temperatureCelsius, fahrenheit: fahrenheit), palette: palette)
            PerfStatTile(label: L10n.text(.perfCpuPower, lang: lang), value: Formatters.formatWatts(cpu.packageWatts), palette: palette)
            PerfStatTile(label: L10n.text(.navProcesses, lang: lang), value: Formatters.formatCount(processCount), palette: palette)
            PerfStatTile(label: L10n.text(.statusThreads, lang: lang), value: Formatters.formatCount(threadCount), palette: palette)
            PerfStatTile(label: L10n.text(.statusOpenFds, lang: lang), value: Formatters.formatCount(openFdCount), palette: palette)
            PerfStatTile(label: L10n.text(.statusUptimePrefix, lang: lang), value: Formatters.formatUptime(uptimeSeconds, lang: lang), palette: palette)
        }
    }

    private func specsCard(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            KernSectionHeader(lang == .zhHans ? "处理器规格" : "Processor Specifications", dotColor: palette.cpuCyan)
            Divider().background(palette.subtleDivider)
            PerfSpecRow(label: lang == .zhHans ? "芯片型号" : "Chip", value: hostSpecs.chipName, palette: palette)
            PerfSpecRow(label: lang == .zhHans ? "设备机型" : "Model", value: "\(hostSpecs.modelName) (\(hostSpecs.modelIdentifier))", palette: palette)
            PerfSpecRow(label: L10n.text(.aboutArchitecture, lang: lang), value: hostSpecs.architecture, palette: palette)
            PerfSpecRow(label: L10n.text(.perfCpuPCores, lang: lang), value: "\(cpu.pCoreCount > 0 ? cpu.pCoreCount : hostSpecs.pCoreCount)", palette: palette)
            PerfSpecRow(label: L10n.text(.perfCpuECores, lang: lang), value: "\(cpu.eCoreCount > 0 ? cpu.eCoreCount : hostSpecs.eCoreCount)", palette: palette)
            PerfSpecRow(label: lang == .zhHans ? "内核版本" : "Darwin Kernel", value: hostSpecs.kernelVersion, palette: palette)
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    // MARK: - Detail Tab (Thermals & Power)

    private func detailContent(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            clusterSummaryCard(palette: palette)
            thermalsSection(palette: palette)
        }
    }

    private func clusterSummaryCard(palette: KernPalette) -> some View {
        let pLoads = cpu.coreLoads.filter(\.isPerformanceCore).map(\.percent)
        let eLoads = cpu.coreLoads.filter { !$0.isPerformanceCore }.map(\.percent)
        let pAvg = pLoads.isEmpty ? 0 : pLoads.reduce(0, +) / Double(pLoads.count)
        let eAvg = eLoads.isEmpty ? 0 : eLoads.reduce(0, +) / Double(eLoads.count)

        return VStack(alignment: .leading, spacing: 10) {
            KernSectionHeader(lang == .zhHans ? "核心簇负载与功耗遥测" : "Cluster Utilization & Power Telemetry", dotColor: palette.cpuCyan)
            HStack(spacing: 10) {
                PerfStatTile(label: "\(L10n.text(.perfCpuPCores, lang: lang)) (\(pLoads.count))", value: Formatters.formatPercent(pAvg), accent: palette.cpuCyan, palette: palette)
                PerfStatTile(label: "\(L10n.text(.perfCpuECores, lang: lang)) (\(eLoads.count))", value: Formatters.formatPercent(eAvg), accent: palette.eCorePeriwinkle, palette: palette)
                PerfStatTile(label: L10n.text(.perfCpuPower, lang: lang), value: Formatters.formatWatts(cpu.packageWatts), palette: palette)
                PerfStatTile(label: L10n.text(.perfCpuTemperature, lang: lang), value: Formatters.formatTemp(cpu.temperatureCelsius, fahrenheit: fahrenheit), palette: palette)
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func thermalsSection(palette: KernPalette) -> some View {
        let columns = [GridItem(.adaptive(minimum: 185), spacing: 8)]
        return VStack(alignment: .leading, spacing: 10) {
            KernSectionHeader(
                "\(L10n.text(.perfThermalSensors, lang: lang)) (\(thermals.count))",
                dotColor: palette.diskAmber
            )
            if thermals.isEmpty {
                Text(lang == .zhHans ? "当前系统未上报 HID 温度传感器数据" : "No HID thermal sensor readings reported")
                    .font(KernFont.metricLabel(size: 12))
                    .foregroundStyle(palette.textMuted)
                    .padding(.vertical, 8)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(thermals) { sensor in
                        thermalSensorTile(sensor, palette: palette)
                    }
                }
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func thermalSensorTile(_ sensor: ThermalSensorReading, palette: KernPalette) -> some View {
        let tempColor: Color = {
            if sensor.celsius >= 78 { return palette.destructiveRed }
            if sensor.celsius >= 58 { return palette.diskAmber }
            return palette.cpuCyan
        }()

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sensor.name)
                    .font(KernFont.metricLabel(size: 11.5))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(sensor.category)
                    .font(KernFont.metricLabel(size: 10))
                    .foregroundStyle(palette.textMuted)
            }
            Spacer(minLength: 4)
            Text(Formatters.formatTemp(sensor.celsius, fahrenheit: fahrenheit))
                .font(KernFont.monoDigit(size: 13, weight: .semibold))
                .foregroundStyle(tempColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .kernCard(cornerRadius: 7, elevated: true)
    }

    private func legendItem(color: Color, label: String, value: String, palette: KernPalette) -> some View {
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
