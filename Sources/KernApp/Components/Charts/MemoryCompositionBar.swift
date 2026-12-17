import SwiftUI

// MARK: - MemorySegment Model

/// Describes one memory segment in `MemoryCompositionBar`.
public struct MemorySegment: Identifiable, Sendable, Equatable {
    enum SemanticRole: Sendable, Equatable {
        case active, compressed, cached, free
    }

    public let id: String
    public let title: String
    public let bytes: UInt64
    public let formattedSize: String
    public let explanation: String
    public let color: Color
    public let isHatched: Bool
    let semanticRole: SemanticRole?

    public init(
        id: String,
        title: String,
        bytes: UInt64,
        formattedSize: String,
        explanation: String,
        color: Color,
        isHatched: Bool = false
    ) {
        self.init(
            id: id, title: title, bytes: bytes, formattedSize: formattedSize,
            explanation: explanation, color: color, isHatched: isHatched, semanticRole: nil
        )
    }

    init(
        id: String,
        title: String,
        bytes: UInt64,
        formattedSize: String,
        explanation: String,
        color: Color,
        isHatched: Bool,
        semanticRole: SemanticRole?
    ) {
        self.id = id
        self.title = title
        self.bytes = bytes
        self.formattedSize = formattedSize
        self.explanation = explanation
        self.color = color
        self.isHatched = isHatched
        self.semanticRole = semanticRole
    }

    func resolvedColor(in palette: KernPalette) -> Color {
        switch semanticRole {
        case .active: return palette.memoryPurple
        case .compressed: return palette.eCorePeriwinkle
        case .cached: return palette.cpuCyan
        case .free: return palette.textMuted.opacity(0.28)
        case .none: return color
        }
    }
}

// MARK: - MemoryCompositionBar

