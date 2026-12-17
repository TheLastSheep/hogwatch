use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};

pub use crate::settings_store::{SettingsError, SettingsLoadResult, SettingsStore};
pub use crate::settings_types::{
    AppLanguage, AppThemeMode, AppThemeStyle, ByteUnitMode, DesktopHudConfig,
    ExportedDesktopHudConfig, NavPosition, NetRateUnitMode, OverviewStripMode, ProcessRule,
    ProcessRuleMatchType, TrayClickMode, TrayStyle, WindowFrame, BACKGROUND_SAMPLE_INTERVAL_MAX,
    BACKGROUND_SAMPLE_INTERVAL_MIN, HISTORY_RETENTION_MAX_DAYS, HISTORY_RETENTION_MIN_DAYS,
    HUD_CRITICAL_THRESHOLD_MAX, HUD_CRITICAL_THRESHOLD_MIN, HUD_OPACITY_MAX, HUD_OPACITY_MIN,
    HUD_WARNING_THRESHOLD_MAX, HUD_WARNING_THRESHOLD_MIN, PROCESS_NICE_MAX, PROCESS_NICE_MIN,
    SAMPLE_INTERVAL_MAX, SAMPLE_INTERVAL_MIN,
};

use crate::settings_types::clamp_finite;

/// Maximum settings JSON import payload size (4 MiB) per `spec/settings-schema.json`.
pub const MAX_IMPORT_BYTES: usize = 4_194_304;

/// Portable settings export envelope version.
pub const SETTINGS_SCHEMA_VERSION: u32 = 1;

/// All 24 portable fields matching `spec/settings-schema.json`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct ExportableSettings {
    pub language: AppLanguage,
    pub theme_mode: AppThemeMode,
    #[serde(default)]
    pub theme_style: AppThemeStyle,
    pub nav_position: NavPosition,
    pub overview_strip_mode: OverviewStripMode,
    pub sample_interval_seconds: f64,
    #[serde(default = "default_background_sample_interval")]
    pub background_sample_interval_seconds: f64,
    pub byte_unit_mode: ByteUnitMode,
    pub net_rate_unit_mode: NetRateUnitMode,
    pub temperature_fahrenheit: bool,
    pub tray_style: TrayStyle,
    #[serde(default)]
    pub tray_click_mode: TrayClickMode,
    pub show_menu_bar_extra: bool,
    pub keep_in_menu_bar_on_close: bool,
    pub global_hotkey_enabled: bool,
    pub history_enabled: bool,
    pub history_retention_days: u32,
    pub process_rules: Vec<ProcessRule>,
    pub hidden_devices: Vec<String>,
    pub device_order: Vec<String>,
    pub desktop_hud: ExportedDesktopHudConfig,
    pub show_kernel_cpu_overlay: bool,
    pub compact_process_rows: bool,
    pub confirm_process_termination: bool,
}

impl Default for ExportableSettings {
    fn default() -> Self {
        Self::from(&AppSettings::default())
    }
}

impl ExportableSettings {
    pub fn sanitize(&mut self) {
        self.sample_interval_seconds = clamp_finite(
            self.sample_interval_seconds,
            SAMPLE_INTERVAL_MIN,
            SAMPLE_INTERVAL_MAX,
            1.0,
        );
        self.background_sample_interval_seconds = clamp_finite(
            self.background_sample_interval_seconds,
            BACKGROUND_SAMPLE_INTERVAL_MIN,
            BACKGROUND_SAMPLE_INTERVAL_MAX,
            5.0,
        );
        self.history_retention_days = self
            .history_retention_days
            .clamp(HISTORY_RETENTION_MIN_DAYS, HISTORY_RETENTION_MAX_DAYS);
        self.desktop_hud.opacity = clamp_finite(
            self.desktop_hud.opacity,
            HUD_OPACITY_MIN,
            HUD_OPACITY_MAX,
            0.88,
        );
        self.desktop_hud.warning_threshold = clamp_finite(
            self.desktop_hud.warning_threshold,
            HUD_WARNING_THRESHOLD_MIN,
            HUD_WARNING_THRESHOLD_MAX,
            75.0,
        );
        self.desktop_hud.critical_threshold = clamp_finite(
            self.desktop_hud.critical_threshold,
            HUD_CRITICAL_THRESHOLD_MIN,
            HUD_CRITICAL_THRESHOLD_MAX,
            90.0,
        );
        for rule in &mut self.process_rules {
            rule.sanitize();
        }
    }
}

