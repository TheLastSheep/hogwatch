import KernCore
import Foundation

/// Display mode for the Processes page table.
public enum ProcessViewMode: String, Sendable, Codable, CaseIterable, Hashable {
    case groupedByApp
    case tree
    case flat
}

/// Discriminator for rows emitted by `ProcessModelBuilder`.
public enum ProcessRowKind: String, Sendable, Codable, Hashable {
    case groupHeader
    case appGroup
    case process
    case window
}

/// Expansion state for collapsible category headers, app groups, tree nodes, and window lists.
public struct ProcessExpansionState: Sendable, Codable, Equatable, Hashable {
    /// Category headers start expanded by default; collapsed categories are recorded here.
    public var collapsedGroups: Set<ProcessCategory>
    /// App groups, tree nodes, and process window rows start collapsed; expanded row IDs live here.
    public var expandedRows: Set<String>

    public init(
        collapsedGroups: Set<ProcessCategory> = [],
        expandedRows: Set<String> = []
    ) {
        self.collapsedGroups = collapsedGroups
        self.expandedRows = expandedRows
    }

    public func isGroupExpanded(_ category: ProcessCategory) -> Bool {
        !collapsedGroups.contains(category)
    }

    public func isRowExpanded(_ rowID: String) -> Bool {
        expandedRows.contains(rowID)
    }

    public mutating func toggleGroup(_ category: ProcessCategory) {
        if collapsedGroups.contains(category) {
            collapsedGroups.remove(category)
        } else {
            collapsedGroups.insert(category)
        }
    }

    public mutating func toggleRow(_ rowID: String) {
        if expandedRows.contains(rowID) {
            expandedRows.remove(rowID)
        } else {
            expandedRows.insert(rowID)
        }
    }

    public mutating func toggle(node: ProcessRowNode) {
        switch node.kind {
        case .groupHeader:
            toggleGroup(node.category)
        case .appGroup, .process:
            if node.hasChildren {
                toggleRow(node.id)
            }
        case .window:
            break
        }
    }
}

/// Immutable display row ready for SwiftUI table/list rendering.
public struct ProcessRowNode: Identifiable, Sendable, Equatable {
    public let id: String
    public let kind: ProcessRowKind
    public let category: ProcessCategory
    public let depth: Int
    public let hasChildren: Bool
    public let isExpanded: Bool
    public let isAutoExpanded: Bool
    public let childCount: Int
    public let groupProcessCount: Int
    public let title: String
    public let subtitle: String?
    public let pidLabel: String
    public let process: ProcessInfoItem?
    public let childProcesses: [ProcessInfoItem]
    public let windowTitle: String?
    public let totals: ProcessColumnTotals
    public let heat: ProcessHeatProfile
    public let isMatchedBySearch: Bool

    public init(
        id: String,
        kind: ProcessRowKind,
        category: ProcessCategory,
        depth: Int,
        hasChildren: Bool,
        isExpanded: Bool,
        isAutoExpanded: Bool = false,
        childCount: Int = 0,
        groupProcessCount: Int = 0,
        title: String,
        subtitle: String? = nil,
        pidLabel: String = "",
        process: ProcessInfoItem? = nil,
        childProcesses: [ProcessInfoItem] = [],
        windowTitle: String? = nil,
        totals: ProcessColumnTotals,
        heat: ProcessHeatProfile,
        isMatchedBySearch: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.category = category
        self.depth = depth
        self.hasChildren = hasChildren
        self.isExpanded = isExpanded
        self.isAutoExpanded = isAutoExpanded
        self.childCount = childCount
        self.groupProcessCount = groupProcessCount
        self.title = title
        self.subtitle = subtitle
        self.pidLabel = pidLabel
        self.process = process
        self.childProcesses = childProcesses
        self.windowTitle = windowTitle
        self.totals = totals
        self.heat = heat
        self.isMatchedBySearch = isMatchedBySearch
    }

    /// Stable ID for a category section header row.
    public static func groupHeaderID(for category: ProcessCategory) -> String {
        "group:\(category.rawValue)"
    }

    /// Stable ID for an individual process row.
    public static func processRowID(pid: Int32) -> String {
        "proc:\(pid)"
    }

    /// Stable ID for a child window row attached to a process.
    public static func windowRowID(ownerID: String, index: Int) -> String {
        "win:\(ownerID):\(index)"
    }
}

/// Complete output of `ProcessModelBuilder.build(...)`.
public struct ProcessBuildResult: Sendable, Equatable {
    public let rows: [ProcessRowNode]
    public let tableTotals: ProcessColumnTotals
    public let visibleProcessCount: Int
    public let totalProcessCount: Int
    public let rowOrder: [String]
    public let usesCategorySections: Bool

    public init(
        rows: [ProcessRowNode],
        tableTotals: ProcessColumnTotals,
        visibleProcessCount: Int,
        totalProcessCount: Int,
        rowOrder: [String],
        usesCategorySections: Bool
    ) {
        self.rows = rows
        self.tableTotals = tableTotals
        self.visibleProcessCount = visibleProcessCount
        self.totalProcessCount = totalProcessCount
        self.rowOrder = rowOrder
        self.usesCategorySections = usesCategorySections
    }
}
