import AppKit
import KernCore
import KernViewLogic
import SwiftUI

struct KernSwitchToggleStyle: ToggleStyle {
    let palette: KernPalette
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let trackW: CGFloat = compact ? 28 : 34
        let trackH: CGFloat = compact ? 16 : 19
        let knobSize: CGFloat = compact ? 12 : 15

        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(configuration.isOn ? palette.cpuCyan : palette.elevated)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(configuration.isOn ? palette.cpuCyan : palette.border, lineWidth: 1)
                    )
                    .frame(width: trackW, height: trackH)

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.25), radius: 1.5, y: 0.5)
                    .frame(width: knobSize, height: knobSize)
                    .padding(2)
            }
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeInOut(duration: 0.14), value: configuration.isOn)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsAppearanceCard: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    var body: some View {
        let lang = store.lang
        VStack(alignment: .leading, spacing: 12) {
            KernSectionHeader(L10n.text(.settingsSectionAppearance, lang: lang), dotColor: palette.cpuCyan)

            VStack(spacing: 10) {
                settingPickerRow(L10n.text(.settingsLanguage, lang: lang)) {
                    Picker("", selection: binding(\.language)) {
                        Text("简体中文").tag(AppLanguage.zhHans)
                        Text("English").tag(AppLanguage.en)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }

                Divider().overlay(palette.subtleDivider)

                settingPickerRow(L10n.text(.settingsThemeMode, lang: lang)) {
                    Picker("", selection: binding(\.themeMode)) {
                        ForEach(AppThemeMode.allCases, id: \.self) { mode in
                            Text(L10n.themeMode(mode, lang: lang)).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }

                Divider().overlay(palette.subtleDivider)

                settingPickerRow(L10n.text(.settingsNavPosition, lang: lang)) {
                    Picker("", selection: binding(\.navPosition)) {
                        ForEach(NavPosition.allCases, id: \.self) { pos in
                            Text(L10n.navPosition(pos, lang: lang)).tag(pos)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }

                Divider().overlay(palette.subtleDivider)

                settingPickerRow(L10n.text(.settingsOverviewMode, lang: lang)) {
                    Picker("", selection: binding(\.overviewStripMode)) {
                        ForEach(OverviewStripMode.allCases, id: \.self) { mode in
                            Text(L10n.overviewStripMode(mode, lang: lang)).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 255)
                }

                Divider().overlay(palette.subtleDivider)

                SettingsThemeStyleGallery(store: store, palette: palette)
            }
            .kernCard(cornerRadius: 8, padding: 14)
        }
    }

    private func settingPickerRow<Content: View>(_ title: String, @ViewBuilder control: () -> Content) -> some View {
        HStack {
            Text(title)
                .font(KernFont.tableCell(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            control()
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { val in store.updateSettings { $0[keyPath: keyPath] = val } }
        )
    }
}

struct SettingsSamplingAndUnitsCard: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    var body: some View {
        let lang = store.lang
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                KernSectionHeader(L10n.text(.settingsSectionSampling, lang: lang), dotColor: palette.networkEmerald)

                VStack(spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang == .zhHans ? "前台刷新间隔" : "Foreground Refresh Interval")
                                .font(KernFont.tableCell(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text(lang == .zhHans ? "主窗口可见时的硬件与进程采样频率" : "Sampling cadence while main window is active")
                                .font(KernFont.metricLabel(size: 11))
                                .foregroundStyle(palette.textMuted)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.sampleIntervalSeconds },
                            set: { store.setSampleInterval($0) }
                        )) {
                            Text("0.5s").tag(0.5)
                            Text("1.0s").tag(1.0)
                            Text("2.0s").tag(2.0)
                            Text("5.0s").tag(5.0)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }

                    Divider().overlay(palette.subtleDivider)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang == .zhHans ? "后台静默间隔" : "Background Refresh Interval")
                                .font(KernFont.tableCell(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text(lang == .zhHans ? "窗口最小化或仅留菜单栏图标时的节流间隔" : "Throttled cadence when minimized to menu bar")
                                .font(KernFont.metricLabel(size: 11))
                                .foregroundStyle(palette.textMuted)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.backgroundSampleIntervalSeconds },
                            set: { v in store.updateSettings { $0.backgroundSampleIntervalSeconds = v } }
                        )) {
                            Text("2s").tag(2.0)
                            Text("5s").tag(5.0)
                            Text("10s").tag(10.0)
                            Text("30s").tag(30.0)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }

                    Divider().overlay(palette.subtleDivider)

                    toggleRow(L10n.text(.settingsConfirmKill, lang: lang), isOn: boolBinding(\.confirmProcessTermination))
                    Divider().overlay(palette.subtleDivider)
                    toggleRow(L10n.text(.settingsCompactRows, lang: lang), isOn: boolBinding(\.compactProcessRows))
                    Divider().overlay(palette.subtleDivider)
                    toggleRow(L10n.text(.settingsShowKernelOverlay, lang: lang), isOn: boolBinding(\.showKernelCpuOverlay))
                    Divider().overlay(palette.subtleDivider)
                    toggleRow(L10n.text(.settingsLaunchAtLogin, lang: lang), isOn: boolBinding(\.launchAtLogin))
                }
                .kernCard(cornerRadius: 8, padding: 14)
            }

            VStack(alignment: .leading, spacing: 12) {
                KernSectionHeader(L10n.text(.settingsSectionUnits, lang: lang), dotColor: palette.memoryPurple)

                VStack(spacing: 10) {
                    HStack {
                        Text(L10n.text(.settingsByteUnit, lang: lang))
                            .font(KernFont.tableCell(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.byteUnitMode },
                            set: { v in store.updateSettings { $0.byteUnitMode = v } }
                        )) {
                            ForEach(ByteUnitMode.allCases, id: \.self) { mode in
                                Text(L10n.byteUnit(mode, lang: lang)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 220)
                    }

                    Divider().overlay(palette.subtleDivider)

                    HStack {
                        Text(L10n.text(.settingsNetRateUnit, lang: lang))
                            .font(KernFont.tableCell(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.netRateUnitMode },
                            set: { v in store.updateSettings { $0.netRateUnitMode = v } }
                        )) {
                            ForEach(NetRateUnitMode.allCases, id: \.self) { mode in
                                Text(L10n.netRateUnit(mode, lang: lang)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                    }

                    Divider().overlay(palette.subtleDivider)

                    HStack {
                        Text(L10n.text(.settingsTempUnit, lang: lang))
                            .font(KernFont.tableCell(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.settings.temperatureFahrenheit },
                            set: { v in store.updateSettings { $0.temperatureFahrenheit = v } }
                        )) {
                            Text(L10n.text(.settingsTempCelsius, lang: lang)).tag(false)
                            Text(L10n.text(.settingsTempFahrenheit, lang: lang)).tag(true)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }
                }
                .kernCard(cornerRadius: 8, padding: 14)
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(KernFont.tableCell(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(KernSwitchToggleStyle(palette: palette))
        }
    }

    private func boolBinding(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { val in store.updateSettings { $0[keyPath: keyPath] = val } }
        )
    }
}

struct SettingsHistoryAndBackupCard: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette
    @State private var confirmClearHistory = false
    @State private var dbFolder: URL = HistoryStore.defaultDatabaseURL.deletingLastPathComponent()

    var body: some View {
        let lang = store.lang

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                KernSectionHeader(L10n.text(.settingsSectionHistory, lang: lang), dotColor: palette.diskAmber) {
                    KernBadgePill(
                        Formatters.formatBytes(store.historyDbSizeBytes, unit: store.settings.byteUnitMode),
                        style: .neutral,
                        fontSize: 10
                    )
                }

                VStack(spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text(.settingsHistoryEnabled, lang: lang))
                                .font(KernFont.tableCell(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text(lang == .zhHans ? "每 5 秒聚合写入本地 SQLite WAL 数据库" : "Aggregates samples every 5s into local SQLite WAL storage")
                                .font(KernFont.metricLabel(size: 11))
                                .foregroundStyle(palette.textMuted)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { store.settings.historyEnabled },
                            set: { v in store.updateSettings { $0.historyEnabled = v } }
                        ))
                        .labelsHidden()
                        .toggleStyle(KernSwitchToggleStyle(palette: palette))
                    }

                    Divider().overlay(palette.subtleDivider)

                    HStack {
                        Text(L10n.text(.settingsHistoryRetentionDays, lang: lang))
                            .font(KernFont.tableCell(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Stepper(
                            value: Binding(
                                get: { store.settings.historyRetentionDays },
                                set: { v in store.updateSettings { $0.historyRetentionDays = v } }
                            ),
                            in: 1...365
                        ) {
                            Text(lang == .zhHans
                                 ? "\(store.settings.historyRetentionDays) 天"
                                 : "\(store.settings.historyRetentionDays) days")
                                .font(KernFont.monoDigit(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                        }
                        .frame(width: 150)
                    }

                    Divider().overlay(palette.subtleDivider)

                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text(.settingsHistoryFolder, lang: lang))
                                .font(KernFont.tableCell(size: 12, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text(dbFolder.path)
                                .font(KernFont.monoCode(size: 10.5))
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button(lang == .zhHans ? "打开目录" : "Open Folder") {
                            NSWorkspace.shared.open(dbFolder)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(lang == .zhHans ? "清空历史" : "Clear History", role: .destructive) {
                            confirmClearHistory = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .kernCard(cornerRadius: 8, padding: 14)
            }

            VStack(alignment: .leading, spacing: 12) {
                KernSectionHeader(L10n.text(.settingsSectionBackup, lang: lang), dotColor: palette.gpuRose)

                VStack(alignment: .leading, spacing: 10) {
                    Text(lang == .zhHans
                         ? "支持导出/导入 schemaVersion = 1 的 JSON 配置（上限 4 MiB）。为保护本机隐私，导入时会自动保留本机 AI 开关、历史目录与窗口坐标。"
                         : "Export or import schemaVersion = 1 JSON settings (up to 4 MiB). Machine-local privacy fields (AI access opt-in, local folders, window coordinates) are preserved.")
                        .font(KernFont.metricLabel(size: 11.5))
                        .foregroundStyle(palette.textSecondary)

                    HStack(spacing: 10) {
                        Button(L10n.text(.settingsExportJson, lang: lang)) {
                            store.saveSettingsWithPanel()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button(L10n.text(.settingsImportJson, lang: lang)) {
                            store.openSettingsWithPanel()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .kernCard(cornerRadius: 8, padding: 14)
            }
        }
        .confirmationDialog(
            lang == .zhHans ? "确认清空所有历史采样数据？" : "Clear all recorded history data?",
            isPresented: $confirmClearHistory,
            titleVisibility: .visible
        ) {
            Button(lang == .zhHans ? "确认清空" : "Clear All History", role: .destructive) {
                store.clearHistory()
            }
            Button(L10n.text(.dialogCancel, lang: lang), role: .cancel) {}
        }
        .task {
            if let db = store.historyDatabase {
                dbFolder = await db.databaseURL.deletingLastPathComponent()
            }
        }
    }
}
