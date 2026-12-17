import AppKit
import KernCore
import KernViewLogic
import SwiftUI

enum ConnectionsViewMode: String, CaseIterable, Identifiable {
    case groupedByApp
    case flat
    var id: String { rawValue }
}

enum ConnectionsStateFilter: String, CaseIterable, Identifiable {
    case all
    case listening
    case established
    var id: String { rawValue }
}

struct ConnectionsFilterBar: View {
    @ObservedObject var store: AppStore
    @Binding var viewMode: ConnectionsViewMode
    @Binding var stateFilter: ConnectionsStateFilter
    @Binding var protocolFilter: SocketProtocol?
    @Binding var hideSystemProcesses: Bool
    let selectedConnection: ConnectionItem?
    let palette: KernPalette
    let onOpenFileLocks: () -> Void

    var body: some View {
        let lang = store.lang
        HStack(spacing: 8) {
            viewModeToggle(lang: lang)
            stateFilterStrip(lang: lang)
            protocolMenu(lang: lang)

            Toggle(isOn: $hideSystemProcesses) {
                Text(L10n.text(.processHideSystem, lang: lang))
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)

            Spacer(minLength: 6)

            if let selected = selectedConnection {
                Button {
                    store.jumpToProcess(pid: selected.pid)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.cpuCyan)
                        Text(L10n.text(.connLocateProcess, lang: lang))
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

            Button(action: onOpenFileLocks) {
                HStack(spacing: 4) {
                    Image(systemName: "lock.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.diskAmber)
                    Text(L10n.text(.connFileLocksTitle, lang: lang))
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textPrimary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(L10n.text(.connFileLocksDropHint, lang: lang))

            Button {
                store.refreshConnections()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(lang == .zhHans ? "刷新网络连接" : "Refresh Connections")
        }
    }

    private func viewModeToggle(lang: AppLanguage) -> some View {
        HStack(spacing: 2) {
            ForEach(ConnectionsViewMode.allCases) { mode in
                let isActive = viewMode == mode
                let label = mode == .groupedByApp
                    ? (lang == .zhHans ? "按应用分组" : "Grouped")
                    : (lang == .zhHans ? "列表" : "Flat")
                let icon = mode == .groupedByApp ? "square.stack.3d.up" : "list.bullet"
                Button {
                    viewMode = mode
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: icon).font(.system(size: 10))
                        Text(label).font(KernFont.metricLabel(size: 11))
                    }
                    .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(isActive ? palette.rowSelected : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(isActive ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.surfaceCard))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
    }

    private func stateFilterStrip(lang: AppLanguage) -> some View {
        HStack(spacing: 2) {
            ForEach(ConnectionsStateFilter.allCases) { filter in
                let isActive = stateFilter == filter
                let label: String = {
                    switch filter {
                    case .all: return lang == .zhHans ? "全部" : "All"
                    case .listening: return lang == .zhHans ? "监听" : "Listen"
                    case .established: return lang == .zhHans ? "已连接" : "Established"
                    }
                }()
                Button {
                    stateFilter = filter
                } label: {
                    Text(label)
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(isActive ? palette.textPrimary : palette.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(isActive ? palette.rowSelected : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(isActive ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.surfaceCard))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
    }

    private func protocolMenu(lang: AppLanguage) -> some View {
        let label = protocolFilter.map(ConnectionRowView.protocolLabel)
            ?? (lang == .zhHans ? "全部协议" : "All Protocols")

        return Menu {
            Button(lang == .zhHans ? "全部协议" : "All Protocols") { protocolFilter = nil }
            Divider()
            ForEach(SocketProtocol.allCases, id: \.self) { proto in
                Button(ConnectionRowView.protocolLabel(proto)) { protocolFilter = proto }
            }
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.textMuted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.surfaceCard))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
