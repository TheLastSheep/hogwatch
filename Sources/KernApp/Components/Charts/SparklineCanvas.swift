import SwiftUI

// MARK: - Shared Chart Geometry Helpers

enum KernChartGeometry {
    /// Maps a normalized `[Double]` series into `CGPoint` coordinates inside `rect`.
    static func mapPoints(
        values: [Double],
        minScale: Double,
        maxScale: Double,
        in rect: CGRect
    ) -> [CGPoint] {
        guard !values.isEmpty, rect.width > 0, rect.height > 0 else { return [] }
        let range = max(maxScale - minScale, 1e-9)

        if values.count == 1 {
            let norm = min(max((values[0] - minScale) / range, 0.0), 1.0)
            let y = rect.maxY - CGFloat(norm) * rect.height
            return [CGPoint(x: rect.minX, y: y), CGPoint(x: rect.maxX, y: y)]
        }

        let stepX = rect.width / CGFloat(values.count - 1)
        return values.enumerated().map { idx, val in
            let norm = min(max((val - minScale) / range, 0.0), 1.0)
            let x = rect.minX + CGFloat(idx) * stepX
            let y = rect.maxY - CGFloat(norm) * rect.height
            return CGPoint(x: x, y: y)
        }
    }

    /// Builds a smooth midpoint-quadratic or linear `Path` across `points`.
    /// When `closedBottomY` is non-nil, closes the area down to that baseline for fills.
    static func buildLinePath(
        points: [CGPoint],
        smooth: Bool,
        stepped: Bool = false,
        closedBottomY: CGFloat? = nil
    ) -> Path {
        var path = Path()
        guard let first = points.first else { return path }

        path.move(to: first)
        if points.count == 2 || (!smooth && !stepped) {
            for pt in points.dropFirst() {
                path.addLine(to: pt)
            }
        } else if stepped {
            var prev = first
            for pt in points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x, y: prev.y))
                path.addLine(to: pt)
                prev = pt
            }
        } else {
            for i in 1..<points.count {
                let prev = points[i - 1]
                let curr = points[i]
                let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                if i == 1 {
                    path.addLine(to: mid)
                } else {
                    path.addQuadCurve(to: mid, control: prev)
                }
            }
            if let last = points.last {
                path.addLine(to: last)
            }
        }

        if let bottomY = closedBottomY, let last = points.last {
            path.addLine(to: CGPoint(x: last.x, y: bottomY))
            path.addLine(to: CGPoint(x: first.x, y: bottomY))
            path.closeSubpath()
        }

        return path
    }

    /// Computes a clean upper ceiling when `maxScale` is auto-scaled.
    static func resolvedMaxScale(
        primary: [Double],
        secondary: [Double]? = nil,
        explicitMax: Double?,
        minScale: Double = 0,
        floorSpan: Double = 1.0
    ) -> Double {
        if let explicitMax {
            return max(explicitMax, minScale + 1e-6)
        }
        let maxP = primary.max() ?? 0
        let maxS = secondary?.max() ?? 0
        let rawMax = max(maxP, maxS)
        return max(rawMax * 1.12, minScale + floorSpan)
    }
}

// MARK: - SparklineCanvas

