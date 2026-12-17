import KernCore
import Foundation
import Testing
@testable import KernViewLogic

@Suite("ProcessModelBuilder")
struct ProcessModelBuilderTests {
    private func sampleProcesses() -> [ProcessInfoItem] {
        [
            ProcessInfoItem(
                pid: 100, ppid: 1, name: "Microsoft Edge", displayName: "Microsoft Edge",
                bundleId: "com.microsoft.edgemac",
                executablePath: "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
                category: .application, cpuPercent: 4.0, memoryBytes: 800 * 1024 * 1024,
                networkBytesPerSec: 10 * 1024 * 1024, gpuPercent: 3.0,
                windowTitles: ["HogWatch Docs", "GitHub"]
            ),
            ProcessInfoItem(
                pid: 101, ppid: 100, name: "Microsoft Edge Helper (Renderer)",
                displayName: "Microsoft Edge Helper (Renderer)",
                bundleId: "com.microsoft.edgemac.helper",
                executablePath: "/Applications/Microsoft Edge.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper",
                category: .application, cpuPercent: 7.0, memoryBytes: 1200 * 1024 * 1024,
                networkBytesPerSec: 5 * 1024 * 1024, gpuPercent: 6.9
            ),
            ProcessInfoItem(
                pid: 200, ppid: 1, name: "Safari", displayName: "Safari",
                bundleId: "com.apple.Safari",
                executablePath: "/Applications/Safari.app/Contents/MacOS/Safari",
                category: .application, cpuPercent: 1.2, memoryBytes: 300 * 1024 * 1024,
                windowTitles: ["Apple Developer"]
            ),
            ProcessInfoItem(
                pid: 300, ppid: 1, name: "rust-analyzer", displayName: "rust-analyzer",
                executablePath: "/Users/test/.cargo/bin/rust-analyzer",
                category: .background, cpuPercent: 2.4, memoryBytes: 900 * 1024 * 1024
            ),
            ProcessInfoItem(
                pid: 301, ppid: 300, name: "proc-macro-srv", displayName: "proc-macro-srv",
                executablePath: "/Users/test/.rustup/proc-macro-srv",
                category: .background, cpuPercent: 0.5, memoryBytes: 80 * 1024 * 1024
            ),
            ProcessInfoItem(
                pid: 1, ppid: 0, name: "launchd", displayName: "launchd",
                executablePath: "/sbin/launchd",
                category: .system, cpuPercent: 0.2, memoryBytes: 40 * 1024 * 1024
            )
        ]
    }

    @Test func groupedByAppCreatesThreeCategorySectionsWithSubtotals() {
        let result = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .groupedByApp,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            lang: .zhHans
        )

        #expect(result.usesCategorySections)
        let headers = result.rows.filter { $0.kind == .groupHeader }
        #expect(headers.map(\.title) == ["应用", "后台进程", "系统进程"])
        #expect(headers[0].childCount == 2) // Edge group + Safari
        #expect(headers[0].groupProcessCount == 3) // 2 Edge + 1 Safari
        #expect(abs(headers[0].totals.cpuPercent - 12.2) < 0.001)

        // Edge group aggregates 2 processes and stays collapsed by default
        let edgeRow = result.rows.first { $0.title == "Microsoft Edge" }
        #expect(edgeRow?.kind == .appGroup)
        #expect(edgeRow?.groupProcessCount == 2)
        #expect(edgeRow?.pidLabel == "")
        #expect(edgeRow?.isExpanded == false)
        #expect(abs((edgeRow?.totals.cpuPercent ?? 0) - 11.0) < 0.001)

