import KernCore
import KernViewLogic
import SwiftUI

public struct NavigationBarView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        if store.settings.navPosition == .top {
            topNavigationBar(palette: palette)
        } else {
            sidebarNavigation(palette: palette)
        }
    }

    // MARK: - Top Horizontal Tabs + Page Actions

    @ViewBuilder
    private func topNavigationBar(palette: KernPalette) -> some View {
        GeometryReader { geo in
            let showTabIcons = geo.size.width >= 960
            HStack(spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(PageCatalog.allPages) { page in
                            topTabButton(page: page, showIcon: showTabIcons, palette: palette)
                        }
                    }
                }
                Spacer(minLength: 8)
                PageActionControlsView(store: store)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 36)
        .background(palette.chromeBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.subtleDivider).frame(height: 1)
        }
    }

    @ViewBuilder
    private func topTabButton(page: AppPage, showIcon: Bool, palette: KernPalette) -> some View {
        let isActive = store.selectedPage == page
        Button {
            store.navigate(to: page)
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    if showIcon {
                        Image(systemName: page.sfSymbol)
                            .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                    }
                    Text(PageCatalog.title(for: page, lang: store.lang))
                        .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                }
                .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 34)

                Rectangle()
                    .fill(isActive ? palette.cpuCyan : Color.clear)
                    .frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(PageCatalog.title(for: page, lang: store.lang)) (\(page.shortcutDisplay))")
    }

    // MARK: - Collapsible Resizable Left Sidebar

    @ViewBuilder
    private func sidebarNavigation(palette: KernPalette) -> some View {
        let collapsed = store.sidebarCollapsed
        let width: CGFloat = collapsed ? 54 : min(320, max(150, store.sidebarWidth))

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                // Expand/Collapse toggle
                HStack {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            store.sidebarCollapsed.toggle()
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 30, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.text(collapsed ? .expandSidebar : .collapseSidebar, lang: store.lang))

                    if !collapsed {
                        Text(store.lang == .zhHans ? "导航" : "Navigation")
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(palette.textMuted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)

                // Primary + Components pages
                ForEach(PageCatalog.primaryPages + [.components]) { page in
                    sidebarItem(page: page, collapsed: collapsed, palette: palette)
                }

                Spacer(minLength: 8)

                Divider()
                    .overlay(palette.subtleDivider)
                    .padding(.horizontal, 8)

                // Pinned bottom Settings & About
                ForEach([AppPage.settings, .about]) { page in
                    sidebarItem(page: page, collapsed: collapsed, palette: palette)
                }
            }
            .padding(.bottom, 8)
            .frame(width: width)
            .background(palette.surfaceCard.opacity(0.65))

            // Resize handle
            Rectangle()
                .fill(palette.subtleDivider)
                .frame(width: 1)
                .overlay {
                    if !collapsed {
                        Color.clear
                            .frame(width: 6)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { value in
                                        let next = store.sidebarWidth + value.translation.width
                                        store.sidebarWidth = min(320, max(150, next))
                                    }
                            )
                    }
                }
        }
    }

    @ViewBuilder
    private func sidebarItem(page: AppPage, collapsed: Bool, palette: KernPalette) -> some View {
        let isActive = store.selectedPage == page
        Button {
            store.navigate(to: page)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: page.sfSymbol)
                    .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? palette.cpuCyan : palette.textSecondary)
                    .frame(width: 20)

                if !collapsed {
                    Text(PageCatalog.title(for: page, lang: store.lang))
                        .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(page.shortcutDisplay)
                        .font(KernFont.metricLabel(size: 10))
                        .foregroundStyle(palette.textMuted)
                }
            }
            .padding(.horizontal, collapsed ? 14 : 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? palette.rowSelected : Color.clear)
            )
            .overlay(alignment: .leading) {
                if isActive {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(palette.cpuCyan)
                        .frame(width: 3, height: 16)
                }
            }
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(PageCatalog.title(for: page, lang: store.lang)) (\(page.shortcutDisplay))")
    }
}

public struct PageActionControlsView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang

        HStack(spacing: 6) {
            switch store.selectedPage {
            case .processes:
                // 3-mode view switcher
                HStack(spacing: 2) {
                    viewModeBtn(.groupedByApp, icon: "square.grid.2x2", tip: L10n.text(.processViewGrouped, lang: lang), palette: palette)
                    viewModeBtn(.tree, icon: "list.bullet.indent", tip: L10n.text(.processViewTree, lang: lang), palette: palette)
                    viewModeBtn(.flat, icon: "list.bullet", tip: L10n.text(.processViewFlat, lang: lang), palette: palette)
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))

                iconButton(
                    icon: store.hideSystemProcesses ? "eye.slash" : "eye",
                    active: store.hideSystemProcesses,
                    tip: L10n.text(store.hideSystemProcesses ? .processShowSystem : .processHideSystem, lang: lang),
                    palette: palette
                ) {
                    store.toggleHideSystemProcesses()
                }

                iconButton(
                    icon: "sidebar.right",
                    active: store.showInspectorPanel,
                    tip: L10n.text(.toggleInspector, lang: lang),
                    palette: palette
                ) {
                    store.showInspectorPanel.toggle()
                }

                Divider().frame(height: 16).overlay(palette.subtleDivider)

                iconButton(
                    icon: "plus.circle",
                    active: false,
                    tip: "\(L10n.text(.processRunNewTask, lang: lang)) (⌘N)",
                    palette: palette
                ) {
                    store.runTaskDialogPresented = true
                }

                Menu {
                    Button(L10n.text(.processRunNewTask, lang: lang)) {
                        store.runTaskDialogPresented = true
                    }
                    Button(L10n.text(.connFileLocksTitle, lang: lang)) {
                        store.fileLockDialogPresented = true
                    }
                    Divider()
                    Button(L10n.text(.menuRestartFinder, lang: lang)) {
                        store.restartFinder()
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 26, height: 24)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.elevated))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 26, height: 24)

            case .performance:
                if !store.settings.hiddenDevices.isEmpty || !store.settings.deviceOrder.isEmpty {
                    Button(L10n.text(.perfShowAllDevices, lang: lang)) {
                        store.resetDeviceOrder()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

            case .services, .startup, .network, .history, .components, .settings, .about:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func viewModeBtn(_ mode: ProcessViewMode, icon: String, tip: String, palette: KernPalette) -> some View {
        let active = store.processViewMode == mode
        Button {
            store.setProcessViewMode(mode)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? palette.textPrimary : palette.textSecondary)
                .frame(width: 24, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(active ? palette.surfaceCard : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(tip)
    }

    @ViewBuilder
    private func iconButton(icon: String, active: Bool, tip: String, palette: KernPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(active ? palette.cpuCyan : palette.textSecondary)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(active ? palette.cpuCyan.opacity(0.14) : palette.elevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(active ? palette.cpuCyan.opacity(0.45) : palette.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(tip)
    }
}
