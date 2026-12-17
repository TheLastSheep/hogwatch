import KernCore
import KernViewLogic
import SwiftUI

struct ServiceRowView: View {
    let service: ServiceItem
    let isSelected: Bool
    let isCompact: Bool
    let lang: AppLanguage
    let palette: KernPalette
    let onSelect: () -> Void
    let onStart: () -> Void
    let onStop: () -> Void
    let onRestart: () -> Void
    let onRevealPlist: (String) -> Void
    let onRevealBinary: (String) -> Void
    let onCopy: (String) -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            displayNameCell
                .frame(minWidth: 165, idealWidth: 205, maxWidth: 230, alignment: .leading)

            Text(service.label)
                .font(KernFont.monoCode(size: 11))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 190, maxWidth: .infinity, alignment: .leading)
                .help(service.label)

            Text(service.pid.map(String.init) ?? "—")
                .font(KernFont.tableCell(size: 11.5, weight: service.pid != nil ? .medium : .regular))
                .foregroundStyle(service.pid != nil ? palette.textPrimary : palette.textMuted)
                .frame(width: 62, alignment: .trailing)

            statusBadgeCell
                .frame(width: 96, alignment: .leading)

            domainBadgeCell
                .frame(width: 114, alignment: .leading)

            pathCell
                .frame(minWidth: 170, maxWidth: 280, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isCompact ? 5 : 7)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onSelect() }
        .contextMenu { contextMenuItems }
    }

    private var displayNameCell: some View {
        HStack(spacing: 6) {
            KernStatusDot(
                color: statusColor,
                size: 6,
                glowing: service.status == .running
            )

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(Self.friendlyDisplayName(for: service.label))
                        .font(KernFont.tableCell(size: 12, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    if service.keepAlive {
                        KernBadgePill("KeepAlive", style: .neutral, fontSize: 8.5)
                    }
                }
            }
        }
    }

    private var statusBadgeCell: some View {
        let label: String
        if service.status == .error, let exit = service.lastExitStatus, exit != 0 {
            label = "\(L10n.serviceStatus(service.status, lang: lang)) (\(exit))"
        } else {
            label = L10n.serviceStatus(service.status, lang: lang)
        }
        return KernBadgePill(
            label,
            style: .tinted(statusColor),
            leadingDot: statusColor,
            fontSize: 10
        )
    }

    private var domainBadgeCell: some View {
        let color: Color = {
            switch service.domain {
            case .userAgent: return palette.cpuCyan
            case .globalAgent: return palette.eCorePeriwinkle
            case .systemAgent: return palette.memoryPurple
            case .systemDaemon: return palette.diskAmber
            }
        }()
        return KernBadgePill(
            L10n.serviceDomain(service.domain, lang: lang),
            style: .outline(color),
            fontSize: 9.5
        )
    }

    private var pathCell: some View {
        let pathText = service.plistPath ?? service.programPath ?? "—"
        return Text(pathText)
            .font(KernFont.monoCode(size: 10.5))
            .foregroundStyle(palette.textMuted)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(pathText)
    }

    private var rowBackground: Color {
        if isSelected { return palette.rowSelected }
        if isHovered { return palette.rowHover }
        return .clear
    }

    private var statusColor: Color {
        switch service.status {
        case .running: return palette.networkEmerald
        case .stopped: return palette.textMuted
        case .error: return palette.destructiveRed
        case .disabled: return palette.diskAmber
        case .unknown: return palette.textMuted
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button(L10n.text(.servicesStart, lang: lang)) { onStart() }
            .disabled(service.status == .running)
        Button(L10n.text(.servicesStop, lang: lang)) { onStop() }
            .disabled(service.status == .stopped)
        Button(L10n.text(.servicesRestart, lang: lang)) { onRestart() }

        Divider()

        if let plistPath = service.plistPath {
            Button(L10n.text(.servicesOpenPlist, lang: lang)) {
                onRevealPlist(plistPath)
            }
        }
        if let programPath = service.programPath {
            Button(L10n.text(.servicesRevealBinary, lang: lang)) {
                onRevealBinary(programPath)
            }
        }

        Divider()

        Button(lang == .zhHans ? "复制服务标签 (Label)" : "Copy Label") {
            onCopy(service.label)
        }
        if let path = service.plistPath ?? service.programPath {
            Button(lang == .zhHans ? "复制路径" : "Copy Path") {
                onCopy(path)
            }
        }
    }

    static func friendlyDisplayName(for label: String) -> String {
        let cleaned = label
            .replacingOccurrences(of: #"^(com|org|io|net)\.(apple|homebrew\.mxcl)\."#, with: "", options: .regularExpression)
        let parts = cleaned.split(separator: ".")
        if let last = parts.last, !last.isEmpty {
            if parts.count >= 2 && last.count <= 4 {
                return "\(parts[parts.count - 2]).\(last)"
            }
            return String(last)
        }
        return label
    }
}
