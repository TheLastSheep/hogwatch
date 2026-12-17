import AppKit
import SwiftUI

// MARK: - HogWatch Original Brand Logo View

/// Renders the HogWatch app emblem using the bundled original `AppIconMaster.png`
/// clipped to a macOS continuous squircle with a subtle inner rim highlight,
/// falling back cleanly to a geometric HogWatch pig-head + snout emblem if needed.
public struct KernLogoView: View {
    public let size: CGFloat
    public let paddedForDock: Bool

    public init(size: CGFloat = 24, paddedForDock: Bool = false) {
        self.size = size
        self.paddedForDock = paddedForDock
    }

    public var body: some View {
        let insetRatio: CGFloat = paddedForDock ? 0.088 : 0.0
        let contentSize = size * (1.0 - insetRatio * 2.0)
        let cornerRadius = contentSize * 0.225

        ZStack {
            if let nsImage = KernIconAssets.masterNSImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: contentSize, height: contentSize)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                fallbackCanvas(size: contentSize, cornerRadius: cornerRadius)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: max(0.75, contentSize * 0.02)
                )
                .frame(width: contentSize, height: contentSize)
        )
        .frame(width: size, height: size)
        .shadow(
            color: paddedForDock ? .black.opacity(0.32) : .clear,
            radius: paddedForDock ? contentSize * 0.04 : 0,
            y: paddedForDock ? contentSize * 0.02 : 0
        )
        .accessibilityLabel("HogWatch")
    }

    private func fallbackCanvas(size: CGFloat, cornerRadius: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x1B2230), Color(hex: 0x0F1218)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            Image(nsImage: KernIconAssets.renderMenuBarGlyph(size: max(18, size * 0.68)))
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size * 0.62, height: size * 0.62)
                .foregroundStyle(Color(hex: 0x38BDF8))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - CoreGraphics & NSImage Icon Assets

public enum KernIconAssets {
    private static let cachedMenuBarGlyph18: NSImage = makeMenuBarGlyph(size: 18)

    /// Resolves the master raster app icon PNG bundled with HogWatch.
    public static let masterNSImage: NSImage? = loadMasterNSImage(explicitURL: nil)

