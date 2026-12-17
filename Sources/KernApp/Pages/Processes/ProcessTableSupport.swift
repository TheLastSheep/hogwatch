import AppKit
import KernCore
import KernViewLogic
import SwiftUI

// MARK: - Process Table Column Geometry

enum ProcessTableLayout {
    static let pidWidth: CGFloat = 58
    static let cpuWidth: CGFloat = 68
    static let memoryWidth: CGFloat = 88
    static let diskReadWidth: CGFloat = 86
    static let diskWriteWidth: CGFloat = 86
    static let networkWidth: CGFloat = 92
    static let gpuWidth: CGFloat = 62
    static let cellSpacing: CGFloat = 2

    static func categoryDotColor(_ category: ProcessCategory, in palette: KernPalette) -> Color {
        switch category {
        case .application:
            return palette.cpuCyan
        case .background:
            return palette.gpuRose
        case .system:
            return palette.memoryPurple
        }
    }

    static func categoryHeaderBackground(_ category: ProcessCategory, in palette: KernPalette) -> Color {
        switch category {
        case .application:
            return palette.groupHeaderApp
        case .background:
            return palette.groupHeaderBackground
        case .system:
            return palette.memoryPurple.opacity(palette.isDark ? 0.065 : 0.05)
        }
    }
}

// MARK: - Native App Icon Cache

@MainActor
final class ProcessIconCache {
    static let shared = ProcessIconCache()

    private var cache: [String: NSImage] = [:]
    private let maxEntries = 512

    private init() {}

    func icon(for process: ProcessInfoItem?) -> NSImage {
        guard let process else {
            return defaultSystemIcon(isApp: false)
        }

        let appBundlePath = enclosingAppBundlePath(for: process.executablePath)
        let cacheKey = appBundlePath
            ?? process.bundleId
            ?? process.executablePath
            ?? "cat:\(process.category.rawValue)"

        if let cached = cache[cacheKey] {
            return cached
        }

        let resolved: NSImage
        if let appBundlePath, FileManager.default.fileExists(atPath: appBundlePath) {
            resolved = NSWorkspace.shared.icon(forFile: appBundlePath)
        } else if let bundleId = process.bundleId,
                  let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first,
                  let appIcon = running.icon {
            resolved = appIcon
        } else if let path = process.executablePath, FileManager.default.fileExists(atPath: path) {
            resolved = NSWorkspace.shared.icon(forFile: path)
        } else {
            resolved = defaultSystemIcon(isApp: process.category == .application)
        }

        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[cacheKey] = resolved
        return resolved
    }

    private func enclosingAppBundlePath(for executablePath: String?) -> String? {
        guard let path = executablePath,
              let range = path.range(of: ".app/", options: .caseInsensitive) else {
            return nil
        }
        return String(path[..<range.lowerBound]) + ".app"
    }

    private func defaultSystemIcon(isApp: Bool) -> NSImage {
        let symbol = isApp ? "app.dashed" : "terminal"
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            ?? NSWorkspace.shared.icon(for: .executable)
    }
}

// MARK: - ProcessIconView

struct ProcessIconView: View {
    let process: ProcessInfoItem?
    let size: CGFloat

    init(process: ProcessInfoItem?, size: CGFloat = 16) {
        self.process = process
        self.size = size
    }

    var body: some View {
        let nsImage = ProcessIconCache.shared.icon(for: process)
        Image(nsImage: nsImage)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size > 20 ? 6 : 3, style: .continuous))
    }
}

// MARK: - Heatmap Cell

struct ProcessHeatmapCell: View {
    let text: String
    let heat: Double
    let isZero: Bool
    let width: CGFloat
    let palette: KernPalette
    let fontSize: CGFloat
    let fontWeight: Font.Weight

    init(
        text: String,
        heat: Double,
        isZero: Bool,
        width: CGFloat,
        palette: KernPalette,
        fontSize: CGFloat = 12,
        fontWeight: Font.Weight = .regular
    ) {
        self.text = text
        self.heat = heat
        self.isZero = isZero
        self.width = width
        self.palette = palette
        self.fontSize = fontSize
        self.fontWeight = fontWeight
    }

    var body: some View {
        let bg = palette.heatColor(intensity: heat)
        let fg: Color = {
            if isZero { return palette.textMuted }
            if heat > 0.35 { return palette.textPrimary }
            return palette.textPrimary.opacity(0.92)
        }()

        Text(text)
            .font(KernFont.tableCell(size: fontSize, weight: heat > 0.2 ? .medium : fontWeight))
            .foregroundStyle(fg)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 6)
            .frame(minWidth: width, maxWidth: width, maxHeight: .infinity, alignment: .trailing)
            .background(
                Rectangle()
                    .fill(bg)
            )
    }
}

// MARK: - Sortable Column Header Button

struct ProcessColumnHeaderButton: View {
    let title: String
    let totalText: String?
    let column: ProcessSortColumn
    let currentSort: ProcessSortDescriptor
    let width: CGFloat?
    let alignment: Alignment
    let palette: KernPalette
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        let isSorted = currentSort.column == column
        let arrow = currentSort.ascending ? "chevron.up" : "chevron.down"

        Button(action: onTap) {
            VStack(alignment: alignment == .leading ? .leading : .trailing, spacing: 2) {
                if let totalText {
                    Text(totalText)
                        .font(KernFont.monoDigit(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text(" ")
                        .font(KernFont.monoDigit(size: 13, weight: .medium))
                }

                HStack(spacing: 3) {
                    if alignment == .trailing && isSorted {
                        Image(systemName: arrow)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.cpuCyan)
                    }
                    Text(title)
                        .font(KernFont.cardTitle(size: 11.5))
                        .foregroundStyle(isSorted ? palette.textPrimary : (isHovered ? palette.textSecondary : palette.textMuted))
                        .lineLimit(1)
                    if alignment == .leading && isSorted {
                        Image(systemName: arrow)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.cpuCyan)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(width: width, alignment: alignment)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: alignment)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHovered ? palette.rowHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
