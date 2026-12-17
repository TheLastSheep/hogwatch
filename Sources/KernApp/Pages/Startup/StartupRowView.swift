import KernCore
import KernViewLogic
import SwiftUI

struct StartupRowView: View {
    let item: StartupItem
    let isSelected: Bool
    let isCompact: Bool
    let lang: AppLanguage
    let palette: KernPalette
    let onSelect: () -> Void
    let onToggleEnabled: (Bool) -> Void
    let onDelete: () -> Void
    let onRevealSource: (String) -> Void
    let onCopy: (String) -> Void

    @State private var isHovered = false

    var body: some View {
        let canToggle = item.location == .userLaunchAgent

        HStack(spacing: 8) {
            nameCell
                .frame(minWidth: 165, idealWidth: 205, maxWidth: 235, alignment: .leading)

            publisherCell
                .frame(width: 135, alignment: .leading)

            HStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { onToggleEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(KernSwitchToggleStyle(palette: palette, compact: true))
                .disabled(!canToggle)
                .help(toggleHelpText)

                Text(L10n.text(item.isEnabled ? .startupEnabled : .startupDisabled, lang: lang))
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(item.isEnabled ? palette.networkEmerald : palette.textMuted)
            }
            .frame(width: 96, alignment: .leading)

            locationBadgeCell
                .frame(width: 132, alignment: .leading)

            targetStatusCell
                .frame(width: 108, alignment: .leading)

            commandPathCell
                .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isCompact ? 5 : 7)
        .background(isSelected ? palette.rowSelected : (isHovered ? palette.rowHover : .clear))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onSelect() }
        .contextMenu { contextMenuItems }
    }

    private var nameCell: some View {
        HStack(spacing: 6) {
            KernStatusDot(
                color: item.isRunning ? palette.networkEmerald : (item.isEnabled ? palette.cpuCyan : palette.textMuted),
                size: 6,
                glowing: item.isRunning
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(KernFont.tableCell(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let pid = item.pid {
                    Text("PID " + String(pid))
                        .font(KernFont.metricLabel(size: 10))
                        .foregroundStyle(palette.networkEmerald)
                }
            }
        }
        .help(item.name)
    }

    private var publisherCell: some View {
        Text(item.vendor ?? "—")
            .font(KernFont.tableCell(size: 11.5))
            .foregroundStyle(item.vendor != nil ? palette.textSecondary : palette.textMuted)
            .lineLimit(1)
    }

    private var locationBadgeCell: some View {
        let color: Color = {
            switch item.location {
            case .userLaunchAgent: return palette.cpuCyan
            case .globalLaunchAgent: return palette.eCorePeriwinkle
            case .globalLaunchDaemon: return palette.diskAmber
            case .loginItem: return palette.networkEmerald
            case .cronJob: return palette.memoryPurple
            case .shellProfile: return palette.gpuRose
            }
        }()
        return KernBadgePill(
            L10n.startupLocation(item.location, lang: lang),
            style: .tinted(color),
            fontSize: 9.5
        )
    }

    @ViewBuilder
    private var targetStatusCell: some View {
        if item.targetExists {
            KernBadgePill(
                lang == .zhHans ? "目标正常" : "Valid",
                style: .neutral,
                leadingDot: palette.networkEmerald,
                fontSize: 9.5
            )
        } else {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.diskAmber)
                KernBadgePill(
                    L10n.text(.startupMissingBinary, lang: lang),
                    style: .tinted(palette.diskAmber),
                    fontSize: 9.5
                )
            }
        }
    }

    private var commandPathCell: some View {
        let text = item.executablePath ?? item.plistOrSourcePath ?? "—"
        return Text(text)
            .font(KernFont.monoCode(size: 10.5))
            .foregroundStyle(palette.textMuted)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(text)
    }

    private var toggleHelpText: String {
        if item.location == .userLaunchAgent {
            return lang == .zhHans ? "启用或禁用用户 LaunchAgent" : "Enable or disable user LaunchAgent"
        }
        return lang == .zhHans
            ? "仅用户 LaunchAgent 支持在应用中直接切换；其他位置请在系统设置或终端中管理"
            : "Only User LaunchAgents can be toggled directly here"
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        if item.location == .userLaunchAgent {
            Button(L10n.text(item.isEnabled ? .startupDisableAction : .startupEnableAction, lang: lang)) {
                onToggleEnabled(!item.isEnabled)
            }
            Button(L10n.text(.startupMoveToTrash, lang: lang), role: .destructive) {
                onDelete()
            }
            Divider()
        }

        if let source = item.plistOrSourcePath, source.hasPrefix("/") || source.hasPrefix("~") {
            Button(L10n.text(.startupRevealSource, lang: lang)) {
                onRevealSource(source)
            }
        } else if let exec = item.executablePath, exec.hasPrefix("/") || exec.hasPrefix("~") {
            Button(L10n.text(.startupRevealSource, lang: lang)) {
                onRevealSource(exec)
            }
        }

        Button(lang == .zhHans ? "复制名称" : "Copy Name") {
            onCopy(item.name)
        }
        if let path = item.executablePath ?? item.plistOrSourcePath {
            Button(lang == .zhHans ? "复制路径" : "Copy Path") {
                onCopy(path)
            }
        }
    }
}
