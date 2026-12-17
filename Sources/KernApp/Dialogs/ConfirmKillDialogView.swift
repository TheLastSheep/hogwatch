import KernCore
import KernViewLogic
import SwiftUI

public struct ConfirmKillDialogView: View {
    @ObservedObject public var store: AppStore
    public let confirmation: PendingKillConfirmation
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore, confirmation: PendingKillConfirmation) {
        self.store = store
        self.confirmation = confirmation
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let titleKey: L10nKey = {
            if confirmation.killTree { return .dialogKillTreeTitle }
            if confirmation.action == .forceTerminate { return .dialogForceQuitTitle }
            return .dialogEndTaskTitle
        }()

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(palette.destructiveRed)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text(titleKey, lang: lang))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("\(confirmation.processName)  (PID: \(confirmation.pids.map(String.init).joined(separator: ", ")))")
                        .font(KernFont.monoDigit(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
            }

            Text(L10n.text(.dialogKillConfirmBody, lang: lang))
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)

            HStack {
                Spacer()
                Button(L10n.text(.dialogCancel, lang: lang)) {
                    store.pendingKillConfirm = nil
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.text(.dialogConfirm, lang: lang), role: .destructive) {
                    store.confirmPendingKill()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(palette.destructiveRed)
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(palette.surfaceCard)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

public struct ConfirmStartupDeleteDialogView: View {
    @ObservedObject public var store: AppStore
    public let pending: PendingStartupDelete
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    public init(store: AppStore, pending: PendingStartupDelete) {
        self.store = store
        self.pending = pending
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(palette.destructiveRed)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text(.dialogDeleteStartupTitle, lang: lang))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(pending.item.name)
                        .font(KernFont.monoCode(size: 11.5))
                        .foregroundStyle(palette.textSecondary)
                }
            }

            if let path = pending.item.plistOrSourcePath {
                Text(path)
                    .font(KernFont.monoCode(size: 10.5))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(2)
            }

            HStack {
                Spacer()
                Button(L10n.text(.dialogCancel, lang: lang)) {
                    store.pendingStartupDelete = nil
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.text(.startupMoveToTrash, lang: lang), role: .destructive) {
                    store.confirmDeleteStartupItem()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(palette.destructiveRed)
            }
        }
        .padding(18)
        .frame(width: 440)
        .background(palette.surfaceCard)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}
