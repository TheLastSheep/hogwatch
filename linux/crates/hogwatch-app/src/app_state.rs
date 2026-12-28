use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use egui::TextureHandle;
use hogwatch_history::{
    HistoryAnomalyEvent, HistoryCatalogSummary, HistoryProcessSort, HistorySnapshotResult,
    HistoryTimeseriesResult, HourlyHeatmapCell, TopHistoricalProcess,
};
use hogwatch_model::{
    AppPage, AppSettings, AppThemeStyle, FileLockHolder, HistoryMetricKind, HistoryRangePreset,
    OverviewStripMode, ProcessCategory, ProcessRuleMatchType, SearchTarget, ServiceStatus,
    SettingsLoadResult, SettingsStore, SocketProtocol, SocketState, StartupItem, TrayStyle,
    WindowsServiceDomain, WindowsStartupLocation,
};

use crate::history_worker::{HistoryQueryRequest, HistoryQueryWorker};
use crate::runtime::AppRuntime;
use crate::tray::TrayController;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NoticeKind {
    Info,
    Warning,
    Error,
}

#[derive(Debug, Clone)]
pub struct BannerNotice {
    pub id: u64,
    pub kind: NoticeKind,
    pub text: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum ProcessSortColumn {
    Name,
    Pid,
    #[default]
    Cpu,
    Memory,
    Disk,
    Threads,
    Handles,
    Priority,
}

#[derive(Debug, Default)]
pub struct ProcessPageState {
    pub category_filter: Option<ProcessCategory>,
    pub sort_column: ProcessSortColumn,
    pub sort_descending: bool,
    pub selected_pid: Option<u32>,
    pub pending_terminate: Option<(u32, String)>,
}

impl ProcessPageState {
    pub fn new() -> Self {
        Self {
            sort_column: ProcessSortColumn::Cpu,
            sort_descending: true,
            ..Self::default()
        }
    }
}

#[derive(Debug)]
pub struct HistoryPageState {
    pub range_preset: HistoryRangePreset,
    pub custom_hours: f64,
    pub selected_metric: HistoryMetricKind,
    pub process_sort: HistoryProcessSort,
    pub snapshot_ts_input: String,
    pub snapshot_target_ts: Option<f64>,
    pub selected_anomaly_idx: Option<usize>,
    pub catalog: Option<HistoryCatalogSummary>,
    pub timeseries: Option<HistoryTimeseriesResult>,
    pub heatmap: Vec<HourlyHeatmapCell>,
    pub top_processes: Vec<TopHistoricalProcess>,
    pub snapshot_result: Option<HistorySnapshotResult>,
    pub anomalies: Vec<HistoryAnomalyEvent>,
    pub last_query_error: Option<String>,
    pub last_refreshed_at: Option<Instant>,
    pub dirty: bool,
    pub in_flight: bool,
}

impl Default for HistoryPageState {
    fn default() -> Self {
        Self {
            range_preset: HistoryRangePreset::LastHour,
            custom_hours: 12.0,
            selected_metric: HistoryMetricKind::Cpu,
            process_sort: HistoryProcessSort::Cpu,
            snapshot_ts_input: String::new(),
            snapshot_target_ts: None,
            selected_anomaly_idx: None,
            catalog: None,
            timeseries: None,
            heatmap: Vec::new(),
            top_processes: Vec::new(),
            snapshot_result: None,
            anomalies: Vec::new(),
            last_query_error: None,
            last_refreshed_at: None,
            dirty: true,
            in_flight: false,
        }
    }
}

#[derive(Debug, Default)]
pub struct NetworkPageState {
    pub protocol_filter: Option<SocketProtocol>,
    pub state_filter: Option<SocketState>,
    pub selected_conn_idx: Option<usize>,
}

#[derive(Debug, Default)]
pub struct ServicesPageState {
    pub status_filter: Option<ServiceStatus>,
    pub domain_filter: Option<WindowsServiceDomain>,
    pub selected_service_name: Option<String>,
}

#[derive(Debug, Default)]
pub struct StartupPageState {
    pub location_filter: Option<WindowsStartupLocation>,
    pub selected_id: Option<String>,
}

#[derive(Debug)]
pub struct ComponentsPageState {
    pub lock_path_input: String,
    pub lock_results: Vec<FileLockHolder>,
    pub lock_checked: bool,
    pub lock_error: Option<String>,
    pub rule_match_value: String,
    pub rule_match_type: ProcessRuleMatchType,
    pub rule_enable_nice: bool,
    pub rule_target_nice: i32,
    pub rule_efficiency: Option<bool>,
    pub rule_note: String,
}

impl Default for ComponentsPageState {
    fn default() -> Self {
        Self {
            lock_path_input: String::new(),
            lock_results: Vec::new(),
            lock_checked: false,
            lock_error: None,
            rule_match_value: String::new(),
            rule_match_type: ProcessRuleMatchType::Name,
            rule_enable_nice: true,
            rule_target_nice: 5,
            rule_efficiency: Some(true),
            rule_note: String::new(),
        }
    }
}

#[derive(Default)]
pub struct SettingsPageState {
    pub export_json: String,
    pub import_json: String,
    pub status_message: Option<(bool, String)>,
    pub mcp_copied_at: Option<Instant>,
    pub tray_textures: HashMap<TrayStyle, TextureHandle>,
}

/// Complete GUI application state shared across `eframe::App` and all 9 views.
pub struct HogWatchAppState {
    pub runtime: Arc<AppRuntime>,
    pub history_worker: Option<HistoryQueryWorker>,
    pub settings: AppSettings,
    pub settings_store: Option<SettingsStore>,
    pub active_page: AppPage,
    pub search_query: String,
    pub focus_search_requested: bool,
    pub inspector_open: bool,
    pub window_visible: bool,
    pub allow_quit: bool,
    pub notices: Vec<BannerNotice>,
    next_notice_id: u64,
    pub tray: TrayController,
    pub last_backdrop_applied: Option<(AppThemeStyle, bool)>,
    pub settings_dirty_at: Option<Instant>,
    pub processes: ProcessPageState,
    pub history: HistoryPageState,
    pub network: NetworkPageState,
    pub services: ServicesPageState,
    pub startup: StartupPageState,
    pub components: ComponentsPageState,
    pub settings_ui: SettingsPageState,
}

impl HogWatchAppState {
    pub fn new(
        runtime: Arc<AppRuntime>,
        settings_load: SettingsLoadResult,
        settings_store: Option<SettingsStore>,
        history_fallback_warning: Option<String>,
        tray: TrayController,
        start_hidden: bool,
    ) -> Self {
        let history_worker = runtime
            .history_store()
            .cloned()
            .map(HistoryQueryWorker::spawn);
        let mut state = Self {
            runtime,
            history_worker,
            settings: settings_load.settings,
            settings_store,
            active_page: AppPage::Processes,
            search_query: String::new(),
            focus_search_requested: false,
            inspector_open: true,
            window_visible: !start_hidden,
            allow_quit: false,
            notices: Vec::new(),
            next_notice_id: 1,
            tray,
            last_backdrop_applied: None,
            settings_dirty_at: None,
            processes: ProcessPageState::new(),
            history: HistoryPageState::default(),
            network: NetworkPageState::default(),
            services: ServicesPageState::default(),
            startup: StartupPageState::default(),
            components: ComponentsPageState::default(),
            settings_ui: SettingsPageState::default(),
        };

        if settings_load.recovered_from_corrupt {
            let path_label = settings_load
                .corrupt_backup_path
                .as_ref()
                .map(|p| p.display().to_string())
                .unwrap_or_else(|| "settings.json.corrupt".to_string());
            state.push_notice(
                NoticeKind::Warning,
                format!(
                    "Corrupt or oversized settings file was backed up to {path_label}; defaults restored."
                ),
            );
        }
        if let Some(msg) = history_fallback_warning {
            state.push_notice(NoticeKind::Warning, msg);
        }
        if let Some(msg) = state.tray.warning.clone() {
            state.push_notice(NoticeKind::Info, msg);
        }
        state
    }

