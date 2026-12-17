import KernCore
import KernViewLogic
import SwiftUI

public struct StartupPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    private enum LocationFilter: String, CaseIterable, Identifiable {
        case all
        case userAgent
        case globalAgent
        case loginItem
        case cron
        var id: String { rawValue }
    }

    @State private var locationFilter: LocationFilter = .all
    @State private var onlyMissingTarget: Bool = false
    @State private var selectedItemId: String?

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let filtered = filteredItems

        VStack(spacing: 8) {
            filterAndActionBar(filtered: filtered, palette: palette, lang: lang)

            VStack(spacing: 0) {
                tableHeader(palette: palette, lang: lang)
                Divider().overlay(palette.subtleDivider)

                if store.isLoadingStartup && store.startupItems.isEmpty {
                    loadingState(palette: palette, lang: lang)
                } else if filtered.isEmpty {
                    emptyState(palette: palette, lang: lang)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 0) {
                            ForEach(filtered) { item in
                                StartupRowView(
                                    item: item,
                                    isSelected: selectedItemId == item.id,
                                    isCompact: store.settings.compactProcessRows,
                                    lang: lang,
                                    palette: palette,
                                    onSelect: {
                                        selectedItemId = (selectedItemId == item.id) ? nil : item.id
                                    },
                                    onToggleEnabled: { enabled in
                                        store.toggleStartupItem(item, enabled: enabled)
                                    },
                                    onDelete: {
                                        store.requestDeleteStartupItem(item)
                                    },
                                    onRevealSource: { store.revealPathInFinder($0) },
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
            store.refreshSystemListsIfNeeded(for: .startup)
        }
    }

    // MARK: - Top Filter & Action Bar

    private func filterAndActionBar(filtered: [StartupItem], palette: KernPalette, lang: AppLanguage) -> some View {
        let selected = filtered.first { $0.id == selectedItemId }
            ?? store.startupItems.first { $0.id == selectedItemId }

        return HStack(spacing: 8) {
            locationFilterStrip(palette: palette, lang: lang)

            Toggle(isOn: $onlyMissingTarget) {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.diskAmber)
                    Text(L10n.text(.startupMissingBinary, lang: lang))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)

            Spacer(minLength: 8)

            if let selected {
                if selected.location == .userLaunchAgent {
                    actionButton(
                        L10n.text(selected.isEnabled ? .startupDisableAction : .startupEnableAction, lang: lang),
                        icon: selected.isEnabled ? "pause.circle" : "play.circle",
                        color: selected.isEnabled ? palette.diskAmber : palette.networkEmerald,
                        palette: palette
                    ) {
                        store.toggleStartupItem(selected, enabled: !selected.isEnabled)
                    }

                    actionButton(
                        L10n.text(.startupMoveToTrash, lang: lang),
                        icon: "trash",
                        color: palette.destructiveRed,
                        palette: palette
                    ) {
                        store.requestDeleteStartupItem(selected)
                    }
                }

                if let path = selected.plistOrSourcePath ?? selected.executablePath,
                   path.hasPrefix("/") || path.hasPrefix("~") {
                    actionButton(
                        L10n.text(.startupRevealSource, lang: lang),
                        icon: "folder",
                        color: palette.cpuCyan,
                        palette: palette
                    ) {
                        store.revealPathInFinder(path)
                    }
                }
            }

            Button {
                store.refreshStartupItems()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(lang == .zhHans ? "刷新启动项" : "Refresh Startup Items")
        }
    }

    private func locationFilterStrip(palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 2) {
            ForEach(LocationFilter.allCases) { filter in
                let isActive = locationFilter == filter
                let title: String = {
                    switch filter {
                    case .all: return lang == .zhHans ? "全部" : "All"
                    case .userAgent: return lang == .zhHans ? "用户代理" : "User Agents"
                    case .globalAgent: return lang == .zhHans ? "全局代理" : "Global Agents"
                    case .loginItem: return lang == .zhHans ? "登录项" : "Login Items"
                    case .cron: return "Cron"
                    }
                }()
                Button {
                    locationFilter = filter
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

    private func actionButton(_ title: String, icon: String, color: Color, palette: KernPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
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
            Text(lang == .zhHans ? "名称" : "Name")
                .frame(minWidth: 165, idealWidth: 205, maxWidth: 235, alignment: .leading)
            Text(lang == .zhHans ? "发布者 / 厂商" : "Publisher")
                .frame(width: 135, alignment: .leading)
            Text(lang == .zhHans ? "启用状态" : "State")
                .frame(width: 96, alignment: .leading)
            Text(lang == .zhHans ? "位置" : "Location")
                .frame(width: 132, alignment: .leading)
            Text(lang == .zhHans ? "目标检查" : "Target")
                .frame(width: 108, alignment: .leading)
            Text(lang == .zhHans ? "命令 / 路径" : "Command / Path")
                .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
        }
        .font(KernFont.metricLabel(size: 11))
        .foregroundStyle(palette.textMuted)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.elevated)
    }

    private func summaryFooter(filtered: [StartupItem], palette: KernPalette, lang: AppLanguage) -> some View {
        let enabledCount = filtered.filter(\.isEnabled).count
        let missingCount = filtered.filter { !$0.targetExists }.count

        return HStack(spacing: 10) {
            KernStatusDot(color: palette.cpuCyan, size: 6)
            Text(lang == .zhHans
                 ? "已启用 \(enabledCount) 个，共 \(filtered.count) 个启动项"
                 : "\(enabledCount) enabled of \(filtered.count) startup items")
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textSecondary)

            if missingCount > 0 {
                KernBadgePill(
                    lang == .zhHans ? "缺失目标 \(missingCount) 个" : "\(missingCount) missing target",
                    style: .tinted(palette.diskAmber),
                    fontSize: 10
                )
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(palette.elevated)
    }

    private func loadingState(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(lang == .zhHans ? "正在扫描启动项..." : "Scanning startup items...")
                .font(KernFont.metricLabel(size: 12))
                .foregroundStyle(palette.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func emptyState(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "bolt.circle")
                .font(.system(size: 24))
                .foregroundStyle(palette.textMuted)
            Text(lang == .zhHans ? "没有匹配的启动项" : "No matching startup items")
                .font(KernFont.cardTitle(size: 13))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    // MARK: - Filtering

    private var filteredItems: [StartupItem] {
        let query = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.startupItems.filter { item in
            switch locationFilter {
            case .all: break
            case .userAgent: if item.location != .userLaunchAgent { return false }
            case .globalAgent: if item.location != .globalLaunchAgent && item.location != .globalLaunchDaemon { return false }
            case .loginItem: if item.location != .loginItem { return false }
            case .cron: if item.location != .cronJob && item.location != .shellProfile { return false }
            }
            if onlyMissingTarget && item.targetExists { return false }
            if !query.isEmpty {
                let match = item.name.localizedCaseInsensitiveContains(query)
                    || (item.vendor?.localizedCaseInsensitiveContains(query) ?? false)
                    || (item.executablePath?.localizedCaseInsensitiveContains(query) ?? false)
                    || (item.plistOrSourcePath?.localizedCaseInsensitiveContains(query) ?? false)
                if !match { return false }
            }
            return true
        }
    }
}
