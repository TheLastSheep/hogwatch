import AppKit
import KernCore
import KernViewLogic
import Foundation

extension AppStore {
    // MARK: - Navigation & Chrome Controls

    public func navigate(to page: AppPage) {
        selectedPage = page
        refreshSystemListsIfNeeded(for: page)
    }

    public func cyclePage(back: Bool = false) {
        navigate(to: selectedPage.cycle(back: back))
    }

    public func jumpToPerformance(_ device: PerformanceDeviceSelection) {
        selectedPerformanceDevice = device
        selectedPage = .performance
    }

    public func jumpToProcess(pid: Int32) {
        selectedPage = .processes
        selectedProcessPids = [pid]
        primarySelectedPid = pid
        if let proc = snapshot?.processes.first(where: { $0.pid == pid }) {
            collapsedCategories.remove(proc.category)
            if proc.category == .application {
                if let path = proc.executablePath,
                   let range = path.range(of: ".app/", options: .caseInsensitive) {
                    let key = "app:\(path[..<range.lowerBound].lowercased()).app"
                    expandedKeys.insert(key)
                } else if let bid = proc.bundleId, !bid.isEmpty {
                    expandedKeys.insert("bundle:\(bid.lowercased())")
                }
            }
        }
        rebuildProcessRows()
        refreshSelectedProcessDetail()
    }

    public func togglePause() {
        isPaused.toggle()
        if !isPaused {
            Task { [weak self] in
                await self?.sampleNowAndIngest()
            }
        }
    }

    public func setSampleInterval(_ seconds: Double) {
        updateSettings { $0.sampleIntervalSeconds = seconds }
        let currentSampler = sampler
        Task {
            await currentSampler.setInterval(seconds)
        }
    }

    public func toggleAlwaysOnTop() {
        isAlwaysOnTop.toggle()
    }

    public func focusSearch() {
        isSearchFocused = true
    }

    public func handleEscapeKey() {
        if shortcutsDialogPresented {
            shortcutsDialogPresented = false
        } else if runTaskDialogPresented {
            runTaskDialogPresented = false
        } else if fileLockDialogPresented {
            fileLockDialogPresented = false
        } else if pendingKillConfirm != nil {
            pendingKillConfirm = nil
        } else if pendingStartupDelete != nil {
            pendingStartupDelete = nil
        } else if !searchText.isEmpty {
            searchText = ""
            isSearchFocused = false
        } else if !selectedProcessPids.isEmpty {
            selectedProcessPids.removeAll()
            primarySelectedPid = nil
            selectedProcessDetail = nil
        }
    }

    // MARK: - Process Table Interaction

    public func setProcessViewMode(_ mode: ProcessViewMode) {
        processViewMode = mode
        frozenRowOrder = nil
        rebuildProcessRows()
    }

    public func toggleHideSystemProcesses() {
        hideSystemProcesses.toggle()
        frozenRowOrder = nil
        rebuildProcessRows()
    }

    public func setProcessSort(column: ProcessSortColumn) {
        if processSort.column == column {
            processSort.ascending.toggle()
        } else {
            processSort = ProcessSortDescriptor(column: column, ascending: column == .name)
        }
        frozenRowOrder = nil
        rebuildProcessRows()
    }

    public func toggleProcessExpansion(_ node: ProcessRowNode) {
        switch node.kind {
        case .groupHeader:
            if collapsedCategories.contains(node.category) {
                collapsedCategories.remove(node.category)
            } else {
                collapsedCategories.insert(node.category)
            }
        case .appGroup, .process:
            guard node.hasChildren else { return }
            if expandedKeys.contains(node.id) {
                expandedKeys.remove(node.id)
            } else {
                expandedKeys.insert(node.id)
            }
        case .window:
            break
        }
        frozenRowOrder = nil
        rebuildProcessRows()
    }

    public func setOptionKeyFreeze(_ pressed: Bool) {
        isOptionKeyPressed = pressed
        updateFreezeState()
    }

    public func setTableHovered(_ hovered: Bool) {
        isTableHovered = hovered
        updateFreezeState()
    }

