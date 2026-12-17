import KernCore
import KernViewLogic
import SwiftUI
import UniformTypeIdentifiers

struct DeviceRailView: View {
    @ObservedObject var store: AppStore
    let entries: [PerformanceDeviceEntry]
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    @State private var showHidden = false
    @State private var draggedKey: String?

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let displayed = showHidden ? entries : entries.filter { !$0.isHidden }
        let hiddenCount = entries.filter(\.isHidden).count

        VStack(alignment: .leading, spacing: 0) {
            railHeader(hiddenCount: hiddenCount, palette: palette)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 6) {
                    ForEach(displayed) { entry in
                        railRow(
                            entry: entry,
                            displayedKeys: displayed.map(\.storageKey),
                            palette: palette
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }

            if hiddenCount > 0 || !store.settings.deviceOrder.isEmpty {
                railFooter(hiddenCount: hiddenCount, palette: palette)
            }
        }
        .background(palette.surfaceCard)
        .overlay(alignment: .trailing) {
            Rectangle().fill(palette.border).frame(width: 1)
        }
    }

    // MARK: - Header & Footer

    private func railHeader(hiddenCount: Int, palette: KernPalette) -> some View {
        HStack(spacing: 6) {
            Text(L10n.text(.perfDevices, lang: store.lang))
                .font(KernFont.cardTitle(size: 12))
                .foregroundStyle(palette.textSecondary)

            Spacer()

            if hiddenCount > 0 {
                Button {
                    showHidden.toggle()
                } label: {
                    Image(systemName: showHidden ? "eye.fill" : "eye.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(showHidden ? palette.cpuCyan : palette.textMuted)
                }
                .buttonStyle(.plain)
                .help(L10n.text(.perfShowAllDevices, lang: store.lang))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.subtleDivider).frame(height: 1)
        }
    }

    private func railFooter(hiddenCount: Int, palette: KernPalette) -> some View {
        HStack(spacing: 8) {
            if hiddenCount > 0 {
                Button(L10n.text(.perfShowAllDevices, lang: store.lang)) {
                    store.updateSettings { $0.hiddenDevices = [] }
                    showHidden = false
                }
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.cpuCyan)
                .buttonStyle(.plain)
            }

            Spacer()

            if !store.settings.deviceOrder.isEmpty {
                Button(L10n.text(.perfResetOrder, lang: store.lang)) {
                    store.resetDeviceOrder()
                }
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.textMuted)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(palette.elevated.opacity(0.6))
        .overlay(alignment: .top) {
            Rectangle().fill(palette.subtleDivider).frame(height: 1)
        }
    }

    // MARK: - Device Row

    private func railRow(
        entry: PerformanceDeviceEntry,
        displayedKeys: [String],
        palette: KernPalette
    ) -> some View {
        let isSelected = store.selectedPerformanceDevice == entry.selection

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    KernStatusDot(color: entry.accentColor, size: 6, glowing: isSelected)
                    Text(entry.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(entry.isHidden ? palette.textMuted : palette.textPrimary)
                        .lineLimit(1)
                }

                Text(entry.readout)
                    .font(KernFont.monoDigit(size: 12.5, weight: .semibold))
                    .foregroundStyle(entry.isHidden ? palette.textMuted : palette.textPrimary)
                    .lineLimit(1)

                Text(entry.subtitle)
                    .font(KernFont.metricLabel(size: 10))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            SparklineCanvas(
                values: entry.history,
                secondaryValues: entry.secondaryHistory,
                minScale: 0,
                maxScale: entry.maxScale,
                accentColor: entry.accentColor,
                secondaryColor: entry.accentColor.opacity(0.55),
                showCeilingHairline: false,
                leftFadeMask: true,
                lineWidth: 1.35,
                fillOpacity: 0.22
            )
            .frame(width: 66, height: 32)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? palette.rowSelected : palette.elevated.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(isSelected ? entry.accentColor.opacity(0.65) : palette.border.opacity(0.6), lineWidth: 1)
        )
        .opacity(entry.isHidden ? 0.58 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture {
            store.selectedPerformanceDevice = entry.selection
        }
        .onDrag {
            draggedKey = entry.storageKey
            return NSItemProvider(object: entry.storageKey as NSString)
        }
        .onDrop(
            of: [UTType.text],
            delegate: DeviceRailDropDelegate(
                targetKey: entry.storageKey,
                allKeys: entries.map(\.storageKey),
                draggedKey: $draggedKey,
                onReorder: { newOrder in
                    store.setDeviceOrder(newOrder)
                }
            )
        )
        .contextMenu {
            deviceContextMenu(entry: entry, displayedKeys: displayedKeys)
        }
    }

    @ViewBuilder
    private func deviceContextMenu(entry: PerformanceDeviceEntry, displayedKeys: [String]) -> some View {
        let lang = store.lang
        let idx = displayedKeys.firstIndex(of: entry.storageKey)

        Button {
            store.toggleDeviceHidden(entry.storageKey)
        } label: {
            Label(
                entry.isHidden ? L10n.text(.perfShowAllDevices, lang: lang) : L10n.text(.perfHideDevice, lang: lang),
                systemImage: entry.isHidden ? "eye" : "eye.slash"
            )
        }

        Divider()

        if let idx, idx > 0 {
            Button {
                moveDevice(entry.storageKey, delta: -1)
            } label: {
                Label(lang == .zhHans ? "上移" : "Move Up", systemImage: "arrow.up")
            }
        }

        if let idx, idx < displayedKeys.count - 1 {
            Button {
                moveDevice(entry.storageKey, delta: 1)
            } label: {
                Label(lang == .zhHans ? "下移" : "Move Down", systemImage: "arrow.down")
            }
        }

        Divider()

        if !store.settings.hiddenDevices.isEmpty {
            Button {
                store.updateSettings { $0.hiddenDevices = [] }
            } label: {
                Label(L10n.text(.perfShowAllDevices, lang: lang), systemImage: "eye")
            }
        }

        Button {
            store.resetDeviceOrder()
        } label: {
            Label(L10n.text(.perfResetOrder, lang: lang), systemImage: "arrow.counterclockwise")
        }
    }

    private func moveDevice(_ key: String, delta: Int) {
        var order = entries.map(\.storageKey)
        guard let from = order.firstIndex(of: key) else { return }
        let to = min(max(0, from + delta), order.count - 1)
        guard from != to else { return }
        let item = order.remove(at: from)
        order.insert(item, at: to)
        store.setDeviceOrder(order)
    }
}

private struct DeviceRailDropDelegate: DropDelegate {
    let targetKey: String
    let allKeys: [String]
    @Binding var draggedKey: String?
    let onReorder: ([String]) -> Void

    func dropEntered(info: DropInfo) {
        guard let draggedKey, draggedKey != targetKey,
              let from = allKeys.firstIndex(of: draggedKey),
              let to = allKeys.firstIndex(of: targetKey) else {
            return
        }
        var updated = allKeys
        let moved = updated.remove(at: from)
        updated.insert(moved, at: to)
        onReorder(updated)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedKey = nil
        return true
    }
}
