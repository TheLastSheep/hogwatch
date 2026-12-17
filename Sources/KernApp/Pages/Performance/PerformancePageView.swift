import KernCore
import KernViewLogic
import SwiftUI

public struct PerformancePageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    @State private var railWidth: CGFloat = 248
    @State private var selectedGpuIndex: Int = 0

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let entries = buildDeviceEntries(palette: palette)

        GeometryReader { geo in
            let isNarrow = geo.size.width < 780

            if isNarrow {
                VStack(spacing: 0) {
                    compactDeviceBar(entries: entries, palette: palette)
                    detailPane(palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(palette.chromeBackground)
            } else {
                HStack(spacing: 0) {
                    DeviceRailView(store: store, entries: entries)
                        .frame(width: min(max(railWidth, 210), 320))

                    railResizeHandle

                    detailPane(palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(palette.chromeBackground)
            }
        }
    }

    // MARK: - Narrow Window Selector

    private func compactDeviceBar(entries: [PerformanceDeviceEntry], palette: KernPalette) -> some View {
        let visible = entries.filter { !$0.isHidden }
        let items = visible.isEmpty ? entries : visible

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items) { entry in
                    let isSelected = store.selectedPerformanceDevice == entry.selection
                    Button {
                        store.selectedPerformanceDevice = entry.selection
                    } label: {
                        HStack(spacing: 6) {
                            KernStatusDot(color: entry.accentColor, size: 6)
                            Text(entry.title)
                                .font(KernFont.cardTitle(size: 11.5))
                                .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            Text(entry.readout)
                                .font(KernFont.monoDigit(size: 11, weight: .semibold))
                                .foregroundStyle(entry.accentColor)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? palette.rowSelected : palette.elevated)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isSelected ? entry.accentColor.opacity(0.6) : palette.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(palette.surfaceCard)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.border).frame(height: 1)
        }
    }

    private var railResizeHandle: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 5)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        railWidth = min(max(railWidth + value.translation.width, 210), 320)
                    }
            )
    }

    // MARK: - Active Device Detail Pane

    @ViewBuilder
    private func detailPane(palette: KernPalette) -> some View {
        let snap = store.snapshot
        let lang = store.lang
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode
        let fahrenheit = store.settings.temperatureFahrenheit

        switch store.selectedPerformanceDevice {
        case .cpu:
            CpuPerformanceView(
                cpu: snap?.cpu ?? .empty,
                hostSpecs: snap?.hostSpecs ?? store.hostSpecsCollector.collect(),
                thermals: snap?.thermals ?? [],
                cpuHistory: store.cpuHistory,
                kernelHistory: store.kernelCpuHistory,
                coreHistories: store.perCoreHistory,
                processCount: snap?.processes.count ?? 0,
                threadCount: snap?.totalThreads ?? 0,
                openFdCount: snap?.totalOpenFds ?? 0,
                uptimeSeconds: snap?.uptimeSeconds ?? 0,
                showKernelOverlay: store.settings.showKernelCpuOverlay,
                fahrenheit: fahrenheit,
                lang: lang,
                onToggleKernelOverlay: { enabled in
                    store.updateSettings { $0.showKernelCpuOverlay = enabled }
                }
            )

        case .memory:
            MemoryPerformanceView(
                memory: snap?.memory ?? .empty,
                hostSpecs: snap?.hostSpecs ?? store.hostSpecsCollector.collect(),
                memoryHistory: store.memoryHistory,
                memoryType: store.hostMemoryType,
                byteUnit: byteUnit,
                lang: lang
            )

        case .disk(let bsdName):
            if let disk = snap?.disks.first(where: { $0.bsdName == bsdName }) ?? snap?.disks.first {
                DiskPerformanceView(
                    disk: disk,
                    readHistory: store.perDiskReadHistory[disk.bsdName] ?? store.diskReadHistory,
                    writeHistory: store.perDiskWriteHistory[disk.bsdName] ?? store.diskWriteHistory,
                    byteUnit: byteUnit,
                    fahrenheit: fahrenheit,
                    lang: lang,
                    onRefreshSmart: {
                        Task {
                            await store.sampleNowAndIngest()
                            store.showToast(lang == .zhHans ? "磁盘遥测已刷新" : "Disk telemetry refreshed")
                        }
                    }
                )
            } else {
                emptyDeviceState(L10n.text(.perfDiskTitle, lang: lang), palette: palette)
            }

        case .network(let bsdName):
            if let iface = snap?.networks.first(where: { $0.bsdName == bsdName }) ?? snap?.networks.first {
                NetworkPerformanceView(
                    interface: iface,
                    rxHistory: store.perNetRxHistory[iface.bsdName] ?? store.netRxHistory,
                    txHistory: store.perNetTxHistory[iface.bsdName] ?? store.netTxHistory,
                    byteUnit: byteUnit,
                    netUnit: netUnit,
                    lang: lang
                )
            } else {
                emptyDeviceState(L10n.text(.perfNetTitle, lang: lang), palette: palette)
            }

        case .gpu:
            let gpus = snap?.gpus ?? []
            if !gpus.isEmpty {
                let idx = min(selectedGpuIndex, gpus.count - 1)
                VStack(spacing: 0) {
                    if gpus.count > 1 {
                        gpuPickerBar(gpus: gpus, selectedIndex: idx, palette: palette)
                    }
                    GpuPerformanceView(
                        gpu: gpus[idx],
                        gpuHistory: store.gpuHistory,
                        byteUnit: byteUnit,
                        fahrenheit: fahrenheit,
                        lang: lang
                    )
                }
            } else {
                emptyDeviceState(L10n.text(.perfGpuTitle, lang: lang), palette: palette)
            }

        case .battery:
            BatteryPerformanceView(
                battery: snap?.battery,
                cpuPackageWatts: snap?.cpu.packageWatts,
                batteryHistory: store.batteryHistory,
                powerHistory: store.batteryPowerHistory,
                fahrenheit: fahrenheit,
                lang: lang
            )
        }
    }

    private func gpuPickerBar(gpus: [GpuSnapshot], selectedIndex: Int, palette: KernPalette) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(gpus.enumerated()), id: \.offset) { idx, gpu in
                Button {
                    selectedGpuIndex = idx
                } label: {
                    Text(gpu.name)
                        .font(KernFont.badge(size: 11, weight: selectedIndex == idx ? .semibold : .medium))
                        .foregroundStyle(selectedIndex == idx ? palette.textPrimary : palette.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selectedIndex == idx ? palette.rowSelected : palette.elevated))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func emptyDeviceState(_ title: String, palette: KernPalette) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(KernFont.cardTitle(size: 14))
                .foregroundStyle(palette.textSecondary)
            Text(store.lang == .zhHans ? "暂无硬件遥测数据" : "No telemetry available")
                .font(KernFont.metricLabel(size: 12))
                .foregroundStyle(palette.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.chromeBackground)
    }

    // MARK: - Device List Builder

    private func buildDeviceEntries(palette: KernPalette) -> [PerformanceDeviceEntry] {
        let snap = store.snapshot
        let lang = store.lang
        let byteUnit = store.settings.byteUnitMode
        let netUnit = store.settings.netRateUnitMode
        let hidden = Set(store.settings.hiddenDevices)
        let order = store.settings.deviceOrder

        var list: [PerformanceDeviceEntry] = []

        // CPU
        let cpu = snap?.cpu ?? .empty
        let cpuSub = [
            cpu.frequencyGHz.map { Formatters.formatCpuSpeed($0, estimated: cpu.isFrequencyEstimated) },
            cpu.packageWatts.map { Formatters.formatWatts($0) }
        ].compactMap { $0 }.joined(separator: " · ")
        list.append(PerformanceDeviceEntry(
            selection: .cpu,
            title: "CPU",
            subtitle: cpuSub.isEmpty ? (snap?.hostSpecs.chipName ?? "Apple Silicon") : cpuSub,
            readout: Formatters.formatPercent(cpu.totalPercent),
            accentColor: palette.cpuCyan,
            history: store.cpuHistory.isEmpty ? [cpu.totalPercent] : store.cpuHistory,
            secondaryHistory: store.settings.showKernelCpuOverlay ? store.kernelCpuHistory : nil,
            maxScale: 100,
            isHidden: hidden.contains("cpu")
        ))

        // Memory
        let mem = snap?.memory ?? .empty
        let usedStr = Formatters.formatBytes(mem.usedBytes, unit: byteUnit)
        let totalStr = Formatters.formatBytes(mem.totalBytes, unit: byteUnit)
        list.append(PerformanceDeviceEntry(
            selection: .memory,
            title: L10n.text(.perfMemTitle, lang: lang),
            subtitle: "\(usedStr) / \(totalStr)",
            readout: Formatters.formatPercent(mem.usedPercent),
            accentColor: palette.memoryPurple,
            history: store.memoryHistory.isEmpty ? [mem.usedPercent] : store.memoryHistory,
            secondaryHistory: nil,
            maxScale: 100,
            isHidden: hidden.contains("memory")
        ))

        // Disks
        for disk in snap?.disks ?? [] {
            let rHist = store.perDiskReadHistory[disk.bsdName] ?? [Double(disk.readBytesPerSec)]
            let wHist = store.perDiskWriteHistory[disk.bsdName] ?? [Double(disk.writeBytesPerSec)]
            let totalRate = Double(disk.readBytesPerSec &+ disk.writeBytesPerSec)
            let peak = max(rHist.max() ?? 0, wHist.max() ?? 0, totalRate)
            let volName = disk.volumes.first?.name ?? disk.model
            list.append(PerformanceDeviceEntry(
                selection: .disk(disk.bsdName),
                title: "\(volName) (\(disk.bsdName))",
                subtitle: "\(Formatters.formatBytes(disk.capacityBytes, unit: byteUnit)) · \(disk.mediaType)",
                readout: Formatters.formatByteRate(totalRate, unit: byteUnit),
                accentColor: palette.diskAmber,
                history: rHist,
                secondaryHistory: wHist,
                maxScale: Formatters.rateCeiling(for: peak, unit: byteUnit),
                isHidden: hidden.contains("disk:\(disk.bsdName)")
            ))
        }

        let allNets = snap?.networks ?? []
        let primaryNets = allNets.filter { !Self.isVirtualOrSecondaryInterface($0) }
        let secondaryNets = allNets.filter { Self.isVirtualOrSecondaryInterface($0) }

        // Primary / Physical Networks
        for net in primaryNets {
            list.append(makeNetworkEntry(net, byteUnit: byteUnit, netUnit: netUnit, hidden: hidden, palette: palette))
        }

        // GPU
        if let gpu = snap?.gpus.first {
            list.append(PerformanceDeviceEntry(
                selection: .gpu,
                title: "GPU",
                subtitle: gpu.name,
                readout: Formatters.formatPercent(gpu.utilizationPercent),
                accentColor: palette.gpuRose,
                history: store.gpuHistory.isEmpty ? [gpu.utilizationPercent] : store.gpuHistory,
                secondaryHistory: nil,
                maxScale: 100,
                isHidden: hidden.contains("gpu")
            ))
        }

        // Battery
        if let bat = snap?.battery, bat.isPresent {
            let stateText = bat.isCharging ? L10n.text(.perfBatteryCharging, lang: lang) : (bat.isPluggedIn ? L10n.text(.perfBatteryPluggedIn, lang: lang) : L10n.text(.perfBatteryOnBattery, lang: lang))
            list.append(PerformanceDeviceEntry(
                selection: .battery,
                title: L10n.text(.perfBatteryTitle, lang: lang),
                subtitle: stateText,
                readout: Formatters.formatPercent(bat.chargePercent),
                accentColor: palette.batteryLime,
                history: store.batteryHistory.isEmpty ? [bat.chargePercent] : store.batteryHistory,
                secondaryHistory: nil,
                maxScale: 100,
                isHidden: hidden.contains("battery")
            ))
        }

        // Virtual / Tunnel / Loopback Networks
        for net in secondaryNets {
            list.append(makeNetworkEntry(net, byteUnit: byteUnit, netUnit: netUnit, hidden: hidden, palette: palette))
        }

        if !order.isEmpty {
            let indexMap = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
            let indexed = list.enumerated().map { (offset: $0.offset, entry: $0.element) }
            return indexed.sorted { lhs, rhs in
                let li = indexMap[lhs.entry.storageKey] ?? Int.max
                let ri = indexMap[rhs.entry.storageKey] ?? Int.max
                if li != ri { return li < ri }
                return lhs.offset < rhs.offset
            }.map(\.entry)
        }

        return list
    }

    private func makeNetworkEntry(
        _ net: NetworkInterfaceSnapshot,
        byteUnit: ByteUnitMode,
        netUnit: NetRateUnitMode,
        hidden: Set<String>,
        palette: KernPalette
    ) -> PerformanceDeviceEntry {
        let rxHist = store.perNetRxHistory[net.bsdName] ?? [Double(net.rxBytesPerSec)]
        let txHist = store.perNetTxHistory[net.bsdName] ?? [Double(net.txBytesPerSec)]
        let totalRate = Double(net.rxBytesPerSec &+ net.txBytesPerSec)
        let peak = max(rxHist.max() ?? 0, txHist.max() ?? 0, totalRate)
        let ipOrType = net.ipv4Addresses.first ?? net.interfaceType
        return PerformanceDeviceEntry(
            selection: .network(net.bsdName),
            title: net.displayName,
            subtitle: "\(net.bsdName) · \(ipOrType)",
            readout: Formatters.formatNetworkRate(totalRate, byteUnit: byteUnit, netUnit: netUnit),
            accentColor: palette.networkEmerald,
            history: rxHist,
            secondaryHistory: txHist,
            maxScale: Formatters.rateCeiling(for: peak, unit: byteUnit),
            isHidden: hidden.contains("net:\(net.bsdName)")
        )
    }

    private static func isVirtualOrSecondaryInterface(_ net: NetworkInterfaceSnapshot) -> Bool {
        if net.isPrimary { return false }
        if !net.isUp { return true }
        let name = net.bsdName.lowercased()
        let type = net.interfaceType.lowercased()
        if name == "lo0" || type.contains("loopback") { return true }
        if name.hasPrefix("utun") || name.hasPrefix("awdl") || name.hasPrefix("llw") || name.hasPrefix("ap") || name.hasPrefix("bridge") {
            return true
        }
        return false
    }
}