    private func updateFreezeState() {
        let shouldFreeze = isOptionKeyPressed || isTableHovered
        if shouldFreeze == isOrderFrozen { return }
        isOrderFrozen = shouldFreeze
        if shouldFreeze {
            frozenRowOrder = processRows.map(\.id)
        } else {
            frozenRowOrder = nil
            rebuildProcessRows()
        }
    }

    public func selectProcess(
        pid: Int32,
        toggleIfSingle: Bool = true,
        extendRange: Bool = false,
        toggleMembership: Bool = false
    ) {
        if toggleMembership {
            if selectedProcessPids.contains(pid) {
                selectedProcessPids.remove(pid)
                if primarySelectedPid == pid {
                    primarySelectedPid = selectedProcessPids.first
                }
            } else {
                selectedProcessPids.insert(pid)
                primarySelectedPid = pid
            }
        } else if extendRange, let anchor = primarySelectedPid {
            let orderedPids = processRows.compactMap { $0.process?.pid }
            if let aIdx = orderedPids.firstIndex(of: anchor),
               let tIdx = orderedPids.firstIndex(of: pid) {
                let lo = min(aIdx, tIdx)
                let hi = max(aIdx, tIdx)
                selectedProcessPids.formUnion(orderedPids[lo...hi])
            } else {
                selectedProcessPids = [pid]
                primarySelectedPid = pid
            }
        } else if toggleIfSingle && selectedProcessPids == [pid] && primarySelectedPid == pid {
            selectedProcessPids.removeAll()
            primarySelectedPid = nil
            selectedProcessDetail = nil
            return
        } else {
            selectedProcessPids = [pid]
            primarySelectedPid = pid
        }
        refreshSelectedProcessDetail()
    }

    public func selectAllVisibleProcesses() {
        let pids = processRows.compactMap { $0.process?.pid }
        selectedProcessPids = Set(pids)
        if primarySelectedPid == nil {
            primarySelectedPid = pids.first
        }
        refreshSelectedProcessDetail()
    }

    public func refreshSelectedProcessDetail() {
        guard let pid = primarySelectedPid else {
            selectedProcessDetail = nil
            return
        }
        let collector = processCollector
        Task { [weak self] in
            let detail = await Task.detached(priority: .userInitiated) {
                collector.inspectProcessDetail(pid: pid)
            }.value
            guard self?.primarySelectedPid == pid else { return }
            self?.selectedProcessDetail = detail
        }
    }

    // MARK: - Process Termination & Control

    public func requestTerminate(pids: [Int32]) {
        let valid = pids.filter { $0 > 1 }
        guard !valid.isEmpty else { return }
        if settings.confirmProcessTermination {
            pendingKillConfirm = buildKillConfirmation(action: .terminate, killTree: false, pids: valid)
        } else {
            executeProcessSignals(action: .terminate, killTree: false, pids: valid)
        }
    }

    public func requestForceQuit(pids: [Int32]) {
        let valid = pids.filter { $0 > 1 }
        guard !valid.isEmpty else { return }
        if settings.confirmProcessTermination {
            pendingKillConfirm = buildKillConfirmation(action: .forceTerminate, killTree: false, pids: valid)
        } else {
            executeProcessSignals(action: .forceTerminate, killTree: false, pids: valid)
        }
    }

    public func requestKillTree(pid: Int32) {
        guard pid > 1 else { return }
        if settings.confirmProcessTermination {
            pendingKillConfirm = buildKillConfirmation(action: .terminate, killTree: true, pids: [pid])
        } else {
            executeProcessSignals(action: .terminate, killTree: true, pids: [pid])
        }
    }

    public func confirmPendingKill() {
        guard let pending = pendingKillConfirm else { return }
        pendingKillConfirm = nil
        executeProcessSignals(action: pending.action, killTree: pending.killTree, pids: pending.pids, startTimes: pending.startTimes)
    }

    private func buildKillConfirmation(action: ProcessActionKind, killTree: Bool, pids: [Int32]) -> PendingKillConfirmation {
        let procs = snapshot?.processes ?? []
        var starts: [Int32: Date] = [:]
        for pid in pids {
            if let st = procs.first(where: { $0.pid == pid })?.startTime {
                starts[pid] = st
            }
        }
        let firstName = procs.first(where: { $0.pid == pids[0] })?.displayName ?? "PID \(pids[0])"
        let display = pids.count > 1 ? "\(firstName) (+\(pids.count - 1))" : firstName
        return PendingKillConfirmation(action: action, killTree: killTree, pids: pids, processName: display, startTimes: starts)
    }

