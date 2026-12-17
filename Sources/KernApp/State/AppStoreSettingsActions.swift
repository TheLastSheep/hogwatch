import AppKit
import KernCore
import KernViewLogic
import Foundation

extension AppStore {
    // MARK: - Settings, Rules, Devices, MCP, Clipboard

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        let old = settings
        let next = settingsStore.update(transform)
        settings = next
        effectiveColorScheme = Self.resolveColorScheme(next.themeMode)

        if next.launchAtLogin != old.launchAtLogin {
            do {
                try LaunchAtLoginManager.setEnabled(next.launchAtLogin)
            } catch {
                let reverted = settingsStore.update { $0.launchAtLogin = old.launchAtLogin }
                settings = reverted
                showToast(error.localizedDescription, isError: true)
            }
        }

        if abs(next.sampleIntervalSeconds - old.sampleIntervalSeconds) > 0.01
            || abs(next.backgroundSampleIntervalSeconds - old.backgroundSampleIntervalSeconds) > 0.01 {
            let interval = effectiveSampleIntervalSeconds
            let currentSampler = sampler
            Task { await currentSampler.setInterval(interval) }
        }
        if next.aiAccessEnabled != old.aiAccessEnabled {
            try? mcpBridge?.syncEnabledState(next.aiAccessEnabled)
            if let bridge = mcpBridge {
                mcpActivity = bridge.activity
            }
        }
        if next.language != old.language {
            rebuildProcessRows()
        }
    }

    public func updateWindowFrame(_ frame: WindowFrameRect) {
        let next = settingsStore.update { $0.windowFrame = frame }
        settings = next
    }

    public func updateDesktopHudOrigin(x: Double?, y: Double?) {
        let next = settingsStore.update {
            $0.desktopHud.originX = x
            $0.desktopHud.originY = y
        }
        settings = next
    }

    public func addProcessRule(_ rule: ProcessRule) {
        updateSettings { $0.processRules.append(rule) }
    }

    public func updateProcessRule(_ rule: ProcessRule) {
        updateSettings { s in
            if let idx = s.processRules.firstIndex(where: { $0.id == rule.id }) {
                s.processRules[idx] = rule
            }
        }
    }

    public func deleteProcessRule(id: UUID) {
        updateSettings { $0.processRules.removeAll { $0.id == id } }
    }

    public func toggleProcessRule(id: UUID) {
        updateSettings { s in
            if let idx = s.processRules.firstIndex(where: { $0.id == id }) {
                s.processRules[idx].isEnabled.toggle()
            }
        }
    }

    public func toggleDeviceHidden(_ deviceId: String) {
        updateSettings { s in
            if let idx = s.hiddenDevices.firstIndex(of: deviceId) {
                s.hiddenDevices.remove(at: idx)
            } else {
                s.hiddenDevices.append(deviceId)
            }
        }
    }

    public func setDeviceOrder(_ order: [String]) {
        updateSettings { $0.deviceOrder = order }
    }

    public func resetDeviceOrder() {
        updateSettings {
            $0.deviceOrder = []
            $0.hiddenDevices = []
        }
    }

    public func resetDesktopHudPosition() {
        updateSettings {
            $0.desktopHud.originX = nil
            $0.desktopHud.originY = nil
        }
        hudResetToken = UUID()
    }

    public func toggleAiAccess(_ enabled: Bool) {
        updateSettings { $0.aiAccessEnabled = enabled }
    }

    public func copyMcpConfig() {
        let json = SettingsStore.mcpConfigJSON()
        copyToPasteboard(json, toast: L10n.text(.dialogCopied, lang: lang))
    }

    public func copyAiInstruction() {
        let text = SettingsStore.aiInstructionString()
        copyToPasteboard(text, toast: L10n.text(.dialogCopied, lang: lang))
    }

    public func exportSettingsJSON() -> Data? {
        do {
            return try settingsStore.exportJSONData()
        } catch {
            showToast(error.localizedDescription, isError: true)
            return nil
        }
    }

    public func importSettingsJSON(_ data: Data) {
        do {
            let imported = try settingsStore.importJSONData(data)
            settings = imported
            effectiveColorScheme = Self.resolveColorScheme(imported.themeMode)
            let interval = effectiveSampleIntervalSeconds
            let currentSampler = sampler
            Task { await currentSampler.setInterval(interval) }
            showToast(L10n.text(.settingsImportSuccess, lang: lang))
            rebuildProcessRows()
        } catch {
            showToast("\(L10n.text(.settingsImportFailed, lang: lang)): \(error.localizedDescription)", isError: true)
        }
    }

    public func saveSettingsWithPanel() {
        guard let data = exportSettingsJSON() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "hogwatch-settings.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                showToast(L10n.text(.settingsExportSuccess, lang: lang))
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    public func openSettingsWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                   size > SettingsStore.maxImportBytes {
                    throw SettingsStoreError.fileTooLarge(size)
                }
                let data = try Data(contentsOf: url)
                importSettingsJSON(data)
            } catch {
                showToast("\(L10n.text(.settingsImportFailed, lang: lang)): \(error.localizedDescription)", isError: true)
            }
        }
    }

    public func copyHostSpecsSummary() {
        guard let snap = snapshot else { return }
        let specs = snap.hostSpecs
        var lines: [String] = [
            "Model: \(specs.modelName) (\(specs.modelIdentifier))",
            "Chip: \(specs.chipName) (\(specs.architecture), \(specs.pCoreCount)P + \(specs.eCoreCount)E)",
            "Memory: \(Formatters.formatBytes(specs.totalMemoryBytes, unit: settings.byteUnitMode)) \(hostMemoryType ?? "")",
            "OS: \(specs.osName) \(specs.osVersion) (\(specs.osBuild))"
        ]
        for disk in snap.disks {
            lines.append("Disk: \(disk.model) (\(Formatters.formatBytes(disk.capacityBytes, unit: settings.byteUnitMode)))")
        }
        if let gpu = snap.gpus.first {
            lines.append("GPU: \(gpu.name) (\(gpu.coreCount ?? 0) cores)")
        }
        copyToPasteboard(lines.joined(separator: "\n"), toast: L10n.text(.dialogCopied, lang: lang))
    }

    public func copyDiagnosticsSummary() {
        guard let snap = snapshot else { return }
        let specs = snap.hostSpecs
        let summary = """
        HogWatch v\(Self.appVersion)
        Host: \(specs.modelName) (\(specs.chipName), \(specs.architecture))
        OS: \(specs.osName) \(specs.osVersion) (\(specs.osBuild))
        CPU: \(Formatters.formatPercent(snap.cpu.totalPercent)) (\(specs.pCoreCount)P+\(specs.eCoreCount)E)
        Memory: \(Formatters.formatBytes(snap.memory.usedBytes, unit: settings.byteUnitMode)) / \(Formatters.formatBytes(snap.memory.totalBytes, unit: settings.byteUnitMode))
        Processes: \(snap.processes.count), Threads: \(snap.totalThreads), Open FDs: \(snap.totalOpenFds)
        Uptime: \(Formatters.formatUptime(snap.uptimeSeconds, lang: lang))
        """
        copyToPasteboard(summary, toast: L10n.text(.dialogCopied, lang: lang))
    }

    public func copyToPasteboard(_ text: String, toast: String? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        if let toast {
            showToast(toast)
        }
    }

    public func showToast(_ message: String, isError: Bool = false) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
