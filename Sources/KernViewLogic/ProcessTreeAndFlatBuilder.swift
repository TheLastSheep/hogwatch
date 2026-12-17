import KernCore
import Foundation

extension ProcessModelBuilder {
    // MARK: - Flat View

    static func buildFlatView(
        processes: [ProcessInfoItem],
        sort: ProcessSortDescriptor,
        query: String,
        usesCategorySections: Bool,
        expansion: ProcessExpansionState,
        frozenIndex: [String: Int]?,
        totalMemory: UInt64,
        lang: AppLanguage
    ) -> ([ProcessRowNode], [ProcessInfoItem]) {
        let filtered = query.isEmpty ? processes : processes.filter { matchesProcess($0, query: query) }
        var rows: [ProcessRowNode] = []

        if usesCategorySections {
            var visible: [ProcessInfoItem] = []
            for category in [ProcessCategory.application, .background, .system] {
                let bucket = filtered.filter { $0.category == category }
                guard !bucket.isEmpty else { continue }
                let ordered = applyProcessFreeze(
                    bucket.sorted(by: sort.areInIncreasingOrder),
                    frozenIndex: frozenIndex
                )
                visible.append(contentsOf: ordered)

                let totals = ProcessColumnTotals.compute(from: ordered)
                let isSearchActive = !query.isEmpty
                let isExpanded = isSearchActive || expansion.isGroupExpanded(category)
                rows.append(makeCategoryHeaderNode(
                    category: category,
                    itemCount: ordered.count,
                    processCount: ordered.count,
                    totals: totals,
                    isExpanded: isExpanded,
                    isAutoExpanded: isSearchActive && !expansion.isGroupExpanded(category),
                    totalMemory: totalMemory,
                    lang: lang
                ))
                if isExpanded {
                    for proc in ordered {
                        appendSingleProcessWithOptionalWindows(
                            proc, depth: 1, query: query, expansion: expansion,
                            totalMemory: totalMemory, into: &rows
                        )
                    }
                }
            }
            return (rows, visible)
        }

        let ordered = applyProcessFreeze(
            filtered.sorted(by: sort.areInIncreasingOrder),
            frozenIndex: frozenIndex
        )
        for proc in ordered {
            appendSingleProcessWithOptionalWindows(
                proc, depth: 0, query: query, expansion: expansion,
                totalMemory: totalMemory, into: &rows
            )
        }
        return (rows, ordered)
    }

    // MARK: - Tree View

    static func buildTreeView(
        processes: [ProcessInfoItem],
        sort: ProcessSortDescriptor,
        query: String,
        expansion: ProcessExpansionState,
        frozenIndex: [String: Int]?,
        totalMemory: UInt64
    ) -> ([ProcessRowNode], [ProcessInfoItem]) {
        var byPid: [Int32: ProcessInfoItem] = [:]
        for p in processes { byPid[p.pid] = p }

        let (keptPids, autoExpandPids, directMatches) = computeTreeSearchVisibility(
            processes: processes, byPid: byPid, query: query
        )

        let visibleProcesses = processes.filter { keptPids.contains($0.pid) }
        var childrenMap: [Int32: [ProcessInfoItem]] = [:]
        var roots: [ProcessInfoItem] = []
        var rootPids: Set<Int32> = []

        for proc in visibleProcesses {
            if proc.ppid > 0, proc.ppid != proc.pid, keptPids.contains(proc.ppid) {
                childrenMap[proc.ppid, default: []].append(proc)
            } else {
                roots.append(proc)
                rootPids.insert(proc.pid)
            }
        }

        // Promote one node per disconnected ppid cycle to root so cyclic entries remain reachable.
        var resolvedPids = rootPids
        for proc in visibleProcesses where !resolvedPids.contains(proc.pid) {
            var path: [Int32] = []
            var pathSet: Set<Int32> = []
            var cur: Int32 = proc.pid
            while !resolvedPids.contains(cur), !pathSet.contains(cur), let item = byPid[cur] {
                path.append(cur)
                pathSet.insert(cur)
                cur = item.ppid
            }
            if pathSet.contains(cur), let cycleStart = path.firstIndex(of: cur) {
                let cyclePids = path[cycleStart...]
                if let breakPid = cyclePids.min(), let breakItem = byPid[breakPid] {
                    childrenMap[breakItem.ppid]?.removeAll { $0.pid == breakPid }
                    roots.append(breakItem)
                    rootPids.insert(breakPid)
                }
            }
            resolvedPids.formUnion(pathSet)
        }

        var rows: [ProcessRowNode] = []
        var visitedTree: Set<Int32> = []

        func walk(_ node: ProcessInfoItem, depth: Int) {
            guard !visitedTree.contains(node.pid) else { return }
            visitedTree.insert(node.pid)

            let children = applyProcessFreeze(
                (childrenMap[node.pid] ?? []).sorted(by: sort.areInIncreasingOrder),
                frozenIndex: frozenIndex
            )
            let winMatch = !query.isEmpty && node.windowTitles.contains { matchesQuery($0, query: query) }
            let hasChildren = !children.isEmpty || !node.windowTitles.isEmpty
            let rowID = ProcessRowNode.processRowID(pid: node.pid)
            let autoExpand = autoExpandPids.contains(node.pid) || winMatch
            let isExpanded = hasChildren && (autoExpand || expansion.isRowExpanded(rowID))

            let totals = ProcessColumnTotals.compute(from: [node])
            rows.append(ProcessRowNode(
                id: rowID,
                kind: .process,
                category: node.category,
                depth: depth,
                hasChildren: hasChildren,
                isExpanded: isExpanded,
                isAutoExpanded: autoExpand && !expansion.isRowExpanded(rowID),
                childCount: children.count,
                groupProcessCount: 1,
                title: node.displayName,
                subtitle: node.name != node.displayName ? node.name : nil,
                pidLabel: String(node.pid),
                process: node,
                totals: totals,
                heat: HeatScale.profile(for: node, totalSystemMemoryBytes: totalMemory),
                isMatchedBySearch: directMatches.contains(node.pid)
            ))

            if isExpanded {
                for child in children {
                    walk(child, depth: depth + 1)
                }
                appendWindowRows(
                    ownerID: rowID,
                    category: node.category,
                    titles: node.windowTitles,
                    depth: depth + 1,
                    query: query,
                    into: &rows
                )
            }
        }

        let orderedRoots = applyProcessFreeze(
            roots.sorted(by: sort.areInIncreasingOrder),
            frozenIndex: frozenIndex
        )
        for root in orderedRoots {
            walk(root, depth: 0)
        }
        return (rows, visibleProcesses)
    }

    private static func computeTreeSearchVisibility(
        processes: [ProcessInfoItem],
        byPid: [Int32: ProcessInfoItem],
        query: String
    ) -> (kept: Set<Int32>, autoExpand: Set<Int32>, direct: Set<Int32>) {
        guard !query.isEmpty else {
            return (Set(byPid.keys), [], [])
        }
        var direct: Set<Int32> = []
        for p in processes where matchesProcess(p, query: query) {
            direct.insert(p.pid)
        }
        var kept = direct
        var autoExpand: Set<Int32> = []
        for pid in direct {
            var current = byPid[pid]
            var visited: Set<Int32> = [pid]
            while let node = current, node.ppid > 0, node.ppid != node.pid,
                  let parent = byPid[node.ppid], !visited.contains(parent.pid) {
                visited.insert(parent.pid)
                kept.insert(parent.pid)
                autoExpand.insert(parent.pid)
                current = parent
            }
        }
        return (kept, autoExpand, direct)
    }
}
