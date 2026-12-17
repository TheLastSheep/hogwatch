import AppKit
import KernCore
import KernViewLogic
import Foundation

extension AppStore {
    // MARK: - Services, Startup, Connections, File Locks

    public func startService(_ service: ServiceItem) {
        let collector = servicesCollector
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try collector.startService(service)
                }.value
                self?.showToast("Started \(service.label)")
                self?.refreshServices()
            } catch {
                self?.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    public func stopService(_ service: ServiceItem) {
        let collector = servicesCollector
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try collector.stopService(service)
                }.value
                self?.showToast("Stopped \(service.label)")
                self?.refreshServices()
            } catch {
                self?.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    public func restartService(_ service: ServiceItem) {
        let collector = servicesCollector
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try collector.restartService(service)
                }.value
                self?.showToast("Restarted \(service.label)")
                self?.refreshServices()
            } catch {
                self?.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    public func toggleStartupItem(_ item: StartupItem, enabled: Bool) {
        let collector = startupCollector
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try collector.setEnabled(item: item, enabled: enabled)
                }.value
                self?.showToast("\(enabled ? "Enabled" : "Disabled") \(item.name)")
                self?.refreshStartupItems()
            } catch {
                self?.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    public func requestDeleteStartupItem(_ item: StartupItem) {
        pendingStartupDelete = PendingStartupDelete(item: item)
    }

    public func confirmDeleteStartupItem() {
        guard let pending = pendingStartupDelete else { return }
        pendingStartupDelete = nil
        deleteStartupItem(pending.item)
    }

    public func deleteStartupItem(_ item: StartupItem) {
        let collector = startupCollector
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try collector.deleteUserStartupItem(item: item)
                }.value
                self?.showToast("Moved \(item.name) to Trash")
                self?.refreshStartupItems()
            } catch {
                self?.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    public func killConnectionOwner(_ connection: ConnectionItem, force: Bool = false) {
        if force {
            requestForceQuit(pids: [connection.pid])
        } else {
            requestTerminate(pids: [connection.pid])
        }
    }

    public func handleDroppedFileURLs(_ urls: [URL]) {
        guard let first = urls.first else { return }
        inspectFileLocks(at: first)
    }

    public func inspectFileLocks(at url: URL) {
        inspectFileLocks(path: url.path)
    }

    public func inspectFileLocks(path: String) {
        fileLockTargetPath = path
        fileLockDialogPresented = true
        isInspectingFileLocks = true
        let inspector = fileLockInspector
        Task { [weak self] in
            let entries = await Task.detached(priority: .userInitiated) {
                inspector.inspect(path: path, includeLsofFallback: true)
            }.value
            self?.fileLockResults = entries
            self?.isInspectingFileLocks = false
        }
    }
}
