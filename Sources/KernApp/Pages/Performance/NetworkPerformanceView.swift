import KernCore
import KernViewLogic
import SwiftUI

struct NetworkPerformanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    let interface: NetworkInterfaceSnapshot
    let rxHistory: [Double]
    let txHistory: [Double]
    let byteUnit: ByteUnitMode
    let netUnit: NetRateUnitMode
    let lang: AppLanguage

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let totalRate = Double(interface.rxBytesPerSec &+ interface.txBytesPerSec)
        let statusStr = interface.isUp ? L10n.text(.perfNetUp, lang: lang) : L10n.text(.perfNetDown, lang: lang)
        let subtitle = "\(interface.bsdName) · \(interface.interfaceType) · \(statusStr)"

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                PerfDetailHeaderView(
                    title: interface.displayName,
                    subtitle: subtitle,
                    accent: palette.networkEmerald,
                    heroValue: Formatters.formatNetworkRate(totalRate, byteUnit: byteUnit, netUnit: netUnit),
                    heroDetail: "\(L10n.text(.overviewRx, lang: lang)) \(Formatters.formatNetworkRate(Double(interface.rxBytesPerSec), byteUnit: byteUnit, netUnit: netUnit)) · \(L10n.text(.overviewTx, lang: lang)) \(Formatters.formatNetworkRate(Double(interface.txBytesPerSec), byteUnit: byteUnit, netUnit: netUnit))",
                    palette: palette
                )

                chartCard(palette: palette)
                throughputStats(palette: palette)
                propertiesCard(palette: palette)
            }
            .padding(16)
        }
        .background(palette.chromeBackground)
    }

    private func chartCard(palette: KernPalette) -> some View {
        let maxVal = max(
            rxHistory.max() ?? 0,
            txHistory.max() ?? 0,
            Double(interface.rxBytesPerSec),
            Double(interface.txBytesPerSec)
        )
        let ceiling = Formatters.rateCeiling(for: maxVal, unit: byteUnit)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(lang == .zhHans ? "60 秒收发流量" : "60-Second RX / TX Throughput")
                    .font(KernFont.cardTitle(size: 12))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                if interface.isPrimary {
                    KernBadgePill(L10n.text(.perfNetPrimaryBadge, lang: lang), style: .tinted(palette.networkEmerald), leadingDot: palette.networkEmerald)
                }
                KernBadgePill(
                    interface.isUp ? L10n.text(.perfNetUp, lang: lang) : L10n.text(.perfNetDown, lang: lang),
                    style: .tinted(interface.isUp ? palette.networkEmerald : palette.textMuted)
                )
            }

            PerformanceChartCanvas(
                values: rxHistory.isEmpty ? [Double(interface.rxBytesPerSec)] : rxHistory,
                secondaryValues: txHistory.isEmpty ? [Double(interface.txBytesPerSec)] : txHistory,
                primaryLabel: L10n.text(.perfNetDownload, lang: lang),
                secondaryLabel: L10n.text(.perfNetUpload, lang: lang),
                accentColor: palette.networkEmerald,
                secondaryColor: palette.cpuCyan,
                minScale: 0,
                maxScale: ceiling,
                formatValue: { Formatters.formatNetworkRate($0, byteUnit: byteUnit, netUnit: netUnit) }
            )
            .frame(height: 170)

            HStack(spacing: 16) {
                legendItem(
                    color: palette.networkEmerald,
                    label: L10n.text(.perfNetDownload, lang: lang),
                    value: Formatters.formatNetworkRate(Double(interface.rxBytesPerSec), byteUnit: byteUnit, netUnit: netUnit),
                    palette: palette
                )
                legendItem(
                    color: palette.cpuCyan,
                    label: L10n.text(.perfNetUpload, lang: lang),
                    value: Formatters.formatNetworkRate(Double(interface.txBytesPerSec), byteUnit: byteUnit, netUnit: netUnit),
                    palette: palette
                )
                Spacer()
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
    }

    private func throughputStats(palette: KernPalette) -> some View {
        let columns = [GridItem(.adaptive(minimum: 175), spacing: 8)]
        let rxB = Formatters.formatByteRate(Double(interface.rxBytesPerSec), unit: byteUnit)
        let rxBits = Formatters.formatBitRate(Double(interface.rxBytesPerSec))
        let txB = Formatters.formatByteRate(Double(interface.txBytesPerSec), unit: byteUnit)
        let txBits = Formatters.formatBitRate(Double(interface.txBytesPerSec))

        return LazyVGrid(columns: columns, spacing: 8) {
            PerfStatTile(label: "\(L10n.text(.perfNetDownload, lang: lang)) (B/s)", value: rxB, accent: palette.networkEmerald, palette: palette)
            PerfStatTile(label: "\(L10n.text(.perfNetDownload, lang: lang)) (bps)", value: rxBits, accent: palette.networkEmerald, palette: palette)
            PerfStatTile(label: "\(L10n.text(.perfNetUpload, lang: lang)) (B/s)", value: txB, accent: palette.cpuCyan, palette: palette)
            PerfStatTile(label: "\(L10n.text(.perfNetUpload, lang: lang)) (bps)", value: txBits, accent: palette.cpuCyan, palette: palette)
            PerfStatTile(label: L10n.text(.perfNetTotalRx, lang: lang), value: Formatters.formatBytes(interface.totalRxBytes, unit: byteUnit), palette: palette)
            PerfStatTile(label: L10n.text(.perfNetTotalTx, lang: lang), value: Formatters.formatBytes(interface.totalTxBytes, unit: byteUnit), palette: palette)
        }
    }

    private func propertiesCard(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            KernSectionHeader(lang == .zhHans ? "网络接口属性" : "Interface Properties", dotColor: palette.networkEmerald)
            Divider().background(palette.subtleDivider)

            PerfSpecRow(label: "BSD Name", value: interface.bsdName, palette: palette)
            PerfSpecRow(label: lang == .zhHans ? "接口类型" : "Type", value: interface.interfaceType, palette: palette)
            PerfSpecRow(label: L10n.text(.perfNetLinkSpeed, lang: lang), value: interface.linkSpeedMbps.map { "\($0) Mbps" } ?? "--", palette: palette)
            PerfSpecRow(label: L10n.text(.perfNetMacAddress, lang: lang), value: interface.macAddress ?? "--", palette: palette)
            PerfSpecRow(
                label: L10n.text(.perfNetIpv4, lang: lang),
                value: interface.ipv4Addresses.isEmpty ? "--" : interface.ipv4Addresses.joined(separator: "\n"),
                palette: palette
            )
            PerfSpecRow(
                label: L10n.text(.perfNetIpv6, lang: lang),
                value: interface.ipv6Addresses.isEmpty ? "--" : interface.ipv6Addresses.prefix(3).joined(separator: "\n"),
                palette: palette
            )
            if let ssid = interface.ssid {
                PerfSpecRow(label: L10n.text(.perfNetSsid, lang: lang), value: ssid, palette: palette)
            }
            if let rssi = interface.rssiDbm {
                PerfSpecRow(label: L10n.text(.perfNetSignal, lang: lang), value: "\(rssi) dBm", palette: palette)
            }
        }
        .padding(12)
        .kernCard(cornerRadius: 8)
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
