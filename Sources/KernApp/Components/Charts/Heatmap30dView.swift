import SwiftUI

// MARK: - Heatmap30d Data Model

/// Single hour cell in the 30-day x 24-hour activity heatmap.
public struct HeatmapCell: Identifiable, Sendable, Equatable {
    public let id: String
    public let dayIndex: Int
    public let hour: Int
    public let date: Date
    public let intensity: Double
    public let valueLabel: String?
    public let hasData: Bool

    public init(
        dayIndex: Int,
        hour: Int,
        date: Date,
        intensity: Double,
        valueLabel: String? = nil,
        hasData: Bool = true
    ) {
        self.id = "\(dayIndex)-\(hour)"
        self.dayIndex = dayIndex
        self.hour = min(max(hour, 0), 23)
        self.date = date
        self.intensity = min(max(intensity, 0), 1)
        self.valueLabel = valueLabel
        self.hasData = hasData
    }
}

// MARK: - Heatmap30dView

/// 30-day x 24-hour interactive heatmap grid for History custom range selection.
/// Click any day header to select the full 24h day, or drag across cells to select a custom hour range.
public struct Heatmap30dView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let cells: [HeatmapCell]
    public let dayCount: Int
    public let accentColor: Color?
    public let selectedRange: ClosedRange<Date>?
    public let onSelectRange: (@Sendable (ClosedRange<Date>) -> Void)?

    @State private var hoveredCell: (day: Int, hour: Int)?
    @State private var dragAnchor: (day: Int, hour: Int)?
    @State private var dragCurrent: (day: Int, hour: Int)?

    public init(
        cells: [HeatmapCell],
        dayCount: Int = 30,
        accentColor: Color? = nil,
        selectedRange: ClosedRange<Date>? = nil,
        onSelectRange: (@Sendable (ClosedRange<Date>) -> Void)? = nil
    ) {
        self.cells = cells
        self.dayCount = max(1, dayCount)
        self.accentColor = accentColor
        self.selectedRange = selectedRange
        self.onSelectRange = onSelectRange
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let accent = accentColor ?? palette.cpuCyan
        let grid = buildLookup()
        let dayDates = resolveDayDates(lookup: grid)

        VStack(alignment: .leading, spacing: 8) {
            headerStatusRow(lookup: grid, dayDates: dayDates, accent: accent, palette: palette)

            GeometryReader { geo in
                let layout = GridLayout(size: geo.size, dayCount: dayCount)

                ZStack(alignment: .topLeading) {
                    // Clickable day header strip
                    dayHeaderLabels(layout: layout, dayDates: dayDates, palette: palette)

                    // Hour labels + 30x24 cells Canvas
                    Canvas { context, _ in
                        drawHourLabels(layout: layout, palette: palette, context: &context)
                        drawHeatmapCells(
                            layout: layout,
                            lookup: grid,
                            dayDates: dayDates,
                            accent: accent,
                            palette: palette,
                            context: &context
                        )
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            hoveredCell = cellCoordinate(at: pt, layout: layout)
                        case .ended:
                            hoveredCell = nil
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragAnchor == nil {
                                    dragAnchor = cellCoordinate(at: value.startLocation, layout: layout)
                                }
                                if let current = cellCoordinate(at: value.location, layout: layout) {
                                    dragCurrent = current
                                    hoveredCell = current
                                }
                            }
                            .onEnded { value in
                                defer {
                                    dragAnchor = nil
                                    dragCurrent = nil
                                }
                                let start = dragAnchor ?? cellCoordinate(at: value.startLocation, layout: layout)
                                let end = cellCoordinate(at: value.location, layout: layout) ?? start
                                guard let start, let end else { return }

                                let range = makeDateRange(from: start, to: end, dayDates: dayDates)
                                onSelectRange?(range)
                            }
                    )
                }
            }
            .frame(minHeight: 224)
        }
    }

    // MARK: - Subviews & Drawing

    @ViewBuilder
    private func headerStatusRow(
        lookup: [Int: HeatmapCell],
        dayDates: [Date],
        accent: Color,
        palette: KernPalette
    ) -> some View {
        HStack(spacing: 8) {
            if let hovered = hoveredCell, hovered.day < dayDates.count {
                let key = cellKey(day: hovered.day, hour: hovered.hour)
                let cell = lookup[key]
                let dayText = Self.shortDateFormatter.string(from: dayDates[hovered.day])
                let hourText = String(format: "%02d:00–%02d:59", hovered.hour, hovered.hour)
                Text("\(dayText)  \(hourText)")
                    .font(KernFont.monoDigit(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                if let cell, cell.hasData {
                    let metricText = cell.valueLabel ?? "\(Int((cell.intensity * 100).rounded()))%"
                    KernBadgePill(metricText, style: .tinted(accent), fontSize: 10)
                } else {
                    KernBadgePill("No Data", style: .neutral, fontSize: 10)
                }
            } else {
                Text("Click a day label for 24h or drag across cells to select an hour range")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
            }

            Spacer()

            // Intensity legend
            HStack(spacing: 3) {
                Text("Low")
                    .font(KernFont.metricLabel(size: 9))
                    .foregroundStyle(palette.textMuted)
                ForEach([0.0, 0.25, 0.55, 0.85, 1.0], id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(cellColor(intensity: level, hasData: level > 0, accent: accent, palette: palette))
                        .frame(width: 9, height: 9)
                }
                Text("High")
                    .font(KernFont.metricLabel(size: 9))
                    .foregroundStyle(palette.textMuted)
            }
        }
    }

    @ViewBuilder
    private func dayHeaderLabels(layout: GridLayout, dayDates: [Date], palette: KernPalette) -> some View {
        let grid = layout.gridRect
        let colW = grid.width / CGFloat(dayCount)
        ForEach(0..<dayCount, id: \.self) { day in
            let x = grid.minX + CGFloat(day) * colW
            let showText = (day == 0) || (day == dayCount - 1) || (day % 5 == 0)
            Button {
                if day < dayDates.count {
                    let start = Calendar.current.startOfDay(for: dayDates[day])
                    let end = start.addingTimeInterval(86_399)
                    onSelectRange?(start...end)
                }
            } label: {
                Text(showText && day < dayDates.count ? Self.dayHeaderFormatter.string(from: dayDates[day]) : "")
                    .font(KernFont.metricLabel(size: 9))
                    .foregroundStyle(palette.textMuted)
                    .frame(width: max(colW, 10), height: layout.headerHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .position(x: x + colW * 0.5, y: layout.headerHeight * 0.5)
            .help(day < dayDates.count ? "Select \(Self.shortDateFormatter.string(from: dayDates[day]))" : "")
        }
    }

    private func drawHourLabels(layout: GridLayout, palette: KernPalette, context: inout GraphicsContext) {
        let grid = layout.gridRect
        let rowH = grid.height / 24.0
        for hour in [0, 6, 12, 18, 23] {
            let y = grid.minY + (CGFloat(hour) + 0.5) * rowH
            context.draw(
                Text(String(format: "%02d", hour))
                    .font(KernFont.metricLabel(size: 9))
                    .foregroundColor(palette.textMuted),
                at: CGPoint(x: grid.minX - 6, y: y),
                anchor: .trailing
            )
        }
    }

    private func drawHeatmapCells(
        layout: GridLayout,
        lookup: [Int: HeatmapCell],
        dayDates: [Date],
        accent: Color,
        palette: KernPalette,
        context: inout GraphicsContext
    ) {
        let grid = layout.gridRect
        let colW = grid.width / CGFloat(dayCount)
        let rowH = grid.height / 24.0
        let gap: CGFloat = 1.5

        let activeDragBounds: (minIndex: Int, maxIndex: Int)? = {
            guard let a = dragAnchor, let b = dragCurrent else { return nil }
            let idxA = a.day * 24 + a.hour
            let idxB = b.day * 24 + b.hour
            return (min(idxA, idxB), max(idxA, idxB))
        }()

        for day in 0..<dayCount {
            let dayStart = day < dayDates.count ? Calendar.current.startOfDay(for: dayDates[day]) : Date()
            for hour in 0..<24 {
                let cell = lookup[cellKey(day: day, hour: hour)]
                let rect = CGRect(
                    x: grid.minX + CGFloat(day) * colW + gap * 0.5,
                    y: grid.minY + CGFloat(hour) * rowH + gap * 0.5,
                    width: max(2, colW - gap),
                    height: max(2, rowH - gap)
                )
                let rounded = Path(roundedRect: rect, cornerRadius: 2, style: .continuous)
                let fill = cellColor(
                    intensity: cell?.intensity ?? 0,
                    hasData: cell?.hasData ?? false,
                    accent: accent,
                    palette: palette
                )
                context.fill(rounded, with: .color(fill))

                let linearIdx = day * 24 + hour
                let slotStart = dayStart.addingTimeInterval(Double(hour) * 3600)
                let slotEnd = slotStart.addingTimeInterval(3599)

                let isDragSelected = activeDragBounds.map { linearIdx >= $0.minIndex && linearIdx <= $0.maxIndex } ?? false
                let isRangeSelected = selectedRange.map { slotEnd >= $0.lowerBound && slotStart <= $0.upperBound } ?? false
                let isHovered = hoveredCell?.day == day && hoveredCell?.hour == hour

                if isDragSelected || isRangeSelected {
                    context.stroke(rounded, with: .color(palette.textPrimary.opacity(0.9)), lineWidth: 1.2)
                } else if isHovered {
                    context.stroke(rounded, with: .color(accent), lineWidth: 1.2)
                }
            }
        }
    }

    // MARK: - Helpers

    private func cellColor(
        intensity: Double,
        hasData: Bool,
        accent: Color,
        palette: KernPalette
    ) -> Color {
        guard hasData else {
            return palette.elevated.opacity(palette.isDark ? 0.7 : 0.9)
        }
        let clamped = min(max(intensity, 0.05), 1.0)
        return accent.opacity(0.16 + clamped * 0.78)
    }

    private func buildLookup() -> [Int: HeatmapCell] {
        var map: [Int: HeatmapCell] = [:]
        map.reserveCapacity(cells.count)
        for cell in cells {
            map[cellKey(day: cell.dayIndex, hour: cell.hour)] = cell
        }
        return map
    }

    private func resolveDayDates(lookup: [Int: HeatmapCell]) -> [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<dayCount).map { day in
            if let existing = cells.first(where: { $0.dayIndex == day }) {
                return cal.startOfDay(for: existing.date)
            }
            return cal.date(byAdding: .day, value: -(dayCount - 1 - day), to: today) ?? today
        }
    }

    private func cellCoordinate(at pt: CGPoint, layout: GridLayout) -> (day: Int, hour: Int)? {
        let grid = layout.gridRect
        guard grid.contains(pt), grid.width > 0, grid.height > 0 else { return nil }
        let day = min(max(Int(((pt.x - grid.minX) / grid.width) * CGFloat(dayCount)), 0), dayCount - 1)
        let hour = min(max(Int(((pt.y - grid.minY) / grid.height) * 24.0), 0), 23)
        return (day, hour)
    }

    private func makeDateRange(
        from a: (day: Int, hour: Int),
        to b: (day: Int, hour: Int),
        dayDates: [Date]
    ) -> ClosedRange<Date> {
        let idxA = a.day * 24 + a.hour
        let idxB = b.day * 24 + b.hour
        let lo = idxA <= idxB ? a : b
        let hi = idxA <= idxB ? b : a

        let cal = Calendar.current
        let loDay = lo.day < dayDates.count ? cal.startOfDay(for: dayDates[lo.day]) : cal.startOfDay(for: Date())
        let hiDay = hi.day < dayDates.count ? cal.startOfDay(for: dayDates[hi.day]) : cal.startOfDay(for: Date())

        let startDate = loDay.addingTimeInterval(Double(lo.hour) * 3600)
        let endDate = hiDay.addingTimeInterval(Double(hi.hour + 1) * 3600 - 1)
        return startDate...max(startDate, endDate)
    }

    private func cellKey(day: Int, hour: Int) -> Int {
        day * 24 + hour
    }

    private struct GridLayout {
        let headerHeight: CGFloat = 16
        let gridRect: CGRect

        init(size: CGSize, dayCount: Int) {
            let leftMargin: CGFloat = 24
            let topMargin: CGFloat = headerHeight + 4
            self.gridRect = CGRect(
                x: leftMargin,
                y: topMargin,
                width: max(20, size.width - leftMargin - 4),
                height: max(48, size.height - topMargin - 4)
            )
        }
    }

    private static let dayHeaderFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd"
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
