import AppKit
import KernCore
import KernViewLogic
import SwiftUI
import UniformTypeIdentifiers

public struct MainWindowView: View {
    @ObservedObject public var store: AppStore
    public let trafficLightLeadingPadding: CGFloat
    public let installEventMonitors: Bool

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var isDropTargeted = false
    @State private var keyMonitor: Any?
    @State private var flagsMonitor: Any?

    public init(
        store: AppStore,
        trafficLightLeadingPadding: CGFloat = 84,
        installEventMonitors: Bool = true
    ) {
        self.store = store
        self.trafficLightLeadingPadding = trafficLightLeadingPadding
        self.installEventMonitors = installEventMonitors
    }

    public var body: some View {
        let resolvedScheme = store.effectiveColorScheme ?? systemColorScheme
        let palette = KernPalette.resolve(resolvedScheme, style: store.settings.themeStyle)

        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                TitleBarView(
                    store: store,
                    trafficLightLeadingPadding: store.isMainWindowFullScreen ? 14 : trafficLightLeadingPadding
                )

                if store.settings.navPosition == .top {
                    NavigationBarView(store: store)
                    mainPageColumn
                } else {
                    HStack(spacing: 0) {
                        NavigationBarView(store: store)
                        VStack(spacing: 0) {
                            sidebarHeaderBar(palette: palette)
                            mainPageColumn
                        }
                    }
                }

                StatusBarView(store: store)
            }
            .background(KernWindowBackdropView(palette: palette))

            if isDropTargeted {
                dropOverlay(palette: palette)
            }