    /// Loads `AppIconMaster.png` from an explicit path, app bundle Resources, or SwiftPM module resources.
    public static func loadMasterNSImage(explicitURL: URL?) -> NSImage? {
        if let explicitURL, let img = NSImage(contentsOf: explicitURL) {
            return img
        }
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "AppIconMaster", withExtension: "png"),
            Bundle.main.url(forResource: "AppIconMaster", withExtension: "png", subdirectory: "Resources"),
            Bundle.main.resourceURL?.appendingPathComponent("HogWatch_KernApp.bundle/Resources/AppIconMaster.png"),
            Bundle.main.resourceURL?.appendingPathComponent("HogWatch_KernApp.bundle/Contents/Resources/Resources/AppIconMaster.png"),
            moduleResourceURL()
        ]
        for case let url? in candidates {
            if FileManager.default.fileExists(atPath: url.path), let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }

    private static func moduleResourceURL() -> URL? {
        #if SWIFT_PACKAGE && !STANDALONE_ICONGEN
        return Bundle.module.url(forResource: "AppIconMaster", withExtension: "png", subdirectory: "Resources")
            ?? Bundle.module.url(forResource: "AppIconMaster", withExtension: "png")
        #else
        return nil
        #endif
    }

    /// Renders the HogWatch app icon into an `NSImage` at the requested point size.
    public static func renderAppIcon(
        size: CGFloat,
        paddedForDock: Bool = true,
        masterImageURL: URL? = nil
    ) -> NSImage {
        let pixelSide = max(32, Int((size * 2.0).rounded()))
        if let cgImage = renderCGImage(
            pixelSize: pixelSide,
            paddedForDock: paddedForDock,
            masterImageURL: masterImageURL
        ) {
            return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
        }
        return NSImage(size: NSSize(width: size, height: size))
    }

    /// Renders a clean monochrome HogWatch pig-head + oval snout template glyph for the macOS menu bar.
    public static func renderMenuBarGlyph(size: CGFloat = 18) -> NSImage {
        if abs(size - 18.0) < 0.01 {
            return cachedMenuBarGlyph18
        }
        return makeMenuBarGlyph(size: size)
    }

    private static func makeMenuBarGlyph(size: CGFloat) -> NSImage {
        let imgSize = NSSize(width: size, height: size)
        let img = NSImage(size: imgSize, flipped: false) { rect in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            let cx = rect.midX
            let cy = rect.midY - size * 0.04
            let w = size * 0.76
            let h = size * 0.62

            // Outer hog silhouette: left ear -> crown -> right ear -> cheeks -> chin
            let head = NSBezierPath()
            head.move(to: NSPoint(x: cx - w * 0.21, y: cy + h * 0.42))
            head.curve(
                to: NSPoint(x: cx + w * 0.21, y: cy + h * 0.42),
                controlPoint1: NSPoint(x: cx - w * 0.08, y: cy + h * 0.50),
                controlPoint2: NSPoint(x: cx + w * 0.08, y: cy + h * 0.50)
            )
            head.line(to: NSPoint(x: cx + w * 0.48, y: cy + h * 0.66))
            head.line(to: NSPoint(x: cx + w * 0.44, y: cy + h * 0.14))
            head.curve(
                to: NSPoint(x: cx, y: cy - h * 0.52),
                controlPoint1: NSPoint(x: cx + w * 0.52, y: cy - h * 0.28),
                controlPoint2: NSPoint(x: cx + w * 0.26, y: cy - h * 0.52)
            )
            head.curve(
                to: NSPoint(x: cx - w * 0.44, y: cy + h * 0.14),
                controlPoint1: NSPoint(x: cx - w * 0.26, y: cy - h * 0.52),
                controlPoint2: NSPoint(x: cx - w * 0.52, y: cy - h * 0.28)
            )
            head.line(to: NSPoint(x: cx - w * 0.48, y: cy + h * 0.66))
            head.close()
            head.lineWidth = max(1.25, size * 0.078)
            head.lineJoinStyle = .round
            head.lineCapStyle = .round
            head.stroke()

            // Oval pig snout centered on lower face
            let snoutW = size * 0.40
            let snoutH = size * 0.25
            let snoutY = cy - h * 0.14
            let snoutRect = NSRect(
                x: cx - snoutW * 0.5,
                y: snoutY - snoutH * 0.5,
                width: snoutW,
                height: snoutH
            )
            let snout = NSBezierPath(ovalIn: snoutRect)
            snout.lineWidth = max(1.15, size * 0.068)
            snout.stroke()

            // Twin nostrils inside the snout
            let nostrilR = max(0.85, size * 0.044)
            let nostrilDx = snoutW * 0.22
            for dir in [-1.0, 1.0] {
                let nRect = NSRect(
                    x: cx + CGFloat(dir) * nostrilDx - nostrilR,
                    y: snoutY - nostrilR,
                    width: nostrilR * 2.0,
                    height: nostrilR * 2.0
                )
                NSBezierPath(ovalIn: nRect).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Renders an exact `CGImage` at `pixelSize x pixelSize` pixels (ideal for `16...1024` iconsets).
    public static func renderCGImage(
        pixelSize: Int,
        paddedForDock: Bool = true,
        masterImageURL: URL? = nil
    ) -> CGImage? {
        let side = max(16, pixelSize)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let bounds = CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side))
        let rect = paddedForDock ? bounds.insetBy(dx: bounds.width * 0.088, dy: bounds.height * 0.088) : bounds
        let cornerRadius = rect.width * 0.225
        let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        if paddedForDock {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -rect.width * 0.022),
                blur: rect.width * 0.055,
                color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36)
            )
            ctx.addPath(squircle)
            ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.07, blue: 0.1, alpha: 1.0))
            ctx.fillPath()
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addPath(squircle)
        ctx.clip()

        if let master = loadMasterNSImage(explicitURL: masterImageURL),
           let cgMaster = master.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.draw(cgMaster, in: rect)
        } else {
            drawFallbackInCGContext(rect: rect, ctx: ctx)
        }
        ctx.restoreGState()

        // Subtle inner rim highlight
        let borderWidth = max(1.0, rect.width * 0.018)
        let insetRect = rect.insetBy(dx: borderWidth * 0.5, dy: borderWidth * 0.5)
        let borderPath = CGPath(
            roundedRect: insetRect,
            cornerWidth: max(1, cornerRadius - borderWidth * 0.5),
            cornerHeight: max(1, cornerRadius - borderWidth * 0.5),
            transform: nil
        )
        ctx.saveGState()
        ctx.addPath(borderPath)
        ctx.setLineWidth(borderWidth)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16))
        ctx.strokePath()
        ctx.restoreGState()

        return ctx.makeImage()
    }

    /// Writes a PNG file of the HogWatch app icon at `pixelSize x pixelSize`.
    public static func writePNG(
        to url: URL,
        pixelSize: Int,
        paddedForDock: Bool = true,
        masterImageURL: URL? = nil
    ) throws {
        guard let cgImage = renderCGImage(
            pixelSize: pixelSize,
            paddedForDock: paddedForDock,
            masterImageURL: masterImageURL
        ) else {
            throw NSError(domain: "KernIconAssets", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to render CGImage"])
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: pixelSize, height: pixelSize)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "KernIconAssets", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Vector Fallback Helper

    private static func drawFallbackInCGContext(rect: CGRect, ctx: CGContext) {
        if let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [
                CGColor(srgbRed: 0.11, green: 0.13, blue: 0.19, alpha: 1.0),
                CGColor(srgbRed: 0.05, green: 0.07, blue: 0.10, alpha: 1.0)
            ] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.midX, y: rect.maxY),
                end: CGPoint(x: rect.midX, y: rect.minY),
                options: []
            )
        }

        let cyan = CGColor(srgbRed: 0.220, green: 0.741, blue: 0.973, alpha: 1.0)
        let inset = rect.insetBy(dx: rect.width * 0.18, dy: rect.height * 0.18)
        let cx = inset.midX
        let cy = inset.midY - inset.height * 0.04
        let w = inset.width * 0.78
        let h = inset.height * 0.64

        ctx.setStrokeColor(cyan)
        ctx.setFillColor(cyan)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)

        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - w * 0.21, y: cy + h * 0.42))
        ctx.addCurve(
            to: CGPoint(x: cx + w * 0.21, y: cy + h * 0.42),
            control1: CGPoint(x: cx - w * 0.08, y: cy + h * 0.50),
            control2: CGPoint(x: cx + w * 0.08, y: cy + h * 0.50)
        )
        ctx.addLine(to: CGPoint(x: cx + w * 0.48, y: cy + h * 0.66))
        ctx.addLine(to: CGPoint(x: cx + w * 0.44, y: cy + h * 0.14))
        ctx.addCurve(
            to: CGPoint(x: cx, y: cy - h * 0.52),
            control1: CGPoint(x: cx + w * 0.52, y: cy - h * 0.28),
            control2: CGPoint(x: cx + w * 0.26, y: cy - h * 0.52)
        )
        ctx.addCurve(
            to: CGPoint(x: cx - w * 0.44, y: cy + h * 0.14),
            control1: CGPoint(x: cx - w * 0.26, y: cy - h * 0.52),
            control2: CGPoint(x: cx - w * 0.52, y: cy - h * 0.28)
        )
        ctx.addLine(to: CGPoint(x: cx - w * 0.48, y: cy + h * 0.66))
        ctx.closePath()
        ctx.setLineWidth(max(1.5, inset.width * 0.078))
        ctx.strokePath()

        let snoutW = inset.width * 0.40
        let snoutH = inset.height * 0.25
        let snoutY = cy - h * 0.14
        let snoutRect = CGRect(x: cx - snoutW * 0.5, y: snoutY - snoutH * 0.5, width: snoutW, height: snoutH)
        ctx.setLineWidth(max(1.4, inset.width * 0.068))
        ctx.strokeEllipse(in: snoutRect)

        let nostrilR = max(1.0, inset.width * 0.044)
        let nostrilDx = snoutW * 0.22
        for dir in [-1.0, 1.0] {
            let nRect = CGRect(
                x: cx + CGFloat(dir) * nostrilDx - nostrilR,
                y: snoutY - nostrilR,
                width: nostrilR * 2.0,
                height: nostrilR * 2.0
            )
            ctx.fillEllipse(in: nRect)
        }
    }
}
