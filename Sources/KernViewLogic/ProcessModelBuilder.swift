import KernCore
import Foundation

/// Pure view-logic builder turning `[ProcessInfoItem]` into sorted, grouped/tree/flat display rows.
public enum ProcessModelBuilder {
    /// Builds display rows, totals, and frozen-order metadata for the Processes table.
    public static func build(
        processes: [ProcessInfoItem],
        viewMode: ProcessViewMode = .groupedByApp,
        sort: ProcessSortDescriptor = ProcessSortDescriptor(column: .name, ascending: true),
        searchQuery: String = "",
        hideSystemProcesses: Bool = false,
        expansion: ProcessExpansionState = ProcessExpansionState(),
        frozenRowOrder: [String]? = nil,
        totalSystemMemoryBytes: UInt64 = 0,
        lang: AppLanguage = .zhHans
    ) -> ProcessBuildResult {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let nonSystem = hideSystemProcesses
            ? processes.filter { $0.category != .system }
            : processes

        let frozenIndex = makeFrozenIndex(frozenRowOrder)
        let usesCategorySections = (sort.column == .name && sort.ascending && viewMode != .tree)

        let rows: [ProcessRowNode]
        let visibleProcesses: [ProcessInfoItem]

        switch viewMode {
        case .groupedByApp:
            (rows, visibleProcesses) = buildGroupedView(
                processes: nonSystem,
                sort: sort,
                query: query,
                usesCategorySections: usesCategorySections,
                expansion: expansion,
                frozenIndex: frozenIndex,
                totalMemory: totalSystemMemoryBytes,
                lang: lang
            )
        case .flat:
            (rows, visibleProcesses) = buildFlatView(
                processes: nonSystem,
                sort: sort,
                query: query,
                usesCategorySections: usesCategorySections,
                expansion: expansion,
                frozenIndex: frozenIndex,
                totalMemory: totalSystemMemoryBytes,
                lang: lang
            )
        case .tree:
            (rows, visibleProcesses) = buildTreeView(
                processes: nonSystem,
                sort: sort,
                query: query,
                expansion: expansion,
                frozenIndex: frozenIndex,
                totalMemory: totalSystemMemoryBytes
            )
        }

        let tableTotals = ProcessColumnTotals.compute(from: visibleProcesses)
        return ProcessBuildResult(
            rows: rows,
            tableTotals: tableTotals,
            visibleProcessCount: visibleProcesses.count,
            totalProcessCount: processes.count,
            rowOrder: rows.map(\.id),
            usesCategorySections: usesCategorySections
        )
    }

    // MARK: - Grouped By App View

    struct GroupedEntry {
        let id: String
        let kind: ProcessRowKind
        let category: ProcessCategory
        let primary: ProcessInfoItem
        let members: [ProcessInfoItem]
        let totals: ProcessColumnTotals
        let windowTitles: [String]
        let matchedSelf: Bool
        let matchedChildOrWindow: Bool
    }

    private static func buildGroupedView(
        processes: [ProcessInfoItem],
        sort: ProcessSortDescriptor,
        query: String,
        usesCategorySections: Bool,
        expansion: ProcessExpansionState,
        frozenIndex: [String: Int]?,
        totalMemory: UInt64,
        lang: AppLanguage
    ) -> ([ProcessRowNode], [ProcessInfoItem]) {
        if usesCategorySections {
            return buildGroupedByCategorySections(
                processes: processes,
                sort: sort,
                query: query,
                expansion: expansion,
                frozenIndex: frozenIndex,
                totalMemory: totalMemory,
                lang: lang
            )
        }

        let apps = processes.filter { $0.category == .application }
        let others = processes.filter { $0.category != .application }
        let entries = makeGroupedEntries(apps: apps, others: others, sort: sort, query: query)
        let sortedEntries = applySortAndFreeze(entries, sort: sort, frozenIndex: frozenIndex)
        var rows: [ProcessRowNode] = []
        var visible: [ProcessInfoItem] = []

        for entry in sortedEntries {
            visible.append(contentsOf: entry.members)
            appendGroupedEntry(
                entry,
                baseDepth: 0,
                query: query,
                sort: sort,
                expansion: expansion,
                frozenIndex: frozenIndex,
                totalMemory: totalMemory,
                into: &rows
            )
        }
        return (rows, visible)
    }

    private static func buildGroupedByCategorySections(
        processes: [ProcessInfoItem],
        sort: ProcessSortDescriptor,
        query: String,
        expansion: ProcessExpansionState,
        frozenIndex: [String: Int]?,
        totalMemory: UInt64,
        lang: AppLanguage
    ) -> ([ProcessRowNode], [ProcessInfoItem]) {
        var rows: [ProcessRowNode] = []
        var visible: [ProcessInfoItem] = []

        for category in [ProcessCategory.application, .background, .system] {
            let bucket = processes.filter { $0.category == category }
            guard !bucket.isEmpty else { continue }

            let entries = category == .application
                ? makeGroupedEntries(apps: bucket, others: [], sort: sort, query: query)
                : makeGroupedEntries(apps: [], others: bucket, sort: sort, query: query)
            guard !entries.isEmpty else { continue }

            let sortedEntries = applySortAndFreeze(entries, sort: sort, frozenIndex: frozenIndex)
            let sectionMembers = sortedEntries.flatMap(\.members)
            visible.append(contentsOf: sectionMembers)

            let sectionTotals = ProcessColumnTotals.compute(from: sectionMembers)
            let isSearchActive = !query.isEmpty
            let isExpanded = isSearchActive || expansion.isGroupExpanded(category)
            rows.append(makeCategoryHeaderNode(
                category: category,
                itemCount: sortedEntries.count,
                processCount: sectionMembers.count,
                totals: sectionTotals,
                isExpanded: isExpanded,
                isAutoExpanded: isSearchActive && !expansion.isGroupExpanded(category),
                totalMemory: totalMemory,
                lang: lang
            ))

            if isExpanded {
                for entry in sortedEntries {
                    appendGroupedEntry(
                        entry,
                        baseDepth: 1,
                        query: query,
                        sort: sort,
                        expansion: expansion,
                        frozenIndex: frozenIndex,
                        totalMemory: totalMemory,
                        into: &rows
                    )
                }
            }
        }
        return (rows, visible)
    }

