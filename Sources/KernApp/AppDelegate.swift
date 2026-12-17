import AppKit
import KernCore
import KernViewLogic
import Combine
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    public let store: AppStore
    private let startHidden: Bool

    private var mainWindow: NSWindow?
    private var menuBarManager: MenuBarManager?
    private var desktopHudManager: DesktopHudManager?
    private let hotkeyManager = GlobalHotkeyManager()
    private var cancellables: Set<AnyCancellable> = []
    private var frameSaveTask: Task<Void, Never>?

    public init(startHidden: Bool) {
        self.startHidden = startHidden
        self.store = AppStore(autoStart: true)
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        McpStdioServer.writePidFile()
        NSApp.applicationIconImage = KernIconAssets.renderAppIcon(size: 256, paddedForDock: true)

        buildMainWindow()
        menuBarManager = MenuBarManager(
            store: store,
            onOpenMainWindow: { [weak self] in self?.showMainWindow() },
            onOpenSettings: { [weak self] in
                self?.showMainWindow()
                self?.store.navigate(to: .settings)
            }
        )
        desktopHudManager = DesktopHudManager(
            store: store,
            onDoubleClick: { [weak self] in self?.showMainWindow() }
        )

        syncActivationPolicy()
        syncHotkey()
        syncWindowAppearance()

        store.$settings
            .map { ($0.themeMode, $0.themeStyle, $0.globalHotkeyEnabled, $0.showMenuBarExtra, $0.keepInMenuBarOnClose) }
            .removeDuplicates { $0 == $1 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncHotkey()
                self?.syncWindowAppearance()
                self?.syncActivationPolicy()
            }
            .store(in: &cancellables)

        store.setMainWindowVisible(!startHidden)
        if !startHidden {
            showMainWindow()
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(store.settings.keepInMenuBarOnClose && store.settings.showMenuBarExtra)
    }

    public func applicationWillTerminate(_ notification: Notification) {
        frameSaveTask?.cancel()
        persistWindowFrameNow()
        hotkeyManager.unregister()
        menuBarManager?.teardown()
        desktopHudManager?.teardown()
        store.flushHistorySync()
        store.stop()
        store.settingsStore.flushSync()
        McpStdioServer.removePidFile()
    }

    // MARK: - Main Window Lifecycle

    public func showMainWindow() {
        if mainWindow == nil {
            buildMainWindow()
        }
        guard let mainWindow else { return }
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(mainWindow.frame) }) {
            mainWindow.center()
        }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        store.setMainWindowVisible(true)
        mainWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func toggleMainWindow() {
        if let mainWindow, mainWindow.isVisible && NSApp.isActive {
            mainWindow.orderOut(nil)
            store.setMainWindowVisible(false)
            syncActivationPolicy()
        } else {
            showMainWindow()
        }
    }

    private func buildMainWindow() {
        let defaultRect = NSRect(x: 0, y: 0, width: 1360, height: 860)
        let savedRect: NSRect? = store.settings.windowFrame.flatMap { rect in
            let candidate = NSRect(x: rect.x, y: rect.y, width: max(820, rect.width), height: max(560, rect.height))
            return NSScreen.screens.contains(where: { $0.visibleFrame.intersects(candidate) }) ? candidate : nil
        }
        let initialRect = savedRect ?? defaultRect

        let window = NSWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "HogWatch"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "HogWatchMainToolbar")
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 560)
        window.delegate = self
        if savedRect == nil {
            window.center()
        }

        let hosting = NSHostingView(
            rootView: MainWindowView(
                store: store,
                trafficLightLeadingPadding: 84,
                installEventMonitors: true
            )
        )
        hosting.safeAreaRegions = []
        hosting.autoresizingMask = [.width, .height]
        window.contentView = hosting
        mainWindow = window
    }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        if store.settings.keepInMenuBarOnClose && store.settings.showMenuBarExtra {
            sender.orderOut(nil)
            store.setMainWindowVisible(false)
            syncActivationPolicy()
            return false
        }
        return true
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        frameSaveTask?.cancel()
        persistWindowFrameNow()
    }

    public func windowWillEnterFullScreen(_ notification: Notification) {
        store.isMainWindowFullScreen = true
    }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        store.isMainWindowFullScreen = true
    }

    public func windowWillExitFullScreen(_ notification: Notification) {
        store.isMainWindowFullScreen = false
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        store.isMainWindowFullScreen = false
    }

    public func windowDidMove(_ notification: Notification) {
        frameSaveTask?.cancel()
        frameSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.persistWindowFrameNow()
        }
    }

    private func persistWindowFrameNow() {
        guard let frame = mainWindow?.frame else { return }
        store.updateWindowFrame(WindowFrameRect(
            x: frame.origin.x,
            y: frame.origin.y,
            width: frame.size.width,
            height: frame.size.height
        ))
    }

    private func syncWindowAppearance() {
        guard let mainWindow else { return }
        switch store.settings.themeMode {
        case .system: mainWindow.appearance = nil
        case .dark: mainWindow.appearance = NSAppearance(named: .darkAqua)
        case .light: mainWindow.appearance = NSAppearance(named: .aqua)
        }
        if store.settings.themeStyle == .appleVibrancy {
            mainWindow.isOpaque = false
            mainWindow.backgroundColor = .clear
        } else {
            let effectiveScheme: ColorScheme = {
                switch store.settings.themeMode {
                case .dark: return .dark
                case .light: return .light
                case .system:
                    let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
                    return match == .darkAqua ? .dark : .light
                }
            }()
            let palette = KernPalette.resolve(effectiveScheme, style: store.settings.themeStyle)
            mainWindow.isOpaque = true
            mainWindow.backgroundColor = NSColor(palette.windowBg)
        }
    }

    private func syncActivationPolicy() {
        let hasVisibleMain = mainWindow?.isVisible ?? false
        if !hasVisibleMain && store.settings.showMenuBarExtra {
            if NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
        } else if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    private func syncHotkey() {
        if store.settings.globalHotkeyEnabled {
            hotkeyManager.register { [weak self] in
                self?.toggleMainWindow()
            }
        } else {
            hotkeyManager.unregister()
        }
    }
}
