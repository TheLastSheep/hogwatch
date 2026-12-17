import KernCore
import KernViewLogic
import SwiftUI

struct HistoryProcessTableView: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    private enum ProcessListSource: String, CaseIterable, Identifiable {
        case moment
        case rangeAggregate
        var id: String { rawValue }
    }

    private enum SortColumn {
        case name, pid, cpu, memory, disk, network, gpu
    }

    @State private var source: ProcessListSource = .moment
    @State private var localSearch: String = ""
    @State private var sortColumn: SortColumn = .cpu
    @State private var sortAscending: Bool = false

    var body: some View {
        let lang = store.lang
        let rows = sortedAndFilteredProcesses

        VStack(spacing: 0) {
            toolbar(lang: lang, count: rows.count)
            Divider().overlay(palette.subtleDivider)
            tableHeader(lang: lang)
            Divider().overlay(palette.subtleDivider)

            if rows.isEmpty {
                Text(L10n.text(.historyNoData, lang: lang))
                    .font(KernFont.metricLabel(size: 11.5))
                    .foregroundStyle(palette.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 88)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { proc in
                            processRow(proc, lang: lang)
                            Divider().overlay(palette.subtleDivider.opacity(0.55))
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .kernCard(cornerRadius: 8)
    }

    private func toolbar(lang: AppLanguage, count: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(ProcessListSource.allCases) { item in
                    let active = source == item
                    let title = item == .moment
                        ? (lang == .zhHans ? "时刻快照进程" : "At Moment")
                        : (lang == .zhHans ? "区间平均排行" : "Range Aggregate")
                    Button {
                        source = item
                    } label: {
                        Text(title)
                            .font(KernFont.metricLabel(size: 10.5))
                            .foregroundStyle(active ? palette.textPrimary : palette.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(active ? palette.rowSelected : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(active ? palette.cpuCyan.opacity(0.45) : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.surfaceCard))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))

            if let ts = store.historySelectedTimestamp {
                KernBadgePill(
                    Self.momentFormatter.string(from: ts),
                    style: .tinted(palette.cpuCyan),
                    fontSize: 10
                )
            }

            KernBadgePill("\(count)", style: .neutral, fontSize: 10)

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textMuted)
                TextField(
                    lang == .zhHans ? "筛选进程名称或 PID" : "Filter process or PID",
                    text: $localSearch
                )
                .textFieldStyle(.plain)
                .font(KernFont.metricLabel(size: 11))
                .frame(width: 170)
                if !localSearch.isEmpty {
                    Button {
                        localSearch = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.surfaceCard))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(palette.elevated)
    }

    private func tableHeader(lang: AppLanguage) -> some View {
        HStack(spacing: 8) {
            headerButton(L10n.text(.colName, lang: lang), col: .name, alignment: .leading)
                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)
            headerButton(L10n.text(.colPid, lang: lang), col: .pid, alignment: .trailing)
                .frame(width: 60, alignment: .trailing)
            headerButton(L10n.text(.colCpu, lang: lang), col: .cpu, alignment: .trailing)
                .frame(width: 68, alignment: .trailing)
            headerButton(L10n.text(.colMemory, lang: lang), col: .memory, alignment: .trailing)
                .frame(width: 86, alignment: .trailing)
            headerButton(lang == .zhHans ? "磁盘 I/O" : "Disk", col: .disk, alignment: .trailing)
                .frame(width: 96, alignment: .trailing)
            headerButton(L10n.text(.colNetwork, lang: lang), col: .network, alignment: .trailing)
                .frame(width: 86, alignment: .trailing)
            headerButton(L10n.text(.colGpu, lang: lang), col: .gpu, alignment: .trailing)
                .frame(width: 62, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.elevated.opacity(0.65))
    }

    private func headerButton(_ title: String, col: SortColumn, alignment: Alignment) -> some View {
        let active = sortColumn == col
        return Button {
            if sortColumn == col { sortAscending.toggle() } else { sortColumn = col; sortAscending = (col == .name) }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(active ? palette.textPrimary : palette.textMuted)
                if active {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(palette.cpuCyan)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func processRow(_ proc: HistoryProcessSample, lang: AppLanguage) -> some View {
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode
        let diskTotal = proc.diskReadBps &+ proc.diskWriteBps
        let dotColor: Color = {
            switch proc.category {
            case .application: return palette.cpuCyan
            case .background: return palette.gpuRose
            case .system: return palette.memoryPurple
            }
        }()

        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                KernStatusDot(color: dotColor, size: 5.5)
                Text(proc.displayName)
                    .font(KernFont.tableCell(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                if proc.displayName != proc.name {
                    Text(proc.name)
                        .font(KernFont.metricLabel(size: 10.5))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)

            Text(String(proc.pid))
                .font(KernFont.tableCell(size: 11))
                .foregroundStyle(palette.textMuted)
                .frame(width: 60, alignment: .trailing)

            Text(Formatters.formatPercent(proc.cpuPercent))
                .font(KernFont.tableCell(size: 11.5, weight: proc.cpuPercent >= 10 ? .semibold : .regular))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 68, alignment: .trailing)

            Text(Formatters.formatTableBytes(proc.memoryBytes, unit: byteUnit))
                .font(KernFont.tableCell(size: 11.5))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 86, alignment: .trailing)

            Text(diskTotal == 0 ? "0" : Formatters.formatByteRate(Double(diskTotal), unit: byteUnit))
                .font(KernFont.tableCell(size: 11))
                .foregroundStyle(diskTotal == 0 ? palette.textMuted : palette.textSecondary)
                .frame(width: 96, alignment: .trailing)

            Text(Formatters.formatTableRate(Double(proc.networkBps), byteUnit: byteUnit, netUnit: netUnit))
                .font(KernFont.tableCell(size: 11))
                .foregroundStyle(proc.networkBps == 0 ? palette.textMuted : palette.textSecondary)
                .frame(width: 86, alignment: .trailing)

            Text(Formatters.formatPercent(proc.gpuPercent))
                .font(KernFont.tableCell(size: 11))
                .foregroundStyle(proc.gpuPercent > 0.1 ? palette.textPrimary : palette.textMuted)
                .frame(width: 62, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            store.jumpToProcess(pid: proc.pid)
        }
        .contextMenu {
            Button(L10n.text(.connLocateProcess, lang: lang)) {
                store.jumpToProcess(pid: proc.pid)
            }
        }
    }

    private var sortedAndFilteredProcesses: [HistoryProcessSample] {
        let base: [HistoryProcessSample]
        if source == .moment && !store.selectedMomentProcesses.isEmpty {
            base = store.selectedMomentProcesses
        } else if !store.historyAggregateProcesses.isEmpty {
            base = store.historyAggregateProcesses
        } else {
            base = store.selectedMomentProcesses
        }

        let q1 = localSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let q2 = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = base.filter { proc in
            let matchesLocal = q1.isEmpty
                || proc.displayName.localizedCaseInsensitiveContains(q1)
                || proc.name.localizedCaseInsensitiveContains(q1)
                || "\(proc.pid)".contains(q1)
            let matchesGlobal = q2.isEmpty
                || proc.displayName.localizedCaseInsensitiveContains(q2)
                || proc.name.localizedCaseInsensitiveContains(q2)
                || "\(proc.pid)".contains(q2)
            return matchesLocal && matchesGlobal
        }

        return filtered.sorted { a, b in
            let asc: Bool
            switch sortColumn {
            case .name: asc = a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
            case .pid: asc = a.pid < b.pid
            case .cpu: asc = a.cpuPercent < b.cpuPercent
            case .memory: asc = a.memoryBytes < b.memoryBytes
            case .disk: asc = (a.diskReadBps + a.diskWriteBps) < (b.diskReadBps + b.diskWriteBps)
            case .network: asc = a.networkBps < b.networkBps
            case .gpu: asc = a.gpuPercent < b.gpuPercent
            }
            return sortAscending ? asc : !asc
        }
    }

    private static let momentFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
