import KernCore
import KernViewLogic
import SwiftUI

// MARK: - GPU Performance View

struct GpuPerformanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    let gpu: GpuSnapshot
    let gpuHistory: [Double]
    let byteUnit: ByteUnitMode
    let fahrenheit: Bool
    let lang: AppLanguage

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let coreStr = gpu.coreCount.map { lang == .zhHans ? "\($0) 核" : "\($0) Cores" }
        let archStr = gpu.isIntegrated ? L10n.text(.perfGpuIntegrated, lang: lang) : gpu.vendor
        let subtitle = [gpu.vendor, coreStr, gpu.metalFamily, archStr].compactMap { $0 }.joined(separator: " · ")

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                PerfDetailHeaderView(
                    title: gpu.name,
                    subtitle: subtitle,
                    accent: palette.gpuRose,
                    heroValue: Formatters.formatPercent(gpu.utilizationPercent),
                    heroDetail: gpu.temperatureCelsius.map { Formatters.formatTemp($0, fahrenheit: fahrenheit) },
                    palette: palette
                )

                VStack(alignment: .leading, spacing: 10) {
                    Text(lang == .zhHans ? "60 秒 GPU 利用率" : "60-Second GPU Utilization")
                        .font(KernFont.cardTitle(size: 12))
                        .foregroundStyle(palette.textSecondary)

                    PerformanceChartCanvas(
                        values: gpuHistory.isEmpty ? [gpu.utilizationPercent] : gpuHistory,
                        primaryLabel: L10n.text(.perfGpuUtilization, lang: lang),
                        accentColor: palette.gpuRose,
                        minScale: 0,
                        maxScale: 100,
                        formatValue: { Formatters.formatPercent($0) }
                    )
                    .frame(height: 170)
                }
                .padding(12)
                .kernCard(cornerRadius: 8)

                let columns = [GridItem(.adaptive(minimum: 155), spacing: 8)]
                LazyVGrid(columns: columns, spacing: 8) {
                    PerfStatTile(label: L10n.text(.perfGpuUtilization, lang: lang), value: Formatters.formatPercent(gpu.utilizationPercent), accent: palette.gpuRose, palette: palette)
                    PerfStatTile(label: L10n.text(.perfGpuRenderer, lang: lang), value: gpu.rendererPercent.map { Formatters.formatPercent($0) } ?? "--", palette: palette)
                    PerfStatTile(label: L10n.text(.perfGpuTiler, lang: lang), value: gpu.tilerPercent.map { Formatters.formatPercent($0) } ?? "--", palette: palette)
                    PerfStatTile(label: lang == .zhHans ? "显存已使用" : "In-Use GPU Memory", value: gpu.vramUsedBytes.map { Formatters.formatBytes($0, unit: byteUnit) } ?? "--", palette: palette)
                    PerfStatTile(label: lang == .zhHans ? "显存已分配" : "Allocated GPU Memory", value: gpu.vramTotalBytes.map { Formatters.formatBytes($0, unit: byteUnit) } ?? "--", palette: palette)
                    PerfStatTile(label: L10n.text(.perfGpuTemperature, lang: lang), value: Formatters.formatTemp(gpu.temperatureCelsius, fahrenheit: fahrenheit), palette: palette)
                }

                VStack(alignment: .leading, spacing: 9) {
                    KernSectionHeader(L10n.text(.perfGpuTitle, lang: lang), dotColor: palette.gpuRose)
                    Divider().background(palette.subtleDivider)
                    PerfSpecRow(label: lang == .zhHans ? "图形处理器" : "GPU Model", value: gpu.name, palette: palette)
                    PerfSpecRow(label: lang == .zhHans ? "厂商" : "Vendor", value: gpu.vendor, palette: palette)
                    PerfSpecRow(label: L10n.text(.perfGpuCores, lang: lang), value: gpu.coreCount.map(String.init) ?? "--", palette: palette)
                    PerfSpecRow(label: L10n.text(.perfGpuMetalFamily, lang: lang), value: gpu.metalFamily ?? "--", palette: palette)
                    PerfSpecRow(label: lang == .zhHans ? "内存架构" : "Architecture", value: gpu.isIntegrated ? L10n.text(.perfGpuIntegrated, lang: lang) : "Discrete VRAM", palette: palette)
                    if let watts = gpu.powerWatts {
                        PerfSpecRow(label: L10n.text(.perfGpuPower, lang: lang), value: Formatters.formatWatts(watts), palette: palette)
                    }
                }
                .padding(12)
                .kernCard(cornerRadius: 8)
            }
            .padding(16)
        }
        .background(palette.chromeBackground)
    }
}

