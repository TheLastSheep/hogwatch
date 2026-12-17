use serde::{Deserialize, Serialize};

/// Sidebar/top-bar navigation grouping from `spec/README.md`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PageGroup {
    Primary,
    Utility,
}

/// Contextual search target bound to `Ctrl+F` / `Cmd+F`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SearchTarget {
    Processes,
    None,
    History,
    Connections,
    Services,
    StartupItems,
}

/// Nine cross-platform navigation pages in exact spec order (`1`..=`9`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppPage {
    #[default]
    Processes,
    Performance,
    History,
    Network,
    Services,
    Startup,
    Components,
    Settings,
    About,
}

impl AppPage {
    /// All 9 pages in canonical order (`1`..=`9`).
    pub const ALL: [Self; 9] = [
        Self::Processes,
        Self::Performance,
        Self::History,
        Self::Network,
        Self::Services,
        Self::Startup,
        Self::Components,
        Self::Settings,
        Self::About,
    ];

    /// Stable lowercase contract identifier matching `spec/README.md`.
    pub const fn id(self) -> &'static str {
        match self {
            Self::Processes => "processes",
            Self::Performance => "performance",
            Self::History => "history",
            Self::Network => "network",
            Self::Services => "services",
            Self::Startup => "startup",
            Self::Components => "components",
            Self::Settings => "settings",
            Self::About => "about",
        }
    }

    /// 1-based keyboard shortcut digit (`1`..=`9` for `Ctrl+1`..`Ctrl+9`).
    pub const fn shortcut_digit(self) -> u8 {
        match self {
            Self::Processes => 1,
            Self::Performance => 2,
            Self::History => 3,
            Self::Network => 4,
            Self::Services => 5,
            Self::Startup => 6,
            Self::Components => 7,
            Self::Settings => 8,
            Self::About => 9,
        }
    }

    /// Resolves a `1`..=`9` shortcut digit into the matching `AppPage`.
    pub const fn from_shortcut_digit(digit: u8) -> Option<Self> {
        match digit {
            1 => Some(Self::Processes),
            2 => Some(Self::Performance),
            3 => Some(Self::History),
            4 => Some(Self::Network),
            5 => Some(Self::Services),
            6 => Some(Self::Startup),
            7 => Some(Self::Components),
            8 => Some(Self::Settings),
            9 => Some(Self::About),
            _ => None,
        }
    }

    /// Navigation group (`Primary` for 1..=6, `Utility` for 7..=9).
    pub const fn group(self) -> PageGroup {
        match self {
            Self::Processes
            | Self::Performance
            | Self::History
            | Self::Network
            | Self::Services
            | Self::Startup => PageGroup::Primary,
            Self::Components | Self::Settings | Self::About => PageGroup::Utility,
        }
    }

    /// Whether this page is active when the desktop app starts.
    pub const fn starts_on_launch(self) -> bool {
        matches!(self, Self::Processes)
    }

    /// Target collection searched by `Ctrl+F` on this page.
    pub const fn search_target(self) -> SearchTarget {
        match self {
            Self::Processes => SearchTarget::Processes,
            Self::History => SearchTarget::History,
            Self::Network => SearchTarget::Connections,
            Self::Services => SearchTarget::Services,
            Self::Startup => SearchTarget::StartupItems,
            Self::Performance | Self::Components | Self::Settings | Self::About => {
                SearchTarget::None
            }
        }
    }

    /// Whether the overview strip appears in `OverviewStripMode::Auto`.
    pub const fn shows_auto_overview_strip(self) -> bool {
        matches!(
            self,
            Self::Processes | Self::Performance | Self::Network | Self::Services | Self::Startup
        )
    }

    /// Whether this page renders a detail inspector pane.
    pub const fn has_inspector_pane(self) -> bool {
        matches!(
            self,
            Self::Processes | Self::History | Self::Network | Self::Services | Self::Startup
        )
    }

    /// Lookup key for localized page title in `i18n::tr`.
    pub const fn title_key(self) -> &'static str {
        match self {
            Self::Processes => "nav.processes",
            Self::Performance => "nav.performance",
            Self::History => "nav.history",
            Self::Network => "nav.network",
            Self::Services => "nav.services",
            Self::Startup => "nav.startup",
            Self::Components => "nav.components",
            Self::Settings => "nav.settings",
            Self::About => "nav.about",
        }
    }
}