/// Hardware-accelerated `Canvas` area sparkline matching the HogWatch overview cards:
/// smooth vertical gradient fade, accent ceiling hairline, optional top-right scale label,
/// optional dashed secondary series (kernel / disk write / net TX), and left ambient fade mask.
public struct SparklineCanvas: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let values: [Double]
    public let secondaryValues: [Double]?
    public let minScale: Double
    public let maxScale: Double?
    public let accentColor: Color
    public let secondaryColor: Color?
    public let scaleLabel: String?
    public let showCeilingHairline: Bool
    public let leftFadeMask: Bool
    public let lineWidth: CGFloat
    public let fillOpacity: Double
    public let smooth: Bool

    public init(
        values: [Double],
        secondaryValues: [Double]? = nil,
        minScale: Double = 0,
        maxScale: Double? = nil,
        accentColor: Color,
        secondaryColor: Color? = nil,
        scaleLabel: String? = nil,
        showCeilingHairline: Bool = true,
        leftFadeMask: Bool = true,
        lineWidth: CGFloat = 1.6,
        fillOpacity: Double = 0.24,
        smooth: Bool = true
    ) {
        self.values = values
        self.secondaryValues = secondaryValues
        self.minScale = minScale
        self.maxScale = maxScale
        self.accentColor = accentColor
        self.secondaryColor = secondaryColor
        self.scaleLabel = scaleLabel
        self.showCeilingHairline = showCeilingHairline
        self.leftFadeMask = leftFadeMask
        self.lineWidth = lineWidth
        self.fillOpacity = fillOpacity
        self.smooth = smooth
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)

        ZStack(alignment: .topTrailing) {
            Canvas { context, size in
                guard size.width > 4, size.height > 4 else { return }
                let topInset: CGFloat = showCeilingHairline ? 1.5 : 0.5
                let plotRect = CGRect(
                    x: 0,
                    y: topInset,
                    width: size.width,
                    height: max(1, size.height - topInset - 0.5)
                )

                if showCeilingHairline {
                    var ceiling = Path()
                    ceiling.move(to: CGPoint(x: plotRect.minX, y: plotRect.minY))
                    ceiling.addLine(to: CGPoint(x: plotRect.maxX, y: plotRect.minY))
                    context.stroke(
                        ceiling,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: accentColor.opacity(palette.isDark ? 0.25 : 0.20), location: 0.28),
                                .init(color: accentColor.opacity(palette.isDark ? 0.45 : 0.35), location: 1.0)
                            ]),
                            startPoint: CGPoint(x: plotRect.minX, y: plotRect.minY),
                            endPoint: CGPoint(x: plotRect.maxX, y: plotRect.minY)
                        ),
                        lineWidth: 1.0
                    )
                }

                let resolvedMax = KernChartGeometry.resolvedMaxScale(
                    primary: values,
                    secondary: secondaryValues,
                    explicitMax: maxScale,
                    minScale: minScale
                )

                context.drawLayer { layer in
                    if let secondaryValues, !secondaryValues.isEmpty {
                        let secPoints = KernChartGeometry.mapPoints(
                            values: secondaryValues,
                            minScale: minScale,
                            maxScale: resolvedMax,
                            in: plotRect
                        )
                        let secStroke = KernChartGeometry.buildLinePath(points: secPoints, smooth: smooth)
                        let secColor = secondaryColor ?? accentColor.opacity(0.62)
                        layer.stroke(
                            secStroke,
                            with: .color(secColor),
                            style: StrokeStyle(
                                lineWidth: max(1.0, lineWidth * 0.78),
                                lineCap: .round,
                                lineJoin: .round,
                                dash: [3.5, 2.5]
                            )
                        )
                    }

                    if !values.isEmpty {
                        let points = KernChartGeometry.mapPoints(
                            values: values,
                            minScale: minScale,
                            maxScale: resolvedMax,
                            in: plotRect
                        )
                        let fillPath = KernChartGeometry.buildLinePath(
                            points: points,
                            smooth: smooth,
                            closedBottomY: plotRect.maxY
                        )
                        let effectiveFillOpacity = palette.isDark ? fillOpacity : fillOpacity * 0.65
                        layer.fill(
                            fillPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    accentColor.opacity(effectiveFillOpacity),
                                    accentColor.opacity(0.01)
                                ]),
                                startPoint: CGPoint(x: plotRect.midX, y: plotRect.minY),
                                endPoint: CGPoint(x: plotRect.midX, y: plotRect.maxY)
                            )
                        )

                        let strokePath = KernChartGeometry.buildLinePath(points: points, smooth: smooth)
                        layer.stroke(
                            strokePath,
                            with: .color(accentColor),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
            }
            .mask(
                Group {
                    if leftFadeMask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white.opacity(0.45), location: 0.14),
                                .init(color: .white, location: 0.30),
                                .init(color: .white, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    } else {
                        Color.white
                    }
                }
            )

            if let scaleLabel {
                Text(scaleLabel)
                    .font(KernFont.metricLabel(size: 10))
                    .foregroundStyle(palette.textMuted)
                    .padding(.top, -14)
                    .allowsHitTesting(false)
            }
        }
    }
}
