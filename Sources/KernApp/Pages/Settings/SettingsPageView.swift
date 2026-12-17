import KernCore
import KernViewLogic
import SwiftUI

public struct SettingsPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    private enum SettingsSection: String, CaseIterable, Identifiable {
        case appearance
        case samplingUnits
        case historyBackup
        case aiAccess
        case rules

        var id: String { rawValue }

        var sfSymbol: String {
            switch self {
            case .appearance: return "paintbrush"
            case .samplingUnits: return "gauge.with.dots.needle.33percent"
            case .historyBackup: return "internaldrive"
            case .aiAccess: return "sparkles"
            case .rules: return "list.bullet.indent"
            }
        }

        func title(lang: AppLanguage) -> String {
            switch self {
            case .appearance: return L10n.text(.settingsSectionAppearance, lang: lang)
            case .samplingUnits: return L10n.text(.settingsSectionSampling, lang: lang) + " & " + (lang == .zhHans ? "单位" : "Units")
            case .historyBackup: return L10n.text(.settingsSectionHistory, lang: lang) + " & " + (lang == .zhHans ? "备份" : "Backup")
            case .aiAccess: return L10n.text(.settingsSectionAiAccess, lang: lang)
            case .rules: return L10n.text(.settingsSectionRules, lang: lang)
            }
        }

        func keywords(lang: AppLanguage) -> String {
            switch self {
            case .appearance:
                return "language theme style glassmorphism material carbon swiss brutalist vibrancy dark light nav sidebar overview 简体中文 english 语言 主题 风格 玻璃 磨砂 碳素 莫兰迪 瑞士 粗野 深色 浅色 顶部 侧边栏 概览条"
            case .samplingUnits:
                return "interval refresh unit byte binary iec decimal network rate confirm kill compact kernel login 采样 刷新 间隔 单位 确认 结束 紧凑"
            case .historyBackup:
                return "history retention sqlite database clear export import json 历史 保留 30天 清空 导出 导入"
            case .aiAccess:
                return "ai mcp socket privacy copy config instruction 隐私 只读 复制配置 指令"
            case .rules:
                return "process rule nice efficiency bundle path 进程 规则 优先级 能效"
            }
        }
    }

    @State private var selectedSection: SettingsSection = .appearance
    @State private var sectionSearch: String = ""

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let visibleSections = matchingSections(lang: lang)

        ScrollViewReader { proxy in
            HStack(spacing: 12) {
                leftRail(visibleSections: visibleSections, proxy: proxy, palette: palette, lang: lang)
                    .frame(width: 225)

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 18) {
                        if visibleSections.contains(.appearance) {
                            SettingsAppearanceCard(store: store, palette: palette)
                                .id(SettingsSection.appearance)
                        }
                        if visibleSections.contains(.samplingUnits) {
                            SettingsSamplingAndUnitsCard(store: store, palette: palette)
                                .id(SettingsSection.samplingUnits)
                        }
                        if visibleSections.contains(.historyBackup) {
                            SettingsHistoryAndBackupCard(store: store, palette: palette)
                                .id(SettingsSection.historyBackup)
                        }
                        if visibleSections.contains(.aiAccess) {
                            SettingsAiAccessCard(store: store, palette: palette)
                                .id(SettingsSection.aiAccess)
                        }
                        if visibleSections.contains(.rules) {
                            SettingsProcessRulesCard(store: store, palette: palette)
                                .id(SettingsSection.rules)
                        }
                    }
                    .padding(.trailing, 4)
                    .padding(.bottom, 16)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.chromeBackground)
        .onAppear {
            store.refreshHistoryDbSize()
        }
    }

    private func leftRail(
        visibleSections: [SettingsSection],
        proxy: ScrollViewProxy,
        palette: KernPalette,
        lang: AppLanguage
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textMuted)
                TextField(lang == .zhHans ? "搜索设置项..." : "Search settings...", text: $sectionSearch)
                    .textFieldStyle(.plain)
                    .font(KernFont.metricLabel(size: 11.5))
                if !sectionSearch.isEmpty {
                    Button {
                        sectionSearch = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                ForEach(visibleSections) { section in
                    let isSelected = selectedSection == section
                    Button {
                        selectedSection = section
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(section, anchor: .top)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: section.sfSymbol)
                                .font(.system(size: 12.5))
                                .foregroundStyle(isSelected ? palette.cpuCyan : palette.textSecondary)
                                .frame(width: 18)
                            Text(section.title(lang: lang))
                                .font(KernFont.tableCell(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isSelected ? palette.rowSelected : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(isSelected ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()
        }
        .padding(10)
        .kernCard(cornerRadius: 8)
    }

    private func matchingSections(lang: AppLanguage) -> [SettingsSection] {
        let query = sectionSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return SettingsSection.allCases }
        return SettingsSection.allCases.filter { section in
            section.title(lang: lang).localizedCaseInsensitiveContains(query)
                || section.keywords(lang: lang).localizedCaseInsensitiveContains(query)
        }
    }
}
