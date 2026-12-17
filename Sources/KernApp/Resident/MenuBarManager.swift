import AppKit
import KernCore
import KernViewLogic
import Combine
import SwiftUI

@MainActor
public final class MenuBarManager: NSObject {
    private let store: AppStore
    private let onOpenMainWindow: () -> Void
    private let onOpenSettings: () -> Void

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables: Set<AnyCancellable> = []
    private var catTimer: Timer?
    private var catFrame: Int = 0
    private var currentCatInterval: TimeInterval = 0.24

    public init(
        store: AppStore,
        onOpenMainWindow: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.store = store
        self.onOpenMainWindow = onOpenMainWindow
        self.onOpenSettings = onOpenSettings
        super.init()
        setupBindings()
        syncVisibility()
    }

    public func teardown() {
        catTimer?.invalidate()
        catTimer = nil
        popover?.close()
        popover = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func setupBindings() {
        store.$settings
            .map { ($0.showMenuBarExtra, $0.trayStyle, $0.language, $0.desktopHud.enabled) }
            .removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncVisibility()
                self?.refreshIcon()
                self?.syncCatAnimationTimer()
            }
            .store(in: &cancellables)

        store.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshIcon()
                self?.syncCatAnimationTimer()
            }
            .store(in: &cancellables)
    }

    private func syncVisibility() {
        if store.settings.showMenuBarExtra {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    button.target = self
                    button.action = #selector(statusItemClicked(_:))
                    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                }
                statusItem = item
                buildPopoverIfNeeded()
                refreshIcon()
                syncCatAnimationTimer()
            }
        } else {
            catTimer?.invalidate()
            catTimer = nil
            popover?.close()
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    private func buildPopoverIfNeeded() {
        guard popover == nil else { return }
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentSize = NSSize(width: 320, height: 390)
        pop.contentViewController = NSHostingController(
            rootView: TrayPopoverView(
                store: store,
                onOpenMainWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.onOpenMainWindow()
                },
                onOpenSettings: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.onOpenSettings()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        popover = pop
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || store.settings.trayClickMode == .menu {
            showContextMenu(from: sender)
            return
        }
        togglePopover(from: sender)
    }

    private func togglePopover(from button: NSStatusBarButton) {
        buildPopoverIfNeeded()
        guard let popover else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let lang = store.lang
        let menu = NSMenu()
        menu.addItem(withTitle: lang == .zhHans ? "打开 HogWatch" : "Open HogWatch", action: #selector(menuOpenMain), keyEquivalent: "").target = self
        menu.addItem(withTitle: lang == .zhHans ? "快速面板" : "Quick Panel", action: #selector(menuShowPopover), keyEquivalent: "").target = self
        menu.addItem(withTitle: store.isPaused ? (lang == .zhHans ? "恢复采样" : "Resume") : (lang == .zhHans ? "暂停采样" : "Pause"), action: #selector(menuTogglePause), keyEquivalent: "").target = self
        menu.addItem(NSMenuItem.separator())

        let styleMenu = NSMenu()
        for style in TrayStyle.allCases {
            let item = NSMenuItem(title: L10n.trayStyle(style, lang: lang), action: #selector(menuSelectStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = store.settings.trayStyle == style ? .on : .off
            styleMenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: L10n.text(.compTrayStyleLabel, lang: lang), action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        let hudItem = NSMenuItem(title: L10n.text(.compHudEnable, lang: lang), action: #selector(menuToggleHud), keyEquivalent: "")
        hudItem.target = self
        hudItem.state = store.settings.desktopHud.enabled ? .on : .off
        menu.addItem(hudItem)

        menu.addItem(withTitle: PageCatalog.title(for: .settings, lang: lang), action: #selector(menuOpenSettings), keyEquivalent: "").target = self
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: lang == .zhHans ? "退出 HogWatch" : "Quit HogWatch", action: #selector(menuQuit), keyEquivalent: "q").target = self

        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    private func refreshIcon() {
        guard let button = statusItem?.button else { return }
        let snap = store.snapshot ?? .empty
        let image = TrayIconRenderer.render(
            style: store.settings.trayStyle,
            cpuPercent: snap.cpu.totalPercent,
            memoryPercent: snap.memory.usedPercent,
            memoryPressure: snap.memory.pressureLevel,
            cpuHistory: store.cpuHistory,
            catFrame: catFrame
        )
        button.image = image
        button.toolTip = "HogWatch — CPU \(Formatters.formatPercent(snap.cpu.totalPercent)) · RAM \(Formatters.formatPercent(snap.memory.usedPercent))"
    }

    private func syncCatAnimationTimer() {
        guard store.settings.showMenuBarExtra, store.settings.trayStyle == .runningCat else {
            catTimer?.invalidate()
            catTimer = nil
            return
        }
        let cpu = store.snapshot?.cpu.totalPercent ?? 0
        // Higher CPU -> faster running cat cadence (0.08s..0.34s)
        let targetInterval = max(0.08, 0.34 - min(1.0, cpu / 100.0) * 0.24)
        if catTimer == nil || abs(targetInterval - currentCatInterval) > 0.04 {
            currentCatInterval = targetInterval
            catTimer?.invalidate()
            catTimer = Timer.scheduledTimer(withTimeInterval: targetInterval, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.catFrame = (self.catFrame + 1) % 5
                    self.refreshIcon()
                }
            }
        }
    }

    @objc private func menuOpenMain() { onOpenMainWindow() }
    @objc private func menuShowPopover() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let button = self.statusItem?.button else { return }
            self.togglePopover(from: button)
        }
    }
    @objc private func menuTogglePause() { store.togglePause() }
    @objc private func menuToggleHud() { store.updateSettings { $0.desktopHud.enabled.toggle() } }
    @objc private func menuOpenSettings() { onOpenSettings() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    @objc private func menuSelectStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = TrayStyle(rawValue: raw) else { return }
        store.updateSettings { $0.trayStyle = style }
    }
}
