import AppKit
import KernCore
import KernViewLogic
import SwiftUI
import UniformTypeIdentifiers

public struct ConnectionsPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    private enum SortColumn {
        case process, pid, proto, local, remote, state
    }

    @State private var viewMode: ConnectionsViewMode = .flat
    @State private var hideSystemProcesses: Bool = false
    @State private var stateFilter: ConnectionsStateFilter = .all
    @State private var protocolFilter: SocketProtocol? = nil
    @State private var expandedPids: Set<Int32> = []
    @State private var selectedConnectionId: String?
    @State private var sortColumn: SortColumn = .process
    @State private var sortAscending: Bool = true

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let processByPid = Dictionary(
            (store.snapshot?.processes ?? []).map { ($0.pid, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let filtered = filteredConnections(processByPid: processByPid)
        let groups = groupedConnections(from: filtered, processByPid: processByPid)
        let selectedConn = filtered.first { $0.id == selectedConnectionId }

        VStack(spacing: 8) {
            ConnectionsFilterBar(
                store: store,
                viewMode: $viewMode,
                stateFilter: $stateFilter,
                protocolFilter: $protocolFilter,
                hideSystemProcesses: $hideSystemProcesses,
                selectedConnection: selectedConn,
                palette: palette,
                onOpenFileLocks: openFileLockPicker
            )

            VStack(spacing: 0) {
                tableHeader(palette: palette, lang: lang)
                Divider().overlay(palette.subtleDivider)

                if store.isLoadingConnections && store.connections.isEmpty {
                    loadingState(palette: palette, lang: lang)
                } else if filtered.isEmpty {
                    emptyState(palette: palette, lang: lang)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 0) {
                            if viewMode == .groupedByApp {
                                groupedList(groups: groups, palette: palette, lang: lang)
                            } else {
                                flatList(items: filtered, processByPid: processByPid, palette: palette, lang: lang)
                            }
                        }
                    }
                }

                Divider().overlay(palette.subtleDivider)
                summaryFooter(filtered: filtered, groups: groups, palette: palette, lang: lang)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .kernCard(cornerRadius: 8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.chromeBackground)
        .onAppear {
            store.refreshSystemListsIfNeeded(for: .network)
        }
    }

    // MARK: - Table Rows & Header

    private func tableHeader(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 8) {
            sortHeader(L10n.text(.connProcess, lang: lang), col: .process, alignment: .leading, palette: palette)
                .frame(minWidth: 165, idealWidth: 195, maxWidth: 230, alignment: .leading)
            sortHeader(L10n.text(.connPid, lang: lang), col: .pid, alignment: .trailing, palette: palette)
                .frame(width: 60, alignment: .trailing)
            sortHeader(L10n.text(.connProtocol, lang: lang), col: .proto, alignment: .leading, palette: palette)
                .frame(width: 68, alignment: .leading)
            sortHeader(L10n.text(.connLocalEndpoint, lang: lang), col: .local, alignment: .leading, palette: palette)
                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
            sortHeader(L10n.text(.connRemoteEndpoint, lang: lang), col: .remote, alignment: .leading, palette: palette)
                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
            sortHeader(L10n.text(.connState, lang: lang), col: .state, alignment: .leading, palette: palette)
                .frame(width: 114, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.elevated)
    }

    private func sortHeader(_ title: String, col: SortColumn, alignment: Alignment, palette: KernPalette) -> some View {
        let active = sortColumn == col
        return Button {
            if sortColumn == col { sortAscending.toggle() } else { sortColumn = col; sortAscending = true }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(active ? palette.textPrimary : palette.textMuted)
                if active {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(palette.cpuCyan)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func flatList(items: [ConnectionItem], processByPid: [Int32: ProcessInfoItem], palette: KernPalette, lang: AppLanguage) -> some View {
        ForEach(items) { conn in
            ConnectionRowView(
                connection: conn,
                process: processByPid[conn.pid],
                indented: false,
                isSelected: selectedConnectionId == conn.id,
                isCompact: store.settings.compactProcessRows,
                lang: lang,
                palette: palette,
                onSelect: { selectedConnectionId = (selectedConnectionId == conn.id) ? nil : conn.id },
                onDoubleClick: { store.jumpToProcess(pid: conn.pid) },
                onEndProcess: { force in store.killConnectionOwner(conn, force: force) },
                onCopy: { store.copyToPasteboard($0, toast: L10n.text(.dialogCopied, lang: lang)) }
            )
            Divider().overlay(palette.subtleDivider.opacity(0.6))
        }
    }

    @ViewBuilder
    private func groupedList(groups: [ConnectionAppGroup], palette: KernPalette, lang: AppLanguage) -> some View {
        ForEach(groups) { group in
            let isExpanded = !expandedPids.contains(group.pid)
            ConnectionGroupRowView(
                group: group,
                isExpanded: isExpanded,
                isCompact: store.settings.compactProcessRows,
                lang: lang,
                palette: palette,
                onToggleExpand: {
                    if expandedPids.contains(group.pid) {
                        expandedPids.remove(group.pid)
                    } else {
                        expandedPids.insert(group.pid)
                    }
                },
                onJumpToProcess: { store.jumpToProcess(pid: group.pid) },
                onEndProcess: { force in
                    if let first = group.connections.first {
                        store.killConnectionOwner(first, force: force)
                    }
                }
            )
            Divider().overlay(palette.subtleDivider.opacity(0.6))

            if isExpanded {
                ForEach(group.connections) { conn in
                    ConnectionRowView(
                        connection: conn,
                        process: group.process,
                        indented: true,
                        isSelected: selectedConnectionId == conn.id,
                        isCompact: store.settings.compactProcessRows,
                        lang: lang,
                        palette: palette,
                        onSelect: { selectedConnectionId = (selectedConnectionId == conn.id) ? nil : conn.id },
                        onDoubleClick: { store.jumpToProcess(pid: conn.pid) },
                        onEndProcess: { force in store.killConnectionOwner(conn, force: force) },
                        onCopy: { store.copyToPasteboard($0, toast: L10n.text(.dialogCopied, lang: lang)) }
                    )
                    Divider().overlay(palette.subtleDivider.opacity(0.45))
                }
            }
        }
    }

    private func summaryFooter(filtered: [ConnectionItem], groups: [ConnectionAppGroup], palette: KernPalette, lang: AppLanguage) -> some View {
        let listen = filtered.filter { $0.state == .listen }.count
        let estab = filtered.filter { $0.state == .established }.count

        return HStack(spacing: 10) {
            KernStatusDot(color: palette.networkEmerald, size: 6)
            Text(lang == .zhHans
                 ? "共 \(filtered.count) 条连接（\(groups.count) 个进程）· 监听 \(listen) · 已连接 \(estab)"
                 : "\(filtered.count) connections (\(groups.count) processes) · \(listen) listening · \(estab) established")
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text(lang == .zhHans ? "双击连接跳转至对应进程" : "Double-click row to locate process")
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.textMuted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(palette.elevated)
    }

    private func loadingState(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(lang == .zhHans ? "正在扫描网络套接字..." : "Scanning active sockets...")
                .font(KernFont.metricLabel(size: 12))
                .foregroundStyle(palette.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func emptyState(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "network")
                .font(.system(size: 24))
                .foregroundStyle(palette.textMuted)
            Text(lang == .zhHans ? "没有匹配的网络连接" : "No matching network connections")
                .font(KernFont.cardTitle(size: 13))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func openFileLockPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.inspectFileLocks(at: url)
        }
    }

    // MARK: - Filtering & Grouping

    private func filteredConnections(processByPid: [Int32: ProcessInfoItem]) -> [ConnectionItem] {
        let query = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = store.connections.filter { conn in
            if hideSystemProcesses {
                if let proc = processByPid[conn.pid] {
                    if proc.category == .system { return false }
                } else if conn.pid <= 1 {
                    return false
                }
            }
            switch stateFilter {
            case .all: break
            case .listening: if conn.state != .listen { return false }
            case .established: if conn.state != .established { return false }
            }
            if let protocolFilter, conn.protocolKind != protocolFilter { return false }
            if !query.isEmpty {
                let procDisplay = processByPid[conn.pid]?.displayName ?? conn.processName
                let localEP = ConnectionRowView.formatEndpoint(conn.localAddress, port: conn.localPort)
                let remoteEP = ConnectionRowView.formatEndpoint(conn.remoteAddress, port: conn.remotePort)
                let match = procDisplay.localizedCaseInsensitiveContains(query)
                    || conn.processName.localizedCaseInsensitiveContains(query)
                    || "\(conn.pid)".contains(query)
                    || localEP.localizedCaseInsensitiveContains(query)
                    || remoteEP.localizedCaseInsensitiveContains(query)
                    || ConnectionRowView.protocolLabel(conn.protocolKind).localizedCaseInsensitiveContains(query)
                    || ConnectionRowView.stateLabel(conn.state).localizedCaseInsensitiveContains(query)
                if !match { return false }
            }
            return true
        }
        return filtered.sorted { compare($0, $1, processByPid: processByPid) }
    }

    private func groupedConnections(from items: [ConnectionItem], processByPid: [Int32: ProcessInfoItem]) -> [ConnectionAppGroup] {
        let byPid = Dictionary(grouping: items, by: \.pid)
        return byPid.map { pid, list in
            let proc = processByPid[pid]
            let name = proc?.displayName ?? list.first?.processName ?? "pid \(pid)"
            return ConnectionAppGroup(pid: pid, processName: name, process: proc, connections: list)
        }.sorted {
            if $0.connections.count != $1.connections.count {
                return $0.connections.count > $1.connections.count
            }
            return $0.processName.localizedCaseInsensitiveCompare($1.processName) == .orderedAscending
        }
    }

    private func compare(_ a: ConnectionItem, _ b: ConnectionItem, processByPid: [Int32: ProcessInfoItem]) -> Bool {
        let asc: Bool
        switch sortColumn {
        case .process:
            let na = processByPid[a.pid]?.displayName ?? a.processName
            let nb = processByPid[b.pid]?.displayName ?? b.processName
            asc = na.localizedCaseInsensitiveCompare(nb) == .orderedAscending
        case .pid:
            asc = a.pid < b.pid
        case .proto:
            asc = a.protocolKind.rawValue < b.protocolKind.rawValue
        case .local:
            asc = a.localPort != b.localPort ? a.localPort < b.localPort : a.localAddress < b.localAddress
        case .remote:
            asc = a.remotePort != b.remotePort ? a.remotePort < b.remotePort : a.remoteAddress < b.remoteAddress
        case .state:
            asc = a.state.rawValue < b.state.rawValue
        }
        return sortAscending ? asc : !asc
    }
}