    pub fn push_notice(&mut self, kind: NoticeKind, text: impl Into<String>) {
        let id = self.next_notice_id;
        self.next_notice_id += 1;
        self.notices.push(BannerNotice {
            id,
            kind,
            text: text.into(),
        });
        if self.notices.len() > 6 {
            self.notices.remove(0);
        }
    }

    pub fn dismiss_notice(&mut self, id: u64) {
        self.notices.retain(|n| n.id != id);
    }

    pub fn mark_settings_changed(&mut self, immediate_save: bool) {
        self.settings.sanitize();
        self.runtime
            .sync_settings(&self.settings, self.window_visible);
        if immediate_save {
            self.save_settings_now();
            self.settings_dirty_at = None;
        } else {
            self.settings_dirty_at = Some(Instant::now());
        }
    }

    pub fn flush_debounced_settings(&mut self) {
        if let Some(dirty_at) = self.settings_dirty_at {
            if dirty_at.elapsed().as_millis() >= 450 {
                self.save_settings_now();
                self.settings_dirty_at = None;
            }
        }
    }

    pub fn save_settings_now(&mut self) {
        if let Some(store) = &self.settings_store {
            if let Err(err) = store.save(&self.settings) {
                self.push_notice(
                    NoticeKind::Error,
                    format!("Failed to persist settings: {err}"),
                );
            }
        }
    }

