import AppKit
import KernCore
import KernViewLogic
import Combine
import SwiftUI

private struct HudLayoutSignature: Equatable {
    let hasBattery: Bool
    let hasTemp: Bool
    let hasWatts: Bool
    let language: AppLanguage
    let themeStyle: AppThemeStyle
}

@MainActor
public final class DesktopHudManager: NSObject, NSWindowDelegate {
    private let store: AppStore
    private let onDoubleClick: () -> Void
    private var panel: NSPanel?
    private var hostingView: NSHostingView<DesktopHudView>?
    private var cancellables: Set<AnyCancellable> = []
    private var originSaveTask: Task<Void, Never>?
    private var isProgrammaticMove = false

    public init(store: AppStore, onDoubleClick: @escaping () -> Void) {
        self.store = store
        self.onDoubleClick = onDoubleClick
        super.init()
        store.$settings
            .map(\.desktopHud)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncPanelState()
            }
            .store(in: &cancellables)
        store.$hudResetToken
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.resetPosition()
            }
            .store(in: &cancellables)
        Publishers.CombineLatest(store.$snapshot, store.$settings)
            .map { snap, settings in
                HudLayoutSignature(
                    hasBattery: snap?.battery?.isPresent ?? false,
                    hasTemp: snap?.cpu.temperatureCelsius != nil,
                    hasWatts: snap?.cpu.packageWatts != nil,
                    language: settings.language,
                    themeStyle: settings.themeStyle
                )
            }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.schedulePanelResize()
            }
            .store(in: &cancellables)
        syncPanelState()
    }

    public func teardown() {
        originSaveTask?.cancel()
        originSaveTask = nil
        cancellables.removeAll()
        hostingView = nil
        panel?.close()
        panel = nil
    }

    public func resetPosition() {
        originSaveTask?.cancel()
        if let panel, let screen = NSScreen.main ?? NSScreen.screens.first {
            let origin = defaultOrigin(in: screen, panelSize: panel.frame.size)
            isProgrammaticMove = true
            panel.setFrameOrigin(origin)
            isProgrammaticMove = false
        }
    }

    private func syncPanelState() {
        let cfg = store.settings.desktopHud
        guard cfg.enabled else {
            panel?.orderOut(nil)
            return
        }

        if panel == nil {
            createPanel()
        }
        guard let panel else { return }
        panel.level = cfg.alwaysOnTop ? .floating : .normal
        panel.alphaValue = CGFloat(min(1.0, max(0.2, cfg.opacity)))
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        schedulePanelResize()
    }

    private func schedulePanelResize() {
        DispatchQueue.main.async { [weak self] in
            self?.updatePanelSizeKeepingTopAnchor()
        }
    }

    private func createPanel() {
        let hosting = NSHostingView(rootView: DesktopHudView(store: store, onDoubleClick: onDoubleClick))
        hosting.autoresizingMask = [.width, .height]
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let size = NSSize(width: max(224, ceil(fitting.width)), height: max(68, ceil(fitting.height)))
        let screen = NSScreen.main ?? NSScreen.screens.first
        let origin: NSPoint
        if let x = store.settings.desktopHud.originX,
           let y = store.settings.desktopHud.originY,
           NSScreen.screens.contains(where: { $0.visibleFrame.intersects(NSRect(origin: NSPoint(x: x, y: y), size: size)) }) {
            origin = NSPoint(x: x, y: y)
        } else if let screen {
            origin = defaultOrigin(in: screen, panelSize: size)
        } else {
            origin = NSPoint(x: 40, y: 40)
        }

        let p = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self

        p.contentView = hosting
        hostingView = hosting
        panel = p
        updatePanelSizeKeepingTopAnchor()
    }

    private func updatePanelSizeKeepingTopAnchor() {
        guard let panel, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let targetSize = NSSize(
            width: max(224, ceil(fitting.width)),
            height: max(68, ceil(fitting.height))
        )
        if abs(panel.frame.width - targetSize.width) > 1 || abs(panel.frame.height - targetSize.height) > 1 {
            let newY = panel.frame.maxY - targetSize.height
            isProgrammaticMove = true
            panel.setFrame(
                NSRect(x: panel.frame.origin.x, y: newY, width: targetSize.width, height: targetSize.height),
                display: true
            )
            isProgrammaticMove = false
            if store.settings.desktopHud.originX != nil, store.settings.desktopHud.originY != nil {
                store.updateDesktopHudOrigin(x: panel.frame.origin.x, y: panel.frame.origin.y)
            }
        }
    }

    private func defaultOrigin(in screen: NSScreen, panelSize: NSSize) -> NSPoint {
        let vf = screen.visibleFrame
        return NSPoint(
            x: vf.maxX - panelSize.width - 20,
            y: vf.maxY - panelSize.height - 20
        )
    }

    public func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove, let origin = panel?.frame.origin else { return }
        originSaveTask?.cancel()
        let x = origin.x
        let y = origin.y
        originSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.store.updateDesktopHudOrigin(x: x, y: y)
        }
    }
}

