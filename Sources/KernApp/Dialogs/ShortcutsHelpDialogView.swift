import KernCore
import KernViewLogic
import SwiftUI

public struct ShortcutsHelpDialogView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let isZh = lang == .zhHans

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "keyboard")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.cpuCyan)
                Text(isZh ? "键盘快捷键" : "Keyboard Shortcuts")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Button(L10n.text(.dialogClose, lang: lang)) {
                    store.shortcutsDialogPresented = false
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
            }

            Divider().overlay(palette.subtleDivider)

            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(isZh ? "导航与窗口" : "Navigation & Window", palette: palette)
                shortcutRow("⌘1 – ⌘9", isZh ? "切换至对应页面标签" : "Switch directly to page tab", palette: palette)
                shortcutRow("⌃Tab / ⌃⇧Tab", isZh ? "下一个 / 上一个页面" : "Next / Previous page", palette: palette)
                shortcutRow("⌃⌥⎋", isZh ? "全局显示 / 隐藏 HogWatch 窗口" : "Global toggle HogWatch window", palette: palette)
                shortcutRow("⌘F", isZh ? "聚焦搜索框" : "Focus search field", palette: palette)
                shortcutRow("Esc", isZh ? "关闭弹窗 / 清空搜索 / 取消选中" : "Dismiss dialog / clear search / deselect", palette: palette)

                sectionTitle(isZh ? "进程与任务操作" : "Processes & Tasks", palette: palette)
                shortcutRow("⌘N", isZh ? "运行新任务" : "Run new task", palette: palette)
                shortcutRow("⌘⌫ / Delete", isZh ? "结束选中进程 (SIGTERM)" : "End selected process (SIGTERM)", palette: palette)
                shortcutRow("⇧⌘⌫", isZh ? "强制退出选中进程 (SIGKILL)" : "Force quit selected process (SIGKILL)", palette: palette)
                shortcutRow("Return", isZh ? "展开分组或前置应用窗口" : "Toggle group or focus window", palette: palette)
                shortcutRow(isZh ? "按住 ⌥ (Option)" : "Hold ⌥ (Option)", isZh ? "冻结进程列表顺序以便点击" : "Freeze process table order", palette: palette)
            }

            HStack {
                Spacer()
                Button(L10n.text(.dialogOk, lang: lang)) {
                    store.shortcutsDialogPresented = false
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 480)
        .background(palette.surfaceCard)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }

    private func sectionTitle(_ title: String, palette: KernPalette) -> some View {
        Text(title)
            .font(KernFont.cardTitle(size: 11.5))
            .foregroundStyle(palette.textSecondary)
            .padding(.top, 2)
    }

    private func shortcutRow(_ keys: String, _ desc: String, palette: KernPalette) -> some View {
        HStack {
            Text(desc)
                .font(.system(size: 12))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            KernBadgePill(keys, style: .keycap, fontSize: 10.5)
        }
    }
}
