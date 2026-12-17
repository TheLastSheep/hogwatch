import KernCore
import KernViewLogic
import SwiftUI

struct ProcessRowView: View {
    @ObservedObject var store: AppStore
    let node: ProcessRowNode
    let usesCategorySections: Bool
    let palette: KernPalette

    @State private var isHovered = false

    var body: some View {
        let compact = store.settings.compactProcessRows

        switch node.kind {
        case .groupHeader:
            groupHeaderRow(compact: compact)
        case .window:
            windowRow(compact: compact)
        case .appGroup, .process:
            processRow(compact: compact)
        }
    }

    // MARK: - Category Group Header

    private func groupHeaderRow(compact: Bool) -> some View {
        let dotColor = ProcessTableLayout.categoryDotColor(node.category, in: palette)
        let rowBg = ProcessTableLayout.categoryHeaderBackground(node.category, in: palette)
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode
        let t = node.totals

        return HStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.textMuted)
                    .frame(width: 14, height: 14)

                KernStatusDot(color: dotColor, size: 6)

                Text(node.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                KernBadgePill("\(node.childCount)", style: .tinted(dotColor), fontSize: 10.5)

                Spacer(minLength: 8)
            }
            .padding(.leading, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            HStack(spacing: ProcessTableLayout.cellSpacing) {
                Color.clear
                    .frame(width: ProcessTableLayout.pidWidth)
                groupSummaryCell(Formatters.formatPercent(t.cpuPercent), width: ProcessTableLayout.cpuWidth, isZero: t.cpuPercent < 0.05)
                groupSummaryCell(Formatters.formatTableBytes(t.memoryBytes, unit: byteUnit), width: ProcessTableLayout.memoryWidth, isZero: t.memoryBytes == 0)
                groupSummaryCell(Formatters.formatTableRate(Double(t.diskReadBytesPerSec), byteUnit: byteUnit, netUnit: .bytesPerSec), width: ProcessTableLayout.diskReadWidth, isZero: t.diskReadBytesPerSec == 0)
                groupSummaryCell(Formatters.formatTableRate(Double(t.diskWriteBytesPerSec), byteUnit: byteUnit, netUnit: .bytesPerSec), width: ProcessTableLayout.diskWriteWidth, isZero: t.diskWriteBytesPerSec == 0)
                groupSummaryCell(Formatters.formatTableRate(Double(t.networkBytesPerSec), byteUnit: byteUnit, netUnit: netUnit), width: ProcessTableLayout.networkWidth, isZero: t.networkBytesPerSec == 0)
                groupSummaryCell(Formatters.formatPercent(t.gpuPercent), width: ProcessTableLayout.gpuWidth, isZero: t.gpuPercent < 0.05)
            }
            .padding(.trailing, 4)
        }
        .frame(height: compact ? 26 : 30)
        .background(rowBg)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.subtleDivider).frame(height: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            store.toggleProcessExpansion(node)
        }
    }

    private func groupSummaryCell(_ text: String, width: CGFloat, isZero: Bool) -> some View {
        Text(text)
            .font(KernFont.tableCell(size: 11.5, weight: .medium))
            .foregroundStyle(isZero ? palette.textMuted : palette.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 6)
            .frame(width: width, alignment: .trailing)
    }

    // MARK: - Window Child Row

    private func windowRow(compact: Bool) -> some View {
        let indent = CGFloat(max(0, node.depth - (usesCategorySections ? 1 : 0))) * 16 + 24

        return HStack(spacing: 6) {
            Image(systemName: "macwindow")
                .font(.system(size: 11))
                .foregroundStyle(palette.textMuted)
            Text(node.windowTitle ?? node.title)
                .font(KernFont.metricLabel(size: 11.5))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 8)
        }
        .padding(.leading, indent)
        .padding(.trailing, 8)
        .frame(height: compact ? 22 : 24)
        .background(isHovered ? palette.rowHover : Color.clear)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.subtleDivider.opacity(0.45)).frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    // MARK: - App Group & Process Row

    private func processRow(compact: Bool) -> some View {
        let proc = node.process
        let pid = proc?.pid ?? -1
        let isSelected = proc != nil && store.selectedProcessPids.contains(pid)
        let indentLevel = max(0, node.depth - (usesCategorySections ? 1 : 0))
        let leadingIndent: CGFloat = 8 + CGFloat(indentLevel) * 16
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode
        let t = node.totals
        let h = node.heat

        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                disclosureButton(palette: palette)

                ProcessIconView(process: proc, size: 16)

                Text(node.title)
                    .font(.system(size: 12.5, weight: (node.kind == .appGroup || proc?.category == .application) ? .medium : .regular))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .layoutPriority(1)

                if node.kind == .appGroup && node.groupProcessCount > 1 {
                    KernBadgePill("\(node.groupProcessCount)", style: .neutral, fontSize: 10)
                }

                if let subtitle = node.subtitle {
                    Text(subtitle)
                        .font(KernFont.metricLabel(size: 11.5))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                }

                statusPills(for: proc)

                Spacer(minLength: 8)
            }
            .padding(.leading, leadingIndent)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            HStack(spacing: ProcessTableLayout.cellSpacing) {
                Text(node.pidLabel)
                    .font(KernFont.tableCell(size: 11.5))
                    .foregroundStyle(palette.textMuted)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(minWidth: ProcessTableLayout.pidWidth, maxWidth: ProcessTableLayout.pidWidth, maxHeight: .infinity, alignment: .trailing)

                ProcessHeatmapCell(text: Formatters.formatPercent(t.cpuPercent), heat: h.cpu, isZero: t.cpuPercent < 0.05, width: ProcessTableLayout.cpuWidth, palette: palette)
                ProcessHeatmapCell(text: Formatters.formatTableBytes(t.memoryBytes, unit: byteUnit), heat: h.memory, isZero: t.memoryBytes == 0, width: ProcessTableLayout.memoryWidth, palette: palette)
                ProcessHeatmapCell(text: Formatters.formatTableRate(Double(t.diskReadBytesPerSec), byteUnit: byteUnit, netUnit: .bytesPerSec), heat: h.diskRead, isZero: t.diskReadBytesPerSec == 0, width: ProcessTableLayout.diskReadWidth, palette: palette)
                ProcessHeatmapCell(text: Formatters.formatTableRate(Double(t.diskWriteBytesPerSec), byteUnit: byteUnit, netUnit: .bytesPerSec), heat: h.diskWrite, isZero: t.diskWriteBytesPerSec == 0, width: ProcessTableLayout.diskWriteWidth, palette: palette)
                ProcessHeatmapCell(text: Formatters.formatTableRate(Double(t.networkBytesPerSec), byteUnit: byteUnit, netUnit: netUnit), heat: h.network, isZero: t.networkBytesPerSec == 0, width: ProcessTableLayout.networkWidth, palette: palette)
                ProcessHeatmapCell(text: Formatters.formatPercent(t.gpuPercent), heat: h.gpu, isZero: t.gpuPercent < 0.05, width: ProcessTableLayout.gpuWidth, palette: palette)
            }
            .padding(.trailing, 4)
        }
        .frame(height: compact ? 25 : 29)
        .background(rowBackground(isSelected: isSelected))
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle().fill(palette.cpuCyan).frame(width: 2.5)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.subtleDivider.opacity(0.45)).frame(height: 0.5)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                store.hoveredRowId = node.id
            } else if store.hoveredRowId == node.id {
                store.hoveredRowId = nil
            }
        }
        .onTapGesture {
            handleRowTap(proc: proc)
        }
        .contextMenu {
            if let proc {
                ProcessRowContextMenu(store: store, node: node, process: proc)
            }
        }
    }

    @ViewBuilder
    private func disclosureButton(palette: KernPalette) -> some View {
        if node.hasChildren {
            Button {
                store.toggleProcessExpansion(node)
            } label: {
                Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.textMuted)
                    .frame(width: 14, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(width: 14, height: 18)
        }
    }

    @ViewBuilder
    private func statusPills(for proc: ProcessInfoItem?) -> some View {
        if let proc {
            let lang = store.lang
            if proc.isSuspended {
                KernBadgePill(L10n.text(.badgeSuspended, lang: lang), style: .neutral, fontSize: 9.5)
            }
            if proc.leakSuspected {
                KernBadgePill(
                    L10n.text(.badgeLeakSuspected, lang: lang),
                    style: .tinted(palette.destructiveRed),
                    leadingDot: palette.destructiveRed,
                    fontSize: 9.5
                )
                .help(proc.leakReason ?? L10n.text(.inspectorLeakAlertTitle, lang: lang))
            }
            if proc.isEfficiencyMode {
                KernBadgePill(L10n.text(.badgeEfficiency, lang: lang), style: .tinted(palette.networkEmerald), fontSize: 9.5)
            }
            if proc.isTranslated {
                KernBadgePill(L10n.text(.badgeRosetta, lang: lang), style: .tinted(palette.eCorePeriwinkle), fontSize: 9.5)
            }
        }
    }

    private func rowBackground(isSelected: Bool) -> Color {
        if isSelected { return palette.rowSelected }
        if isHovered { return palette.rowHover }
        return Color.clear
    }

    private func handleRowTap(proc: ProcessInfoItem?) {
        guard let proc else { return }
        let event = NSApp.currentEvent
        let clickCount = event?.clickCount ?? 1
        let modifiers = event?.modifierFlags ?? []
        let isCmd = modifiers.contains(.command)
        let isShift = modifiers.contains(.shift)

        if clickCount >= 2 {
            store.selectProcess(pid: proc.pid, toggleIfSingle: false, extendRange: false, toggleMembership: false)
            if node.hasChildren {
                store.toggleProcessExpansion(node)
            } else if proc.category == .application || !proc.windowTitles.isEmpty {
                store.focusProcessWindow(pid: proc.pid)
            } else {
                store.showInspectorPanel = true
            }
            return
        }

        store.selectProcess(
            pid: proc.pid,
            toggleIfSingle: true,
            extendRange: isShift,
            toggleMembership: isCmd
        )
    }
}

