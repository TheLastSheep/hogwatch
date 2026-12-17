import KernCore
import KernViewLogic
import SwiftUI

struct HistoryRangeSheet: View {
    @ObservedObject var store: AppStore
    @Binding var activeQuickRange: HistoryQuickRange
    let onApplyQuickRange: (HistoryQuickRange) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    @State private var customStart: Date
    @State private var customEnd: Date

    init(
        store: AppStore,
        activeQuickRange: Binding<HistoryQuickRange>,
        onApplyQuickRange: @escaping (HistoryQuickRange) -> Void
    ) {
        self.store = store
        self._activeQuickRange = activeQuickRange
        self.onApplyQuickRange = onApplyQuickRange
        let current = store.historyCustomRange ?? (Date().addingTimeInterval(-3600)...Date())
        self._customStart = State(initialValue: current.lowerBound)
        self._customEnd = State(initialValue: current.upperBound)
    }

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang

        VStack(alignment: .leading, spacing: 14) {
            sheetHeader(palette: palette, lang: lang)
            Divider().overlay(palette.subtleDivider)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    presetsAndCustomSection(palette: palette, lang: lang)
                    heatmapSection(palette: palette, lang: lang)
                    eventsSection(palette: palette, lang: lang)
                }
            }
        }
        .padding(16)
        .frame(width: 780, height: 640)
        .background(KernWindowBackdropView(palette: palette))
    }

    private func sheetHeader(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.cpuCyan)
                Text(lang == .zhHans ? "历史时间范围、30 天热力图与异常事件" : "Time Range, 30-Day Heatmap & Anomaly Events")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            Spacer()
            Button(L10n.text(.dialogClose, lang: lang)) {
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func presetsAndCustomSection(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KernSectionHeader(
                lang == .zhHans ? "预设时间范围" : "Quick Presets",
                dotColor: palette.cpuCyan
            )

            HStack(spacing: 6) {
                ForEach(HistoryQuickRange.allCases.filter { $0 != .custom }) { preset in
                    let isSelected = activeQuickRange == preset
                    Button {
                        onApplyQuickRange(preset)
                        dismiss()
                    } label: {
                        Text(preset.title(lang: lang))
                            .font(KernFont.metricLabel(size: 11.5))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isSelected ? palette.rowSelected : palette.elevated))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(isSelected ? palette.cpuCyan : palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                DatePicker(
                    lang == .zhHans ? "开始" : "From",
                    selection: $customStart,
                    in: ...Date(),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .datePickerStyle(.field)

                Text("→")
                    .font(KernFont.metricLabel(size: 12))
                    .foregroundStyle(palette.textMuted)

                DatePicker(
                    lang == .zhHans ? "结束" : "To",
                    selection: $customEnd,
                    in: customStart...Date(),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .datePickerStyle(.field)

                Spacer()

                Button(lang == .zhHans ? "应用自定义范围" : "Apply Custom Range") {
                    let lo = min(customStart, customEnd)
                    let hi = max(customStart.addingTimeInterval(10), customEnd)
                    activeQuickRange = .custom
                    store.selectHistoryCustomRange(lo...hi)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .kernCard(cornerRadius: 8, padding: 12)
    }

    private func heatmapSection(palette: KernPalette, lang: AppLanguage) -> some View {
        let matrix = HistoryBucketer.buildHeatmapMatrix30d(aggregates: store.heatmap30dCells)
        let viewCells: [HeatmapCell] = matrix.enumerated().flatMap { dayIdx, dayRow in
            dayRow.enumerated().map { hourIdx, cell in
                HeatmapCell(
                    dayIndex: dayIdx,
                    hour: hourIdx,
                    date: cell.dayStart,
                    intensity: min(max(cell.avgCpu / 100.0, 0), 1),
                    valueLabel: cell.sampleCount > 0
                        ? "CPU \(Formatters.formatPercent(cell.avgCpu)) · Peak \(Formatters.formatPercent(cell.maxCpu))"
                        : nil,
                    hasData: cell.sampleCount > 0
                )
            }
        }

        return VStack(alignment: .leading, spacing: 8) {
            KernSectionHeader(L10n.text(.historyHeatmapTitle, lang: lang), dotColor: palette.memoryPurple)
            Heatmap30dView(
                cells: viewCells,
                dayCount: 30,
                accentColor: palette.cpuCyan,
                selectedRange: store.historyCustomRange,
                onSelectRange: { range in
                    Task { @MainActor in
                        activeQuickRange = .custom
                        store.selectHistoryCustomRange(range)
                        dismiss()
                    }
                }
            )
        }
        .kernCard(cornerRadius: 8, padding: 12)
    }

    private func eventsSection(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            KernSectionHeader(L10n.text(.historyEventsTitle, lang: lang), dotColor: palette.diskAmber) {
                KernBadgePill("\(store.historyEvents.count)", style: .neutral, fontSize: 10)
            }

            if store.historyEvents.isEmpty {
                Text(lang == .zhHans ? "当前窗口内未检测到显著负载尖峰或异常事件。" : "No significant spikes or anomaly events detected in this window.")
                    .font(KernFont.metricLabel(size: 11.5))
                    .foregroundStyle(palette.textMuted)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(store.historyEvents) { event in
                        eventRow(event, palette: palette, lang: lang)
                    }
                }
            }
        }
        .kernCard(cornerRadius: 8, padding: 12)
    }

    private func eventRow(_ event: HistoryEvent, palette: KernPalette, lang: AppLanguage) -> some View {
        let sevColor: Color = {
            switch event.severity {
            case .info: return palette.cpuCyan
            case .elevated: return palette.diskAmber
            case .critical: return palette.destructiveRed
            }
        }()

        return HStack(spacing: 8) {
            KernBadgePill(
                L10n.historyEventSeverity(event.severity, lang: lang),
                style: .tinted(sevColor),
                leadingDot: sevColor,
                fontSize: 9.5
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(L10n.historyMetric(event.metric, lang: lang))
                        .font(KernFont.tableCell(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(Self.eventTimeFormatter.string(from: event.peakTime))
                        .font(KernFont.monoDigit(size: 10.5))
                        .foregroundStyle(palette.textMuted)
                    if let top = event.topProcessName {
                        KernBadgePill("\(L10n.text(.historyTopProcess, lang: lang)): \(top)", style: .neutral, fontSize: 9.5)
                    }
                }
                Text(event.summary)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }

            Spacer()

            Button(L10n.text(.historyJumpToMoment, lang: lang)) {
                store.inspectHistoryMoment(at: event.peakTime)
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
    }

    private static let eventTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm:ss"
        return f
    }()
}