impl From<&AppSettings> for ExportableSettings {
    fn from(s: &AppSettings) -> Self {
        let mut exported = Self {
            language: s.language,
            theme_mode: s.theme_mode,
            theme_style: s.theme_style,
            nav_position: s.nav_position,
            overview_strip_mode: s.overview_strip_mode,
            sample_interval_seconds: s.sample_interval_seconds,
            background_sample_interval_seconds: s.background_sample_interval_seconds,
            byte_unit_mode: s.byte_unit_mode,
            net_rate_unit_mode: s.net_rate_unit_mode,
            temperature_fahrenheit: s.temperature_fahrenheit,
            tray_style: s.tray_style,
            tray_click_mode: s.tray_click_mode,
            show_menu_bar_extra: s.show_menu_bar_extra,
            keep_in_menu_bar_on_close: s.keep_in_menu_bar_on_close,
            global_hotkey_enabled: s.global_hotkey_enabled,
            history_enabled: s.history_enabled,
            history_retention_days: s.history_retention_days,
            process_rules: s.process_rules.clone(),
            hidden_devices: s.hidden_devices.clone(),
            device_order: s.device_order.clone(),
            desktop_hud: s.desktop_hud.to_exported(),
            show_kernel_cpu_overlay: s.show_kernel_cpu_overlay,
            compact_process_rows: s.compact_process_rows,
            confirm_process_termination: s.confirm_process_termination,
        };
        exported.sanitize();
        exported
    }
}

/// Complete local application settings (24 portable fields + 6 machine-local preserved fields).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct AppSettings {
    pub language: AppLanguage,
    pub theme_mode: AppThemeMode,
    pub theme_style: AppThemeStyle,
    pub nav_position: NavPosition,
    pub overview_strip_mode: OverviewStripMode,
    pub sample_interval_seconds: f64,
    pub background_sample_interval_seconds: f64,
    pub byte_unit_mode: ByteUnitMode,
    pub net_rate_unit_mode: NetRateUnitMode,
    pub temperature_fahrenheit: bool,
    pub tray_style: TrayStyle,
    pub tray_click_mode: TrayClickMode,
    pub show_menu_bar_extra: bool,
    pub keep_in_menu_bar_on_close: bool,
    pub global_hotkey_enabled: bool,
    pub history_enabled: bool,
    pub history_retention_days: u32,
    pub process_rules: Vec<ProcessRule>,
    pub hidden_devices: Vec<String>,
    pub device_order: Vec<String>,
    pub desktop_hud: DesktopHudConfig,
    pub show_kernel_cpu_overlay: bool,
    pub compact_process_rows: bool,
    pub confirm_process_termination: bool,

    // Machine-local preserved fields (never exported or overwritten on import).
    pub history_folder: Option<String>,
    pub launch_at_login: bool,
    pub ai_access_enabled: bool,
    pub window_frame: Option<WindowFrame>,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            language: AppLanguage::ZhHans,
            theme_mode: AppThemeMode::System,
            theme_style: AppThemeStyle::AppleVibrancy,
            nav_position: NavPosition::Top,
            overview_strip_mode: OverviewStripMode::Auto,
            sample_interval_seconds: 1.0,
            background_sample_interval_seconds: 5.0,
            byte_unit_mode: ByteUnitMode::Iec,
            net_rate_unit_mode: NetRateUnitMode::BytesPerSec,
            temperature_fahrenheit: false,
            tray_style: TrayStyle::SparkColumns,
            tray_click_mode: TrayClickMode::Popover,
            show_menu_bar_extra: true,
            keep_in_menu_bar_on_close: true,
            global_hotkey_enabled: true,
            history_enabled: true,
            history_retention_days: 30,
            process_rules: Vec::new(),
            hidden_devices: Vec::new(),
            device_order: Vec::new(),
            desktop_hud: DesktopHudConfig::default(),
            show_kernel_cpu_overlay: true,
            compact_process_rows: false,
            confirm_process_termination: true,
            history_folder: None,
            launch_at_login: false,
            ai_access_enabled: false,
            window_frame: None,
        }
    }
}

