import SwiftUI

// MARK: - PerformanceChartCanvas

/// Full 60-second performance chart with subtle gridlines, Y/X axis labels,
/// optional dashed secondary series (kernel CPU / disk write / net TX),
/// and interactive hover crosshair + floating tooltip readout.
public struct PerformanceChartCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let values: [Double]
    public let secondaryValues: [Double]?
    public let primaryLabel: String
    public let secondaryLabel: String?
    public let accentColor: Color
    public let secondaryColor: Color?
    public let minScale: Double
    public let maxScale: Double?
    public let timeWindowSeconds: Int
    public let yAxisSteps: Int
    public let smooth: Bool
    public let stepped: Bool
    public let showGrid: Bool
    public let showXAxis: Bool
    public let formatValue: @Sendable (Double) -> String
    public let onHoverIndex: (@Sendable (Int?) -> Void)?

    @State private var hoverLocation: CGPoint?

    public init(
        values: [Double],
        secondaryValues: [Double]? = nil,
        primaryLabel: String = "Total",
        secondaryLabel: String? = nil,
        accentColor: Color,
        secondaryColor: Color? = nil,
        minScale: Double = 0,
        maxScale: Double? = nil,
        timeWindowSeconds: Int = 60,
        yAxisSteps: Int = 4,
        smooth: Bool = true,
        stepped: Bool = false,
        showGrid: Bool = true,
        showXAxis: Bool = true,
        formatValue: @escaping @Sendable (Double) -> String = { "\(Int($0.rounded()))%" },
        onHoverIndex: (@Sendable (Int?) -> Void)? = nil
    ) {
        self.values = values
        self.secondaryValues = secondaryValues
        self.primaryLabel = primaryLabel
        self.secondaryLabel = secondaryLabel
        self.accentColor = accentColor
        self.secondaryColor = secondaryColor
        self.minScale = minScale
        self.maxScale = maxScale
        self.timeWindowSeconds = max(1, timeWindowSeconds)
        self.yAxisSteps = max(2, yAxisSteps)
        self.smooth = smooth
        self.stepped = stepped
        self.showGrid = showGrid
        self.showXAxis = showXAxis
        self.formatValue = formatValue
        self.onHoverIndex = onHoverIndex
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)

        GeometryReader { geo in
            let layout = ChartLayout(
                size: geo.size,
                showXAxis: showXAxis
            )
            let resolvedMax = KernChartGeometry.resolvedMaxScale(
                primary: values,
                secondary: secondaryValues,
                explicitMax: maxScale,
                minScale: minScale
            )
            let hoveredIdx = hoveredSampleIndex(in: layout.plotRect)

            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawGridAndAxes(
                        context: &context,
                        layout: layout,
                        palette: palette,
                        maxScale: resolvedMax
                    )
                    drawSeries(
                        context: &context,
                        plotRect: layout.plotRect,
                        palette: palette,
                        maxScale: resolvedMax
                    )
                    if let hoveredIdx {
                        drawCrosshair(
                            context: &context,
                            index: hoveredIdx,
                            plotRect: layout.plotRect,
                            palette: palette,
                            maxScale: resolvedMax
                        )
                    }
                }

                if let hoveredIdx {
                    hoverTooltip(
                        index: hoveredIdx,
                        layout: layout,
                        palette: palette
                    )
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoverLocation = location
                    onHoverIndex?(hoveredSampleIndex(in: layout.plotRect))
                case .ended:
                    hoverLocation = nil
                    onHoverIndex?(nil)
                }
            }
        }
    }

    // MARK: - Canvas Drawing

    private func drawGridAndAxes(
        context: inout GraphicsContext,
        layout: ChartLayout,
        palette: KernPalette,
        maxScale: Double
    ) {
        let plot = layout.plotRect
        guard plot.width > 10, plot.height > 10 else { return }

        // Border around plot area
        let borderRect = Path(plot)
        context.stroke(borderRect, with: .color(palette.subtleDivider), lineWidth: 1)

        if showGrid {
            // Horizontal gridlines + Y labels
            for step in 0...yAxisSteps {
                let frac = Double(step) / Double(yAxisSteps)
                let y = plot.maxY - CGFloat(frac) * plot.height
                if step > 0 && step < yAxisSteps {
                    var line = Path()
                    line.move(to: CGPoint(x: plot.minX, y: y))
                    line.addLine(to: CGPoint(x: plot.maxX, y: y))
                    context.stroke(
                        line,
                        with: .color(palette.subtleDivider),
                        style: StrokeStyle(lineWidth: 0.75, dash: [3, 3])
                    )
                }

                let val = minScale + frac * (maxScale - minScale)
                let label = Text(formatValue(val))
                    .font(KernFont.metricLabel(size: 10))
                    .foregroundColor(palette.textMuted)
                context.draw(
                    label,
                    at: CGPoint(x: plot.minX - 6, y: y),
                    anchor: .trailing
                )
            }

            // Vertical time gridlines (quarters)
            let vSegments = 4
            for i in 1..<vSegments {
                let frac = CGFloat(i) / CGFloat(vSegments)
                let x = plot.minX + frac * plot.width
                var line = Path()
                line.move(to: CGPoint(x: x, y: plot.minY))
                line.addLine(to: CGPoint(x: x, y: plot.maxY))
                context.stroke(
                    line,
                    with: .color(palette.subtleDivider.opacity(0.7)),
                    style: StrokeStyle(lineWidth: 0.75, dash: [3, 3])
                )
            }
        }

        if showXAxis {
            let ticks = [0.0, 0.25, 0.5, 0.75, 1.0]
            for frac in ticks {
                let x = plot.minX + CGFloat(frac) * plot.width
                let secAgo = Int((Double(timeWindowSeconds) * (1.0 - frac)).rounded())
                let labelText = secAgo == 0 ? "0s" : "-\(secAgo)s"
                let anchor: UnitPoint = frac == 0 ? .topLeading : (frac == 1 ? .topTrailing : .top)
                let label = Text(labelText)
                    .font(KernFont.metricLabel(size: 10))
                    .foregroundColor(palette.textMuted)
                context.draw(label, at: CGPoint(x: x, y: plot.maxY + 4), anchor: anchor)
            }
        }
    }

    private func drawSeries(
        context: inout GraphicsContext,
        plotRect: CGRect,
        palette: KernPalette,
        maxScale: Double
    ) {
        guard plotRect.width > 4, plotRect.height > 4 else { return }

        context.drawLayer { layer in
            layer.clip(to: Path(plotRect))

            // Secondary dashed overlay first
            if let secondaryValues, !secondaryValues.isEmpty {
                let secPts = KernChartGeometry.mapPoints(
                    values: secondaryValues,
                    minScale: minScale,
                    maxScale: maxScale,
                    in: plotRect
                )
                let secColor = secondaryColor ?? accentColor.opacity(0.65)
                let secFill = KernChartGeometry.buildLinePath(
                    points: secPts,
                    smooth: smooth,
                    stepped: stepped,
                    closedBottomY: plotRect.maxY
                )
                layer.fill(secFill, with: .color(secColor.opacity(palette.isDark ? 0.08 : 0.06)))

                let secStroke = KernChartGeometry.buildLinePath(
                    points: secPts,
                    smooth: smooth,
                    stepped: stepped
                )
                layer.stroke(
                    secStroke,
                    with: .color(secColor),
                    style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round, dash: [4, 3])
                )
            }

            // Primary series
            if !values.isEmpty {
                let pts = KernChartGeometry.mapPoints(
                    values: values,
                    minScale: minScale,
                    maxScale: maxScale,
                    in: plotRect
                )
                let fill = KernChartGeometry.buildLinePath(
                    points: pts,
                    smooth: smooth,
                    stepped: stepped,
                    closedBottomY: plotRect.maxY
                )
                layer.fill(
                    fill,
                    with: .linearGradient(
                        Gradient(colors: [
                            accentColor.opacity(palette.isDark ? 0.28 : 0.18),
                            accentColor.opacity(0.02)
                        ]),
                        startPoint: CGPoint(x: plotRect.midX, y: plotRect.minY),
                        endPoint: CGPoint(x: plotRect.midX, y: plotRect.maxY)
                    )
                )

                let stroke = KernChartGeometry.buildLinePath(
                    points: pts,
                    smooth: smooth,
                    stepped: stepped
                )
                layer.stroke(
                    stroke,
                    with: .color(accentColor),
                    style: StrokeStyle(lineWidth: 1.85, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }

    private func drawCrosshair(
        context: inout GraphicsContext,
        index: Int,
        plotRect: CGRect,
        palette: KernPalette,
        maxScale: Double
    ) {
        guard index >= 0, index < values.count else { return }
        let x = xPosition(for: index, count: values.count, in: plotRect)
        var line = Path()
        line.move(to: CGPoint(x: x, y: plotRect.minY))
        line.addLine(to: CGPoint(x: x, y: plotRect.maxY))
        context.stroke(
            line,
            with: .color(palette.textMuted.opacity(0.75)),
            style: StrokeStyle(lineWidth: 1, dash: [3, 2])
        )

        let yPrimary = yPosition(for: values[index], maxScale: maxScale, in: plotRect)
        drawHoverDot(at: CGPoint(x: x, y: yPrimary), color: accentColor, palette: palette, context: &context)

        if let secondaryValues, index < secondaryValues.count {
            let ySec = yPosition(for: secondaryValues[index], maxScale: maxScale, in: plotRect)
            drawHoverDot(
                at: CGPoint(x: x, y: ySec),
                color: secondaryColor ?? accentColor.opacity(0.75),
                palette: palette,
                context: &context
            )
        }
    }

    private func drawHoverDot(
        at pt: CGPoint,
        color: Color,
        palette: KernPalette,
        context: inout GraphicsContext
    ) {
        let outer = CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)
        let inner = CGRect(x: pt.x - 2.5, y: pt.y - 2.5, width: 5, height: 5)
        context.fill(Path(ellipseIn: outer), with: .color(palette.surfaceCard))
        context.fill(Path(ellipseIn: inner), with: .color(color))
    }

    // MARK: - Hover Calculation & Tooltip

    private func hoveredSampleIndex(in plotRect: CGRect) -> Int? {
        guard let loc = hoverLocation,
              values.count >= 2,
              plotRect.width > 0,
              loc.x >= plotRect.minX - 6,
              loc.x <= plotRect.maxX + 6,
              loc.y >= plotRect.minY - 6,
              loc.y <= plotRect.maxY + 6 else {
            return nil
        }
        let frac = min(max((loc.x - plotRect.minX) / plotRect.width, 0), 1)
        let idx = Int((frac * CGFloat(values.count - 1)).rounded())
        return min(max(idx, 0), values.count - 1)
    }

    private func xPosition(for index: Int, count: Int, in rect: CGRect) -> CGFloat {
        guard count > 1 else { return rect.midX }
        return rect.minX + CGFloat(index) / CGFloat(count - 1) * rect.width
    }

    private func yPosition(for value: Double, maxScale: Double, in rect: CGRect) -> CGFloat {
        let range = max(maxScale - minScale, 1e-9)
        let norm = min(max((value - minScale) / range, 0), 1)
        return rect.maxY - CGFloat(norm) * rect.height
    }

    @ViewBuilder
    private func hoverTooltip(index: Int, layout: ChartLayout, palette: KernPalette) -> some View {
        let plot = layout.plotRect
        let x = xPosition(for: index, count: values.count, in: plot)
        let frac = values.count > 1 ? Double(index) / Double(values.count - 1) : 1.0
        let secAgo = Int((Double(timeWindowSeconds) * (1.0 - frac)).rounded())
        let timeLabel = secAgo == 0 ? "Now" : "-\(secAgo)s"
        let placeOnLeft = x > plot.midX

        VStack(alignment: .leading, spacing: 3) {
            Text(timeLabel)
                .font(KernFont.metricLabel(size: 10))
                .foregroundStyle(palette.textMuted)
            HStack(spacing: 5) {
                KernStatusDot(color: accentColor, size: 5)
                Text(primaryLabel)
                    .font(KernFont.metricLabel(size: 10))
                    .foregroundStyle(palette.textSecondary)
                Text(formatValue(values[index]))
                    .font(KernFont.monoDigit(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            if let secondaryValues, index < secondaryValues.count, let secondaryLabel {
                HStack(spacing: 5) {
                    KernStatusDot(color: secondaryColor ?? accentColor.opacity(0.65), size: 5)
                    Text(secondaryLabel)
                        .font(KernFont.metricLabel(size: 10))
                        .foregroundStyle(palette.textSecondary)
                    Text(formatValue(secondaryValues[index]))
                        .font(KernFont.monoDigit(size: 11, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.elevated.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.10), radius: 6, y: 2)
        .position(
            x: min(max(placeOnLeft ? x - 72 : x + 72, plot.minX + 64), plot.maxX - 64),
            y: plot.minY + 28
        )
        .allowsHitTesting(false)
    }

    private struct ChartLayout {
        let plotRect: CGRect

        init(size: CGSize, showXAxis: Bool) {
            let leftMargin: CGFloat = 52
            let rightMargin: CGFloat = 10
            let topMargin: CGFloat = 8
            let bottomMargin: CGFloat = showXAxis ? 20 : 8
            self.plotRect = CGRect(
                x: leftMargin,
                y: topMargin,
                width: max(10, size.width - leftMargin - rightMargin),
                height: max(10, size.height - topMargin - bottomMargin)
            )
        }
    }
}