            if let toast = store.toastMessage {
                toastBanner(message: toast, isError: store.toastIsError, palette: palette)
                    .padding(.trailing, 16)
                    .padding(.bottom, 40)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .kernPalette(palette)
        .kernThemeStyle(store.settings.themeStyle)
        .preferredColorScheme(store.effectiveColorScheme)
        .kernWindowStyle(
            alwaysOnTop: store.isAlwaysOnTop,
            movableByBackground: false,
            transparentTitlebar: true
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .sheet(isPresented: $store.runTaskDialogPresented) {
            RunTaskDialogView(store: store)
                .kernPalette(palette)
                .kernThemeStyle(store.settings.themeStyle)
                .preferredColorScheme(store.effectiveColorScheme)
        }
        .sheet(isPresented: $store.fileLockDialogPresented) {
            FileLockDialogView(store: store)
                .kernPalette(palette)
                .kernThemeStyle(store.settings.themeStyle)
                .preferredColorScheme(store.effectiveColorScheme)
        }
        .sheet(isPresented: $store.shortcutsDialogPresented) {
            ShortcutsHelpDialogView(store: store)
                .kernPalette(palette)
                .kernThemeStyle(store.settings.themeStyle)
                .preferredColorScheme(store.effectiveColorScheme)
        }
        .sheet(item: $store.pendingKillConfirm) { confirmation in
            ConfirmKillDialogView(store: store, confirmation: confirmation)
                .kernPalette(palette)
                .kernThemeStyle(store.settings.themeStyle)
                .preferredColorScheme(store.effectiveColorScheme)
        }
        .sheet(item: $store.pendingStartupDelete) { pending in
            ConfirmStartupDeleteDialogView(store: store, pending: pending)
                .kernPalette(palette)
                .kernThemeStyle(store.settings.themeStyle)
                .preferredColorScheme(store.effectiveColorScheme)
        }
        .onAppear {
            if installEventMonitors {
                installMonitors()
            }
        }
        .onDisappear {
            removeMonitors()
        }
    }

    @ViewBuilder
    private var mainPageColumn: some View {
        VStack(spacing: 0) {
            if store.showOverviewStrip {
                OverviewStripView(store: store)
            }
            activePageView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func sidebarHeaderBar(palette: KernPalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: store.selectedPage.sfSymbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.cpuCyan)
            Text(PageCatalog.title(for: store.selectedPage, lang: store.lang))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            PageActionControlsView(store: store)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(palette.chromeBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.subtleDivider).frame(height: 1)
        }
    }

    @ViewBuilder
    private var activePageView: some View {
        switch store.selectedPage {
        case .processes:
            ProcessesPageView(store: store)
        case .performance:
            PerformancePageView(store: store)
        case .services:
            ServicesPageView(store: store)
        case .startup:
            StartupPageView(store: store)
        case .network:
            ConnectionsPageView(store: store)
        case .history:
            HistoryPageView(store: store)
        case .components:
            ComponentsPageView(store: store)
        case .settings:
            SettingsPageView(store: store)
        case .about:
            AboutPageView(store: store)
        }
    }

    @ViewBuilder
    private func dropOverlay(palette: KernPalette) -> some View {
        ZStack {
            Color.black.opacity(0.35)
            VStack(spacing: 10) {
                Image(systemName: "lock.doc.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(palette.cpuCyan)
                Text(L10n.text(.connFileLocksDropHint, lang: store.lang))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(28)
            .kernCard(cornerRadius: 12, elevated: true, isHighlighted: true, accentBorder: palette.cpuCyan)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func toastBanner(message: String, isError: Bool, palette: KernPalette) -> some View {
        HStack(spacing: 8) {
            KernStatusDot(color: isError ? palette.destructiveRed : palette.networkEmerald, size: 7)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .kernCard(
            cornerRadius: 8,
            elevated: true,
            isHighlighted: true,
            accentBorder: isError ? palette.destructiveRed.opacity(0.6) : palette.networkEmerald.opacity(0.6)
        )
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL? = {
                    if let data = item as? Data {
                        return URL(dataRepresentation: data, relativeTo: nil)
                    }
                    if let u = item as? URL {
                        return u
                    }
                    if let str = item as? String {
                        return URL(string: str)
                    }
                    return nil
                }()
                if let url {
                    Task { @MainActor in
                        store.inspectFileLocks(at: url)
                    }
                }
            }
        }
        return accepted
    }

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [store] event in
            if handleKeyEvent(event, store: store) {
                return nil
            }
            return event
        }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [store] event in
            let optionDown = event.modifierFlags.contains(.option)
            Task { @MainActor in
                store.setOptionKeyFreeze(optionDown)
            }
            return event
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent, store: AppStore) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isEditingText = (NSApp.keyWindow?.firstResponder as? NSTextView) != nil

        // Cmd+1..9
        if flags == [.command], let num = Int(chars), let page = PageCatalog.page(forShortcut: num) {
            store.navigate(to: page)
            return true
        }
        // Ctrl+Tab / Ctrl+Shift+Tab
        if event.keyCode == 48 && flags.contains(.control) {
            store.cyclePage(back: flags.contains(.shift))
            return true
        }
        // Cmd+F
        if flags == [.command] && chars == "f" {
            store.focusSearch()
            return true
        }
        // Cmd+N
        if flags == [.command] && chars == "n" {
            store.runTaskDialogPresented = true
            return true
        }
        // Esc
        if event.keyCode == 53 {
            store.handleEscapeKey()
            return true
        }

        guard !isEditingText else { return false }

        let hasActiveSheet = store.runTaskDialogPresented
            || store.fileLockDialogPresented
            || store.shortcutsDialogPresented
            || store.pendingKillConfirm != nil
            || store.pendingStartupDelete != nil

        // Shift+Cmd+Backspace -> Force Quit (Processes page only, no modal open)
        if store.selectedPage == .processes && !hasActiveSheet
            && flags == [.command, .shift] && event.keyCode == 51 && !store.selectedProcessPids.isEmpty {
            store.requestForceQuit(pids: Array(store.selectedProcessPids))
            return true
        }
        // Cmd+Backspace or Forward Delete -> Terminate (Processes page only, no modal open)
        if store.selectedPage == .processes && !hasActiveSheet
            && ((flags == [.command] && event.keyCode == 51) || (flags.isEmpty && (event.keyCode == 51 || event.keyCode == 117))),
           !store.selectedProcessPids.isEmpty {
            store.requestTerminate(pids: Array(store.selectedProcessPids))
            return true
        }
        // Return -> expand/collapse or focus selected process
        if flags.isEmpty && event.keyCode == 36, store.selectedPage == .processes, let pid = store.primarySelectedPid {
            if let node = store.processRows.first(where: { $0.process?.pid == pid }), node.hasChildren {
                store.toggleProcessExpansion(node)
            } else {
                store.focusProcessWindow(pid: pid)
            }
            return true
        }
        return false
    }
}