impl AppSettings {
    /// Clamps all bounded fields and rule nice values into valid contract ranges.
    pub fn sanitize(&mut self) {
        self.sample_interval_seconds = clamp_finite(
            self.sample_interval_seconds,
            SAMPLE_INTERVAL_MIN,
            SAMPLE_INTERVAL_MAX,
            1.0,
        );
        self.background_sample_interval_seconds = clamp_finite(
            self.background_sample_interval_seconds,
            BACKGROUND_SAMPLE_INTERVAL_MIN,
            BACKGROUND_SAMPLE_INTERVAL_MAX,
            5.0,
        );
        self.history_retention_days = self
            .history_retention_days
            .clamp(HISTORY_RETENTION_MIN_DAYS, HISTORY_RETENTION_MAX_DAYS);
        self.desktop_hud.sanitize();
        for rule in &mut self.process_rules {
            rule.sanitize();
        }
    }

    /// Merges imported portable settings while preserving all 6 machine-local fields.
    pub fn apply_exported(&self, exported: &ExportableSettings) -> Self {
        let mut next = Self {
            language: exported.language,
            theme_mode: exported.theme_mode,
            theme_style: exported.theme_style,
            nav_position: exported.nav_position,
            overview_strip_mode: exported.overview_strip_mode,
            sample_interval_seconds: exported.sample_interval_seconds,
            background_sample_interval_seconds: exported.background_sample_interval_seconds,
            byte_unit_mode: exported.byte_unit_mode,
            net_rate_unit_mode: exported.net_rate_unit_mode,
            temperature_fahrenheit: exported.temperature_fahrenheit,
            tray_style: exported.tray_style,
            tray_click_mode: exported.tray_click_mode,
            show_menu_bar_extra: exported.show_menu_bar_extra,
            keep_in_menu_bar_on_close: exported.keep_in_menu_bar_on_close,
            global_hotkey_enabled: exported.global_hotkey_enabled,
            history_enabled: exported.history_enabled,
            history_retention_days: exported.history_retention_days,
            process_rules: exported.process_rules.clone(),
            hidden_devices: exported.hidden_devices.clone(),
            device_order: exported.device_order.clone(),
            desktop_hud: DesktopHudConfig::from_exported(
                &exported.desktop_hud,
                self.desktop_hud.origin_x,
                self.desktop_hud.origin_y,
            ),
            show_kernel_cpu_overlay: exported.show_kernel_cpu_overlay,
            compact_process_rows: exported.compact_process_rows,
            confirm_process_termination: exported.confirm_process_termination,
            history_folder: self.history_folder.clone(),
            launch_at_login: self.launch_at_login,
            ai_access_enabled: self.ai_access_enabled,
            window_frame: self.window_frame.clone(),
        };
        next.sanitize();
        next
    }
}

/// Top-level `SettingsExportEnvelope` v1 JSON payload.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct SettingsExportEnvelope {
    pub schema_version: u32,
    pub exported_at: DateTime<Utc>,
    pub settings: ExportableSettings,
}

fn default_background_sample_interval() -> f64 {
    5.0
}
