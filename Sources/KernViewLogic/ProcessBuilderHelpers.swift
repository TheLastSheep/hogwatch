import KernCore
import Foundation

extension ProcessModelBuilder {
    // MARK: - Row Builders

    static func makeCategoryHeaderNode(
        category: ProcessCategory,
        itemCount: Int,
        processCount: Int,
        totals: ProcessColumnTotals,
        isExpanded: Bool,
        isAutoExpanded: Bool,
        totalMemory: UInt64,
        lang: AppLanguage
    ) -> ProcessRowNode {
        ProcessRowNode(
            id: ProcessRowNode.groupHeaderID(for: category),
            kind: .groupHeader,
            category: category,
            depth: 0,
            hasChildren: true,
            isExpanded: isExpanded,
            isAutoExpanded: isAutoExpanded,
            childCount: itemCount,
            groupProcessCount: processCount,
            title: L10n.category(category, lang: lang),
            totals: totals,
            heat: HeatScale.profile(for: totals, totalSystemMemoryBytes: totalMemory)
        )
    }

    static func appendSingleProcessWithOptionalWindows(
        _ proc: ProcessInfoItem,
        depth: Int,
        query: String,
        expansion: ProcessExpansionState,
        totalMemory: UInt64,
        into rows: inout [ProcessRowNode]
    ) {
        let rowID = ProcessRowNode.processRowID(pid: proc.pid)
        let hasWindows = !proc.windowTitles.isEmpty
        let winMatch = !query.isEmpty && proc.windowTitles.contains { matchesQuery($0, query: query) }
        let isExpanded = hasWindows && (winMatch || expansion.isRowExpanded(rowID))
        let totals = ProcessColumnTotals.compute(from: [proc])

        rows.append(ProcessRowNode(
            id: rowID,
            kind: .process,
            category: proc.category,
            depth: depth,
            hasChildren: hasWindows,
            isExpanded: isExpanded,
            isAutoExpanded: winMatch && !expansion.isRowExpanded(rowID),
            childCount: proc.windowTitles.count,
            groupProcessCount: 1,
            title: proc.displayName,
            subtitle: proc.name != proc.displayName ? proc.name : nil,
            pidLabel: String(proc.pid),
            process: proc,
            totals: totals,
            heat: HeatScale.profile(for: proc, totalSystemMemoryBytes: totalMemory),
            isMatchedBySearch: !query.isEmpty && matchesProcess(proc, query: query)
        ))

        if isExpanded {
            appendWindowRows(
                ownerID: rowID,
                category: proc.category,
                titles: proc.windowTitles,
                depth: depth + 1,
                query: query,
                into: &rows
            )
        }
    }

    static func appendWindowRows(
        ownerID: String,
        category: ProcessCategory,
        titles: [String],
        depth: Int,
        query: String,
        into rows: inout [ProcessRowNode]
    ) {
        let filtered: [(Int, String)]
        if query.isEmpty {
            filtered = Array(titles.enumerated())
        } else {
            let matching = titles.enumerated().filter { matchesQuery($0.element, query: query) }
            filtered = matching.isEmpty ? Array(titles.enumerated()) : matching
        }
        for (idx, title) in filtered {
            rows.append(ProcessRowNode(
                id: ProcessRowNode.windowRowID(ownerID: ownerID, index: idx),
                kind: .window,
                category: category,
                depth: depth,
                hasChildren: false,
                isExpanded: false,
                title: title,
                windowTitle: title,
                totals: .zero,
                heat: .zero,
                isMatchedBySearch: !query.isEmpty && matchesQuery(title, query: query)
            ))
        }
    }

    // MARK: - App Grouping & Matching

    static func appGroupKey(for process: ProcessInfoItem) -> String {
        if let path = process.executablePath,
           let range = path.range(of: ".app/", options: .caseInsensitive) {
            return "app:\(path[..<range.lowerBound].lowercased()).app"
        }
        if let bundleId = process.bundleId, !bundleId.isEmpty {
            return "bundle:\(bundleId.lowercased())"
        }
        return "name:\(process.displayName.lowercased())"
    }

