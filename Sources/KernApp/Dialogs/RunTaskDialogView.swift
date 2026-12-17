import AppKit
import KernCore
import KernViewLogic
import SwiftUI

public struct RunTaskDialogView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    @State private var command: String = ""
    @State private var argumentsText: String = ""

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.cpuCyan)
                Text(L10n.text(.dialogRunTaskTitle, lang: lang))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                KernBadgePill("⌘N", style: .keycap, fontSize: 10)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(lang == .zhHans ? "程序路径或命令" : "Application path or command")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)

                HStack(spacing: 8) {
                    TextField(L10n.text(.dialogRunTaskPlaceholder, lang: lang), text: $command)
                        .textFieldStyle(.roundedBorder)
                        .font(KernFont.monoCode(size: 12))
                        .onSubmit { submit() }

                    Button(lang == .zhHans ? "浏览…" : "Browse…") {
                        browseExecutable()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text(lang == .zhHans ? "参数（可选，空格分隔）" : "Arguments (optional, space-separated)")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.top, 2)

                TextField(lang == .zhHans ? "例如 --version 或 ~/Desktop" : "e.g. --version or ~/Desktop", text: $argumentsText)
                    .textFieldStyle(.roundedBorder)
                    .font(KernFont.monoCode(size: 12))
                    .onSubmit { submit() }
            }

            HStack(spacing: 6) {
                Text(lang == .zhHans ? "快捷:" : "Quick:")
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(palette.textMuted)
                quickFillPill("Terminal", path: "/System/Applications/Utilities/Terminal.app")
                quickFillPill("Activity Monitor", path: "/System/Applications/Utilities/Activity Monitor.app")
                quickFillPill("Console", path: "/System/Applications/Utilities/Console.app")
            }

            HStack {
                Spacer()
                Button(L10n.text(.dialogCancel, lang: lang)) {
                    store.runTaskDialogPresented = false
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.text(.dialogRunAction, lang: lang)) {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

    private func quickFillPill(_ label: String, path: String) -> some View {
        Button {
            command = path
        } label: {
            KernBadgePill(label, style: .neutral, fontSize: 10)
        }
        .buttonStyle(.plain)
    }

    private func browseExecutable() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            command = url.path
        }
    }

    private func submit() {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let args = argumentsText
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        store.launchTask(command: trimmed, arguments: args)
    }
}
