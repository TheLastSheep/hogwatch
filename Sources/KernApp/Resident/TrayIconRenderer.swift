import AppKit
import KernCore
import Foundation

public enum TrayIconRenderer {
    public static func render(
        style: TrayStyle,
        cpuPercent: Double,
        memoryPercent: Double = 0,
        memoryPressure: MemoryPressureLevel,
        cpuHistory: [Double],
        catFrame: Int
    ) -> NSImage {
        switch style {
        case .appIcon:
            return KernIconAssets.renderMenuBarGlyph(size: 18)
        case .sparkColumns:
            return renderSparkColumns(cpuHistory: cpuHistory, cpuPercent: cpuPercent, pressure: memoryPressure)
        case .ringGauge:
            return renderRingGauge(cpuPercent: cpuPercent, memoryPercent: memoryPercent, pressure: memoryPressure)
        case .percentNumber:
            return renderPercentNumber(cpuPercent: cpuPercent, pressure: memoryPressure)
        case .runningCat:
            return renderRunningCat(frame: catFrame, pressure: memoryPressure)
        }
    }

    private static func tintColor(for pressure: MemoryPressureLevel) -> NSColor? {
        switch pressure {
        case .normal: return nil
        case .warning: return NSColor(kernHex: 0xF59E0B)
        case .critical: return NSColor(kernHex: 0xEF4444)
        }
    }

    private static func renderSparkColumns(
        cpuHistory: [Double],
        cpuPercent: Double,
        pressure: MemoryPressureLevel
    ) -> NSImage {
        let size = NSSize(width: 24, height: 18)
        let warnColor = tintColor(for: pressure)
        let img = NSImage(size: size, flipped: false) { rect in
            let samples = Array(cpuHistory.suffix(8))
            let values = samples.isEmpty ? [cpuPercent] : samples
            let barCount = 8
            let padX: CGFloat = 2
            let gap: CGFloat = 1
            let usableW = rect.width - padX * 2
            let barW = (usableW - CGFloat(barCount - 1) * gap) / CGFloat(barCount)
            let baseY: CGFloat = 3
            let maxH: CGFloat = 12

            (warnColor ?? NSColor.labelColor).setFill()
            let offset = max(0, barCount - values.count)
            for idx in 0..<barCount {
                let val = idx >= offset ? values[idx - offset] : 5.0
                let frac = max(0.12, min(1.0, val / 100.0))
                let h = max(1.5, CGFloat(frac) * maxH)
                let x = padX + CGFloat(idx) * (barW + gap)
                let barRect = NSRect(x: x, y: baseY, width: barW, height: h)
                NSBezierPath(roundedRect: barRect, xRadius: 0.7, yRadius: 0.7).fill()
            }
            return true
        }
        img.isTemplate = (warnColor == nil)
        return img
    }

    private static func renderRingGauge(
        cpuPercent: Double,
        memoryPercent: Double,
        pressure: MemoryPressureLevel
    ) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let warnColor = tintColor(for: pressure)
        let cpuFrac = max(0.05, min(1.0, cpuPercent / 100.0))
        let memFrac = max(0.05, min(1.0, memoryPercent / 100.0))

        let img = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let baseColor = warnColor ?? NSColor.labelColor

            func drawRing(radius: CGFloat, lineWidth: CGFloat, fraction: Double, alpha: CGFloat) {
                let track = NSBezierPath()
                track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
                track.lineWidth = lineWidth
                baseColor.withAlphaComponent(0.22).setStroke()
                track.stroke()

                let arc = NSBezierPath()
                let startDeg: CGFloat = 90
                let endDeg: CGFloat = 90 - CGFloat(fraction) * 360
                arc.appendArc(withCenter: center, radius: radius, startAngle: startDeg, endAngle: endDeg, clockwise: true)
                arc.lineWidth = lineWidth
                arc.lineCapStyle = .round
                baseColor.withAlphaComponent(alpha).setStroke()
                arc.stroke()
            }