    static func pickPrimaryProcess(from members: [ProcessInfoItem]) -> ProcessInfoItem {
        members.min { lhs, rhs in
            let lIsHelper = lhs.name.localizedCaseInsensitiveContains("helper")
            let rIsHelper = rhs.name.localizedCaseInsensitiveContains("helper")
            if lIsHelper != rIsHelper { return !lIsHelper }
            let lHasWin = !lhs.windowTitles.isEmpty
            let rHasWin = !rhs.windowTitles.isEmpty
            if lHasWin != rHasWin { return lHasWin }
            return lhs.pid < rhs.pid
        } ?? members[0]
    }

    static func collectWindowTitles(from members: [ProcessInfoItem]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for member in members {
            for title in member.windowTitles where !title.isEmpty && !seen.contains(title) {
                seen.insert(title)
                result.append(title)
            }
        }
        return result
    }

    static func matchesProcess(_ process: ProcessInfoItem, query: String) -> Bool {
        if matchesProcessFields(process, query: query) { return true }
        return process.windowTitles.contains { matchesQuery($0, query: query) }
    }

    static func matchesProcessFields(_ process: ProcessInfoItem, query: String) -> Bool {
        if matchesQuery(process.name, query: query) { return true }
        if matchesQuery(process.displayName, query: query) { return true }
        if let bundleId = process.bundleId, matchesQuery(bundleId, query: query) { return true }
        if matchesQuery(String(process.pid), query: query) { return true }
        if let path = process.executablePath, matchesQuery(path, query: query) { return true }
        return false
    }

    static func matchesQuery(_ text: String, query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    // MARK: - Order Freeze

    static func makeFrozenIndex(_ frozenRowOrder: [String]?) -> [String: Int]? {
        guard let frozenRowOrder, !frozenRowOrder.isEmpty else { return nil }
        var map: [String: Int] = [:]
        map.reserveCapacity(frozenRowOrder.count)
        for (idx, id) in frozenRowOrder.enumerated() where map[id] == nil {
            map[id] = idx
        }
        return map
    }

    static func applySortAndFreeze(
        _ entries: [GroupedEntry],
        sort: ProcessSortDescriptor,
        frozenIndex: [String: Int]?
    ) -> [GroupedEntry] {
        let sorted = entries.sorted { lhs, rhs in
            sort.areGroupsInIncreasingOrder(
                lhsName: lhs.primary.displayName,
                lhsPid: lhs.primary.pid,
                lhsTotals: lhs.totals,
                rhsName: rhs.primary.displayName,
                rhsPid: rhs.primary.pid,
                rhsTotals: rhs.totals
            )
        }
        guard let frozenIndex else { return sorted }
        var known: [(Int, GroupedEntry)] = []
        var newcomers: [GroupedEntry] = []
        for entry in sorted {
            if let idx = frozenIndex[entry.id] {
                known.append((idx, entry))
            } else {
                newcomers.append(entry)
            }
        }
        known.sort { $0.0 < $1.0 }
        return known.map(\.1) + newcomers
    }

    static func applyProcessFreeze(
        _ sorted: [ProcessInfoItem],
        frozenIndex: [String: Int]?
    ) -> [ProcessInfoItem] {
        guard let frozenIndex else { return sorted }
        var known: [(Int, ProcessInfoItem)] = []
        var newcomers: [ProcessInfoItem] = []
        for item in sorted {
            let rowID = ProcessRowNode.processRowID(pid: item.pid)
            if let idx = frozenIndex[rowID] {
                known.append((idx, item))
            } else {
                newcomers.append(item)
            }
        }
        known.sort { $0.0 < $1.0 }
        return known.map(\.1) + newcomers
    }
}
