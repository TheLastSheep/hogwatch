import KernCore
import KernViewLogic
import SwiftUI

// MARK: - History Metric Helpers & Range Options

enum HistoryQuickRange: String, CaseIterable, Identifiable {
    case min5
    case hour3
    case day1
    case day3
    case day7
    case day30
    case custom

    var id: String { rawValue }

    func title(lang: AppLanguage) -> String {
        switch self {
        case .min5: return lang == .zhHans ? "5分钟" : "5m"
        case .hour3: return lang == .zhHans ? "3小时" : "3h"
        case .day1: return lang == .zhHans ? "1天" : "1d"
        case .day3: return lang == .zhHans ? "3天" : "3d"
        case .day7: return lang == .zhHans ? "7天" : "7d"
        case .day30: return lang == .zhHans ? "30天" : "30d"
        case .custom: return lang == .zhHans ? "自定义" : "Custom"
        }
    }

    var rollingSeconds: TimeInterval? {
        switch self {
        case .min5: return 300
        case .hour3: return 10_800
        case .day1: return 86_400
        case .day3: return 259_200
        case .day7: return 604_800
        case .day30: return 2_592_000
        case .custom: return nil
        }
    }

    var backingPreset: HistoryRangePreset {
        switch self {
        case .min5: return .lastHour
        case .hour3: return .last6Hours
        case .day1: return .last24Hours
        case .day3: return .last7Days
        case .day7: return .last7Days
        case .day30: return .last30Days
        case .custom: return .custom
        }
    }
}

enum HistoryMetricStyling {
    static func color(for metric: HistoryMetricKind, in palette: KernPalette) -> Color {
        switch metric {
        case .cpu, .cpuMax: return palette.cpuCyan
        case .kernelCpu: return palette.eCorePeriwinkle
        case .cpuTemp, .gpuTemp: return palette.diskAmber
        case .cpuWatts, .batteryWatts: return palette.batteryLime
        case .memUsedPct, .memUsedBytes, .swapUsedBytes: return palette.memoryPurple
        case .diskReadBps: return palette.diskAmber
        case .diskWriteBps: return palette.destructiveRed
        case .netRxBps: return palette.networkEmerald
        case .netTxBps: return palette.cpuCyan
        case .gpuPct: return palette.gpuRose
        case .batteryPct: return palette.batteryLime
        case .processCount, .threadCount, .fdCount: return palette.eCorePeriwinkle
        }
    }

    static func defaultAxis(for metric: HistoryMetricKind) -> HistoryAxisSide {
        switch metric {
        case .cpuTemp, .gpuTemp, .cpuWatts, .batteryWatts:
            return .right
        default:
            return .left
        }
    }

    static func formatValue(
        _ value: Double?,
        metric: HistoryMetricKind,
        settings: AppSettings
    ) -> String {
        guard let value, value.isFinite else { return "--" }
        switch metric {
        case .cpu, .cpuMax, .kernelCpu, .memUsedPct, .gpuPct, .batteryPct:
            return Formatters.formatPercent(value)
        case .cpuTemp, .gpuTemp:
            return Formatters.formatTemp(value, fahrenheit: settings.temperatureFahrenheit)
        case .cpuWatts, .batteryWatts:
            return Formatters.formatWatts(value)
        case .memUsedBytes, .swapUsedBytes:
            return Formatters.formatBytes(UInt64(max(0, value)), unit: settings.byteUnitMode)
        case .diskReadBps, .diskWriteBps:
            return Formatters.formatByteRate(max(0, value), unit: settings.byteUnitMode)
        case .netRxBps, .netTxBps:
            return Formatters.formatNetworkRate(
                max(0, value),
                byteUnit: settings.byteUnitMode,
                netUnit: settings.netRateUnitMode
            )
        case .processCount, .threadCount, .fdCount:
            return Formatters.formatCount(Int(value.rounded()))
        }
    }
}

// MARK: - Top Live Metric Tag Strip & Track Controls

struct HistoryMetricControlStrip: View {
    @ObservedObject var store: AppStore
    @Binding var axisOverrides: [HistoryMetricKind: HistoryAxisSide]
    @Binding var showRangeBand: Bool
    let palette: KernPalette

    private struct PrimaryMetricTag: Identifiable {
        let metric: HistoryMetricKind
        let shortTitleZh: String
        let shortTitleEn: String
        var id: HistoryMetricKind { metric }
    }

    private static let primaryTags: [PrimaryMetricTag] = [
        PrimaryMetricTag(metric: .cpu, shortTitleZh: "CPU", shortTitleEn: "CPU"),
        PrimaryMetricTag(metric: .memUsedPct, shortTitleZh: "内存", shortTitleEn: "Memory"),
        PrimaryMetricTag(metric: .diskReadBps, shortTitleZh: "磁盘", shortTitleEn: "Disk"),
        PrimaryMetricTag(metric: .netRxBps, shortTitleZh: "网络", shortTitleEn: "Network"),
        PrimaryMetricTag(metric: .gpuPct, shortTitleZh: "GPU", shortTitleEn: "GPU"),
        PrimaryMetricTag(metric: .batteryPct, shortTitleZh: "电池", shortTitleEn: "Battery")
    ]

    var body: some View {
        let lang = store.lang
        let latestFrame = store.selectedMomentFrame ?? store.historyFrames.last

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Self.primaryTags) { tag in
                    primaryTagButton(tag, frame: latestFrame, lang: lang)
                }

                moreReadingsMenu(lang: lang)

                Spacer(minLength: 4)

