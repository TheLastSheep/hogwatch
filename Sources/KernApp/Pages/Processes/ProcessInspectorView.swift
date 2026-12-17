import KernCore
import KernViewLogic
import SwiftUI

struct ProcessInspectorView: View {
    @ObservedObject var store: AppStore
    let pid: Int32
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    enum DetailTab: String, CaseIterable, Identifiable {
        case files
        case sockets
        case windows
        var id: String { rawValue }
    }

    @State private var activeTab: DetailTab = .files

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .medium
        return f
    }()

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let proc = store.snapshot?.processes.first(where: { $0.pid == pid })

        VStack(alignment: .leading, spacing: 10) {
            if let proc {
                headerSection(proc, palette: palette)
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        actionButtons(proc, palette: palette)
                        if proc.leakSuspected {
                            leakAlertCard(proc, palette: palette)
                        }
                        sparklineRow(proc, palette: palette)
                        metadataCard(proc, palette: palette)
                        openDetailsSection(proc, palette: palette)
                    }
                    .padding(.bottom, 4)
                }
            } else {
                exitedProcessView(palette: palette)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .kernCard(cornerRadius: 8)
    }

    // MARK: - Header & Quick Actions

    private func headerSection(_ proc: ProcessInfoItem, palette: KernPalette) -> some View {
        HStack(spacing: 10) {
            ProcessIconView(process: proc, size: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(proc.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("PID \(proc.pid)")
                        .font(KernFont.monoDigit(size: 11, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    KernBadgePill(L10n.category(proc.category, lang: store.lang), style: .neutral, fontSize: 9.5)
                }
            }

            Spacer(minLength: 4)

            Button {
                store.selectedProcessPids.removeAll()
                store.primarySelectedPid = nil
                store.selectedProcessDetail = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(palette.elevated))
            }
            .buttonStyle(.plain)
            .help(L10n.text(.dialogClose, lang: store.lang))
        }
    }

    private func actionButtons(_ proc: ProcessInfoItem, palette: KernPalette) -> some View {
        let lang = store.lang
        return FlowActionRow(spacing: 6) {
            Button {
                store.terminateProcess(pid: proc.pid)
            } label: {
                actionChip(L10n.text(.menuEndTask, lang: lang), icon: "xmark.circle", color: palette.textPrimary, palette: palette)
            }
            .buttonStyle(.plain)

            Button {
                store.forceQuitProcess(pid: proc.pid)
            } label: {
                actionChip(L10n.text(.menuForceQuit, lang: lang), icon: "bolt.circle", color: palette.destructiveRed, palette: palette)
            }
            .buttonStyle(.plain)

            Button {
                if proc.isSuspended {
                    store.resumeProcess(pid: proc.pid)
                } else {
                    store.suspendProcess(pid: proc.pid)
                }
            } label: {
                actionChip(
                    L10n.text(proc.isSuspended ? .menuResume : .menuSuspend, lang: lang),
                    icon: proc.isSuspended ? "play.circle" : "pause.circle",
                    color: palette.diskAmber,
                    palette: palette
                )
            }
            .buttonStyle(.plain)

            if proc.executablePath != nil {
                Button {
                    store.revealProcessInFinder(pid: proc.pid)
                } label: {
                    actionChip("Finder", icon: "folder", color: palette.cpuCyan, palette: palette)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func actionChip(_ title: String, icon: String, color: Color, palette: KernPalette) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
            Text(title)
                .font(KernFont.badge(size: 10.5, weight: .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.border, lineWidth: 1))
    }

    // MARK: - Leak Alert & Live Sparklines

    private func leakAlertCard(_ proc: ProcessInfoItem, palette: KernPalette) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(palette.destructiveRed)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.text(.inspectorLeakAlertTitle, lang: store.lang))
                    .font(KernFont.cardTitle(size: 11.5))
                    .foregroundStyle(palette.destructiveRed)
                if let reason = proc.leakReason {
                    Text(reason)
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.destructiveRed.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.destructiveRed.opacity(0.35), lineWidth: 1))
    }

    private func sparklineRow(_ proc: ProcessInfoItem, palette: KernPalette) -> some View {
        let cpuSeries = store.processSparkCpu[proc.pid] ?? [proc.cpuPercent]
        let memSeries = store.processSparkMem[proc.pid] ?? [Double(proc.memoryBytes)]
        let byteUnit = store.settings.byteUnitMode

        return HStack(spacing: 8) {
            sparkCard(
                title: L10n.text(.colCpu, lang: store.lang),
                value: Formatters.formatPercent(proc.cpuPercent),
                series: cpuSeries,
                maxScale: max(100, cpuSeries.max() ?? 100),
                accent: palette.cpuCyan,
                palette: palette
            )
            sparkCard(
                title: L10n.text(.colMemory, lang: store.lang),
                value: Formatters.formatBytes(proc.memoryBytes, unit: byteUnit),
                series: memSeries,
                maxScale: nil,
                accent: palette.memoryPurple,
                palette: palette
            )
        }
    }

    private func sparkCard(
        title: String,
        value: String,
        series: [Double],
        maxScale: Double?,
        accent: Color,
        palette: KernPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                KernStatusDot(color: accent, size: 5)
                Text(title)
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Text(value)
                    .font(KernFont.monoDigit(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }

            SparklineCanvas(
                values: series,
                minScale: 0,
                maxScale: maxScale,
                accentColor: accent,
                showCeilingHairline: false,
                leftFadeMask: true,
                lineWidth: 1.4
            )
            .frame(height: 32)
        }
        .padding(8)
        .kernCard(cornerRadius: 7, elevated: true)
    }

    // MARK: - Metadata & Open Files / Sockets

    private func metadataCard(_ proc: ProcessInfoItem, palette: KernPalette) -> some View {
        let lang = store.lang
        let detail = store.selectedProcessDetail
        let archText = proc.isTranslated ? "Rosetta 2 (x86_64)" : "Apple Silicon (arm64)"
        let cpuTimeText = String(format: "%.1fs (U: %.1fs / S: %.1fs)", proc.cpuUserSeconds + proc.cpuSystemSeconds, proc.cpuUserSeconds, proc.cpuSystemSeconds)
        let startStr = proc.startTime.map { Self.timeFormatter.string(from: $0) } ?? "--"
        let cmdline = detail?.cmdline ?? proc.cmdline

        return VStack(alignment: .leading, spacing: 7) {
            KernSectionHeader(L10n.text(.inspectorProcessDetails, lang: lang), dotColor: palette.cpuCyan)
            Divider().background(palette.subtleDivider)

            metaRow(label: "PID", value: "\(proc.pid)", palette: palette)
            HStack {
                Text(L10n.text(.inspectorParentPid, lang: lang))
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
                Spacer()
                Button {
                    if proc.ppid > 0 { store.jumpToProcess(pid: proc.ppid) }
                } label: {
                    Text("\(proc.ppid)")
                        .font(KernFont.monoDigit(size: 11, weight: .medium))
                        .foregroundStyle(proc.ppid > 0 ? palette.cpuCyan : palette.textPrimary)
                }
                .buttonStyle(.plain)
            }
            metaRow(label: L10n.text(.inspectorUser, lang: lang), value: "\(proc.username) (\(proc.uid))", palette: palette)
            metaRow(label: L10n.text(.aboutArchitecture, lang: lang), value: archText, palette: palette)
            metaRow(label: L10n.text(.inspectorNiceValue, lang: lang), value: "\(proc.nice)", palette: palette)
            metaRow(label: L10n.text(.badgeEfficiency, lang: lang), value: L10n.text(proc.isEfficiencyMode ? .commonYes : .commonNo, lang: lang), palette: palette)
            metaRow(label: L10n.text(.colThreads, lang: lang), value: "\(proc.threads)", palette: palette)
            metaRow(label: L10n.text(.colOpenFds, lang: lang), value: "\(detail?.totalOpenFds ?? proc.openFds)", palette: palette)
            metaRow(label: L10n.text(.inspectorCpuTime, lang: lang), value: cpuTimeText, palette: palette)
            metaRow(label: L10n.text(.inspectorStartTime, lang: lang), value: startStr, palette: palette)

            if let bundleId = proc.bundleId {
                metaRow(label: L10n.text(.inspectorBundleId, lang: lang), value: bundleId, palette: palette)
            }

            if let path = proc.executablePath {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(L10n.text(.inspectorExecutablePath, lang: lang))
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(palette.textMuted)
                        Spacer()
                        Button(L10n.text(.dialogCopy, lang: lang)) {
                            store.copyToPasteboard(path, toast: L10n.text(.dialogCopied, lang: lang))
                        }
                        .font(KernFont.metricLabel(size: 10))
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.cpuCyan)
                    }
                    Text(path)
                        .font(KernFont.monoCode(size: 10))
                        .foregroundStyle(palette.textSecondary)
                        .textSelection(.enabled)
                }
            }

            if let cmdline, !cmdline.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(L10n.text(.inspectorCommandLine, lang: lang))
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(palette.textMuted)
                        Spacer()
                        Button(L10n.text(.dialogCopy, lang: lang)) {
                            store.copyToPasteboard(cmdline, toast: L10n.text(.dialogCopied, lang: lang))
                        }
                        .font(KernFont.metricLabel(size: 10))
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.cpuCyan)
                    }
                    Text(cmdline)
                        .font(KernFont.monoCode(size: 10))
                        .foregroundStyle(palette.textSecondary)
                        .textSelection(.enabled)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.elevated))
                }
            }
        }
        .padding(10)
        .kernCard(cornerRadius: 8)
    }

    private func openDetailsSection(_ proc: ProcessInfoItem, palette: KernPalette) -> some View {
        let lang = store.lang
        let allItems = store.selectedProcessDetail?.openFiles ?? []
        let fileItems = allItems.filter { $0.kind != .socket }
        let socketItems = allItems.filter { $0.kind == .socket }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                tabPill(.files, "\(L10n.text(.inspectorOpenFiles, lang: lang)) (\(fileItems.count))", palette: palette)
                tabPill(.sockets, "\(L10n.text(.inspectorSockets, lang: lang)) (\(socketItems.count))", palette: palette)
                tabPill(.windows, "\(L10n.text(.inspectorOpenWindows, lang: lang)) (\(proc.windowTitles.count))", palette: palette)
            }

            switch activeTab {
            case .files:
                if fileItems.isEmpty {
                    emptyRowLabel(lang == .zhHans ? "无已读取的文件句柄" : "No file descriptors available", palette: palette)
                } else {
                    ForEach(fileItems.prefix(60)) { item in
                        HStack(spacing: 6) {
                            Text("\(item.fd)")
                                .font(KernFont.monoCode(size: 10))
                                .foregroundStyle(palette.textMuted)
                                .frame(width: 28, alignment: .trailing)
                            Text(item.path)
                                .font(KernFont.monoCode(size: 10))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                    }
                }
            case .sockets:
                if socketItems.isEmpty {
                    emptyRowLabel(lang == .zhHans ? "无活跃网络套接字" : "No sockets available", palette: palette)
                } else {
                    ForEach(socketItems.prefix(60)) { item in
                        HStack(spacing: 6) {
                            KernBadgePill(item.protocolName ?? "SOCK", style: .neutral, fontSize: 9)
                            Text(item.path)
                                .font(KernFont.monoCode(size: 10))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            if let state = item.state {
                                Text(state)
                                    .font(KernFont.badge(size: 9))
                                    .foregroundStyle(palette.networkEmerald)
                            }
                        }
                    }
                }
            case .windows:
                if proc.windowTitles.isEmpty {
                    emptyRowLabel(lang == .zhHans ? "无可见窗口" : "No visible windows", palette: palette)
                } else {
                    ForEach(proc.windowTitles, id: \.self) { title in
                        HStack(spacing: 6) {
                            Image(systemName: "macwindow")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.cpuCyan)
                            Text(title)
                                .font(KernFont.metricLabel(size: 11))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(10)
        .kernCard(cornerRadius: 8)
    }

    private func tabPill(_ tab: DetailTab, _ title: String, palette: KernPalette) -> some View {
        let selected = activeTab == tab
        return Button {
            activeTab = tab
        } label: {
            Text(title)
                .font(KernFont.badge(size: 10, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(selected ? palette.elevated : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(selected ? palette.cpuCyan.opacity(0.5) : palette.border.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func metaRow(label: String, value: String, palette: KernPalette) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textMuted)
            Spacer(minLength: 8)
            Text(value)
                .font(KernFont.monoDigit(size: 11, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func emptyRowLabel(_ text: String, palette: KernPalette) -> some View {
        Text(text)
            .font(KernFont.metricLabel(size: 11))
            .foregroundStyle(palette.textMuted)
            .padding(.vertical, 6)
    }

    private func exitedProcessView(palette: KernPalette) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 24))
                .foregroundStyle(palette.textMuted)
            Text(store.lang == .zhHans ? "进程已退出 (PID \(pid))" : "Process exited (PID \(pid))")
                .font(KernFont.cardTitle(size: 13))
                .foregroundStyle(palette.textSecondary)
            Button(store.lang == .zhHans ? "返回本机配置" : "Back to Host Specs") {
                store.selectedProcessPids.removeAll()
                store.primarySelectedPid = nil
                store.selectedProcessDetail = nil
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct FlowActionRow<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) {
                content()
                Spacer(minLength: 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) {
                    content()
                }
            }
        }
    }
}