    private func executeProcessSignals(
        action: ProcessActionKind,
        killTree: Bool,
        pids: [Int32],
        startTimes: [Int32: Date]? = nil
    ) {
        let currentProcesses = snapshot?.processes ?? []
        do {
            for pid in pids {
                let startTime = startTimes?[pid] ?? currentProcesses.first(where: { $0.pid == pid })?.startTime
                if killTree {
                    try ProcessActions.killProcessTree(
                        rootPid: pid,
                        processes: currentProcesses,
                        force: action == .forceTerminate,
                        expectedStartTime: startTime
                    )
                } else if action == .forceTerminate {
                    try ProcessActions.forceQuit(pid: pid, expectedStartTime: startTime)
                } else {
                    try ProcessActions.terminate(pid: pid, expectedStartTime: startTime)
                }
            }
            Task { [weak self] in await self?.sampleNowAndIngest() }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func terminateProcess(pid: Int32) { requestTerminate(pids: [pid]) }
    public func forceQuitProcess(pid: Int32) { requestForceQuit(pids: [pid]) }
    public func killProcessTree(pid: Int32) { requestKillTree(pid: pid) }

    public func suspendProcess(pid: Int32) {
        let st = snapshot?.processes.first(where: { $0.pid == pid })?.startTime
        do {
            try ProcessActions.suspend(pid: pid, expectedStartTime: st)
            Task { [weak self] in await self?.sampleNowAndIngest() }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func resumeProcess(pid: Int32) {
        let st = snapshot?.processes.first(where: { $0.pid == pid })?.startTime
        do {
            try ProcessActions.resume(pid: pid, expectedStartTime: st)
            Task { [weak self] in await self?.sampleNowAndIngest() }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func setProcessNice(pid: Int, nice: Int) {
        setProcessNice(pid: Int32(pid), nice: nice)
    }

    public func setProcessNice(pid: Int32, nice: Int) {
        let st = snapshot?.processes.first(where: { $0.pid == pid })?.startTime
        do {
            try ProcessActions.setNice(pid: pid, nice: nice, expectedStartTime: st)
            showToast("Nice = \(nice)")
            Task { [weak self] in await self?.sampleNowAndIngest() }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func setProcessEfficiencyMode(pid: Int32, enabled: Bool) {
        let st = snapshot?.processes.first(where: { $0.pid == pid })?.startTime
        do {
            try ProcessActions.setEfficiencyMode(pid: pid, enabled: enabled, expectedStartTime: st)
            Task { [weak self] in await self?.sampleNowAndIngest() }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func revealProcessInFinder(pid: Int32) {
        guard let path = snapshot?.processes.first(where: { $0.pid == pid })?.executablePath else {
            showToast("Executable path unavailable", isError: true)
            return
        }
        if !ProcessActions.revealInFinder(path: path) {
            showToast("File not found: \(path)", isError: true)
        }
    }

    public func revealPathInFinder(_ path: String) {
        if !ProcessActions.revealInFinder(path: path) {
            showToast("File not found: \(path)", isError: true)
        }
    }

    public func focusProcessWindow(pid: Int32) {
        if !ProcessActions.focusWindow(pid: pid) {
            showToast("No activatable app window for PID \(pid)", isError: true)
        }
    }

    public func launchTask(command: String, arguments: [String] = []) {
        do {
            let pid = try ProcessActions.launchCommand(command: command, arguments: arguments)
            runTaskDialogPresented = false
            showToast("Started PID \(pid)")
            Task { [weak self] in await self?.sampleNowAndIngest() }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func restartFinder() {
        do {
            try ProcessActions.restartFinder()
            showToast("Finder restarting...")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    public func exportProcessDiagnosticReport(pid: Int32) {
        Task { [weak self] in
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try ProcessActions.sampleCrashReport(pid: pid)
                }.value
                _ = ProcessActions.revealInFinder(path: url.path)
                self?.showToast("Saved \(url.lastPathComponent)")
            } catch {
                self?.showToast(error.localizedDescription, isError: true)
            }
        }
    }
}
