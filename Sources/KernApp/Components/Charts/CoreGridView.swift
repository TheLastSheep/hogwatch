import SwiftUI

// MARK: - CoreGrid Data Types

/// CPU core cluster classification for Apple Silicon and hybrid CPUs.
public enum CoreClusterKind: String, Sendable, CaseIterable {
    case performance
    case efficiency
    case lowPowerEfficiency

    public var badgeText: String {
        switch self {
        case .performance: return "P"
        case .efficiency: return "E"
        case .lowPowerEfficiency: return "LP-E"
        }
    }

    public func color(in palette: KernPalette) -> Color {
        switch self {
        case .performance: return palette.cpuCyan
        case .efficiency: return palette.eCorePeriwinkle
        case .lowPowerEfficiency: return palette.lpECoreGreen
        }
    }
}

/// Self-contained value model for a single logical CPU core tile.
public struct CoreSparkItem: Identifiable, Sendable, Equatable {
    public let id: Int
    public let index: Int
    public let kind: CoreClusterKind
    public let currentPercent: Double
    public let history: [Double]
    public let frequencyGHz: Double?

    public init(
        id: Int? = nil,
        index: Int,
        kind: CoreClusterKind,
        currentPercent: Double,
        history: [Double],
        frequencyGHz: Double? = nil
    ) {
        self.id = id ?? index
        self.index = index
        self.kind = kind
        self.currentPercent = currentPercent
        self.history = history
        self.frequencyGHz = frequencyGHz
    }

    public init(
        id: Int? = nil,
        index: Int,
        isPerformanceCore: Bool,
        currentPercent: Double,
        history: [Double],
        frequencyGHz: Double? = nil
    ) {
        self.init(
            id: id,
            index: index,
            kind: isPerformanceCore ? .performance : .efficiency,
            currentPercent: currentPercent,
            history: history,
            frequencyGHz: frequencyGHz
        )
    }
}

// MARK: - CoreGridView

