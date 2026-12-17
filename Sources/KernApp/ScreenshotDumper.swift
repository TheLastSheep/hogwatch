import AppKit
import KernCore
import KernViewLogic
import Foundation
import SwiftUI

@MainActor
public enum ScreenshotDumper {
    public static func run(outputDirectoryPath: String) async -> Int32 {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let outDir = URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        } catch {
            fputs("[ScreenshotDumper] Failed to create directory \(outDir.path): \(error)\n", stderr)
            return 1
        }

        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("hogwatch-dump-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempBase, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempBase) }

        let tempSettings = SettingsStore(fileURL: tempBase.appendingPathComponent("settings.json"))
        tempSettings.update {
            $0.language = .zhHans
            $0.themeMode = .dark
            $0.navPosition = .top
            $0.overviewStripMode = .auto
            $0.historyEnabled = true
        }
        let tempHistory = try? HistoryStore(
            databaseURL: tempBase.appendingPathComponent("history.sqlite"),
            aggregationIntervalSeconds: 1.0
        )

        let store = AppStore(
            settingsStore: tempSettings,
            historyDatabase: tempHistory,
            enableMcpBridge: false,
            autoStart: false
        )

        // Take multiple real samples so CPU, Disk, Network deltas and sparklines are live & non-zero.
        for tick in 0..<5 {
            await store.sampleNowAndIngest()
            if let snap = store.snapshot, let tempHistory {
                try? await tempHistory.recordSample(snap, enabled: true)
            }
            if tick < 4 {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        if let tempHistory {
            try? await tempHistory.flush()
        }

        // Load system lists & history in parallel and yield via Task.sleep so MainActor tasks complete.
        store.refreshServices()
        store.refreshStartupItems()
        store.refreshConnections()
        store.reloadHistory()

        let waitDeadline = Date().addingTimeInterval(15.0)
        while Date() < waitDeadline {
            if !store.isLoadingServices && !store.isLoadingStartup && !store.isLoadingConnections && !store.isLoadingHistory {
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        if let snap = store.snapshot {
            let cpu = String(format: "%.1f%%", snap.cpu.totalPercent)
            let memGb = String(format: "%.1f/%.1f GB", Double(snap.memory.usedBytes) / 1_073_741_824.0, Double(snap.memory.totalBytes) / 1_073_741_824.0)
            let gpuPct = String(format: "%.1f%%", snap.gpus.first?.utilizationPercent ?? 0)
            print("[ScreenshotDumper] Telemetry: CPU=\(cpu) (\(snap.hostSpecs.pCoreCount)P+\(snap.hostSpecs.eCoreCount)E, \(snap.cpu.coreLoads.count) cores), Mem=\(memGb), GPU=\(gpuPct), Disks=\(snap.disks.count), Nets=\(snap.networks.count), Thermals=\(snap.thermals.count), Procs=\(snap.processes.count), Services=\(store.services.count), Startup=\(store.startupItems.count), Conns=\(store.connections.count), HistoryFrames=\(store.historyFrames.count)")
        }

        let size = NSSize(width: 1440, height: 900)
        let window = NSWindow(
            contentRect: NSRect(x: -12000, y: -12000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = true
        window.hasShadow = false
        let hostingView = NSHostingView(
            rootView: MainWindowView(
                store: store,
                trafficLightLeadingPadding: 14,
                installEventMonitors: false
            )
        )
        hostingView.frame = NSRect(origin: .zero, size: size)
        window.contentView = hostingView
        window.orderBack(nil)

        let shots: [(filename: String, page: AppPage, dark: Bool, style: AppThemeStyle)] = [
            ("processes-dark.png", .processes, true, .appleVibrancy),
            ("processes-light.png", .processes, false, .appleVibrancy),
            ("performance-dark.png", .performance, true, .appleVibrancy),
            ("performance-light.png", .performance, false, .appleVibrancy),
            ("history-dark.png", .history, true, .appleVibrancy),
            ("connections-dark.png", .network, true, .appleVibrancy),
            ("services-dark.png", .services, true, .appleVibrancy),
            ("startup-dark.png", .startup, true, .appleVibrancy),
            ("components-dark.png", .components, true, .appleVibrancy),
            ("settings-dark.png", .settings, true, .appleVibrancy),
            ("about-dark.png", .about, true, .appleVibrancy),
            ("theme-obsidian-dark.png", .processes, true, .obsidianDeck),
            ("theme-aurora-glass-dark.png", .processes, true, .auroraGlass),
            ("theme-carbon-dark.png", .performance, true, .carbonPrecision),
            ("theme-material-light.png", .processes, false, .materialTonal),
            ("theme-swiss-light.png", .processes, false, .swissEditorial),
            ("theme-neobrutal-light.png", .processes, false, .neoBrutal),
            ("theme-settings-gallery-dark.png", .settings, true, .appleVibrancy)
        ]

        var allOk = true
        for shot in shots {
            store.selectedPage = shot.page
            if shot.page == .performance {
                store.selectedPerformanceDevice = .cpu
            }
            store.updateSettings {
                $0.themeMode = shot.dark ? .dark : .light
                $0.themeStyle = shot.style
            }
            let appearance = NSAppearance(named: shot.dark ? .darkAqua : .aqua)
            let resolvedPalette = KernPalette.resolve(shot.dark ? .dark : .light, style: shot.style)
            window.appearance = appearance
            hostingView.appearance = appearance
            window.backgroundColor = NSColor(resolvedPalette.windowBg)

            try? await Task.sleep(nanoseconds: 120_000_000)
            pumpRunLoop(seconds: 0.20)
            hostingView.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            pumpRunLoop(seconds: 0.10)

            let dest = outDir.appendingPathComponent(shot.filename)
            if !capturePNG(view: hostingView, to: dest) {
                fputs("[ScreenshotDumper] Failed to capture \(shot.filename)\n", stderr)
                allOk = false
            } else {
                print("[ScreenshotDumper] Wrote \(dest.path)")
            }
        }

        window.orderOut(nil)
        store.stop()
        return allOk ? 0 : 1
    }

    private static func pumpRunLoop(seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
    }

    private static func capturePNG(view: NSView, to url: URL) -> Bool {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            return false
        }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        do {
            try pngData.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
