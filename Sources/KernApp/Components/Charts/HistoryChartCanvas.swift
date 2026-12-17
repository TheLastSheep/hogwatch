import SwiftUI

// MARK: - HistoryChartCanvas

/// Multi-track step-line history chart with dual Y-axes (left + right), min-max translucent range bands,
/// diagonal-hatched unrecorded gap bands with reason pill, interactive hover crosshair,
/// and drag/click selection scrubbing.
public struct HistoryChartCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let tracks: [HistoryTrack]
    public let gaps: [HistoryGapBand]
    public let timeRange: ClosedRange<Date>?
    public let selectedTimestamp: Date?
    public let selectedRange: ClosedRange<Date>?
    public let gapBreakSeconds: TimeInterval
    public let onSelectTimestamp: (@Sendable (Date) -> Void)?
    public let onSelectRange: (@Sendable (ClosedRange<Date>) -> Void)?

    @State private var hoverLocation: CGPoint?
    @State private var dragStartX: CGFloat?
    @State private var dragCurrentX: CGFloat?

    public init(
        tracks: [HistoryTrack],
        gaps: [HistoryGapBand] = [],
        timeRange: ClosedRange<Date>? = nil,
        selectedTimestamp: Date? = nil,
        selectedRange: ClosedRange<Date>? = nil,
        gapBreakSeconds: TimeInterval = 45,
        onSelectTimestamp: (@Sendable (Date) -> Void)? = nil,
        onSelectRange: (@Sendable (ClosedRange<Date>) -> Void)? = nil
    ) {
        self.tracks = tracks
        self.gaps = gaps
        self.timeRange = timeRange
        self.selectedTimestamp = selectedTimestamp
        self.selectedRange = selectedRange
        self.gapBreakSeconds = gapBreakSeconds
        self.onSelectTimestamp = onSelectTimestamp
        self.onSelectRange = onSelectRange
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let span = HistoryMath.timeSpan(explicit: timeRange, tracks: tracks, gaps: gaps)
        let hasLeft = tracks.contains { $0.axis == .left }
        let hasRight = tracks.contains { $0.axis == .right }
        let leftBounds = HistoryMath.axisBounds(for: .left, tracks: tracks)
        let rightBounds = HistoryMath.axisBounds(for: .right, tracks: tracks)

        GeometryReader { geo in
            let layout = HistoryLayout(size: geo.size, hasLeftAxis: hasLeft, hasRightAxis: hasRight)
            let hoverTime = hoveredDate(in: layout.plotRect, span: span)

            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawAxesAndGrid(
                        context: &context, layout: layout, span: span,
                        leftBounds: leftBounds, rightBounds: rightBounds,
                        hasLeft: hasLeft, hasRight: hasRight, palette: palette
                    )
                    drawGapBands(context: &context, plot: layout.plotRect, span: span, palette: palette)
                    drawSelectionOverlay(context: &context, plot: layout.plotRect, span: span, palette: palette)

                    for track in tracks {
                        let bounds = track.axis == .left ? leftBounds : rightBounds
                        drawTrack(track, bounds: bounds, plot: layout.plotRect, span: span, palette: palette, context: &context)
                    }

                    if let selectedTimestamp {
                        drawVerticalPin(
                            date: selectedTimestamp, color: palette.cpuCyan, dashed: false,
                            plot: layout.plotRect, span: span, context: &context
                        )
                    }
                    if let hoverTime {
                        drawHoverCrosshair(
                            date: hoverTime, leftBounds: leftBounds, rightBounds: rightBounds,
                            plot: layout.plotRect, span: span, palette: palette, context: &context
                        )
                    }
                }

                gapReasonPills(plot: layout.plotRect, span: span)

                if let hoverTime {
                    hoverTooltip(at: hoverTime, plot: layout.plotRect, span: span, palette: palette)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc): hoverLocation = loc
                case .ended: hoverLocation = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = clampX(value.startLocation.x, in: layout.plotRect)
                        let current = clampX(value.location.x, in: layout.plotRect)
                        if dragStartX == nil { dragStartX = start }
                        dragCurrentX = current
                    }
                    .onEnded { value in
                        let start = dragStartX ?? clampX(value.startLocation.x, in: layout.plotRect)
                        let end = clampX(value.location.x, in: layout.plotRect)
                        dragStartX = nil
                        dragCurrentX = nil

                        if abs(end - start) > 6 {
                            let d1 = HistoryMath.dateForX(min(start, end), in: layout.plotRect, span: span)
                            let d2 = HistoryMath.dateForX(max(start, end), in: layout.plotRect, span: span)
                            onSelectRange?(d1...d2)
                        } else {
                            let d = HistoryMath.dateForX(end, in: layout.plotRect, span: span)
                            onSelectTimestamp?(HistoryMath.nearestSampleDate(to: d, tracks: tracks) ?? d)
                        }
                    }
            )
        }
    }

    // MARK: - Grid, Gaps, & Selection

    private func drawAxesAndGrid(
        context: inout GraphicsContext,
        layout: HistoryLayout,
        span: ClosedRange<Date>,
        leftBounds: (min: Double, max: Double),
        rightBounds: (min: Double, max: Double),
        hasLeft: Bool,
        hasRight: Bool,
        palette: KernPalette
    ) {
        let plot = layout.plotRect
        guard plot.width > 12, plot.height > 12 else { return }
        context.stroke(Path(plot), with: .color(palette.subtleDivider), lineWidth: 1)

        let steps = 4
        let leftSample = tracks.first(where: { $0.axis == .left })
        let rightSample = tracks.first(where: { $0.axis == .right })

        for step in 0...steps {
            let frac = Double(step) / Double(steps)
            let y = plot.maxY - CGFloat(frac) * plot.height
            if step > 0 && step < steps {
                var hLine = Path()
                hLine.move(to: CGPoint(x: plot.minX, y: y))
                hLine.addLine(to: CGPoint(x: plot.maxX, y: y))
                context.stroke(hLine, with: .color(palette.subtleDivider), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            }
            if hasLeft {
                let text = HistoryMath.formatAxisValue(leftBounds.min + frac * (leftBounds.max - leftBounds.min), track: leftSample)
                context.draw(Text(text).font(KernFont.metricLabel(size: 10)).foregroundColor(palette.textMuted),
                             at: CGPoint(x: plot.minX - 6, y: y), anchor: .trailing)
            }
            if hasRight {
                let text = HistoryMath.formatAxisValue(rightBounds.min + frac * (rightBounds.max - rightBounds.min), track: rightSample)
                context.draw(Text(text).font(KernFont.metricLabel(size: 10)).foregroundColor(palette.textMuted),
                             at: CGPoint(x: plot.maxX + 6, y: y), anchor: .leading)
            }
        }

        let xTicks = 5
        let duration = span.upperBound.timeIntervalSince(span.lowerBound)
        let formatter = DateFormatter()
        formatter.dateFormat = duration > 86_400 ? "MM/dd HH:mm" : "HH:mm"

        for i in 0...xTicks {
            let frac = CGFloat(i) / CGFloat(xTicks)
            let x = plot.minX + frac * plot.width
            let date = span.lowerBound.addingTimeInterval(duration * Double(frac))
            let anchor: UnitPoint = i == 0 ? .topLeading : (i == xTicks ? .topTrailing : .top)
            context.draw(
                Text(formatter.string(from: date)).font(KernFont.metricLabel(size: 10)).foregroundColor(palette.textMuted),
                at: CGPoint(x: x, y: plot.maxY + 4),
                anchor: anchor
            )
        }
    }

    private func drawGapBands(
        context: inout GraphicsContext,
        plot: CGRect,
        span: ClosedRange<Date>,
        palette: KernPalette
    ) {
        context.drawLayer { layer in
            layer.clip(to: Path(plot))
            for gap in gaps {
                let x1 = HistoryMath.xForDate(max(gap.start, span.lowerBound), in: plot, span: span)
                let x2 = HistoryMath.xForDate(min(gap.end, span.upperBound), in: plot, span: span)
                guard x2 - x1 > 1 else { continue }
                let gapRect = CGRect(x: x1, y: plot.minY, width: x2 - x1, height: plot.height)
                layer.fill(Path(gapRect), with: .color(palette.textMuted.opacity(palette.isDark ? 0.08 : 0.07)))

                layer.drawLayer { hatch in
                    hatch.clip(to: Path(gapRect))
                    var p = Path()
                    var x = gapRect.minX - gapRect.height
                    while x <= gapRect.maxX + gapRect.height {
                        p.move(to: CGPoint(x: x, y: gapRect.maxY))
                        p.addLine(to: CGPoint(x: x + gapRect.height, y: gapRect.minY))
                        x += 7
                    }
                    hatch.stroke(p, with: .color(palette.textMuted.opacity(0.22)), lineWidth: 1)
                }

                var edges = Path()
                edges.move(to: CGPoint(x: x1, y: plot.minY))
                edges.addLine(to: CGPoint(x: x1, y: plot.maxY))
                edges.move(to: CGPoint(x: x2, y: plot.minY))
                edges.addLine(to: CGPoint(x: x2, y: plot.maxY))
                layer.stroke(edges, with: .color(palette.textMuted.opacity(0.38)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
    }

    private func drawSelectionOverlay(
        context: inout GraphicsContext,
        plot: CGRect,
        span: ClosedRange<Date>,
        palette: KernPalette
    ) {
        let pixels: (CGFloat, CGFloat)? = {
            if let s = dragStartX, let c = dragCurrentX, abs(c - s) > 4 { return (min(s, c), max(s, c)) }
            if let range = selectedRange {
                let x1 = HistoryMath.xForDate(range.lowerBound, in: plot, span: span)
                let x2 = HistoryMath.xForDate(range.upperBound, in: plot, span: span)
                if x2 - x1 > 2 { return (x1, x2) }
            }
            return nil
        }()
        guard let (x1, x2) = pixels else { return }
        let rect = CGRect(x: x1, y: plot.minY, width: x2 - x1, height: plot.height)
        context.fill(Path(rect), with: .color(palette.cpuCyan.opacity(0.14)))
        context.stroke(Path(rect), with: .color(palette.cpuCyan.opacity(0.65)), lineWidth: 1)
    }

    // MARK: - Track Drawing

    private func drawTrack(
        _ track: HistoryTrack,
        bounds: (min: Double, max: Double),
        plot: CGRect,
        span: ClosedRange<Date>,
        palette: KernPalette,
        context: inout GraphicsContext
    ) {
        let visible = track.points.filter { $0.timestamp >= span.lowerBound && $0.timestamp <= span.upperBound }
        guard !visible.isEmpty else { return }
        let segments = HistoryMath.splitSegments(points: visible, gaps: gaps, gapBreakSeconds: gapBreakSeconds)

        context.drawLayer { layer in
            layer.clip(to: Path(plot))
            for segment in segments {
                if track.showRangeBand && segment.contains(where: { $0.minValue != nil && $0.maxValue != nil }) {
                    drawRangeBand(segment: segment, track: track, bounds: bounds, plot: plot, span: span, palette: palette, layer: &layer)
                }
                let linePts = segment.map {
                    CGPoint(
                        x: HistoryMath.xForDate($0.timestamp, in: plot, span: span),
                        y: HistoryMath.yForValue($0.value, bounds: bounds, in: plot)
                    )
                }
                let stepPath = KernChartGeometry.buildLinePath(points: linePts, smooth: false, stepped: true)
                let style = track.isDashed
                    ? StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                    : StrokeStyle(lineWidth: 1.75)
                layer.stroke(stepPath, with: .color(track.color), style: style)
            }
        }
    }

    private func drawRangeBand(
        segment: [HistoryPoint],
        track: HistoryTrack,
        bounds: (min: Double, max: Double),
        plot: CGRect,
        span: ClosedRange<Date>,
        palette: KernPalette,
        layer: inout GraphicsContext
    ) {
        let upperPts = segment.map {
            CGPoint(x: HistoryMath.xForDate($0.timestamp, in: plot, span: span),
                    y: HistoryMath.yForValue($0.maxValue ?? $0.value, bounds: bounds, in: plot))
        }
        let lowerPts = segment.map {
            CGPoint(x: HistoryMath.xForDate($0.timestamp, in: plot, span: span),
                    y: HistoryMath.yForValue($0.minValue ?? $0.value, bounds: bounds, in: plot))
        }
        guard let u0 = upperPts.first else { return }
        var band = Path()
        band.move(to: u0)
        var prev = u0
        for u in upperPts.dropFirst() {
            band.addLine(to: CGPoint(x: u.x, y: prev.y))
            band.addLine(to: u)
            prev = u
        }
        if let lLast = lowerPts.last {
            band.addLine(to: lLast)
            var prevL = lLast
            for l in lowerPts.dropLast().reversed() {
                band.addLine(to: CGPoint(x: prevL.x, y: l.y))
                band.addLine(to: l)
                prevL = l
            }
        }
        band.closeSubpath()
        layer.fill(band, with: .color(track.color.opacity(palette.isDark ? 0.17 : 0.12)))
    }

    // MARK: - Crosshair & Overlays

    private func drawVerticalPin(
        date: Date,
        color: Color,
        dashed: Bool,
        plot: CGRect,
        span: ClosedRange<Date>,
        context: inout GraphicsContext
    ) {
        guard date >= span.lowerBound, date <= span.upperBound else { return }
        let x = HistoryMath.xForDate(date, in: plot, span: span)
        var line = Path()
        line.move(to: CGPoint(x: x, y: plot.minY))
        line.addLine(to: CGPoint(x: x, y: plot.maxY))
        let style = dashed ? StrokeStyle(lineWidth: 1, dash: [3, 2]) : StrokeStyle(lineWidth: 1.4)
        context.stroke(line, with: .color(color), style: style)
    }

    private func drawHoverCrosshair(
        date: Date,
        leftBounds: (min: Double, max: Double),
        rightBounds: (min: Double, max: Double),
        plot: CGRect,
        span: ClosedRange<Date>,
        palette: KernPalette,
        context: inout GraphicsContext
    ) {
        drawVerticalPin(date: date, color: palette.textMuted.opacity(0.8), dashed: true, plot: plot, span: span, context: &context)
        for track in tracks {
            guard let pt = HistoryMath.nearestPoint(in: track.points, to: date) else { continue }
            let bounds = track.axis == .left ? leftBounds : rightBounds
            let x = HistoryMath.xForDate(pt.timestamp, in: plot, span: span)
            let y = HistoryMath.yForValue(pt.value, bounds: bounds, in: plot)
            context.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)), with: .color(palette.surfaceCard))
            context.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(track.color))
        }
    }

    @ViewBuilder
    private func gapReasonPills(plot: CGRect, span: ClosedRange<Date>) -> some View {
        ForEach(gaps) { gap in
            let x1 = HistoryMath.xForDate(max(gap.start, span.lowerBound), in: plot, span: span)
            let x2 = HistoryMath.xForDate(min(gap.end, span.upperBound), in: plot, span: span)
            if x2 - x1 >= 52 {
                KernBadgePill(gap.reason, style: .neutral, fontSize: 9)
                    .position(x: (x1 + x2) * 0.5, y: plot.minY + 14)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func hoverTooltip(at date: Date, plot: CGRect, span: ClosedRange<Date>, palette: KernPalette) -> some View {
        let x = HistoryMath.xForDate(date, in: plot, span: span)
        let activeGap = gaps.first { date >= $0.start && date <= $0.end }
        let placeLeft = x > plot.midX

        VStack(alignment: .leading, spacing: 3) {
            Text(HistoryMath.tooltipFormatter.string(from: date))
                .font(KernFont.metricLabel(size: 10))
                .foregroundStyle(palette.textMuted)
            if let activeGap {
                HStack(spacing: 4) {
                    KernStatusDot(color: palette.textMuted, size: 5)
                    Text(activeGap.reason)
                        .font(KernFont.monoDigit(size: 10, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                ForEach(tracks) { track in
                    if let pt = HistoryMath.nearestPoint(in: track.points, to: date) {
                        HStack(spacing: 5) {
                            KernStatusDot(color: track.color, size: 5)
                            Text(track.label)
                                .font(KernFont.metricLabel(size: 10))
                                .foregroundStyle(palette.textSecondary)
                            Text(HistoryMath.formatAxisValue(pt.value, track: track))
                                .font(KernFont.monoDigit(size: 11, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.10), radius: 6, y: 2)
        .position(x: min(max(placeLeft ? x - 86 : x + 86, plot.minX + 76), plot.maxX - 76), y: plot.minY + 34)
        .allowsHitTesting(false)
    }

    private func clampX(_ x: CGFloat, in rect: CGRect) -> CGFloat {
        min(max(x, rect.minX), rect.maxX)
    }

    private func hoveredDate(in plot: CGRect, span: ClosedRange<Date>) -> Date? {
        guard let loc = hoverLocation,
              loc.x >= plot.minX - 4, loc.x <= plot.maxX + 4,
              loc.y >= plot.minY - 4, loc.y <= plot.maxY + 4 else { return nil }
        let d = HistoryMath.dateForX(loc.x, in: plot, span: span)
        return HistoryMath.nearestSampleDate(to: d, tracks: tracks) ?? d
    }

    private struct HistoryLayout {
        let plotRect: CGRect

        init(size: CGSize, hasLeftAxis: Bool, hasRightAxis: Bool) {
            let left: CGFloat = hasLeftAxis ? 52 : 10
            let right: CGFloat = hasRightAxis ? 54 : 10
            self.plotRect = CGRect(
                x: left, y: 10,
                width: max(12, size.width - left - right),
                height: max(12, size.height - 32)
            )
        }
    }
}
