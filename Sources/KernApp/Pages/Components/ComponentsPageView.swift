import KernCore
import KernViewLogic
import SwiftUI

public struct ComponentsPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    private enum ComponentSection: String, CaseIterable, Identifiable {
        case trayIcon
        case desktopHud
        case shortcuts

        var id: String { rawValue }

        var sfSymbol: String {
            switch self {
            case .trayIcon: return "menubar.rectangle"
            case .desktopHud: return "macwindow.on.rectangle"
            case .shortcuts: return "keyboard"
            }
        }

        func title(lang: AppLanguage) -> String {
            switch self {
            case .trayIcon: return lang == .zhHans ? "菜单栏图标" : "Menu Bar Icon"
            case .desktopHud: return lang == .zhHans ? "桌面悬浮窗" : "Desktop HUD"
            case .shortcuts: return lang == .zhHans ? "快捷键" : "Shortcuts"
            }
        }
    }

    @State private var selectedSection: ComponentSection = .trayIcon

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang

        HStack(spacing: 12) {
            leftSectionRail(palette: palette, lang: lang)
                .frame(width: 210)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedSection {
                    case .trayIcon:
                        ComponentsTrayConfigView(store: store, palette: palette)
                    case .desktopHud:
                        ComponentsHudConfigView(store: store, palette: palette)
                    case .shortcuts:
                        shortcutsConfigView(palette: palette, lang: lang)
                    }
                }
                .padding(.trailing, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.chromeBackground)
    }

    // MARK: - Left Section Rail

    private func leftSectionRail(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text(.navComponents, lang: lang))
                .font(KernFont.cardTitle(size: 12))
                .foregroundStyle(palette.textMuted)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 4)

            ForEach(ComponentSection.allCases) { section in
                let isSelected = selectedSection == section
                Button {
                    selectedSection = section
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: section.sfSymbol)
                            .font(.system(size: 13))
                            .foregroundStyle(isSelected ? palette.cpuCyan : palette.textSecondary)
                            .frame(width: 18)
                        Text(section.title(lang: lang))
                            .font(KernFont.tableCell(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? palette.rowSelected : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isSelected ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(8)
        .kernCard(cornerRadius: 8)
    }

    // MARK: - Shortcuts Section

    private func shortcutsConfigView(palette: KernPalette, lang: AppLanguage) -> some View {
        let items: [(key: String, zh: String, en: String)] = [
            ("⌃⌥⎋", "全局唤醒 / 隐藏 HogWatch 主窗口", "Global toggle show/hide HogWatch window"),
            ("⌘1 – ⌘9", "快速切换 9 个功能页面", "Switch between the 9 main pages"),
            ("⌃Tab / ⌃⇧Tab", "按顺序向前 / 向后循环切换页面", "Cycle pages forward / backward"),
            ("⌘F", "聚焦顶部搜索框", "Focus global search field"),
            ("⌘N", "运行新任务", "Run New Task dialog"),
            ("Delete / ⌘⌫", "温和结束选中进程 (SIGTERM)", "End selected process (SIGTERM)"),
            ("⇧⌘⌫", "强制退出选中进程 (SIGKILL)", "Force quit selected process (SIGKILL)"),
            ("⌥ (按住)", "冻结进程列表排序以便点击", "Hold Option to freeze row order"),
            ("Esc", "关闭弹窗 / 清空搜索或选择", "Dismiss overlay / clear search or selection")
        ]

        return VStack(alignment: .leading, spacing: 14) {
            KernSectionHeader(L10n.text(.settingsGlobalHotkey, lang: lang), dotColor: palette.networkEmerald)

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(lang == .zhHans ? "启用全局唤醒快捷键" : "Enable Global Wake Hotkey")
                            .font(KernFont.tableCell(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        KernBadgePill("⌃⌥⎋", style: .keycap, fontSize: 10)
                    }
                    Text(lang == .zhHans ? "在任意应用中按下 Control + Option + Esc 显示或隐藏 HogWatch" : "Press Control + Option + Esc from any app to toggle HogWatch")
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textMuted)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.settings.globalHotkeyEnabled },
                    set: { v in store.updateSettings { $0.globalHotkeyEnabled = v } }
                ))
                .labelsHidden()
                .toggleStyle(KernSwitchToggleStyle(palette: palette))
            }
            .kernCard(cornerRadius: 8, padding: 14)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(lang == .zhHans ? "快捷键参考" : "Keyboard Shortcuts Reference")
                        .font(KernFont.cardTitle(size: 12.5))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button(lang == .zhHans ? "弹窗查看" : "Open Dialog") {
                        store.shortcutsDialogPresented = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                VStack(spacing: 6) {
                    ForEach(items, id: \.key) { item in
                        HStack {
                            Text(lang == .zhHans ? item.zh : item.en)
                                .font(KernFont.metricLabel(size: 12))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            KernBadgePill(item.key, style: .keycap, fontSize: 10.5)
                        }
                        .padding(.vertical, 3)
                        Divider().overlay(palette.subtleDivider.opacity(0.6))
                    }
                }
            }
            .kernCard(cornerRadius: 8, padding: 14)
        }
    }
}