    private static func makeGroupedEntries(
        apps: [ProcessInfoItem],
        others: [ProcessInfoItem],
        sort: ProcessSortDescriptor,
        query: String
    ) -> [GroupedEntry] {
        var grouped: [String: [ProcessInfoItem]] = [:]
        var orderedKeys: [String] = []

        for app in apps {
            let key = appGroupKey(for: app)
            if grouped[key] == nil { orderedKeys.append(key) }
            grouped[key, default: []].append(app)
        }

        var entries: [GroupedEntry] = []
        for key in orderedKeys {
            guard let members = grouped[key], !members.isEmpty else { continue }
            let sortedMembers = members.sorted(by: sort.areInIncreasingOrder)
            let primary = pickPrimaryProcess(from: sortedMembers)
            let windows = collectWindowTitles(from: sortedMembers)
            let selfMatch = !query.isEmpty && matchesProcessFields(primary, query: query)
            let childMatch = !query.isEmpty && sortedMembers.contains {
                $0.pid != primary.pid && matchesProcess($0, query: query)
            }
            let winMatch = !query.isEmpty && windows.contains { matchesQuery($0, query: query) }

            if query.isEmpty || selfMatch || childMatch || winMatch {
                entries.append(GroupedEntry(
                    id: key,
                    kind: .appGroup,
                    category: .application,
                    primary: primary,
                    members: sortedMembers,
                    totals: ProcessColumnTotals.compute(from: sortedMembers),
                    windowTitles: windows,
                    matchedSelf: selfMatch,
                    matchedChildOrWindow: childMatch || winMatch
                ))
            }
        }

        for item in others where query.isEmpty || matchesProcess(item, query: query) {
            let winMatch = !query.isEmpty && item.windowTitles.contains { matchesQuery($0, query: query) }
            entries.append(GroupedEntry(
                id: ProcessRowNode.processRowID(pid: item.pid),
                kind: .process,
                category: item.category,
                primary: item,
                members: [item],
                totals: ProcessColumnTotals.compute(from: [item]),
                windowTitles: item.windowTitles,
                matchedSelf: !query.isEmpty && matchesProcessFields(item, query: query),
                matchedChildOrWindow: winMatch
            ))
        }
        return entries
    }

    private static func appendGroupedEntry(
        _ entry: GroupedEntry,
        baseDepth: Int,
        query: String,
        sort: ProcessSortDescriptor,
        expansion: ProcessExpansionState,
        frozenIndex: [String: Int]?,
        totalMemory: UInt64,
        into rows: inout [ProcessRowNode]
    ) {
        let hasMultiMembers = entry.members.count > 1
        let hasWindows = !entry.windowTitles.isEmpty
        let hasChildren = (entry.kind == .appGroup) ? (hasMultiMembers || hasWindows) : hasWindows
        let autoExpand = !query.isEmpty && entry.matchedChildOrWindow && hasChildren
        let isExpanded = hasChildren && (autoExpand || expansion.isRowExpanded(entry.id))

        let pidLabel = (entry.kind == .appGroup && hasMultiMembers) ? "" : String(entry.primary.pid)
        rows.append(ProcessRowNode(
            id: entry.id,
            kind: entry.kind,
            category: entry.category,
            depth: baseDepth,
            hasChildren: hasChildren,
            isExpanded: isExpanded,
            isAutoExpanded: autoExpand && !expansion.isRowExpanded(entry.id),
            childCount: hasMultiMembers ? entry.members.count : entry.windowTitles.count,
            groupProcessCount: entry.members.count,
            title: entry.primary.displayName,
            subtitle: entry.primary.name != entry.primary.displayName ? entry.primary.name : nil,
            pidLabel: pidLabel,
            process: entry.primary,
            childProcesses: entry.members,
            totals: entry.totals,
            heat: HeatScale.profile(for: entry.totals, totalSystemMemoryBytes: totalMemory),
            isMatchedBySearch: !query.isEmpty && (entry.matchedSelf || entry.matchedChildOrWindow)
        ))

        guard isExpanded else { return }

        if hasMultiMembers {
            let childrenToShow: [ProcessInfoItem]
            if !query.isEmpty && !entry.matchedSelf {
                let matching = entry.members.filter { matchesProcess($0, query: query) }
                childrenToShow = matching.isEmpty ? entry.members : matching
            } else {
                childrenToShow = entry.members
            }
            let orderedChildren = applyProcessFreeze(
                childrenToShow.sorted(by: sort.areInIncreasingOrder),
                frozenIndex: frozenIndex
            )
            for child in orderedChildren {
                appendSingleProcessWithOptionalWindows(
                    child,
                    depth: baseDepth + 1,
                    query: query,
                    expansion: expansion,
                    totalMemory: totalMemory,
                    into: &rows
                )
            }
        } else {
            appendWindowRows(
                ownerID: entry.id,
                category: entry.category,
                titles: entry.windowTitles,
                depth: baseDepth + 1,
                query: query,
                into: &rows
            )
        }
    }
}
