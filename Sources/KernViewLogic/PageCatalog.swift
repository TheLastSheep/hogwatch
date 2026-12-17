import KernCore
import Foundation

/// Identifies what the global search bar (`⌘F`) targets on a given page.
public enum PageSearchTarget: String, Sendable, Codable, CaseIterable, Hashable {
    case processes
    case services
    case startupItems
    case connections
    case history
    case none
}

/// The nine top-level pages in HogWatch, ordered by `⌘1`..`⌘9`.
public enum AppPage: String, Sendable, Codable, CaseIterable, Hashable, Identifiable {
    case processes
    case performance
    case history
    case network
    case services
    case startup
    case components
    case settings
    case about

    public var id: String { rawValue }

    /// 1-based shortcut index (`1` through `9`, corresponding to `⌘1`..`⌘9`).
    public var shortcutIndex: Int {
        switch self {
        case .processes: return 1
        case .performance: return 2
        case .history: return 3
        case .network: return 4
        case .services: return 5
        case .startup: return 6
        case .components: return 7
        case .settings: return 8
        case .about: return 9
        }
    }

    /// Single-character key equivalent (`"1"`..`"9"`).
    public var shortcutKeyEquivalent: String {
        String(shortcutIndex)
    }

    /// Human-readable shortcut badge (`"⌘1"`..`"⌘9"`).
    public var shortcutDisplay: String {
        "⌘\(shortcutIndex)"
    }

    /// Creates a page from a 1-based shortcut index (`1...9`).
    public init?(shortcutIndex: Int) {
        switch shortcutIndex {
        case 1: self = .processes
        case 2: self = .performance
        case 3: self = .history
        case 4: self = .network
        case 5: self = .services
        case 6: self = .startup
        case 7: self = .components
        case 8: self = .settings
        case 9: self = .about
        default: return nil
        }
    }

    /// Cycles forward or backward through the nine pages, wrapping around ends.
    public func cycle(back: Bool = false) -> AppPage {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .processes }
        let delta = back ? -1 : 1
        let nextIndex = (idx + delta + all.count) % all.count
        return all[nextIndex]
    }

    /// What `⌘F` searches when this page is active.
    public var searchTarget: PageSearchTarget {
        switch self {
        case .processes: return .processes
        case .services: return .services
        case .startup: return .startupItems
        case .network: return .connections
        case .history: return .history
        case .performance, .components, .settings, .about:
            return .none
        }
    }

    /// Whether the page uses the top search field.
    public var supportsSearch: Bool {
        searchTarget != .none
    }

    /// Whether this page opens automatically when HogWatch launches.
    public var opensAtStart: Bool {
        self == .processes
    }

    /// Whether the top live resource overview strip is displayed in `.auto` mode.
    public var showsOverviewStripInAutoMode: Bool {
        switch self {
        case .processes, .performance, .services, .startup, .network:
            return true
        case .history, .components, .settings, .about:
            return false
        }
    }

    /// Whether the page has a collapsible right-hand inspector/detail pane.
    public var supportsInspectorPanel: Bool {
        switch self {
        case .processes, .services, .startup, .network, .history:
            return true
        case .performance, .components, .settings, .about:
            return false
        }
    }

    /// SF Symbol name representing this page in top/sidebar navigation.
    public var sfSymbol: String {
        switch self {
        case .processes: return "list.bullet.rectangle"
        case .performance: return "waveform.path.ecg"
        case .services: return "gearshape.2"
        case .startup: return "bolt.circle"
        case .network: return "network"
        case .history: return "clock.arrow.circlepath"
        case .components: return "square.grid.2x2"
        case .settings: return "slider.horizontal.3"
        case .about: return "info.circle"
        }
    }

    /// Localization key for the page tab title.
    public var titleKey: L10nKey {
        switch self {
        case .processes: return .navProcesses
        case .performance: return .navPerformance
        case .services: return .navServices
        case .startup: return .navStartup
        case .network: return .navNetwork
        case .history: return .navHistory
        case .components: return .navComponents
        case .settings: return .navSettings
        case .about: return .navAbout
        }
    }

    /// Localization key for the contextual search field placeholder.
    public var searchPlaceholderKey: L10nKey {
        switch searchTarget {
        case .processes: return .searchPlaceholderProcesses
        case .services: return .searchPlaceholderServices
        case .startupItems: return .searchPlaceholderStartup
        case .connections: return .searchPlaceholderConnections
        case .history: return .searchPlaceholderHistory
        case .none: return .searchPlaceholderGlobal
        }
    }
}

/// Convenience catalog helpers for navigation bars and command menus.
public enum PageCatalog {
    public static let allPages: [AppPage] = AppPage.allCases
    public static let startPage: AppPage = .processes
    public static let primaryPages: [AppPage] = [.processes, .performance, .history, .network, .services, .startup]
    public static let utilityPages: [AppPage] = [.components, .settings, .about]

    public static func page(forShortcut index: Int) -> AppPage? {
        AppPage(shortcutIndex: index)
    }

    public static func page(forKeyEquivalent key: String) -> AppPage? {
        guard let index = Int(key.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        return AppPage(shortcutIndex: index)
    }

    public static func title(for page: AppPage, lang: AppLanguage) -> String {
        L10n.text(page.titleKey, lang: lang)
    }
}