// MARK: - Battery Performance View

struct BatteryPerformanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    let battery: BatterySnapshot?
    let cpuPackageWatts: Double?
    let batteryHistory: [Double]
    let powerHistory: [Double]
    let fahrenheit: Bool
    let lang: AppLanguage

    @State private var showPowerChart = false

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)

        ScrollView(.vertical, showsIndicators: true) {
            if let battery, battery.isPresent {
                batteryContent(battery, palette: palette)
                    .padding(16)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "powerplug")
                        .font(.system(size: 28))
                        .foregroundStyle(palette.textMuted)
                    Text(lang == .zhHans ? "未检测到内置电池（台式 Mac 或电源供电）" : "No internal battery detected")
                        .font(KernFont.cardTitle(size: 13))
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 320)
                .padding(16)
            }
        }
        .background(palette.chromeBackground)
    }

    private func batteryContent(_ battery: BatterySnapshot, palette: KernPalette) -> some View {
        let stateLabel: String = {
            if battery.isCharging { return L10n.text(.perfBatteryCharging, lang: lang) }
            if battery.isFullyCharged { return L10n.text(.perfBatteryFull, lang: lang) }
            if battery.isPluggedIn { return L10n.text(.perfBatteryPluggedIn, lang: lang) }
            return L10n.text(.perfBatteryOnBattery, lang: lang)
        }()
        let etaText = battery.timeRemainingMinutes.map { mins -> String in
            let h = mins / 60
            let m = mins % 60
            return lang == .zhHans ? "\(h) 小时 \(m) 分钟" : "\(h)h \(m)m"
        }

        return VStack(alignment: .leading, spacing: 14) {
            PerfDetailHeaderView(
                title: L10n.text(.perfBatteryTitle, lang: lang),
                subtitle: [stateLabel, battery.condition, etaText].compactMap { $0 }.joined(separator: " · "),
                accent: palette.batteryLime,
                heroValue: Formatters.formatPercent(battery.chargePercent),
                heroDetail: battery.powerWatts.map { Formatters.formatWatts(abs($0)) },
                palette: palette
            )

            chartCard(battery: battery, palette: palette)
            statsGrid(battery: battery, palette: palette)
            specsCard(battery: battery, palette: palette)
        }
    }

    private func chartCard(battery: BatterySnapshot, palette: KernPalette) -> some View {
        let absPowerHistory = powerHistory.map { abs($0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(showPowerChart
                     ? (lang == .zhHans ? "60 秒充放电功率 (W)" : "60-Second Battery Power (W)")
                     : (lang == .zhHans ? "60 秒电池电量走势" : "60-Second Battery Charge"))
                    .font(KernFont.cardTitle(size: 12))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button {
                    showPowerChart.toggle()
                } label: {
                    Text(showPowerChart ? (lang == .zhHans ? "切换电量曲线" : "Show Charge %") : (lang == .zhHans ? "切换功率曲线" : "Show Power (W)"))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.cpuCyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .kernCard(cornerRadius: 5, elevated: true)
                }
                .buttonStyle(.plain)
            }

            if showPowerChart {
                PerformanceChartCanvas(
                    values: absPowerHistory.isEmpty ? [abs(battery.powerWatts ?? 0)] : absPowerHistory,
                    primaryLabel: L10n.text(.perfBatteryPower, lang: lang),
                    accentColor: palette.diskAmber,
                    minScale: 0,
                    maxScale: max(30, (absPowerHistory.max() ?? 10) * 1.2),
                    formatValue: { Formatters.formatWatts($0) }
                )
                .frame(height: 170)
            } else {
                PerformanceChartCanvas(
                    values: batteryHistory.isEmpty ? [battery.chargePercent] : batteryHistory,
                    primaryLabel: L10n.text(.perfBatteryCharge, lang: lang),
                    accentColor: palette.batteryLime,
                    minScale: 0,
                    maxScale: 100,
                    formatValue: { Formatters.formatPercent($0) }
                )
                .frame(height: 170)
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func statsGrid(battery: BatterySnapshot, palette: KernPalette) -> some View {
        let columns = [GridItem(.adaptive(minimum: 155), spacing: 8)]
        let voltageStr = battery.voltageMv.map { String(format: "%.2f V", Double($0) / 1000.0) } ?? "--"
        let ampStr = battery.amperageMa.map { "\($0) mA" } ?? "--"
        let battWattsStr = battery.powerWatts.map { watts -> String in
            let sign = watts < -0.05 ? "-" : (watts > 0.05 ? "+" : "")
            return "\(sign)\(Formatters.formatWatts(abs(watts)))"
        } ?? "--"

        return LazyVGrid(columns: columns, spacing: 8) {
            PerfStatTile(label: L10n.text(.perfBatteryCharge, lang: lang), value: Formatters.formatPercent(battery.chargePercent), accent: palette.batteryLime, palette: palette)
            PerfStatTile(label: L10n.text(.perfBatteryHealth, lang: lang), value: battery.healthPercent.map { "\(Int($0.rounded()))%" } ?? "--", palette: palette)
            PerfStatTile(label: L10n.text(.perfBatteryCycles, lang: lang), value: battery.cycleCount.map(String.init) ?? "--", palette: palette)
            PerfStatTile(label: L10n.text(.perfBatteryVoltage, lang: lang), value: voltageStr, palette: palette)
            PerfStatTile(label: L10n.text(.perfBatteryAmperage, lang: lang), value: ampStr, palette: palette)
            PerfStatTile(label: L10n.text(.perfBatteryPower, lang: lang), value: battWattsStr, palette: palette)
            PerfStatTile(label: lang == .zhHans ? "整机负载功率" : "System Load", value: Formatters.formatWatts(cpuPackageWatts), palette: palette)
            PerfStatTile(label: L10n.text(.perfDiskTemperature, lang: lang), value: Formatters.formatTemp(battery.temperatureCelsius, fahrenheit: fahrenheit), palette: palette)
        }
    }

    private func specsCard(battery: BatterySnapshot, palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            KernSectionHeader(lang == .zhHans ? "容量与电源适配器" : "Capacity & Power Adapter", dotColor: palette.batteryLime)
            Divider().background(palette.subtleDivider)

            PerfSpecRow(label: L10n.text(.perfBatteryDesignCapacity, lang: lang), value: battery.designCapacityMah.map { "\($0) mAh" } ?? "--", palette: palette)
            PerfSpecRow(label: L10n.text(.perfBatteryMaxCapacity, lang: lang), value: battery.maxCapacityMah.map { "\($0) mAh" } ?? "--", palette: palette)
            PerfSpecRow(label: lang == .zhHans ? "当前剩余容量" : "Current Capacity", value: battery.currentCapacityMah.map { "\($0) mAh" } ?? "--", palette: palette)
            PerfSpecRow(label: L10n.text(.perfBatteryAdapter, lang: lang), value: battery.adapterWatts.map { "\($0) W" } ?? (battery.isPluggedIn ? "Connected" : L10n.text(.commonNone, lang: lang)), palette: palette)
            PerfSpecRow(label: L10n.text(.perfBatteryCondition, lang: lang), value: battery.condition, palette: palette)
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }
}