                liveStatusButton(lang: lang)
            }

            activeTracksStrip(lang: lang)
        }
    }

    private func primaryTagButton(_ tag: PrimaryMetricTag, frame: HistoryFrame?, lang: AppLanguage) -> some View {
        let color = HistoryMetricStyling.color(for: tag.metric, in: palette)
        let isActive = store.historySelectedMetrics.contains(tag.metric)
        let valText = HistoryMetricStyling.formatValue(
            frame?.value(for: tag.metric),
            metric: tag.metric,
            settings: store.settings
        )

        return HStack(spacing: 5) {
            Button {
                switchPrimaryMetric(tag.metric)
            } label: {
                HStack(spacing: 5) {
                    KernStatusDot(color: color, size: 6)
                    Text(lang == .zhHans ? tag.shortTitleZh : tag.shortTitleEn)
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textSecondary)
                    Text(valText)
                        .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.addHistoryTrack(tag.metric)
            } label: {
                Image(systemName: isActive ? "checkmark" : "plus")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(isActive ? color : palette.textMuted)
                    .frame(width: 15, height: 15)
                    .background(Circle().fill(palette.elevated))
            }
            .buttonStyle(.plain)
            .help(L10n.text(.historyAddMetric, lang: lang))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? color.opacity(palette.isDark ? 0.14 : 0.10) : palette.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(isActive ? color.opacity(0.55) : palette.border, lineWidth: 1)
        )
    }

    private func moreReadingsMenu(lang: AppLanguage) -> some View {
        Menu {
            ForEach(HistoryMetricKind.allCases, id: \.self) { metric in
                let active = store.historySelectedMetrics.contains(metric)
                Button {
                    if active {
                        store.removeHistoryTrack(metric)
                    } else {
                        store.addHistoryTrack(metric)
                    }
                } label: {
                    HStack {
                        Text(L10n.historyMetric(metric, lang: lang))
                        if active {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.2.rectangle.and.arrow.triangle.2.circlepath")
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.cpuCyan)
                Text(lang == .zhHans ? "更多读数" : "More Metrics")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(palette.textMuted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.surfaceCard))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func liveStatusButton(lang: AppLanguage) -> some View {
        let isLive = store.historyIsLive && store.historySelectedTimestamp == nil
        return Button {
            store.returnHistoryToLive()
        } label: {
            HStack(spacing: 5) {
                KernStatusDot(
                    color: isLive ? palette.networkEmerald : palette.diskAmber,
                    size: 6,
                    glowing: isLive
                )
                Text(isLive
                     ? (lang == .zhHans ? "实时" : "Live")
                     : (lang == .zhHans ? "回到最新" : "Return to Live"))
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(isLive ? palette.networkEmerald : palette.textPrimary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isLive ? palette.networkEmerald.opacity(0.12) : palette.elevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isLive ? palette.networkEmerald.opacity(0.45) : palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func activeTracksStrip(lang: AppLanguage) -> some View {
        HStack(spacing: 6) {
            Text(L10n.text(.historyTracksTitle, lang: lang))
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.textMuted)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(store.historySelectedMetrics.enumerated()), id: \.element) { idx, metric in
                        trackChip(metric: metric, index: idx, total: store.historySelectedMetrics.count, lang: lang)
                    }
                }
            }

            Spacer(minLength: 4)

            Toggle(isOn: $showRangeBand) {
                Text(lang == .zhHans ? "最值波动带" : "Min/Max Band")
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(palette.textSecondary)
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
        }
    }

    private func trackChip(metric: HistoryMetricKind, index: Int, total: Int, lang: AppLanguage) -> some View {
        let color = HistoryMetricStyling.color(for: metric, in: palette)
        let axis = axisOverrides[metric] ?? HistoryMetricStyling.defaultAxis(for: metric)

        return HStack(spacing: 4) {
            KernStatusDot(color: color, size: 5)
            Text(L10n.historyMetric(metric, lang: lang))
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.textPrimary)

            Button {
                axisOverrides[metric] = (axis == .left) ? .right : .left
            } label: {
                Text(axis == .left ? (lang == .zhHans ? "左" : "L") : (lang == .zhHans ? "右" : "R"))
                    .font(KernFont.badge(size: 9))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.elevated))
            }
            .buttonStyle(.plain)
            .help(axis == .left ? L10n.text(.historyLeftAxis, lang: lang) : L10n.text(.historyRightAxis, lang: lang))

            if index > 0 {
                Button {
                    moveTrack(at: index, offset: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(palette.textMuted)
                }
                .buttonStyle(.plain)
            }
            if index < total - 1 {
                Button {
                    moveTrack(at: index, offset: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(palette.textMuted)
                }
                .buttonStyle(.plain)
            }

            if total > 1 {
                Button {
                    store.removeHistoryTrack(metric)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(palette.textMuted)
                }
                .buttonStyle(.plain)
                .help(L10n.text(.historyRemoveMetric, lang: lang))
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.surfaceCard))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(color.opacity(0.45), lineWidth: 1))
    }

    private func switchPrimaryMetric(_ metric: HistoryMetricKind) {
        if store.historySelectedMetrics.isEmpty {
            store.historySelectedMetrics = [metric]
        } else if !store.historySelectedMetrics.contains(metric) {
            store.historySelectedMetrics[0] = metric
        } else if let idx = store.historySelectedMetrics.firstIndex(of: metric), idx != 0 {
            store.historySelectedMetrics.swapAt(0, idx)
        }
    }

    private func moveTrack(at index: Int, offset: Int) {
        let target = index + offset
        guard store.historySelectedMetrics.indices.contains(index),
              store.historySelectedMetrics.indices.contains(target) else { return }
        store.historySelectedMetrics.swapAt(index, target)
    }
}
