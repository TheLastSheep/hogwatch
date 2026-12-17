import KernCore
import KernViewLogic
import SwiftUI

struct SettingsAiAccessCard: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    @State private var showConfigPreview: Bool = false

    var body: some View {
        let lang = store.lang
        let isEnabled = store.settings.aiAccessEnabled
        let activity = store.mcpActivity

        VStack(alignment: .leading, spacing: 12) {
            KernSectionHeader(L10n.text(.settingsSectionAiAccess, lang: lang), dotColor: palette.networkEmerald) {
                KernBadgePill(
                    isEnabled ? L10n.text(.settingsAiStatusActive, lang: lang) : L10n.text(.settingsAiStatusOff, lang: lang),
                    style: .tinted(isEnabled ? palette.networkEmerald : palette.textMuted),
                    leadingDot: isEnabled ? palette.networkEmerald : palette.textMuted,
                    fontSize: 10
                )
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.text(.settingsAiEnable, lang: lang))
                            .font(KernFont.tableCell(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang == .zhHans
                             ? "默认关闭。开启后通过权限 0600 的本地 Unix Socket 向 AI 客户端提供只读遥测 MCP 接口"
                             : "Off by default. Exposes read-only telemetry tools over a chmod 0600 local Unix socket when enabled")
                            .font(KernFont.metricLabel(size: 11))
                            .foregroundStyle(palette.textMuted)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { store.settings.aiAccessEnabled },
                        set: { store.toggleAiAccess($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(KernSwitchToggleStyle(palette: palette))
                }

                Divider().overlay(palette.subtleDivider)

                HStack(spacing: 12) {
                    statusChip(
                        title: L10n.text(.settingsAiLastQuery, lang: lang),
                        value: activity.lastQueryAt.map { Self.timeFormatter.string(from: $0) }
                            ?? (lang == .zhHans ? "暂无查询" : "No queries yet")
                    )
                    statusChip(
                        title: lang == .zhHans ? "最近客户端" : "Last Client",
                        value: activity.lastClientName ?? "—"
                    )
                    statusChip(
                        title: lang == .zhHans ? "累计查询" : "Total Queries",
                        value: "\(activity.totalQueries)"
                    )
                }

                HStack(spacing: 8) {
                    Button {
                        store.copyMcpConfig()
                    } label: {
                        Label(lang == .zhHans ? "复制配置" : "Copy Config", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        store.copyAiInstruction()
                    } label: {
                        Label(lang == .zhHans ? "复制 AI 指令" : "Copy AI Instruction", systemImage: "sparkles")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button(showConfigPreview
                           ? (lang == .zhHans ? "收起 JSON" : "Hide JSON")
                           : (lang == .zhHans ? "查看配置 JSON" : "Preview JSON")) {
                        showConfigPreview.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(KernFont.metricLabel(size: 11))
                    .foregroundStyle(palette.cpuCyan)
                }

                if showConfigPreview {
                    Text(SettingsStore.mcpConfigJSON())
                        .font(KernFont.monoCode(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.subtleDivider, lineWidth: 1))
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.networkEmerald)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.text(.settingsAiPrivacyNote, lang: lang))
                            .font(KernFont.tableCell(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang == .zhHans
                             ? "仅暴露只读汇总与脱敏路径（$HOME 替换为 ~）；绝不返回进程命令行参数、用户名、IP 地址、硬件序列号或打开文件清单。"
                             : "Strictly read-only with home-path redaction; never exposes process command lines, usernames, IP addresses, hardware serials, or open file lists.")
                            .font(KernFont.metricLabel(size: 10.5))
                            .foregroundStyle(palette.textMuted)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.networkEmerald.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.networkEmerald.opacity(0.25), lineWidth: 1))
            }
            .kernCard(cornerRadius: 8, padding: 14)
        }
    }

    private func statusChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(KernFont.metricLabel(size: 10))
                .foregroundStyle(palette.textMuted)
            Text(value)
                .font(KernFont.monoDigit(size: 11.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.subtleDivider, lineWidth: 1))
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm:ss"
        return f
    }()
}

// MARK: - Process Rules List & Editor

struct SettingsProcessRulesCard: View {
    @ObservedObject var store: AppStore
    let palette: KernPalette

    @State private var editingRule: ProcessRule?
    @State private var showNewRuleSheet: Bool = false

