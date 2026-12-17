import KernCore
import KernViewLogic
import SwiftUI

struct ProcessTableView: View {
    @ObservedObject var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let usesCategorySections = (
            store.processSort.column == .name
                && store.processSort.ascending
                && store.processViewMode != .tree
        )

        VStack(spacing: 0) {
            tableHeaderBar(palette: palette)

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 0) {
                    if store.processRows.isEmpty {
                        emptyStateView(palette: palette)
                    } else {
                        ForEach(store.processRows) { node in
                            ProcessRowView(
                                store: store,
                                node: node,
                                usesCategorySections: usesCategorySections,
                                palette: palette
                            )
                        }
                    }
                }
            }
            .onHover { hovering in
                store.setTableHovered(hovering)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: palette.resolveCardRadius(8), style: .continuous))
        .kernCard(cornerRadius: 8)
    }

    // MARK: - Table Header & Live Totals

    private func tableHeaderBar(palette: KernPalette) -> some View {
        let lang = store.lang
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode
        let summary = resolvedHeaderSummary()

        return HStack(spacing: 0) {
            nameHeaderCell(palette: palette, lang: lang)

            HStack(spacing: ProcessTableLayout.cellSpacing) {
                ProcessColumnHeaderButton(
                    title: L10n.text(.colPid, lang: lang),
                    totalText: nil,
                    column: .pid,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.pidWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .pid)
                }

                ProcessColumnHeaderButton(
                    title: L10n.text(.colCpu, lang: lang),
                    totalText: Formatters.formatPercent(summary.cpuPercent),
                    column: .cpu,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.cpuWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .cpu)
                }

                ProcessColumnHeaderButton(
                    title: L10n.text(.colMemory, lang: lang),
                    totalText: Formatters.formatPercent(summary.memoryPercent),
                    column: .memory,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.memoryWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .memory)
                }

                ProcessColumnHeaderButton(
                    title: L10n.text(.colDiskRead, lang: lang),
                    totalText: Formatters.formatByteRate(Double(summary.diskReadBps), unit: byteUnit),
                    column: .diskRead,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.diskReadWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .diskRead)
                }

                ProcessColumnHeaderButton(
                    title: L10n.text(.colDiskWrite, lang: lang),
                    totalText: Formatters.formatByteRate(Double(summary.diskWriteBps), unit: byteUnit),
                    column: .diskWrite,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.diskWriteWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .diskWrite)
                }

                ProcessColumnHeaderButton(
                    title: L10n.text(.colNetwork, lang: lang),
                    totalText: Formatters.formatNetworkRate(Double(summary.networkBps), byteUnit: byteUnit, netUnit: netUnit),
                    column: .network,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.networkWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .network)
                }

                ProcessColumnHeaderButton(
                    title: L10n.text(.colGpu, lang: lang),
                    totalText: Formatters.formatPercent(summary.gpuPercent),
                    column: .gpu,
                    currentSort: store.processSort,
                    width: ProcessTableLayout.gpuWidth,
                    alignment: .trailing,
                    palette: palette
                ) {
                    store.setProcessSort(column: .gpu)
                }
            }
            .padding(.trailing, 4)
        }
        .padding(.vertical, 2)
        .background(palette.surfaceCard)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.border).frame(height: 1)
        }
    }

    private func nameHeaderCell(palette: KernPalette, lang: AppLanguage) -> some View {
        let isSorted = store.processSort.column == .name
        let arrow = store.processSort.ascending ? "chevron.up" : "chevron.down"
        let countText = L10n.processCount(store.visibleProcessCount, lang: lang)

        return Button {
            store.setProcessSort(column: .name)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(countText)
                        .font(KernFont.monoDigit(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)

                    if store.isOrderFrozen {
                        KernBadgePill(
                            L10n.text(.processOrderFrozen, lang: lang),
                            style: .tinted(palette.cpuCyan),
                            fontSize: 9.5
                        )
                    }

                    if store.selectedProcessPids.count > 1 {
                        KernBadgePill(
                            "\(store.selectedProcessPids.count)",
                            style: .tinted(palette.memoryPurple),
                            fontSize: 9.5
                        )
                    }
                }

                HStack(spacing: 4) {
                    Text(L10n.text(.colName, lang: lang))
                        .font(KernFont.cardTitle(size: 11.5))
                        .foregroundStyle(isSorted ? palette.textPrimary : palette.textMuted)
                    if isSorted {
                        Image(systemName: arrow)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.cpuCyan)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func emptyStateView(palette: KernPalette) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22))
                .foregroundStyle(palette.textMuted)
            Text(store.lang == .zhHans ? "没有匹配的进程" : "No matching processes")
                .font(KernFont.cardTitle(size: 13))
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    // MARK: - Summary Calculation

    private func resolvedHeaderSummary() -> (
        cpuPercent: Double,
        memoryPercent: Double,
        diskReadBps: UInt64,
        diskWriteBps: UInt64,
        networkBps: UInt64,
        gpuPercent: Double
    ) {
        let totals = store.processTotals
        let snap = store.snapshot
        let isUnfiltered = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.hideSystemProcesses

        let totalMem = max(1, snap?.memory.totalBytes ?? 1)
        let logicalCores = Double(max(1, snap?.hostSpecs.logicalCores ?? ProcessInfo.processInfo.activeProcessorCount))

        let cpuPct: Double = {
            if isUnfiltered, let sysCpu = snap?.cpu.totalPercent {
                return sysCpu
            }
            return min(100.0, totals.cpuPercent / logicalCores)
        }()

        let memPct: Double = {
            if isUnfiltered, let sysMem = snap?.memory.usedPercent {
                return sysMem
            }
            return min(100.0, (Double(totals.memoryBytes) / Double(totalMem)) * 100.0)
        }()

        let diskRead: UInt64 = {
            if totals.diskReadBytesPerSec > 0 || !isUnfiltered {
                return totals.diskReadBytesPerSec
            }
            return snap?.disks.reduce(UInt64(0)) { $0 &+ $1.readBytesPerSec } ?? 0
        }()

        let diskWrite: UInt64 = {
            if totals.diskWriteBytesPerSec > 0 || !isUnfiltered {
                return totals.diskWriteBytesPerSec
            }
            return snap?.disks.reduce(UInt64(0)) { $0 &+ $1.writeBytesPerSec } ?? 0
        }()

        let netRate: UInt64 = {
            if totals.networkBytesPerSec > 0 || !isUnfiltered {
                return totals.networkBytesPerSec
            }
            let nonLoop = (snap?.networks ?? []).filter { $0.bsdName != "lo0" && $0.interfaceType.lowercased() != "loopback" }
            return nonLoop.reduce(UInt64(0)) { $0 &+ $1.rxBytesPerSec &+ $1.txBytesPerSec }
        }()

        let gpuPct: Double = {
            if totals.gpuPercent > 0 || !isUnfiltered {
                return totals.gpuPercent
            }
            return snap?.gpus.first?.utilizationPercent ?? 0
        }()

        return (cpuPct, memPct, diskRead, diskWrite, netRate, gpuPct)
    }
}
