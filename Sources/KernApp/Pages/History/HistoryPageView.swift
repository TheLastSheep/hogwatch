import KernCore
import KernViewLogic
import SwiftUI

public struct HistoryPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    @State private var quickRange: HistoryQuickRange = .min5
    @State private var axisOverrides: [HistoryMetricKind: HistoryAxisSide] = [:]
    @State private var showRangeBand: Bool = true
    @State private var rangeSheetPresented: Bool = false

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let span = effectiveSpan()
        let tracks = buildTracks(in: span, palette: palette)
        let gaps = buildGapBands(in: span, lang: lang)

        VStack(spacing: 8) {
            if !store.settings.historyEnabled {
                disabledBanner(palette: palette, lang: lang)
            }

            topControlBar(palette: palette, lang: lang)

            HistoryMetricControlStrip(
                store: store,
                axisOverrides: $axisOverrides,
                showRangeBand: $showRangeBand,
                palette: palette
            )

            chartSection(tracks: tracks, gaps: gaps, span: span, palette: palette, lang: lang)

            HistoryProcessTableView(store: store, palette: palette)
                .frame(minHeight: 165, maxHeight: 245)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.chromeBackground)
        .sheet(isPresented: $rangeSheetPresented) {
            HistoryRangeSheet(
                store: store,
                activeQuickRange: $quickRange,
                onApplyQuickRange: applyQuickRange
            )
        }
        .onAppear {
            store.refreshSystemListsIfNeeded(for: .history)
        }
    }

    // MARK: - Top Range Bar & Disabled Banner

    private func disabledBanner(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(palette.diskAmber)
            Text(L10n.text(.historyDisabledNotice, lang: lang))
                .font(KernFont.metricLabel(size: 11.5))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Button(lang == .zhHans ? "立即开启" : "Enable") {
                store.updateSettings { $0.historyEnabled = true }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.diskAmber.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.diskAmber.opacity(0.45), lineWidth: 1))
    }

    private func topControlBar(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(HistoryQuickRange.allCases.filter { $0 != .custom }) { option in
                    let active = quickRange == option && store.historyRangePreset != .custom
                    Button {
                        applyQuickRange(option)
                    } label: {
                        Text(option.title(lang: lang))
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(active ? palette.textPrimary : palette.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(active ? palette.rowSelected : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(active ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.surfaceCard))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.border, lineWidth: 1))

            Button {
                rangeSheetPresented = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.cpuCyan)
                    Text(quickRange == .custom || store.historyRangePreset == .custom
                         ? L10n.text(.historyRangeCustom, lang: lang)
                         : (lang == .zhHans ? "热力图与异常" : "Heatmap & Events"))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textPrimary)
                    if !store.historyEvents.isEmpty {
                        KernBadgePill("\(store.historyEvents.count)", style: .tinted(palette.diskAmber), fontSize: 9.5)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.surfaceCard))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()

            if !store.historyEvents.isEmpty {
                let topEvent = store.historyEvents[0]
                Button {
                    store.inspectHistoryMoment(at: topEvent.peakTime)
                } label: {
                    HStack(spacing: 5) {
                        KernStatusDot(color: palette.diskAmber, size: 5)
                        Text(topEvent.summary)
                            .font(KernFont.metricLabel(size: 10.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Button {
                store.reloadHistory()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Chart Section & Moment Inspector Bar

    private func chartSection(
        tracks: [HistoryTrack],
        gaps: [HistoryGapBand],
        span: ClosedRange<Date>,
        palette: KernPalette,
        lang: AppLanguage
    ) -> some View {
        VStack(spacing: 0) {
            if tracks.allSatisfy({ $0.points.isEmpty }) {
                VStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 24))
                        .foregroundStyle(palette.textMuted)
                    Text(L10n.text(.historyNoData, lang: lang))
                        .font(KernFont.metricLabel(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 210)
            } else {
                HistoryChartCanvas(
                    tracks: tracks,
                    gaps: gaps,
                    timeRange: span,
                    selectedTimestamp: store.historySelectedTimestamp,
                    selectedRange: store.historyCustomRange,
                    gapBreakSeconds: max(25, store.settings.sampleIntervalSeconds * 15),
                    onSelectTimestamp: { date in
                        Task { @MainActor in
                            store.inspectHistoryMoment(at: date)
                        }
                    },
                    onSelectRange: { range in
                        Task { @MainActor in
                            quickRange = .custom
                            store.selectHistoryCustomRange(range)
                        }
                    }
                )
                .frame(minHeight: 215, maxHeight: .infinity)
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }

            Divider().overlay(palette.subtleDivider)
            momentSummaryBar(palette: palette, lang: lang)
        }
        .kernCard(cornerRadius: 8)
    }

    private func momentSummaryBar(palette: KernPalette, lang: AppLanguage) -> some View {
        let frame = store.selectedMomentFrame ?? store.historyFrames.last
        let tsText = frame.map { Self.momentDateFormatter.string(from: $0.timestamp) } ?? "—"

        return HStack(spacing: 10) {
            HStack(spacing: 5) {
                KernStatusDot(
                    color: store.historySelectedTimestamp != nil ? palette.cpuCyan : palette.networkEmerald,
                    size: 5.5
                )
                Text(L10n.text(.historyMomentInspector, lang: lang))
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(palette.textMuted)
                Text(tsText)
                    .font(KernFont.monoDigit(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }

            if let frame {
                Text("CPU \(Formatters.formatPercent(frame.cpu))")
                    .font(KernFont.monoDigit(size: 10.5))
                    .foregroundStyle(palette.cpuCyan)
                Text((lang == .zhHans ? "内存 " : "Mem ") + Formatters.formatPercent(frame.memUsedPct))
                    .font(KernFont.monoDigit(size: 10.5))
                    .foregroundStyle(palette.memoryPurple)
                if let temp = frame.cpuTemp {
                    Text(Formatters.formatTemp(temp, fahrenheit: store.settings.temperatureFahrenheit))
                        .font(KernFont.monoDigit(size: 10.5))
                        .foregroundStyle(palette.diskAmber)
                }
            }

            Spacer()

            Text(lang == .zhHans
                 ? "点击图表检查时刻 · 拖拽缩放区间 (\(store.historyFrames.count) 采样)"
                 : "Click to scrub · Drag to zoom (\(store.historyFrames.count) samples)")
                .font(KernFont.metricLabel(size: 10))
                .foregroundStyle(palette.textMuted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.elevated)
    }

    // MARK: - Track & Span Resolution

    private func applyQuickRange(_ option: HistoryQuickRange) {
        quickRange = option
        if option == .custom {
            rangeSheetPresented = true
        } else {
            store.selectHistoryPreset(option.backingPreset)
        }
    }

    private func effectiveSpan() -> ClosedRange<Date> {
        if quickRange == .custom || store.historyRangePreset == .custom,
           let custom = store.historyCustomRange {
            return custom
        }
        let now = store.historyFrames.last?.timestamp ?? store.lastUpdated
        let requestedDuration = quickRange.rollingSeconds
            ?? HistoryBucketer.durationSeconds(for: store.historyRangePreset)
        if let firstTs = store.historyFrames.first?.timestamp,
           let lastTs = store.historyFrames.last?.timestamp,
           lastTs > firstTs,
           lastTs.timeIntervalSince(firstTs) < 90,
           store.historyGaps.isEmpty {
            return firstTs...lastTs
        }
        return now.addingTimeInterval(-requestedDuration)...now
    }

    private func buildTracks(in span: ClosedRange<Date>, palette: KernPalette) -> [HistoryTrack] {
        let frames = store.historyFrames.filter { $0.timestamp >= span.lowerBound && $0.timestamp <= span.upperBound }
        let bucketCount = 160
        let downsampled: [HistoryMetricKind: [HistorySeriesPoint]] = frames.count > bucketCount
            ? HistoryBucketer.downsampleMultiple(
                frames: frames,
                metrics: store.historySelectedMetrics,
                bucketCount: bucketCount,
                rangeStart: span.lowerBound,
                rangeEnd: span.upperBound
            )
            : [:]

        let settingsSnapshot = store.settings
        return store.historySelectedMetrics.map { metric in
            let points: [HistoryPoint]
            if frames.count <= bucketCount {
                points = frames.compactMap { frame in
                    guard let val = frame.value(for: metric) else { return nil }
                    return HistoryPoint(timestamp: frame.timestamp, value: convertTempIfNeeded(val, metric: metric, settings: settingsSnapshot))
                }
            } else {
                points = (downsampled[metric] ?? []).map { pt in
                    HistoryPoint(
                        timestamp: pt.timestamp,
                        value: convertTempIfNeeded(pt.avgValue, metric: metric, settings: settingsSnapshot),
                        minValue: convertTempIfNeeded(pt.minValue, metric: metric, settings: settingsSnapshot),
                        maxValue: convertTempIfNeeded(pt.maxValue, metric: metric, settings: settingsSnapshot)
                    )
                }
            }

            let isTemp = (metric == .cpuTemp || metric == .gpuTemp)
            let isPct = [.cpu, .cpuMax, .kernelCpu, .memUsedPct, .gpuPct, .batteryPct].contains(metric)
            let axis = axisOverrides[metric] ?? HistoryMetricStyling.defaultAxis(for: metric)

            return HistoryTrack(
                id: metric.rawValue,
                label: L10n.historyMetric(metric, lang: settingsSnapshot.language),
                unit: isTemp ? (settingsSnapshot.temperatureFahrenheit ? "°F" : "°C") : (isPct ? "%" : ""),
                color: HistoryMetricStyling.color(for: metric, in: palette),
                axis: axis,
                minScale: isTemp ? (settingsSnapshot.temperatureFahrenheit ? 68 : 20) : 0,
                maxScale: isPct ? 100 : nil,
                points: points,
                isDashed: axis == .right,
                showRangeBand: showRangeBand,
                formatValue: { val in
                    let raw = (isTemp && settingsSnapshot.temperatureFahrenheit) ? (val - 32.0) * 5.0 / 9.0 : val
                    return HistoryMetricStyling.formatValue(raw, metric: metric, settings: settingsSnapshot)
                }
            )
        }
    }

    private func buildGapBands(in span: ClosedRange<Date>, lang: AppLanguage) -> [HistoryGapBand] {
        let reasonText = L10n.text(.historyGapSleepOrInactive, lang: lang)
        var bands = store.historyGaps.compactMap { gap -> HistoryGapBand? in
            guard gap.endTime >= span.lowerBound && gap.startTime <= span.upperBound else { return nil }
            return HistoryGapBand(id: gap.id, start: gap.startTime, end: gap.endTime, reason: reasonText)
        }
        let detected = HistoryBucketer.detectGaps(
            frames: store.historyFrames.filter { $0.timestamp >= span.lowerBound && $0.timestamp <= span.upperBound },
            expectedIntervalSeconds: max(5.0, store.settings.sampleIntervalSeconds * 5.0),
            reason: reasonText
        )
        for g in detected {
            let overlaps = bands.contains { abs($0.start.timeIntervalSince(g.startTime)) < 10 && abs($0.end.timeIntervalSince(g.endTime)) < 10 }
            if !overlaps {
                bands.append(HistoryGapBand(id: g.id, start: g.startTime, end: g.endTime, reason: reasonText))
            }
        }
        return bands
    }

    private func convertTempIfNeeded(_ value: Double, metric: HistoryMetricKind, settings: AppSettings) -> Double {
        if (metric == .cpuTemp || metric == .gpuTemp) && settings.temperatureFahrenheit {
            return value * 9.0 / 5.0 + 32.0
        }
        return value
    }

    private static let momentDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm:ss"
        return f
    }()
}