        // Hiding system processes removes the 系统进程 section and launchd
        let noSys = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .groupedByApp,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            hideSystemProcesses: true
        )
        #expect(noSys.visibleProcessCount == 5)
        #expect(!noSys.rows.contains { $0.category == .system })
    }

    @Test func groupedByAppExpansionAndNonNameSortOmitsHeaders() {
        let edgeGroupID = "app:/applications/microsoft edge.app"
        var expansion = ProcessExpansionState()
        expansion.toggleRow(edgeGroupID)

        let expanded = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .groupedByApp,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            expansion: expansion
        )
        let childRows = expanded.rows.filter { $0.depth == 2 && $0.kind == .process }
        #expect(childRows.count == 2)

        // Sorting by CPU descending drops category headers
        let byCpu = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .groupedByApp,
            sort: ProcessSortDescriptor(column: .cpu, ascending: false)
        )
        #expect(!byCpu.usesCategorySections)
        #expect(!byCpu.rows.contains { $0.kind == .groupHeader })
        #expect(byCpu.rows.first?.title == "Microsoft Edge")
    }

    @Test func treeModeExpansionAndSearchAutoExpand() {
        // Collapsed by default: launchd is root at depth 0
        let collapsed = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .tree,
            sort: ProcessSortDescriptor(column: .name, ascending: true)
        )
        #expect(!collapsed.usesCategorySections)
        #expect(collapsed.rows.count == 1)
        #expect(collapsed.rows[0].title == "launchd")
        #expect(collapsed.rows[0].hasChildren)

        // Search for deep grandchild auto-expands launchd -> rust-analyzer -> proc-macro-srv
        let searched = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .tree,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            searchQuery: "proc-macro"
        )
        #expect(searched.rows.map(\.title) == ["launchd", "rust-analyzer", "proc-macro-srv"])
        #expect(searched.rows.map(\.depth) == [0, 1, 2])
        #expect(searched.rows[0].isExpanded)
        #expect(searched.rows[0].isAutoExpanded)
        #expect(searched.rows[1].isExpanded)
        #expect(searched.rows[2].isMatchedBySearch)

        // Search by window title auto-expands Safari window row
        let windowSearch = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .groupedByApp,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            searchQuery: "Apple Developer"
        )
        #expect(windowSearch.rows.contains { $0.kind == .window && $0.windowTitle == "Apple Developer" })
    }

    @Test func orderFreezeKeepsOrderUpdatesNumbersAndAppendsNewcomers() {
        let p1 = ProcessInfoItem(pid: 10, name: "Alpha", category: .background, cpuPercent: 40)
        let p2 = ProcessInfoItem(pid: 20, name: "Beta", category: .background, cpuPercent: 10)
        let sort = ProcessSortDescriptor(column: .cpu, ascending: false)

        let tick1 = ProcessModelBuilder.build(
            processes: [p1, p2],
            viewMode: .flat,
            sort: sort
        )
        #expect(tick1.rows.map(\.title) == ["Alpha", "Beta"])

        // Beta spikes above Alpha and Gamma spawns at 90% CPU
        let p1Updated = ProcessInfoItem(pid: 10, name: "Alpha", category: .background, cpuPercent: 5)
        let p2Spiked = ProcessInfoItem(pid: 20, name: "Beta", category: .background, cpuPercent: 75)
        let p3New = ProcessInfoItem(pid: 30, name: "Gamma", category: .background, cpuPercent: 90)

        let frozenTick2 = ProcessModelBuilder.build(
            processes: [p1Updated, p2Spiked, p3New],
            viewMode: .flat,
            sort: sort,
            frozenRowOrder: tick1.rowOrder
        )

        #expect(frozenTick2.rows.map(\.title) == ["Alpha", "Beta", "Gamma"])
        #expect(frozenTick2.rows[0].totals.cpuPercent == 5)
        #expect(frozenTick2.rows[1].totals.cpuPercent == 75)
        #expect(frozenTick2.rows[2].totals.cpuPercent == 90)
    }

    @Test func flatModeSearchFieldsAndCycleSafety() {
        let flatGrouped = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .flat,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            lang: .en
        )
        #expect(flatGrouped.usesCategorySections)
        let headers = flatGrouped.rows.filter { $0.kind == .groupHeader }
        #expect(headers.map(\.title) == ["Applications", "Background Processes", "System Processes"])
        #expect(flatGrouped.visibleProcessCount == 6)

        // Search by PID, bundleId, and executablePath
        let pidSearch = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .flat,
            searchQuery: "301"
        )
        #expect(pidSearch.visibleProcessCount == 1)
        #expect(pidSearch.rows.first(where: { $0.kind == .process })?.process?.pid == 301)

        let bundleSearch = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .groupedByApp,
            searchQuery: "com.apple.Safari"
        )
        #expect(bundleSearch.visibleProcessCount == 1)

        // Toggle collapse on a category header
        var expansion = ProcessExpansionState()
        if let appHeader = flatGrouped.rows.first(where: { $0.kind == .groupHeader }) {
            expansion.toggle(node: appHeader)
        }
        let collapsedHeader = ProcessModelBuilder.build(
            processes: sampleProcesses(),
            viewMode: .flat,
            sort: ProcessSortDescriptor(column: .name, ascending: true),
            expansion: expansion
        )
        #expect(!collapsedHeader.rows.contains { $0.category == .application && $0.kind == .process })

        // Cycle in ppid does not drop nodes or infinite loop
        let cyclic = [
            ProcessInfoItem(pid: 10, ppid: 20, name: "CycleA", category: .background),
            ProcessInfoItem(pid: 20, ppid: 10, name: "CycleB", category: .background)
        ]
        var cycleExpand = ProcessExpansionState()
        cycleExpand.toggleRow(ProcessRowNode.processRowID(pid: 10))
        let cycleResult = ProcessModelBuilder.build(processes: cyclic, viewMode: .tree, expansion: cycleExpand)
        #expect(cycleResult.rows.map(\.title) == ["CycleA", "CycleB"])
        #expect(cycleResult.rows.map(\.depth) == [0, 1])
    }
}