    /// Dispatches an asynchronous history query batch to `HistoryQueryWorker` without blocking UI.
    pub fn request_history_refresh(
        &mut self,
        now_ts: f64,
        ctx: Option<egui::Context>,
        force_heatmap: bool,
    ) {
        let Some(worker) = &self.history_worker else {
            self.history.last_query_error = Some("History store is unavailable".into());
            self.history.dirty = false;
            self.history.last_refreshed_at = Some(Instant::now());
            return;
        };

        self.history.dirty = false;
        self.history.in_flight = true;
        worker.request(HistoryQueryRequest {
            now_ts,
            range_preset: self.history.range_preset,
            custom_hours: self.history.custom_hours,
            selected_metric: self.history.selected_metric,
            process_sort: self.history.process_sort,
            snapshot_target_ts: self.history.snapshot_target_ts,
            force_heatmap,
            egui_ctx: ctx,
        });
    }

    /// Applies the newest completed result from `HistoryQueryWorker`, if any.
    pub fn poll_history_results(&mut self) {
        let Some(worker) = &self.history_worker else {
            return;
        };
        if let Some(res) = worker.try_recv_latest() {
            if res.catalog.is_some() {
                self.history.catalog = res.catalog;
            }
            if res.timeseries.is_some() {
                self.history.timeseries = res.timeseries;
            }
            if let Some(cells) = res.heatmap {
                self.history.heatmap = cells;
            }
            self.history.top_processes = res.top_processes;
            self.history.anomalies = res.anomalies;
            if res.snapshot_result.is_some() || self.history.snapshot_target_ts.is_none() {
                self.history.snapshot_result = res.snapshot_result;
            }
            self.history.last_query_error = res.error;
            self.history.last_refreshed_at = Some(Instant::now());
            self.history.in_flight = false;
        }
    }
}

/// Evaluates whether the top live overview strip should render on `page` under `mode`.
pub const fn should_show_overview_strip(mode: OverviewStripMode, page: AppPage) -> bool {
    match mode {
        OverviewStripMode::Always => true,
        OverviewStripMode::Hidden => false,
        OverviewStripMode::Auto => page.shows_auto_overview_strip(),
    }
}

/// Applies `Ctrl+1..9` page jump and `Ctrl+F` search focus logic.
/// Returns `true` if a shortcut action was triggered.
pub fn apply_navigation_shortcut(
    active_page: &mut AppPage,
    focus_search_requested: &mut bool,
    ctrl_or_cmd: bool,
    digit: Option<u8>,
    f_pressed: bool,
) -> bool {
    if !ctrl_or_cmd {
        return false;
    }
    if let Some(d) = digit {
        if let Some(page) = AppPage::from_shortcut_digit(d) {
            *active_page = page;
            return true;
        }
    }
    if f_pressed && active_page.search_target() != SearchTarget::None {
        *focus_search_requested = true;
        return true;
    }
    false
}

/// Handles main window close requests when `keep_in_menu_bar_on_close` is active.
/// Returns `true` if the application should proceed closing, `false` to hide to tray instead.
pub fn handle_window_close(
    keep_in_tray: bool,
    allow_quit: bool,
    window_visible: &mut bool,
) -> bool {
    if allow_quit || !keep_in_tray {
        true
    } else {
        *window_visible = false;
        false
    }
}

/// Checks whether a startup item's executable target exists (`targetExists`).
pub fn startup_target_exists(item: &StartupItem) -> bool {
    let Some(raw) = item.executable_path.as_deref() else {
        return false;
    };
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return false;
    }
    #[cfg(windows)]
    {
        let expanded = hogwatch_win_sys::expand_windows_env_vars(trimmed);
        Path::new(&expanded).exists()
    }
    #[cfg(not(windows))]
    {
        if trimmed.starts_with('/') {
            Path::new(trimmed).exists()
        } else {
            !trimmed.to_ascii_lowercase().contains("missing")
        }
    }
}

pub fn range_preset_seconds(preset: HistoryRangePreset, custom_hours: f64) -> f64 {
    match preset {
        HistoryRangePreset::LastHour => 3_600.0,
        HistoryRangePreset::Last6Hours => 6.0 * 3_600.0,
        HistoryRangePreset::Last24Hours => 86_400.0,
        HistoryRangePreset::Last7Days => 7.0 * 86_400.0,
        HistoryRangePreset::Last30Days => 30.0 * 86_400.0,
        HistoryRangePreset::Custom => custom_hours.clamp(0.25, 24.0 * 30.0) * 3_600.0,
    }
}

pub fn current_unix_seconds() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

pub fn mcp_client_config_snippet() -> String {
    let bin = if cfg!(windows) {
        "hogwatch.exe"
    } else {
        "hogwatch-app"
    };
    serde_json::json!({
        "mcpServers": {
            "hogwatch": {
                "command": bin,
                "args": ["--mcp"]
            }
        }
    })
    .to_string()
}
