import AppKit
import KernCore
import KernViewLogic
import SwiftUI

public struct FileLockDialogView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "lock.doc")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.diskAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text(.connFileLocksTitle, lang: lang))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(store.fileLockTargetPath.isEmpty
                         ? L10n.text(.connFileLocksDropHint, lang: lang)
                         : store.fileLockTargetPath)
                        .font(KernFont.monoCode(size: 11))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
                Spacer()
                Button(lang == .zhHans ? "选择路径…" : "Browse…") {
                    choosePath()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if !store.fileLockTargetPath.isEmpty {
                    Button {
                        store.inspectFileLocks(path: store.fileLockTargetPath)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isInspectingFileLocks)
                }
            }

            Divider().overlay(palette.subtleDivider)

            Group {
                if store.isInspectingFileLocks {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(lang == .zhHans ? "正在扫描占用句柄…" : "Inspecting open file handles…")
                            .font(KernFont.metricLabel(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else if store.fileLockResults.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 24))
                            .foregroundStyle(palette.networkEmerald)
                        Text(lang == .zhHans ? "未检测到占用该路径的进程" : "No processes currently hold open handles to this path.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(store.fileLockResults) { entry in
                                lockEntryRow(entry, palette: palette, lang: lang)
                            }
                        }
                    }
                    .frame(minHeight: 180, maxHeight: 300)
                }
            }

            HStack {
                Text(lang == .zhHans
                     ? "共发现 \(store.fileLockResults.count) 个占用句柄"
                     : "\(store.fileLockResults.count) open handle(s) found")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
                Spacer()
                Button(L10n.text(.dialogClose, lang: lang)) {
                    store.fileLockDialogPresented = false
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 600)
        .background(palette.surfaceCard)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func lockEntryRow(_ entry: FileLockEntry, palette: KernPalette, lang: AppLanguage) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.processName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    KernBadgePill("PID \(entry.pid)", style: .neutral, fontSize: 10)
                    KernBadgePill("FD \(entry.fd)", style: .keycap, fontSize: 10)
                    if let mode = entry.accessMode {
                        KernBadgePill(mode, style: .tinted(palette.diskAmber), fontSize: 10)
                    }
                }
                Text(entry.filePath)
                    .font(KernFont.monoCode(size: 10.5))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button(L10n.text(.connLocateProcess, lang: lang)) {
                store.fileLockDialogPresented = false
                store.jumpToProcess(pid: entry.pid)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(L10n.text(.menuEndTask, lang: lang)) {
                store.terminateProcess(pid: entry.pid)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(palette.destructiveRed)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .kernCard(cornerRadius: 7, elevated: true)
    }

    private func choosePath() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.inspectFileLocks(at: url)
        }
    }
}
