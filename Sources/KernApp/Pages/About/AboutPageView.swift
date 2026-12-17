import AppKit
import KernCore
import KernViewLogic
import SwiftUI

public struct AboutPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride
    @State private var dataFolderURL: URL = HistoryStore.defaultDatabaseURL.deletingLastPathComponent()

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let specs = store.snapshot?.hostSpecs ?? store.hostSpecsCollector.collect()

        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 14) {
                heroCard(specs: specs, palette: palette, lang: lang)
                hostSummaryCard(specs: specs, palette: palette, lang: lang)
                privacyCard(palette: palette, lang: lang)
                licenseCard(palette: palette, lang: lang)
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(palette.chromeBackground)
        .task {
            if let db = store.historyDatabase {
                dataFolderURL = await db.databaseURL.deletingLastPathComponent()
            }
        }
    }

    // MARK: - Hero Card

    private func heroCard(specs: HostSpecs, palette: KernPalette, lang: AppLanguage) -> some View {
        let buildNumber = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
        let versionString = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? AppStore.appVersion
        let dataFolder = dataFolderURL

        return VStack(spacing: 12) {
            KernLogoView(size: 84, paddedForDock: false)

            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Text("HogWatch")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    KernBadgePill("v\(versionString) (\(buildNumber))", style: .tinted(palette.cpuCyan), fontSize: 10.5)
                    KernBadgePill(specs.architecture, style: .neutral, fontSize: 10.5)
                }

                Text(L10n.text(.aboutTagline, lang: lang))
                    .font(KernFont.metricLabel(size: 12.5))
                    .foregroundStyle(palette.textSecondary)
            }

            HStack(spacing: 10) {
                Button {
                    store.shortcutsDialogPresented = true
                } label: {
                    Label(lang == .zhHans ? "快捷键一览" : "Keyboard Shortcuts", systemImage: "keyboard")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    NSWorkspace.shared.open(dataFolder)
                } label: {
                    Label(lang == .zhHans ? "打开数据目录" : "Open Data Folder", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.copyDiagnosticsSummary()
                } label: {
                    Label(L10n.text(.aboutCopyDiagnostics, lang: lang), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .kernCard(cornerRadius: 10, padding: 20)
    }

    // MARK: - Host Summary Card

    private func hostSummaryCard(specs: HostSpecs, palette: KernPalette, lang: AppLanguage) -> some View {
        let memType = store.hostMemoryType.map { " \($0)" } ?? ""
        let memText = Formatters.formatBytes(specs.totalMemoryBytes, unit: store.settings.byteUnitMode) + memType
        let uptimeText = store.snapshot.map { Formatters.formatUptime($0.uptimeSeconds, lang: lang) } ?? "—"

        return VStack(alignment: .leading, spacing: 10) {
            KernSectionHeader(L10n.text(.aboutHostOverview, lang: lang), dotColor: palette.cpuCyan)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                specRow(lang == .zhHans ? "主机型号" : "Model", "\(specs.modelName) (\(specs.modelIdentifier))", palette: palette)
                specRow(lang == .zhHans ? "处理器芯片" : "Chip", "\(specs.chipName) · \(specs.pCoreCount)P + \(specs.eCoreCount)E", palette: palette)
                specRow(lang == .zhHans ? "统一内存" : "Memory", memText, palette: palette)
                specRow(lang == .zhHans ? "操作系统" : "macOS", "\(specs.osName) \(specs.osVersion) (\(specs.osBuild))", palette: palette)
                specRow(L10n.text(.aboutArchitecture, lang: lang), specs.architecture, palette: palette)
                specRow(L10n.text(.statusUptimePrefix, lang: lang), uptimeText, palette: palette)
            }
        }
        .kernCard(cornerRadius: 10, padding: 16)
    }

    private func specRow(_ label: String, _ value: String, palette: KernPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(KernFont.metricLabel(size: 10.5))
                .foregroundStyle(palette.textMuted)
            Text(value)
                .font(KernFont.tableCell(size: 12, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.subtleDivider, lineWidth: 1))
    }

    // MARK: - Privacy & License Cards

    private func privacyCard(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            KernSectionHeader(lang == .zhHans ? "隐私与本地优先设计" : "Privacy & Local-First Guarantee", dotColor: palette.networkEmerald)

            Text(lang == .zhHans
                 ? "HogWatch 零遥测、零云端上报、零外部网络请求。所有实时采样与 30 天历史记录均仅保存在本机 ~/Library/Application Support/HogWatch 目录中。AI 访问 (MCP) 默认关闭，启用后也仅在本地 Unix Socket 提供严格脱敏的只读汇总数据。"
                 : "HogWatch collects zero telemetry and makes zero outbound network requests. All live metrics and 30-day history remain exclusively in ~/Library/Application Support/HogWatch. Local AI MCP access is strictly opt-in, read-only, and redacts sensitive process and host details.")
                .font(KernFont.metricLabel(size: 11.5))
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .kernCard(cornerRadius: 10, padding: 16)
    }

    private func licenseCard(palette: KernPalette, lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            KernSectionHeader(L10n.text(.aboutLicense, lang: lang), dotColor: palette.memoryPurple) {
                KernBadgePill("AGPL-3.0", style: .outline(palette.memoryPurple), fontSize: 10)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(lang == .zhHans
                     ? "原生 macOS SwiftUI + IOKit / libproc / Mach 实时系统监控与诊断工作台"
                     : "Native macOS SwiftUI + IOKit / libproc / Mach real-time system monitor and diagnostic workbench")
                    .font(KernFont.tableCell(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text("Copyright © 2026 HogWatch · GNU AGPL-3.0 License")
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.textMuted)
                Text(lang == .zhHans
                     ? "灵感参考开源系统监视器社区（含 Ray-lea/Argus 等），遵循 GNU AGPL-3.0 开源发布；HogWatch 品牌与图标保留商标权利。"
                     : "Inspired by open-source system monitor projects (including Ray-lea/Argus), released under GNU AGPL-3.0; HogWatch name and icon remain reserved trademarks.")
                    .font(KernFont.metricLabel(size: 10.5))
                    .foregroundStyle(palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .kernCard(cornerRadius: 10, padding: 16)
    }
}