    var body: some View {
        let lang = store.lang
        let rules = store.settings.processRules

        VStack(alignment: .leading, spacing: 12) {
            KernSectionHeader(L10n.text(.settingsSectionRules, lang: lang), dotColor: palette.eCorePeriwinkle) {
                Button {
                    showNewRuleSheet = true
                } label: {
                    Label(L10n.text(.settingsRulesAdd, lang: lang), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }

            VStack(alignment: .leading, spacing: 8) {
                if rules.isEmpty {
                    Text(lang == .zhHans
                         ? "暂无自动进程规则。可按进程名、Bundle ID 或路径前缀自动设置 Nice 优先级与能效模式。"
                         : "No automatic process rules yet. Match by process name, bundle ID, or path prefix to apply nice priority or Efficiency Mode.")
                        .font(KernFont.metricLabel(size: 11.5))
                        .foregroundStyle(palette.textMuted)
                        .padding(.vertical, 8)
                } else {
                    ForEach(rules) { rule in
                        ruleRow(rule, lang: lang)
                        if rule.id != rules.last?.id {
                            Divider().overlay(palette.subtleDivider.opacity(0.6))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kernCard(cornerRadius: 8, padding: 14)
        }
        .sheet(isPresented: $showNewRuleSheet) {
            ProcessRuleEditorSheet(existing: nil, lang: lang, palette: palette) { created in
                store.addProcessRule(created)
            }
        }
        .sheet(item: $editingRule) { rule in
            ProcessRuleEditorSheet(existing: rule, lang: lang, palette: palette) { updated in
                store.updateProcessRule(updated)
            }
        }
    }

    private func ruleRow(_ rule: ProcessRule, lang: AppLanguage) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { _ in store.toggleProcessRule(id: rule.id) }
            ))
            .labelsHidden()
            .toggleStyle(KernSwitchToggleStyle(palette: palette, compact: true))

            KernBadgePill(matchTypeLabel(rule.matchType, lang: lang), style: .tinted(palette.cpuCyan), fontSize: 9.5)

            VStack(alignment: .leading, spacing: 1) {
                Text(rule.matchValue)
                    .font(KernFont.monoCode(size: 11.5, weight: .semibold))
                    .foregroundStyle(rule.isEnabled ? palette.textPrimary : palette.textMuted)
                if let note = rule.note, !note.isEmpty {
                    Text(note)
                        .font(KernFont.metricLabel(size: 10.5))
                        .foregroundStyle(palette.textMuted)
                }
            }

            Spacer()

            if let nice = rule.targetNice {
                KernBadgePill("Nice \(nice)", style: .neutral, fontSize: 9.5)
            }
            if let eff = rule.efficiencyMode {
                KernBadgePill(
                    eff ? L10n.text(.badgeEfficiency, lang: lang) : (lang == .zhHans ? "退出能效" : "Standard QoS"),
                    style: .tinted(eff ? palette.lpECoreGreen : palette.textMuted),
                    fontSize: 9.5
                )
            }

            Button {
                editingRule = rule
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
            .buttonStyle(.plain)

            Button {
                store.deleteProcessRule(id: rule.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.destructiveRed)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private func matchTypeLabel(_ type: ProcessRuleMatchType, lang: AppLanguage) -> String {
        switch type {
        case .name: return L10n.text(.settingsRulesMatchName, lang: lang)
        case .bundleId: return L10n.text(.settingsRulesMatchBundle, lang: lang)
        case .pathPrefix: return L10n.text(.settingsRulesMatchPath, lang: lang)
        }
    }
}

private struct ProcessRuleEditorSheet: View {
    let existing: ProcessRule?
    let lang: AppLanguage
    let palette: KernPalette
    let onSave: (ProcessRule) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var matchType: ProcessRuleMatchType
    @State private var matchValue: String
    @State private var applyNice: Bool
    @State private var niceValue: Int
    @State private var applyEfficiency: Bool
    @State private var efficiencyEnabled: Bool
    @State private var note: String

    init(existing: ProcessRule?, lang: AppLanguage, palette: KernPalette, onSave: @escaping (ProcessRule) -> Void) {
        self.existing = existing
        self.lang = lang
        self.palette = palette
        self.onSave = onSave
        self._matchType = State(initialValue: existing?.matchType ?? .name)
        self._matchValue = State(initialValue: existing?.matchValue ?? "")
        self._applyNice = State(initialValue: existing?.targetNice != nil)
        self._niceValue = State(initialValue: existing?.targetNice ?? 10)
        self._applyEfficiency = State(initialValue: existing?.efficiencyMode != nil)
        self._efficiencyEnabled = State(initialValue: existing?.efficiencyMode ?? true)
        self._note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existing == nil ? L10n.text(.settingsRulesAdd, lang: lang) : L10n.text(.settingsRulesEdit, lang: lang))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            Picker(lang == .zhHans ? "匹配方式" : "Match Type", selection: $matchType) {
                Text(L10n.text(.settingsRulesMatchName, lang: lang)).tag(ProcessRuleMatchType.name)
                Text(L10n.text(.settingsRulesMatchBundle, lang: lang)).tag(ProcessRuleMatchType.bundleId)
                Text(L10n.text(.settingsRulesMatchPath, lang: lang)).tag(ProcessRuleMatchType.pathPrefix)
            }
            .pickerStyle(.segmented)

            TextField(lang == .zhHans ? "匹配值（如 mdworker 或 /Applications/...）" : "Match value (e.g. mdworker or /Applications/...)", text: $matchValue)
                .textFieldStyle(.roundedBorder)

            HStack {
                Toggle(L10n.text(.settingsRulesTargetNice, lang: lang), isOn: $applyNice)
                Spacer()
                if applyNice {
                    Stepper("Nice: \(niceValue)", value: $niceValue, in: -20...20)
                        .font(KernFont.monoDigit(size: 12))
                }
            }

            HStack {
                Toggle(L10n.text(.settingsRulesEfficiency, lang: lang), isOn: $applyEfficiency)
                Spacer()
                if applyEfficiency {
                    Toggle(lang == .zhHans ? "开启能效模式" : "Efficiency Mode", isOn: $efficiencyEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }

            TextField(lang == .zhHans ? "备注（可选）" : "Note (optional)", text: $note)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button(L10n.text(.dialogCancel, lang: lang)) { dismiss() }
                    .buttonStyle(.bordered)
                Button(L10n.text(.dialogConfirm, lang: lang)) {
                    let trimmed = matchValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    let rule = ProcessRule(
                        id: existing?.id ?? UUID(),
                        matchValue: trimmed,
                        matchType: matchType,
                        targetNice: applyNice ? niceValue : nil,
                        efficiencyMode: applyEfficiency ? efficiencyEnabled : nil,
                        isEnabled: existing?.isEnabled ?? true,
                        note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
                    )
                    onSave(rule)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(matchValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440)
        .background(KernWindowBackdropView(palette: palette))
    }
}
