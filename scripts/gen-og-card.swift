#!/usr/bin/env swift
import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconURL = root.appendingPathComponent("website/assets/app-icon.png")
let shotURL = root.appendingPathComponent("website/assets/screens/processes-dark.png")
let outURL = root.appendingPathComponent("website/assets/og-card.png")

let width = 1200
let height = 630

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
),
let gfx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to allocate bitmap context\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = gfx
let ctx = gfx.cgContext
let canvasRect = CGRect(x: 0, y: 0, width: width, height: height)

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

func drawAuroraOrb(center: CGPoint, radius: CGFloat, color: NSColor, alpha: CGFloat) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let colors = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
}

func drawPill(_ text: String, x: CGFloat, y: CGFloat, dot: NSColor) {
    let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: rgba(226, 232, 240)]
    let size = (text as NSString).size(withAttributes: attrs)
    let pillRect = CGRect(x: x, y: y, width: size.width + 44, height: 34)
    let path = NSBezierPath(roundedRect: pillRect, xRadius: 17, yRadius: 17)
    rgba(255, 255, 255, 0.06).setFill()
    path.fill()
    rgba(255, 255, 255, 0.16).setStroke()
    path.lineWidth = 1
    path.stroke()
    let dotPath = NSBezierPath(ovalIn: CGRect(x: x + 14, y: y + 13, width: 8, height: 8))
    dot.setFill()
    dotPath.fill()
    (text as NSString).draw(at: CGPoint(x: x + 28, y: y + 8), withAttributes: attrs)
}

// Base gradient
let bgGrad = NSGradient(colors: [rgba(6, 10, 20), rgba(11, 18, 36), rgba(8, 14, 28)])
bgGrad?.draw(in: canvasRect, angle: -25)

// Spatial Aurora radial glows
drawAuroraOrb(center: CGPoint(x: 180, y: 510), radius: 360, color: rgba(14, 165, 233), alpha: 0.28)
drawAuroraOrb(center: CGPoint(x: 960, y: 470), radius: 410, color: rgba(99, 102, 241), alpha: 0.26)
drawAuroraOrb(center: CGPoint(x: 680, y: 70), radius: 340, color: rgba(20, 184, 166), alpha: 0.20)

// Left column: App icon + Title + Tagline + Pills
if let iconImg = NSImage(contentsOf: iconURL) {
    let iconRect = CGRect(x: 64, y: 486, width: 72, height: 72)
    ctx.saveGState()
    NSBezierPath(roundedRect: iconRect, xRadius: 16, yRadius: 16).addClip()
    iconImg.draw(in: iconRect)
    ctx.restoreGState()
}

let badgeAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 14, weight: .bold),
    .foregroundColor: rgba(56, 189, 248),
    .kern: 1.4
]
("NATIVE · ZERO ELECTRON · AGPL-3.0" as NSString).draw(at: CGPoint(x: 152, y: 534), withAttributes: badgeAttrs)

let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 52, weight: .heavy),
    .foregroundColor: rgba(248, 250, 252)
]
("HogWatch" as NSString).draw(at: CGPoint(x: 150, y: 478), withAttributes: titleAttrs)

let subStyle = NSMutableParagraphStyle()
subStyle.lineSpacing = 6
let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 24, weight: .medium),
    .foregroundColor: rgba(203, 213, 225),
    .paragraphStyle: subStyle
]
("High-Density System Monitor for macOS, Windows 10/11 & Linux" as NSString)
    .draw(in: CGRect(x: 64, y: 348, width: 470, height: 100), withAttributes: subAttrs)

drawPill("Swift 6 + Clean-Room Rust Core", x: 64, y: 274, dot: rgba(56, 189, 248))
drawPill("7 UI Themes · 30-Day SQLite History", x: 64, y: 226, dot: rgba(167, 139, 250))
drawPill("File-Lock Inspector · Read-Only AI MCP", x: 64, y: 178, dot: rgba(45, 212, 191))

let footAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .medium),
    .foregroundColor: rgba(148, 163, 184)
]
("github.com/TheLastSheep/hogwatch" as NSString).draw(at: CGPoint(x: 64, y: 74), withAttributes: footAttrs)

// Right column: Framed dark app preview
if let shotImg = NSImage(contentsOf: shotURL) {
    let frameRect = CGRect(x: 562, y: 118, width: 580, height: 394)
    let shadowRect = frameRect.insetBy(dx: -12, dy: -12)
    drawAuroraOrb(center: CGPoint(x: frameRect.midX, y: frameRect.midY), radius: 340, color: rgba(56, 189, 248), alpha: 0.16)
    let outerBezel = NSBezierPath(roundedRect: shadowRect, xRadius: 22, yRadius: 22)
    rgba(255, 255, 255, 0.05).setFill()
    outerBezel.fill()
    rgba(148, 163, 184, 0.24).setStroke()
    outerBezel.lineWidth = 1.25
    outerBezel.stroke()

    let imgRect = CGRect(x: frameRect.minX, y: frameRect.minY + 15, width: 580, height: 363)
    ctx.saveGState()
    NSBezierPath(roundedRect: imgRect, xRadius: 14, yRadius: 14).addClip()
    ctx.interpolationQuality = .high
    shotImg.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    ctx.restoreGState()
}

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: outURL)
print("Wrote \(outURL.path) (\(pngData.count) bytes)")