/// 4-segment stacked horizontal memory composition bar
/// (Active/Wired, diagonal-hatched Compressed, Modified/Cached, Free)
/// with interactive hover explanations on both bar segments and legend pills.
public struct MemoryCompositionBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public let segments: [MemorySegment]
    public let totalBytes: UInt64
    public let barHeight: CGFloat
    public let defaultSummary: String?

    @State private var hoveredSegmentID: String?

    public init(
        segments: [MemorySegment],
        totalBytes: UInt64,
        barHeight: CGFloat = 18,
        defaultSummary: String? = nil
    ) {
        self.segments = segments
        self.totalBytes = max(totalBytes, 1)
        self.barHeight = barHeight
        self.defaultSummary = defaultSummary
    }

    /// Convenience initializer from raw byte metrics using standard HogWatch memory coloring.
    public init(
        activeWiredBytes: UInt64,
        compressedBytes: UInt64,
        compressedSavingsBytes: UInt64 = 0,
        modifiedCachedBytes: UInt64,
        freeBytes: UInt64,
        totalBytes: UInt64,
        palette: KernPalette? = nil,
        barHeight: CGFloat = 18,
        activeTitle: String = "Active / Wired",
        compressedTitle: String = "Compressed",
        cachedTitle: String = "Modified / Cached",
        freeTitle: String = "Free",
        formatBytes: (UInt64) -> String = MemoryCompositionBar.defaultFormatBytes
    ) {
        let p = palette ?? .dark
        let activeStr = formatBytes(activeWiredBytes)
        let compStr = formatBytes(compressedBytes)
        let savingsNote = compressedSavingsBytes > 0
            ? " (saved ~\(formatBytes(compressedSavingsBytes)))"
            : ""
        let cachedStr = formatBytes(modifiedCachedBytes)
        let freeStr = formatBytes(freeBytes)

        self.segments = [
            MemorySegment(
                id: "active",
                title: activeTitle,
                bytes: activeWiredBytes,
                formattedSize: activeStr,
                explanation: "App working memory and non-pageable kernel wired pages currently locked in RAM.",
                color: p.memoryPurple,
                isHatched: false,
                semanticRole: palette == nil ? .active : nil
            ),
            MemorySegment(
                id: "compressed",
                title: compressedTitle,
                bytes: compressedBytes,
                formattedSize: compStr,
                explanation: "Inactive pages compressed in RAM to avoid swap I/O\(savingsNote).",
                color: p.eCorePeriwinkle,
                isHatched: true,
                semanticRole: palette == nil ? .compressed : nil
            ),
            MemorySegment(
                id: "cached",
                title: cachedTitle,
                bytes: modifiedCachedBytes,
                formattedSize: cachedStr,
                explanation: "File cache and modified buffers that macOS can reclaim immediately under pressure.",
                color: p.cpuCyan,
                isHatched: false,
                semanticRole: palette == nil ? .cached : nil
            ),
            MemorySegment(
                id: "free",
                title: freeTitle,
                bytes: freeBytes,
                formattedSize: freeStr,
                explanation: "Immediately available unallocated physical RAM.",
                color: p.textMuted.opacity(0.28),
                isHatched: false,
                semanticRole: palette == nil ? .free : nil
            )
        ]
        self.totalBytes = max(totalBytes, 1)
        self.barHeight = barHeight
        self.defaultSummary = nil
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let normalized = normalizedFractions()
        let activeHovered = segments.first(where: { $0.id == hoveredSegmentID })

        VStack(alignment: .leading, spacing: 10) {
            // Stacked Horizontal Bar
            GeometryReader { geo in
                let totalW = max(geo.size.width, 1)
                Canvas { context, size in
                    let barRect = CGRect(origin: .zero, size: size)
                    let outerClip = Path(roundedRect: barRect, cornerRadius: 6, style: .continuous)

                    context.drawLayer { layer in
                        layer.clip(to: outerClip)
                        layer.fill(outerClip, with: .color(palette.elevated))

                        var xCursor: CGFloat = 0
                        for item in normalized {
                            let segW = item.fraction * size.width
                            guard segW > 0.5 else { continue }
                            let segRect = CGRect(x: xCursor, y: 0, width: segW, height: size.height)
                            let isDimmed = hoveredSegmentID != nil && hoveredSegmentID != item.segment.id
                            let alphaMultiplier: Double = isDimmed ? 0.42 : 1.0

                            layer.fill(
                                Path(segRect),
                                with: .color(item.segment.resolvedColor(in: palette).opacity(alphaMultiplier))
                            )

                            if item.segment.isHatched {
                                drawDiagonalHatch(
                                    in: segRect,
                                    color: Color.white.opacity((palette.isDark ? 0.28 : 0.42) * alphaMultiplier),
                                    layer: &layer
                                )
                            }

                            if xCursor > 0.5 {
                                var sep = Path()
                                sep.move(to: CGPoint(x: xCursor, y: 0))
                                sep.addLine(to: CGPoint(x: xCursor, y: size.height))
                                layer.stroke(sep, with: .color(palette.surfaceCard.opacity(0.85)), lineWidth: 1.2)
                            }
                            xCursor += segW
                        }
                    }

                    let borderPath = Path(
                        roundedRect: barRect.insetBy(dx: 0.5, dy: 0.5),
                        cornerRadius: 5.5,
                        style: .continuous
                    )
                    context.stroke(
                        borderPath,
                        with: .color(palette.border),
                        lineWidth: 1
                    )
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        hoveredSegmentID = segmentID(atX: loc.x, totalWidth: totalW, items: normalized)
                    case .ended:
                        hoveredSegmentID = nil
                    }
                }
            }
            .frame(height: barHeight)

            // Legend Chips
            HStack(spacing: 12) {
                ForEach(normalized, id: \.segment.id) { item in
                    let isSelected = hoveredSegmentID == item.segment.id
                    let pctText = String(format: "%.0f%%", item.fraction * 100.0)
                    HStack(spacing: 6) {
                        legendSwatch(for: item.segment, palette: palette)
                        Text(item.segment.title)
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        Text(item.segment.formattedSize)
                            .font(KernFont.monoDigit(size: 11, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("(\(pctText))")
                            .font(KernFont.metricLabel(size: 10))
                            .foregroundStyle(palette.textMuted)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isSelected ? palette.elevated : Color.clear)
                    )
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        hoveredSegmentID = hovering ? item.segment.id : (hoveredSegmentID == item.segment.id ? nil : hoveredSegmentID)
                    }
                }
                Spacer(minLength: 0)
            }

            // Interactive Hover Explanation Row
            explanationRow(hovered: activeHovered, palette: palette)
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func legendSwatch(for segment: MemorySegment, palette: KernPalette) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(segment.resolvedColor(in: palette))
            if segment.isHatched {
                Canvas { context, size in
                    drawDiagonalHatch(
                        in: CGRect(origin: .zero, size: size),
                        color: .white.opacity(palette.isDark ? 0.38 : 0.55),
                        layer: &context
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
            }
        }
        .frame(width: 9, height: 9)
    }

    @ViewBuilder
    private func explanationRow(hovered: MemorySegment?, palette: KernPalette) -> some View {
        HStack(spacing: 8) {
            if let hovered {
                KernStatusDot(color: hovered.resolvedColor(in: palette), size: 6)
                Text("\(hovered.title):")
                    .font(KernFont.monoDigit(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(hovered.explanation)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
            } else {
                Image(systemName: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textMuted)
                Text(defaultSummary ?? "Hover over any memory segment or legend item to inspect allocation details.")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.elevated.opacity(hovered != nil ? 0.95 : 0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(hovered != nil ? palette.border : palette.subtleDivider, lineWidth: 1)
        )
    }

    private func drawDiagonalHatch(in rect: CGRect, color: Color, layer: inout GraphicsContext) {
        layer.drawLayer { hatchLayer in
            hatchLayer.clip(to: Path(rect))
            let spacing: CGFloat = 5.5
            let span = rect.height
            var path = Path()
            var x = rect.minX - span
            while x <= rect.maxX + span {
                path.move(to: CGPoint(x: x, y: rect.maxY))
                path.addLine(to: CGPoint(x: x + span, y: rect.minY))
                x += spacing
            }
            hatchLayer.stroke(path, with: .color(color), lineWidth: 1.25)
        }
    }

    private func normalizedFractions() -> [(segment: MemorySegment, fraction: CGFloat)] {
        let sum = segments.reduce(UInt64(0)) { $0 + $1.bytes }
        let denom = Double(max(sum, totalBytes, 1))
        return segments.map { seg in
            (seg, CGFloat(Double(seg.bytes) / denom))
        }
    }

    private func segmentID(
        atX x: CGFloat,
        totalWidth: CGFloat,
        items: [(segment: MemorySegment, fraction: CGFloat)]
    ) -> String? {
        var cursor: CGFloat = 0
        for item in items {
            let width = item.fraction * totalWidth
            if width > 0.5 && x >= cursor && x <= cursor + width {
                return item.segment.id
            }
            cursor += width
        }
        return nil
    }

    nonisolated public static func defaultFormatBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.0f MB", mb)
    }
}