private struct DesktopHudView: View {
    @ObservedObject var store: AppStore
    let onDoubleClick: () -> Void
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let scheme = store.effectiveColorScheme ?? systemScheme
        let palette = KernPalette.resolve(scheme, style: store.settings.themeStyle)
        let cfg = store.settings.desktopHud
        let snap = store.snapshot ?? .empty
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode

        VStack(alignment: .leading, spacing: cfg.compactMode ? 4 : 7) {
            HStack(spacing: 6) {
                KernLogoView(size: 14, paddedForDock: false)
                Text("HogWatch HUD")
                    .font(KernFont.cardTitle(size: 11))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                if cfg.showTempPower, let temp = snap.cpu.temperatureCelsius {
                    Text(Formatters.formatTemp(temp, fahrenheit: store.settings.temperatureFahrenheit))
                        .font(KernFont.monoDigit(size: 10.5))
                        .foregroundStyle(thresholdColor(temp, warn: 75, crit: 90, normal: palette.textMuted, palette: palette))
                }
                if cfg.showTempPower, let watts = snap.cpu.packageWatts {
                    Text(Formatters.formatWatts(watts))
                        .font(KernFont.monoDigit(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                }
            }

            if cfg.showCpu {
                hudRow(
                    "CPU",
                    Formatters.formatPercent(snap.cpu.totalPercent),
                    color: thresholdColor(snap.cpu.totalPercent, warn: cfg.warningThreshold, crit: cfg.criticalThreshold, normal: palette.cpuCyan, palette: palette),
                    palette: palette
                )
            }
            if cfg.showMemory {
                hudRow(
                    store.lang == .zhHans ? "内存" : "MEM",
                    "\(Formatters.formatBytes(snap.memory.usedBytes, unit: byteUnit)) (\(Formatters.formatPercent(snap.memory.usedPercent)))",
                    color: thresholdColor(snap.memory.usedPercent, warn: cfg.warningThreshold, crit: cfg.criticalThreshold, normal: palette.memoryPurple, palette: palette),
                    palette: palette
                )
            }
            if cfg.showDisk {
                let dTotal = Double(snap.disks.reduce(UInt64(0)) { $0 &+ $1.readBytesPerSec &+ $1.writeBytesPerSec })
                hudRow(
                    store.lang == .zhHans ? "磁盘" : "DISK",
                    Formatters.formatByteRate(dTotal, unit: byteUnit),
                    color: palette.diskAmber,
                    palette: palette
                )
            }
            if cfg.showNetwork {
                let netIfs = snap.networks.filter { $0.interfaceType.lowercased() != "loopback" && $0.bsdName != "lo0" }
                let nTotal = Double(netIfs.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec &+ $1.txBytesPerSec })
                hudRow(
                    store.lang == .zhHans ? "网络" : "NET",
                    Formatters.formatNetworkRate(nTotal, byteUnit: byteUnit, netUnit: netUnit),
                    color: palette.networkEmerald,
                    palette: palette
                )
            }
            if cfg.showGpu {
                let gpuUtil = snap.gpus.first?.utilizationPercent ?? 0
                hudRow(
                    "GPU",
                    Formatters.formatPercent(gpuUtil),
                    color: thresholdColor(gpuUtil, warn: cfg.warningThreshold, crit: cfg.criticalThreshold, normal: palette.gpuRose, palette: palette),
                    palette: palette
                )
            }
            if cfg.showBattery, let bat = snap.battery, bat.isPresent {
                hudRow(
                    store.lang == .zhHans ? "电池" : "BAT",
                    Formatters.formatPercent(bat.chargePercent),
                    color: palette.batteryLime,
                    palette: palette
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minWidth: 224)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            VisualEffectView.hudWindow
                .clipShape(RoundedRectangle(cornerRadius: palette.resolveCardRadius(10), style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: palette.resolveCardRadius(10), style: .continuous)
                .strokeBorder(palette.border, lineWidth: palette.cardBorderWidth)
        )
        .kernPalette(palette)
        .kernThemeStyle(store.settings.themeStyle)
        .preferredColorScheme(store.effectiveColorScheme)
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
    }

    @ViewBuilder
    private func hudRow(_ label: String, _ value: String, color: Color, palette: KernPalette) -> some View {
        HStack {
            HStack(spacing: 5) {
                KernStatusDot(color: color, size: 5)
                Text(label)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(KernFont.monoDigit(size: 11.5, weight: .semibold))
                .foregroundStyle(color)
        }
    }

    private func thresholdColor(_ val: Double, warn: Double, crit: Double, normal: Color, palette: KernPalette) -> Color {
        if val >= crit { return palette.destructiveRed }
        if val >= warn { return palette.diskAmber }
        return normal
    }
}
