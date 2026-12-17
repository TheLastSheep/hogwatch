import AppKit
import KernCore
import KernViewLogic
import SwiftUI

struct HostSpecsPanelView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    let snapshot: SystemSnapshot?
    let hostSpecs: HostSpecs
    let memoryType: String?
    let lang: AppLanguage
    let byteUnit: ByteUnitMode
    let onHidePanel: () -> Void
    let onCopySpecs: (String) -> Void

    @State private var tipsExpanded = true
    @State private var copiedRecently = false

    var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)

        VStack(alignment: .leading, spacing: 10) {
            headerRow(palette: palette)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    tipsBox(palette: palette)
                    processorCard(palette: palette)
                    memoryCard(palette: palette)
                    storageCards(palette: palette)
                    networkCards(palette: palette)
                    gpuCards(palette: palette)
                    batteryCard(palette: palette)
                }
                .padding(.bottom, 4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .kernCard(cornerRadius: 8)
    }

    // MARK: - Header & Tips

    private func headerRow(palette: KernPalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.textSecondary)

            Text(L10n.text(.inspectorHostSpecs, lang: lang))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            Spacer(minLength: 4)

            Button {
                let text = formattedHostSummary()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copiedRecently = true
                onCopySpecs(text)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    copiedRecently = false
                }
            } label: {
                Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(copiedRecently ? palette.networkEmerald : palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(palette.elevated.opacity(0.6))
                    )
            }
            .buttonStyle(.plain)
            .help(L10n.text(.dialogCopy, lang: lang))

            Button(action: onHidePanel) {
                Image(systemName: "eye")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(palette.elevated.opacity(0.6))
                    )
            }
            .buttonStyle(.plain)
            .help(L10n.text(.toggleInspector, lang: lang))
        }
    }

    private func tipsBox(palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    tipsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "lightbulb")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.cpuCyan)
                    Text(L10n.text(.inspectorOperationTips, lang: lang))
                        .font(KernFont.cardTitle(size: 12))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Image(systemName: tipsExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.textMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if tipsExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    tipRow(
                        icon: "cursorarrow.click",
                        text: L10n.text(.inspectorTipSelectProcess, lang: lang),
                        palette: palette
                    )
                    tipRow(
                        icon: "sidebar.right",
                        text: L10n.text(.inspectorTipTogglePanel, lang: lang),
                        palette: palette
                    )
                }
                .transition(.opacity)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.elevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }

    private func tipRow(icon: String, text: String, palette: KernPalette) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(palette.cpuCyan.opacity(0.85))
                .frame(width: 14, alignment: .center)
                .padding(.top, 1)
            Text(text)
                .font(KernFont.metricLabel(size: 11.5))
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Hardware Summary Cards

    private func processorCard(palette: KernPalette) -> some View {
        let pCount = hostSpecs.pCoreCount
        let eCount = hostSpecs.eCoreCount
        let coreDetail: String = {
            if pCount > 0 || eCount > 0 {
                if lang == .zhHans {
                    return "\(hostSpecs.physicalCores) 核 (\(pCount) 性能核 + \(eCount) 能效核) · \(hostSpecs.logicalCores) 线程 · \(hostSpecs.architecture)"
                }
                return "\(hostSpecs.physicalCores) Cores (\(pCount)P + \(eCount)E) · \(hostSpecs.logicalCores) Threads · \(hostSpecs.architecture)"
            }
            return "\(hostSpecs.physicalCores) Cores · \(hostSpecs.logicalCores) Threads · \(hostSpecs.architecture)"
        }()

        return specCard(
            icon: "cpu",
            accent: palette.cpuCyan,
            label: L10n.text(.inspectorCpuLabel, lang: lang),
            title: hostSpecs.chipName,
            subtitle: coreDetail,
            palette: palette
        )
    }

    private func memoryCard(palette: KernPalette) -> some View {
        let total = hostSpecs.totalMemoryBytes > 0
            ? hostSpecs.totalMemoryBytes
            : (snapshot?.memory.totalBytes ?? 0)
        let memLabel = memoryType ?? (lang == .zhHans ? "统一内存" : "Unified Memory")
        let title = "\(Formatters.formatBytes(total, unit: byteUnit)) \(memLabel)"
        let pressure = snapshot.map { L10n.memoryPressure($0.memory.pressureLevel, lang: lang) } ?? "--"
        let osString = hostSpecs.osVersion.isEmpty ? hostSpecs.osName : "\(hostSpecs.osName) \(hostSpecs.osVersion)"
        let subtitle = "\(hostSpecs.modelName) · \(osString) · \(L10n.text(.perfMemPressure, lang: lang)): \(pressure)"

        return specCard(
            icon: "memorychip",
            accent: palette.memoryPurple,
            label: L10n.text(.inspectorMemoryLabel, lang: lang),
            title: title,
            subtitle: subtitle,
            palette: palette
        )
    }

    @ViewBuilder
    private func storageCards(palette: KernPalette) -> some View {
        let disks = snapshot?.disks ?? []
        ForEach(disks) { disk in
            let cap = Formatters.formatBytes(disk.capacityBytes, unit: byteUnit)
            let volumesText = disk.volumes.map(\.name).prefix(2).joined(separator: ", ")
            let detailParts = [cap, disk.mediaType, volumesText].filter { !$0.isEmpty }
            specCard(
                icon: "internaldrive",
                accent: palette.diskAmber,
                label: L10n.text(.inspectorStorageLabel, lang: lang),
                title: disk.model,
                subtitle: detailParts.joined(separator: " · "),
                palette: palette
            )
        }
    }

    @ViewBuilder
    private func networkCards(palette: KernPalette) -> some View {
        let nonLoopback = (snapshot?.networks ?? []).filter {
            $0.bsdName != "lo0" && $0.interfaceType.lowercased() != "loopback"
        }
        let preferred = nonLoopback.filter { $0.isPrimary || ($0.isUp && !$0.ipv4Addresses.isEmpty) }
        let displayed = preferred.isEmpty ? Array(nonLoopback.prefix(1)) : Array(preferred.prefix(2))
        ForEach(displayed) { iface in
            let icon = iface.interfaceType.localizedCaseInsensitiveContains("wi-fi") ? "wifi" : "network"
            let status = iface.isUp ? L10n.text(.perfNetUp, lang: lang) : L10n.text(.perfNetDown, lang: lang)
            let speedPart = iface.linkSpeedMbps.map { "\($0) Mbps" }
            let ipPart = iface.ipv4Addresses.first
            let detail = [iface.interfaceType, status, speedPart, ipPart].compactMap { $0 }.joined(separator: " · ")

            specCard(
                icon: icon,
                accent: palette.networkEmerald,
                label: iface.interfaceType,
                title: iface.displayName,
                subtitle: detail,
                palette: palette
            )
        }
    }

    @ViewBuilder
    private func gpuCards(palette: KernPalette) -> some View {
        let gpus = snapshot?.gpus ?? []
        ForEach(gpus) { gpu in
            let corePart = gpu.coreCount.map { lang == .zhHans ? "\($0) 核" : "\($0) Cores" }
            let archPart = gpu.isIntegrated ? L10n.text(.perfGpuIntegrated, lang: lang) : gpu.vendor
            let detail = [corePart, gpu.metalFamily, archPart].compactMap { $0 }.joined(separator: " · ")

            specCard(
                icon: "sparkles.rectangle.stack",
                accent: palette.gpuRose,
                label: "GPU",
                title: gpu.name,
                subtitle: detail,
                palette: palette
            )
        }
    }

    @ViewBuilder
    private func batteryCard(palette: KernPalette) -> some View {
        if let battery = snapshot?.battery, battery.isPresent {
            let stateText: String = {
                if battery.isCharging { return L10n.text(.perfBatteryCharging, lang: lang) }
                if battery.isFullyCharged { return L10n.text(.perfBatteryFull, lang: lang) }
                if battery.isPluggedIn { return L10n.text(.perfBatteryPluggedIn, lang: lang) }
                return L10n.text(.perfBatteryOnBattery, lang: lang)
            }()
            let title = "\(Formatters.formatPercent(battery.chargePercent)) · \(stateText)"
            let healthPart = battery.healthPercent.map { "\(L10n.text(.perfBatteryHealth, lang: lang)) \(Int($0.rounded()))%" }
            let cyclePart = battery.cycleCount.map { "\(L10n.text(.perfBatteryCycles, lang: lang)) \($0)" }
            let subtitle = [healthPart, cyclePart, battery.condition].compactMap { $0 }.joined(separator: " · ")

            specCard(
                icon: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent",
                accent: palette.batteryLime,
                label: L10n.text(.perfBatteryTitle, lang: lang),
                title: title,
                subtitle: subtitle,
                palette: palette
            )
        }
    }

    private func specCard(
        icon: String,
        accent: Color,
        label: String,
        title: String,
        subtitle: String,
        palette: KernPalette
    ) -> some View {
        HStack(alignment: .center, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(accent.opacity(palette.isDark ? 0.14 : 0.12))
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(accent.opacity(palette.isDark ? 0.28 : 0.22), lineWidth: 1)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(accent)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
                Text(title)
                    .font(KernFont.monoDigit(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .kernCard(cornerRadius: 8)
    }

    private func formattedHostSummary() -> String {
        var lines: [String] = [
            "\(hostSpecs.modelName) (\(hostSpecs.modelIdentifier))",
            "OS: \(hostSpecs.osName) \(hostSpecs.osVersion) (\(hostSpecs.osBuild))",
            "CPU: \(hostSpecs.chipName) — \(hostSpecs.physicalCores)C (\(hostSpecs.pCoreCount)P + \(hostSpecs.eCoreCount)E) / \(hostSpecs.logicalCores)T (\(hostSpecs.architecture))",
            "Memory: \(Formatters.formatBytes(hostSpecs.totalMemoryBytes, unit: byteUnit))"
        ]
        if let disks = snapshot?.disks {
            for d in disks {
                lines.append("Storage [\(d.bsdName)]: \(d.model) (\(Formatters.formatBytes(d.capacityBytes, unit: byteUnit)), \(d.mediaType))")
            }
        }
        if let gpus = snapshot?.gpus {
            for g in gpus {
                lines.append("GPU: \(g.name) (\(g.coreCount.map { "\($0) cores" } ?? g.vendor))")
            }
        }
        return lines.joined(separator: "\n")
    }
}