// MARK: - Context Menu

private struct ProcessRowContextMenu: View {
    @ObservedObject var store: AppStore
    let node: ProcessRowNode
    let process: ProcessInfoItem

    private var targetPids: [Int32] {
        if store.selectedProcessPids.contains(process.pid), store.selectedProcessPids.count > 1 {
            return Array(store.selectedProcessPids)
        }
        return [process.pid]
    }

    var body: some View {
        let lang = store.lang
        let multi = targetPids.count > 1

        Button {
            store.selectProcess(pid: process.pid, toggleIfSingle: false)
            store.showInspectorPanel = true
        } label: {
            Label(L10n.text(.menuInspectDetails, lang: lang), systemImage: "info.circle")
        }

        if process.category == .application || !process.windowTitles.isEmpty {
            Button {
                store.focusProcessWindow(pid: process.pid)
            } label: {
                Label(L10n.text(.menuFocusWindow, lang: lang), systemImage: "macwindow")
            }
        }

        Divider()

        Button {
            store.requestTerminate(pids: targetPids)
        } label: {
            Label(multi ? "\(L10n.text(.menuEndTask, lang: lang)) (\(targetPids.count))" : L10n.text(.menuEndTask, lang: lang), systemImage: "xmark.circle")
        }

        Button(role: .destructive) {
            store.requestForceQuit(pids: targetPids)
        } label: {
            Label(multi ? "\(L10n.text(.menuForceQuit, lang: lang)) (\(targetPids.count))" : L10n.text(.menuForceQuit, lang: lang), systemImage: "bolt.circle")
        }

        Button(role: .destructive) {
            store.killProcessTree(pid: process.pid)
        } label: {
            Label(L10n.text(.menuKillTree, lang: lang), systemImage: "point.3.connected.trianglepath.dotted")
        }

        Divider()

        if process.isSuspended {
            Button {
                store.resumeProcess(pid: process.pid)
            } label: {
                Label(L10n.text(.menuResume, lang: lang), systemImage: "play.circle")
            }
        } else {
            Button {
                store.suspendProcess(pid: process.pid)
            } label: {
                Label(L10n.text(.menuSuspend, lang: lang), systemImage: "pause.circle")
            }
        }

        Menu(L10n.text(.menuSetPriority, lang: lang)) {
            ForEach([-10, -5, 0, 5, 10], id: \.self) { level in
                Button {
                    store.setProcessNice(pid: process.pid, nice: level)
                } label: {
                    let prefix = process.nice == level ? "✓ " : ""
                    Text("\(prefix)Nice \(level)")
                }
            }
        }

        Button {
            store.setProcessEfficiencyMode(pid: process.pid, enabled: !process.isEfficiencyMode)
        } label: {
            let prefix = process.isEfficiencyMode ? "✓ " : ""
            Label("\(prefix)\(L10n.text(.menuEfficiencyMode, lang: lang))", systemImage: "leaf")
        }

        Divider()

        Button {
            store.jumpToPerformance(.cpu)
        } label: {
            Label(lang == .zhHans ? "跳转到性能视图" : "Jump to Performance", systemImage: "waveform.path.ecg")
        }

        if process.executablePath != nil {
            Button {
                store.revealProcessInFinder(pid: process.pid)
            } label: {
                Label(L10n.text(.menuRevealInFinder, lang: lang), systemImage: "folder")
            }
        }

        Button {
            let rule = ProcessRule(
                matchValue: process.name,
                matchType: .name,
                targetNice: 5,
                efficiencyMode: true,
                isEnabled: true
            )
            store.addProcessRule(rule)
            store.showToast(lang == .zhHans ? "已为 \(process.name) 创建能效规则" : "Added rule for \(process.name)")
        } label: {
            Label(L10n.text(.menuCreateRule, lang: lang), systemImage: "wand.and.stars")
        }

        Button {
            store.exportProcessDiagnosticReport(pid: process.pid)
        } label: {
            Label(lang == .zhHans ? "导出进程诊断报告" : "Export Diagnostic Report", systemImage: "doc.text.magnifyingglass")
        }

        Divider()

        Button {
            store.copyToPasteboard(process.displayName, toast: L10n.text(.dialogCopied, lang: lang))
        } label: {
            Label(lang == .zhHans ? "复制进程名称" : "Copy Name", systemImage: "doc.on.doc")
        }

        Button {
            store.copyToPasteboard(String(process.pid), toast: L10n.text(.dialogCopied, lang: lang))
        } label: {
            Label(L10n.text(.menuCopyPid, lang: lang), systemImage: "number")
        }

        if let path = process.executablePath {
            Button {
                store.copyToPasteboard(path, toast: L10n.text(.dialogCopied, lang: lang))
            } label: {
                Label(L10n.text(.menuCopyPath, lang: lang), systemImage: "link")
            }
        }
    }
}