/// Adaptive multi-core grid displaying Apple Silicon P-cores (Cyan), E-cores (Periwinkle),
/// and optional LP-E cores (Green) with compact per-core mini sparklines and hover readouts.
public struct CoreGridView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let cores: [CoreSparkItem]
    public let minTileWidth: CGFloat
    public let showClusterLegend: Bool
    public let onSelectCore: (@Sendable (CoreSparkItem) -> Void)?

    public init(
        cores: [CoreSparkItem],
        minTileWidth: CGFloat = 118,
        showClusterLegend: Bool = true,
        onSelectCore: (@Sendable (CoreSparkItem) -> Void)? = nil
    ) {
        self.cores = cores
        self.minTileWidth = minTileWidth
        self.showClusterLegend = showClusterLegend
        self.onSelectCore = onSelectCore
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let columns = [GridItem(.adaptive(minimum: minTileWidth, maximum: 196), spacing: 8)]

        VStack(alignment: .leading, spacing: 8) {
            if showClusterLegend && !cores.isEmpty {
                clusterSummaryHeader(palette: palette)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(cores) { core in
                    CoreSparkTile(core: core, palette: palette)
                        .onTapGesture {
                            onSelectCore?(core)
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func clusterSummaryHeader(palette: KernPalette) -> some View {
        let pCount = cores.filter { $0.kind == .performance }.count
        let eCount = cores.filter { $0.kind == .efficiency }.count
        let lpCount = cores.filter { $0.kind == .lowPowerEfficiency }.count

        HStack(spacing: 8) {
            if pCount > 0 {
                KernBadgePill("P-Core × \(pCount)", style: .tinted(palette.cpuCyan), leadingDot: palette.cpuCyan)
            }
            if eCount > 0 {
                KernBadgePill("E-Core × \(eCount)", style: .tinted(palette.eCorePeriwinkle), leadingDot: palette.eCorePeriwinkle)
            }
            if lpCount > 0 {
                KernBadgePill("LP-E × \(lpCount)", style: .tinted(palette.lpECoreGreen), leadingDot: palette.lpECoreGreen)
            }
            Spacer()
        }
    }
}

// MARK: - CoreSparkTile

private struct CoreSparkTile: View {
    let core: CoreSparkItem
    let palette: KernPalette

    @State private var hoverPoint: CGPoint?
    @State private var isHovered = false

    var body: some View {
        let accent = core.kind.color(in: palette)
        let hoveredSample = resolvedHoveredSample()

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text("Core \(core.index)")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)

                KernBadgePill(core.kind.badgeText, style: .tinted(accent), fontSize: 9)

                Spacer(minLength: 2)

                let displayValue = hoveredSample?.value ?? core.currentPercent
                Text("\(Int(displayValue.rounded()))%")
                    .font(KernFont.monoDigit(size: 12, weight: .semibold))
                    .foregroundStyle(isHovered ? accent : palette.textPrimary)
            }

            GeometryReader { geo in
                Canvas { context, size in
                    let plot = CGRect(origin: .zero, size: size)
                    guard plot.width > 4, plot.height > 4 else { return }

                    // Subtle 50% midline
                    var mid = Path()
                    mid.move(to: CGPoint(x: 0, y: plot.midY))
                    mid.addLine(to: CGPoint(x: plot.maxX, y: plot.midY))
                    context.stroke(
                        mid,
                        with: .color(palette.subtleDivider),
                        style: StrokeStyle(lineWidth: 0.5, dash: [2, 2])
                    )

                    let series = core.history.isEmpty ? [core.currentPercent] : core.history
                    let pts = KernChartGeometry.mapPoints(
                        values: series,
                        minScale: 0,
                        maxScale: 100,
                        in: plot
                    )

                    let fillPath = KernChartGeometry.buildLinePath(
                        points: pts,
                        smooth: true,
                        closedBottomY: plot.maxY
                    )
                    context.fill(
                        fillPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                accent.opacity(palette.isDark ? 0.28 : 0.18),
                                accent.opacity(0.02)
                            ]),
                            startPoint: CGPoint(x: plot.midX, y: plot.minY),
                            endPoint: CGPoint(x: plot.midX, y: plot.maxY)
                        )
                    )

                    let strokePath = KernChartGeometry.buildLinePath(points: pts, smooth: true)
                    context.stroke(
                        strokePath,
                        with: .color(accent),
                        style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round)
                    )

                    if let hoveredSample, series.count >= 2 {
                        let x = CGFloat(hoveredSample.index) / CGFloat(series.count - 1) * plot.width
                        let y = plot.maxY - CGFloat(min(max(hoveredSample.value / 100.0, 0), 1)) * plot.height
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: x, y: plot.minY))
                        cursor.addLine(to: CGPoint(x: x, y: plot.maxY))
                        context.stroke(cursor, with: .color(palette.textMuted.opacity(0.6)), lineWidth: 1)

                        let dot = CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)
                        context.fill(Path(ellipseIn: dot), with: .color(accent))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        hoverPoint = CGPoint(x: pt.x / max(geo.size.width, 1), y: pt.y)
                    case .ended:
                        hoverPoint = nil
                    }
                }
            }
            .frame(height: 30)

            if isHovered {
                let peak = core.history.max() ?? core.currentPercent
                HStack(spacing: 4) {
                    if let hoveredSample {
                        Text("t-\(max(0, core.history.count - 1 - hoveredSample.index))s")
                            .foregroundStyle(palette.textMuted)
                    } else {
                        Text("Peak")
                            .foregroundStyle(palette.textMuted)
                    }
                    Spacer()
                    Text("Max \(Int(peak.rounded()))%")
                        .foregroundStyle(palette.textSecondary)
                }
                .font(KernFont.metricLabel(size: 10))
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .kernCard(
            cornerRadius: 7,
            elevated: false,
            isHighlighted: isHovered,
            accentBorder: accent.opacity(0.75)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }

    private func resolvedHoveredSample() -> (index: Int, value: Double)? {
        guard let hoverPoint, core.history.count >= 2 else { return nil }
        let frac = min(max(hoverPoint.x, 0), 1)
        let idx = min(max(Int((frac * CGFloat(core.history.count - 1)).rounded()), 0), core.history.count - 1)
        return (idx, core.history[idx])
    }
}
