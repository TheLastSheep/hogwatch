import KernCore
import KernViewLogic
import SwiftUI

public struct ServicesPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    private enum StatusFilter: String, CaseIterable, Identifiable {
        case all
        case running
        case stopped
        var id: String { rawValue }
    }

    private enum SortColumn {
        case name, label, pid, status, domain
    }

    @State private var statusFilter: StatusFilter = .all
    @State private var domainFilter: ServiceDomain? = nil
    @State private var hideAppleServices: Bool = false
    @State private var selectedServiceId: String?
    @State private var sortColumn: SortColumn = .domain
    @State private var sortAscending: Bool = true

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let filtered = filteredServices

        VStack(spacing: 8) {
            filterAndActionBar(filtered: filtered, palette: palette, lang: lang)

            VStack(spacing: 0) {
                tableHeader(palette: palette, lang: lang)
                Divider().overlay(palette.subtleDivider)

                if store.isLoadingServices && store.services.isEmpty {
                    loadingState(palette: palette, lang: lang)
                } else if filtered.isEmpty {
                    emptyState(palette: palette, lang: lang)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 0) {
                            ForEach(filtered) { service in
                                ServiceRowView(
                                    service: service,
                                    isSelected: selectedServiceId == service.id,
                                    isCompact: store.settings.compactProcessRows,
                                    lang: lang,
                                    palette: palette,
                                    onSelect: {
                                        selectedServiceId = (selectedServiceId == service.id) ? nil : service.id
                                    },
                                    onStart: { store.startService(service) },
                                    onStop: { store.stopService(service) },
                                    onRestart: { store.restartService(service) },
                                    onRevealPlist: { store.revealPathInFinder($0) },
                                    onRevealBinary: { store.revealPathInFinder($0) },
                                    onCopy: {
                                        store.copyToPasteboard($0, toast: L10n.text(.dialogCopied, lang: lang))
                                    }
                                )
                                Divider().overlay(palette.subtleDivider.opacity(0.6))
                            }
                        }
                    }
                }

                Divider().overlay(palette.subtleDivider)
                summaryFooter(filtered: filtered, palette: palette, lang: lang)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .kernCard(cornerRadius: 8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.chromeBackground)
        .onAppear {
            store.refreshSystemListsIfNeeded(for: .services)
        }
    }

    // MARK: - Top Filter & Action Bar

    private func filterAndActionBar(filtered: [ServiceItem], palette: KernPalette, lang: AppLanguage) -> some View {
        let selected = filtered.first { $0.id == selectedServiceId }
            ?? store.services.first { $0.id == selectedServiceId }

        return HStack(spacing: 8) {
            statusFilterStrip(palette: palette, lang: lang)
            domainMenu(palette: palette, lang: lang)

            Toggle(isOn: $hideAppleServices) {
                Text(L10n.text(.servicesHideApple, lang: lang))
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)

            Spacer(minLength: 8)

            if let selected {
                actionButton(L10n.text(.servicesStart, lang: lang), icon: "play.fill", color: palette.networkEmerald, palette: palette) {
                    store.startService(selected)
                }
                .disabled(selected.status == .running)

                actionButton(L10n.text(.servicesStop, lang: lang), icon: "stop.fill", color: palette.destructiveRed, palette: palette) {
                    store.stopService(selected)
                }
                .disabled(selected.status == .stopped)

                actionButton(L10n.text(.servicesRestart, lang: lang), icon: "arrow.triangle.2.circlepath", color: palette.cpuCyan, palette: palette) {
                    store.restartService(selected)
                }

                if let plist = selected.plistPath {
                    actionButton(L10n.text(.servicesOpenPlist, lang: lang), icon: "folder", color: palette.textPrimary, palette: palette) {
                        store.revealPathInFinder(plist)
                    }
                }

                actionButton(lang == .zhHans ? "复制标签" : "Copy Label", icon: "doc.on.doc", color: palette.textSecondary, palette: palette) {
                    store.copyToPasteboard(selected.label, toast: L10n.text(.dialogCopied, lang: lang))
                }
            }

            Button {
                store.refreshServices()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(lang == .zhHans ? "刷新服务列表" : "Refresh Services")
        }
    }

    private func statusFilterStrip(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 2) {
            ForEach(StatusFilter.allCases) { item in
                let isActive = statusFilter == item
                let title: String = {
                    switch item {
                    case .all: return lang == .zhHans ? "全部" : "All"
                    case .running: return lang == .zhHans ? "正在运行" : "Running"
                    case .stopped: return lang == .zhHans ? "已停止" : "Stopped"
                    }
                }()
                Button {
                    statusFilter = item
                } label: {
                    Text(title)
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isActive ? palette.rowSelected : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(isActive ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.surfaceCard))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
    }

    private func domainMenu(palette: KernPalette, lang: AppLanguage) -> some View {
        let currentLabel = domainFilter.map { L10n.serviceDomain($0, lang: lang) }
            ?? L10n.text(.servicesDomainAll, lang: lang)

        return Menu {
            Button(L10n.text(.servicesDomainAll, lang: lang)) { domainFilter = nil }
            Divider()
            ForEach(ServiceDomain.allCases, id: \.self) { domain in
                Button(L10n.serviceDomain(domain, lang: lang)) {
                    domainFilter = domain
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(domainFilter != nil ? palette.cpuCyan : palette.textMuted)
                Text(currentLabel)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.textMuted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.surfaceCard))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func actionButton(_ title: String, icon: String, color: Color, palette: KernPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Table Header & Footer

    private func tableHeader(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 8) {
            headerButton(lang == .zhHans ? "显示名称" : "Display Name", col: .name, alignment: .leading, palette: palette)
                .frame(minWidth: 165, idealWidth: 205, maxWidth: 230, alignment: .leading)
            headerButton(lang == .zhHans ? "服务标签 (Label)" : "Label", col: .label, alignment: .leading, palette: palette)
                .frame(minWidth: 190, maxWidth: .infinity, alignment: .leading)
            headerButton("PID", col: .pid, alignment: .trailing, palette: palette)
                .frame(width: 62, alignment: .trailing)
            headerButton(lang == .zhHans ? "状态" : "Status", col: .status, alignment: .leading, palette: palette)
                .frame(width: 96, alignment: .leading)
            headerButton(lang == .zhHans ? "作用域" : "Domain", col: .domain, alignment: .leading, palette: palette)
                .frame(width: 114, alignment: .leading)
            Text(lang == .zhHans ? "Plist / 程序路径" : "Path")
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textMuted)
                .frame(minWidth: 170, maxWidth: 280, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.elevated)
    }

    private func headerButton(_ title: String, col: SortColumn, alignment: Alignment, palette: KernPalette) -> some View {
        let isSorted = sortColumn == col
        return Button {
            if sortColumn == col {
                sortAscending.toggle()
            } else {
                sortColumn = col
                sortAscending = true
            }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(isSorted ? palette.textPrimary : palette.textMuted)
                if isSorted {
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

    private func summaryFooter(filtered: [ServiceItem], palette: KernPalette, lang: AppLanguage) -> some View {
        let total = store.services.count
        let runningTotal = store.services.filter { $0.status == .running }.count
        let summaryText: String = {
            if lang == .zhHans {
                if filtered.count != total {
                    let filteredRunning = filtered.filter { $0.status == .running }.count
                    return "正在运行 \(filteredRunning) 个，共 \(filtered.count) 个筛选服务（总计 \(runningTotal) / \(total)）"
                }
                return "正在运行 \(runningTotal) 个，共 \(total) 个服务"
            } else {
                if filtered.count != total {
                    let filteredRunning = filtered.filter { $0.status == .running }.count
                    return "\(filteredRunning) running of \(filtered.count) shown (\(runningTotal) / \(total) total)"
                }
                return "\(runningTotal) running, \(total) services total"
            }
        }()

        return HStack(spacing: 10) {
            KernStatusDot(color: palette.networkEmerald, size: 6)
            Text(summaryText)
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text(L10n.text(.servicesPrivilegeNote, lang: lang))
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.textMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(palette.elevated)
    }

    private func loadingState(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(lang == .zhHans ? "正在扫描 launchd 服务..." : "Scanning launchd services...")
                .font(KernFont.metricLabel(size: 12))
                .foregroundStyle(palette.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func emptyState(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "gearshape.2")
                .font(.system(size: 24))
                .foregroundStyle(palette.textMuted)
            Text(lang == .zhHans ? "没有匹配的 launchd 服务" : "No matching launchd services")
                .font(KernFont.cardTitle(size: 13))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    // MARK: - Filtering & Sorting

    private var filteredServices: [ServiceItem] {
        let query = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = store.services.filter { item in
            if hideAppleServices && item.isAppleSystem { return false }
            if let domainFilter, item.domain != domainFilter { return false }
            switch statusFilter {
            case .all: break
            case .running: if item.status != .running { return false }
            case .stopped: if item.status == .running { return false }
            }
            if !query.isEmpty {
                let display = ServiceRowView.friendlyDisplayName(for: item.label)
                let match = item.label.localizedCaseInsensitiveContains(query)
                    || display.localizedCaseInsensitiveContains(query)
                    || (item.programPath?.localizedCaseInsensitiveContains(query) ?? false)
                    || (item.plistPath?.localizedCaseInsensitiveContains(query) ?? false)
                    || (item.pid.map(String.init)?.contains(query) ?? false)
                if !match { return false }
            }
            return true
        }
        return list.sorted(by: compareServices)
    }

    private func compareServices(_ a: ServiceItem, _ b: ServiceItem) -> Bool {
        let asc: Bool
        switch sortColumn {
        case .name:
            asc = ServiceRowView.friendlyDisplayName(for: a.label)
                .localizedCaseInsensitiveCompare(ServiceRowView.friendlyDisplayName(for: b.label)) == .orderedAscending
        case .label:
            asc = a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
        case .pid:
            asc = (a.pid ?? Int32.max) < (b.pid ?? Int32.max)
        case .status:
            asc = a.status.rawValue < b.status.rawValue
        case .domain:
            if a.domain != b.domain {
                asc = a.domain.rawValue < b.domain.rawValue
            } else {
                asc = a.label.localizedCaseInsensitiveCompare(b.label) == .orderedAscending
            }
        }
        return sortAscending ? asc : !asc
    }
}