            drawRing(radius: 6.7, lineWidth: 1.8, fraction: cpuFrac, alpha: 1.0)
            drawRing(radius: 3.6, lineWidth: 1.6, fraction: memFrac, alpha: 0.78)
            return true
        }
        img.isTemplate = (warnColor == nil)
        return img
    }

    private static func renderPercentNumber(cpuPercent: Double, pressure: MemoryPressureLevel) -> NSImage {
        let clamped = max(0, min(999, Int(cpuPercent.rounded())))
        let text = "\(clamped)%"
        let warnColor = tintColor(for: pressure) ?? (cpuPercent >= 85 ? NSColor(kernHex: 0xF87171) : nil)
        let color = warnColor ?? NSColor.labelColor
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: color
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let textSize = attrStr.size()
        let width = max(28, ceil(textSize.width) + 8)
        let size = NSSize(width: width, height: 18)

        let img = NSImage(size: size, flipped: false) { rect in
            let borderRect = rect.insetBy(dx: 0.75, dy: 2.25)
            color.withAlphaComponent(0.45).setStroke()
            let path = NSBezierPath(roundedRect: borderRect, xRadius: 4, yRadius: 4)
            path.lineWidth = 1.0
            path.stroke()

            let drawPoint = NSPoint(
                x: (rect.width - textSize.width) * 0.5,
                y: (rect.height - textSize.height) * 0.5 - 0.5
            )
            attrStr.draw(at: drawPoint)
            return true
        }
        img.isTemplate = (warnColor == nil)
        return img
    }

    private static func renderRunningCat(frame: Int, pressure: MemoryPressureLevel) -> NSImage {
        let size = NSSize(width: 24, height: 18)
        let warnColor = tintColor(for: pressure)
        let phase = ((frame % 5) + 5) % 5

        let img = NSImage(size: size, flipped: false) { _ in
            let color = warnColor ?? NSColor.labelColor
            color.setFill()
            color.setStroke()

            // Dynamic stride poses for 5-frame running cat silhouette
            let bounceY: CGFloat = [0.0, 1.2, 1.8, 0.8, 0.2][phase]
            let bodyStretch: CGFloat = [0.0, 1.0, 1.5, 0.5, -0.5][phase]

            // Torso
            let body = NSBezierPath(
                roundedRect: NSRect(x: 6.5 - bodyStretch * 0.3, y: 6.0 + bounceY, width: 9.5 + bodyStretch * 0.6, height: 4.8),
                xRadius: 2.2, yRadius: 2.2
            )
            body.fill()

            // Head
            let headX: CGFloat = 15.0 + bodyStretch * 0.4
            let headY: CGFloat = 8.6 + bounceY
            NSBezierPath(ovalIn: NSRect(x: headX, y: headY, width: 4.8, height: 4.6)).fill()

            // Ears
            let ears = NSBezierPath()
            ears.move(to: NSPoint(x: headX + 0.6, y: headY + 4.0))
            ears.line(to: NSPoint(x: headX + 1.4, y: headY + 6.1))
            ears.line(to: NSPoint(x: headX + 2.4, y: headY + 4.2))
            ears.move(to: NSPoint(x: headX + 2.6, y: headY + 4.2))
            ears.line(to: NSPoint(x: headX + 3.6, y: headY + 6.1))
            ears.line(to: NSPoint(x: headX + 4.3, y: headY + 3.8))
            ears.close()
            ears.fill()

            // Tail curve
            let tailTipY: CGFloat = [11.5, 13.0, 11.8, 9.8, 10.6][phase] + bounceY
            let tail = NSBezierPath()
            tail.lineWidth = 1.6
            tail.lineCapStyle = .round
            tail.move(to: NSPoint(x: 6.8, y: 9.0 + bounceY))
            tail.curve(
                to: NSPoint(x: 2.2, y: tailTipY),
                controlPoint1: NSPoint(x: 4.2, y: 10.2 + bounceY),
                controlPoint2: NSPoint(x: 3.4, y: tailTipY - 0.8)
            )
            tail.stroke()

            // Animated legs (front & back pairs)
            let frontX: [CGFloat] = [16.8, 18.2, 17.5, 14.5, 13.5]
            let backX: [CGFloat] = [5.8, 4.2, 5.2, 8.2, 9.0]
            let legLine = NSBezierPath()
            legLine.lineWidth = 1.5
            legLine.lineCapStyle = .round

            // Front legs
            legLine.move(to: NSPoint(x: 14.8, y: 6.6 + bounceY))
            legLine.line(to: NSPoint(x: frontX[phase], y: 2.4 + bounceY * 0.4))
            legLine.move(to: NSPoint(x: 13.6, y: 6.6 + bounceY))
            legLine.line(to: NSPoint(x: frontX[(phase + 2) % 5], y: 2.8 + bounceY * 0.4))

            // Hind legs
            legLine.move(to: NSPoint(x: 7.4, y: 6.6 + bounceY))
            legLine.line(to: NSPoint(x: backX[phase], y: 2.4 + bounceY * 0.4))
            legLine.move(to: NSPoint(x: 8.6, y: 6.6 + bounceY))
            legLine.line(to: NSPoint(x: backX[(phase + 2) % 5], y: 2.8 + bounceY * 0.4))
            legLine.stroke()

            return true
        }
        img.isTemplate = (warnColor == nil)
        return img
    }
}
