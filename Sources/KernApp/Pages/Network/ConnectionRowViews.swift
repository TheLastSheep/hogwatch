import AppKit
import KernCore
import KernViewLogic
import SwiftUI

struct ConnectionAppGroup: Identifiable {
    let pid: Int32
    let processName: String
    let process: ProcessInfoItem?
    let connections: [ConnectionItem]
    var id: Int32 { pid }
}

// MARK: - Group Header Row

struct ConnectionGroupRowView: View {
    let group: ConnectionAppGroup
    let isExpanded: Bool
    let isCompact: Bool
    let lang: AppLanguage
    let palette: KernPalette
    let onToggleExpand: () -> Void
    let onJumpToProcess: () -> Void
    let onEndProcess: (Bool) -> Void

    @State private var isHovered = false

    var body: some View {
        let listenCount = group.connections.filter { $0.state == .listen }.count
        let estCount = group.connections.filter { $0.state == .established }.count

        HStack(spacing: 8) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.textMuted)
                .frame(width: 12)

            Image(nsImage: ProcessIconCache.shared.icon(for: group.process))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))

            Text(group.process?.displayName ?? group.processName)
                .font(KernFont.tableCell(size: 12, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

            KernBadgePill("\(group.connections.count)", style: .tinted(palette.cpuCyan), fontSize: 10)

            Spacer()

            if listenCount > 0 {
                KernBadgePill("LISTEN ×\(listenCount)", style: .outline(palette.cpuCyan), fontSize: 9.5)
            }
            if estCount > 0 {
                KernBadgePill("ESTAB ×\(estCount)", style: .outline(palette.networkEmerald), fontSize: 9.5)
            }

            Text("PID " + String(group.pid))
                .font(KernFont.tableCell(size: 11))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 72, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isCompact ? 5 : 7)
        .background(isHovered ? palette.rowHover : palette.groupHeaderApp)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { onJumpToProcess() }
        .onTapGesture(count: 1) { onToggleExpand() }
        .contextMenu {
            Button(L10n.text(.connLocateProcess, lang: lang)) { onJumpToProcess() }
            Divider()
            Button(L10n.text(.menuEndTask, lang: lang), role: .destructive) { onEndProcess(false) }
            Button(L10n.text(.menuForceQuit, lang: lang), role: .destructive) { onEndProcess(true) }
        }
    }
}

// MARK: - Connection Row

struct ConnectionRowView: View {
    let connection: ConnectionItem
    let process: ProcessInfoItem?
    let indented: Bool
    let isSelected: Bool
    let isCompact: Bool
    let lang: AppLanguage
    let palette: KernPalette
    let onSelect: () -> Void
    let onDoubleClick: () -> Void
    let onEndProcess: (Bool) -> Void
    let onCopy: (String) -> Void

    @State private var isHovered = false

    var body: some View {
        let localText = Self.formatEndpoint(connection.localAddress, port: connection.localPort)
        let remoteText: String = {
            if connection.remoteAddress.isEmpty && connection.remotePort == 0 {
                return "—"
            }
            return Self.formatEndpoint(connection.remoteAddress, port: connection.remotePort)
        }()

        HStack(spacing: 8) {
            HStack(spacing: 6) {
                if indented {
                    Spacer().frame(width: 18)
                } else {
                    Image(nsImage: ProcessIconCache.shared.icon(for: process))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                }
                Text(process?.displayName ?? connection.processName)
                    .font(KernFont.tableCell(size: 12, weight: indented ? .regular : .medium))
                    .foregroundStyle(indented ? palette.textSecondary : palette.textPrimary)
                    .lineLimit(1)
            }
            .frame(minWidth: 165, idealWidth: 195, maxWidth: 230, alignment: .leading)

            Text(String(connection.pid))
                .font(KernFont.tableCell(size: 11.5))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 60, alignment: .trailing)

            protocolBadge
                .frame(width: 68, alignment: .leading)

            Text(localText)
                .font(KernFont.monoCode(size: 11))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                .help(localText)

            Text(remoteText)
                .font(KernFont.monoCode(size: 11))
                .foregroundStyle(remoteText == "—" ? palette.textMuted : palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
                .help(remoteText)

            stateBadge
                .frame(width: 114, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isCompact ? 4.5 : 6.5)
        .background(isSelected ? palette.rowSelected : (isHovered ? palette.rowHover : .clear))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { onDoubleClick() }
        .onTapGesture(count: 1) { onSelect() }
        .contextMenu {
            Button(L10n.text(.connLocateProcess, lang: lang)) { onDoubleClick() }
            Divider()
            Button(L10n.text(.connCopyEndpoint, lang: lang) + " (\(localText))") {
                onCopy(localText)
            }
            if remoteText != "—" {
                Button((lang == .zhHans ? "复制远端地址" : "Copy Remote") + " (\(remoteText))") {
                    onCopy(remoteText)
                }
            }
            Divider()
            Button(L10n.text(.menuEndTask, lang: lang), role: .destructive) { onEndProcess(false) }
            Button(L10n.text(.menuForceQuit, lang: lang), role: .destructive) { onEndProcess(true) }
        }
    }

    private var protocolBadge: some View {
        let label = Self.protocolLabel(connection.protocolKind)
        let color: Color = (connection.protocolKind == .tcp || connection.protocolKind == .tcp6)
            ? palette.cpuCyan
            : palette.memoryPurple
        return KernBadgePill(label, style: .outline(color), fontSize: 9.5)
    }

    private var stateBadge: some View {
        let label = Self.stateLabel(connection.state)
        let color: Color = {
            switch connection.state {
            case .listen: return palette.cpuCyan
            case .established: return palette.networkEmerald
            case .synSent, .synReceived: return palette.eCorePeriwinkle
            case .timeWait, .closeWait, .finWait1, .finWait2, .closing, .lastAck: return palette.diskAmber
            case .closed, .unknown: return palette.textMuted
            }
        }()
        return KernBadgePill(label, style: .tinted(color), leadingDot: color, fontSize: 9.5)
    }

    static func protocolLabel(_ proto: SocketProtocol) -> String {
        switch proto {
        case .tcp: return "TCP"
        case .tcp6: return "TCPv6"
        case .udp: return "UDP"
        case .udp6: return "UDPv6"
        }
    }

    static func stateLabel(_ state: SocketState) -> String {
        switch state {
        case .listen: return "LISTEN"
        case .established: return "ESTABLISHED"
        case .synSent: return "SYN_SENT"
        case .synReceived: return "SYN_RECV"
        case .finWait1: return "FIN_WAIT_1"
        case .finWait2: return "FIN_WAIT_2"
        case .timeWait: return "TIME_WAIT"
        case .closeWait: return "CLOSE_WAIT"
        case .lastAck: return "LAST_ACK"
        case .closing: return "CLOSING"
        case .closed: return "CLOSED"
        case .unknown: return "—"
        }
    }

    static func formatEndpoint(_ address: String, port: UInt16) -> String {
        let host = address.isEmpty ? "*" : address
        let formattedHost = host.contains(":") ? "[\(host)]" : host
        return port == 0 ? "\(formattedHost):*" : "\(formattedHost):\(port)"
    }
}
