use serde::{Deserialize, Serialize};
use uuid::Uuid;

pub const SAMPLE_INTERVAL_MIN: f64 = 0.25;
pub const SAMPLE_INTERVAL_MAX: f64 = 60.0;
pub const BACKGROUND_SAMPLE_INTERVAL_MIN: f64 = 1.0;
pub const BACKGROUND_SAMPLE_INTERVAL_MAX: f64 = 60.0;
pub const HISTORY_RETENTION_MIN_DAYS: u32 = 1;
pub const HISTORY_RETENTION_MAX_DAYS: u32 = 365;
pub const HUD_OPACITY_MIN: f64 = 0.2;
pub const HUD_OPACITY_MAX: f64 = 1.0;
pub const HUD_WARNING_THRESHOLD_MIN: f64 = 40.0;
pub const HUD_WARNING_THRESHOLD_MAX: f64 = 90.0;
pub const HUD_CRITICAL_THRESHOLD_MIN: f64 = 50.0;
pub const HUD_CRITICAL_THRESHOLD_MAX: f64 = 99.0;
pub const PROCESS_NICE_MIN: i32 = -20;
pub const PROCESS_NICE_MAX: i32 = 20;

/// UI language (`zh-Hans` default or `en`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum AppLanguage {
    #[default]
    #[serde(rename = "zh-Hans")]
    ZhHans,
    #[serde(rename = "en")]
    En,
}

/// Appearance mode (`system`, `dark`, `light`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppThemeMode {
    #[default]
    System,
    Dark,
    Light,
}

/// Seven visual theme styles defined in `spec/theme-tokens.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppThemeStyle {
    ObsidianDeck,
    #[default]
    AppleVibrancy,
    AuroraGlass,
    CarbonPrecision,
    MaterialTonal,
    SwissEditorial,
    NeoBrutal,
}

impl AppThemeStyle {
    pub const ALL: [Self; 7] = [
        Self::AppleVibrancy,
        Self::ObsidianDeck,
        Self::AuroraGlass,
        Self::CarbonPrecision,
        Self::MaterialTonal,
        Self::SwissEditorial,
        Self::NeoBrutal,
    ];

    pub const fn id(self) -> &'static str {
        match self {
            Self::ObsidianDeck => "obsidianDeck",
            Self::AppleVibrancy => "appleVibrancy",
            Self::AuroraGlass => "auroraGlass",
            Self::CarbonPrecision => "carbonPrecision",
            Self::MaterialTonal => "materialTonal",
            Self::SwissEditorial => "swissEditorial",
            Self::NeoBrutal => "neoBrutal",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum NavPosition {
    #[default]
    Top,
    Sidebar,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum OverviewStripMode {
    #[default]
    Auto,
    Always,
    Hidden,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ByteUnitMode {
    Binary,
    #[default]
    Iec,
    Decimal,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum NetRateUnitMode {
    #[default]
    BytesPerSec,
    BitsPerSec,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TrayStyle {
    AppIcon,
    #[default]
    SparkColumns,
    RingGauge,
    PercentNumber,
    RunningCat,
}

impl TrayStyle {
    pub const ALL: [Self; 5] = [
        Self::AppIcon,
        Self::SparkColumns,
        Self::RingGauge,
        Self::PercentNumber,
        Self::RunningCat,
    ];
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TrayClickMode {
    #[default]
    Popover,
    Menu,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProcessRuleMatchType {
    #[default]
    Name,
    BundleId,
    PathPrefix,
}

/// Automated priority / EcoQoS rule applied when matching processes launch.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct ProcessRule {
    pub id: Uuid,
    pub match_value: String,
    pub match_type: ProcessRuleMatchType,
    #[serde(default)]
    pub target_nice: Option<i32>,
    #[serde(default)]
    pub efficiency_mode: Option<bool>,
    pub is_enabled: bool,
    #[serde(default)]
    pub note: Option<String>,
}

impl ProcessRule {
    pub fn sanitize(&mut self) {
        if let Some(nice) = self.target_nice {
            self.target_nice = Some(nice.clamp(PROCESS_NICE_MIN, PROCESS_NICE_MAX));
        }
    }
}

/// Portable desktop HUD settings (without machine-local screen coordinates).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct ExportedDesktopHudConfig {
    pub enabled: bool,
    pub always_on_top: bool,
    pub compact_mode: bool,
    pub opacity: f64,
    pub show_cpu: bool,
    pub show_memory: bool,
    pub show_disk: bool,
    pub show_network: bool,
    pub show_gpu: bool,
    pub show_battery: bool,
    #[serde(default = "default_true")]
    pub show_temp_power: bool,
    #[serde(default = "default_hud_warning_threshold")]
    pub warning_threshold: f64,
    #[serde(default = "default_hud_critical_threshold")]
    pub critical_threshold: f64,
}

impl Default for ExportedDesktopHudConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            always_on_top: true,
            compact_mode: false,
            opacity: 0.88,
            show_cpu: true,
            show_memory: true,
            show_disk: true,
            show_network: true,
            show_gpu: false,
            show_battery: false,
            show_temp_power: true,
            warning_threshold: 75.0,
            critical_threshold: 90.0,
        }
    }
}

/// Desktop HUD settings persisted locally, including machine-local `origin_x` / `origin_y`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct DesktopHudConfig {
    pub enabled: bool,
    pub always_on_top: bool,
    pub compact_mode: bool,
    pub opacity: f64,
    pub show_cpu: bool,
    pub show_memory: bool,
    pub show_disk: bool,
    pub show_network: bool,
    pub show_gpu: bool,
    pub show_battery: bool,
    pub show_temp_power: bool,
    pub warning_threshold: f64,
    pub critical_threshold: f64,
    pub origin_x: Option<f64>,
    pub origin_y: Option<f64>,
}

impl Default for DesktopHudConfig {
    fn default() -> Self {
        Self::from_exported(&ExportedDesktopHudConfig::default(), None, None)
    }
}

impl DesktopHudConfig {
    pub fn from_exported(
        exported: &ExportedDesktopHudConfig,
        origin_x: Option<f64>,
        origin_y: Option<f64>,
    ) -> Self {
        Self {
            enabled: exported.enabled,
            always_on_top: exported.always_on_top,
            compact_mode: exported.compact_mode,
            opacity: clamp_finite(exported.opacity, HUD_OPACITY_MIN, HUD_OPACITY_MAX, 0.88),
            show_cpu: exported.show_cpu,
            show_memory: exported.show_memory,
            show_disk: exported.show_disk,
            show_network: exported.show_network,
            show_gpu: exported.show_gpu,
            show_battery: exported.show_battery,
            show_temp_power: exported.show_temp_power,
            warning_threshold: clamp_finite(
                exported.warning_threshold,
                HUD_WARNING_THRESHOLD_MIN,
                HUD_WARNING_THRESHOLD_MAX,
                75.0,
            ),
            critical_threshold: clamp_finite(
                exported.critical_threshold,
                HUD_CRITICAL_THRESHOLD_MIN,
                HUD_CRITICAL_THRESHOLD_MAX,
                90.0,
            ),
            origin_x,
            origin_y,
        }
    }

    pub fn to_exported(&self) -> ExportedDesktopHudConfig {
        ExportedDesktopHudConfig {
            enabled: self.enabled,
            always_on_top: self.always_on_top,
            compact_mode: self.compact_mode,
            opacity: clamp_finite(self.opacity, HUD_OPACITY_MIN, HUD_OPACITY_MAX, 0.88),
            show_cpu: self.show_cpu,
            show_memory: self.show_memory,
            show_disk: self.show_disk,
            show_network: self.show_network,
            show_gpu: self.show_gpu,
            show_battery: self.show_battery,
            show_temp_power: self.show_temp_power,
            warning_threshold: clamp_finite(
                self.warning_threshold,
                HUD_WARNING_THRESHOLD_MIN,
                HUD_WARNING_THRESHOLD_MAX,
                75.0,
            ),
            critical_threshold: clamp_finite(
                self.critical_threshold,
                HUD_CRITICAL_THRESHOLD_MIN,
                HUD_CRITICAL_THRESHOLD_MAX,
                90.0,
            ),
        }
    }

    pub fn sanitize(&mut self) {
        self.opacity = clamp_finite(self.opacity, HUD_OPACITY_MIN, HUD_OPACITY_MAX, 0.88);
        self.warning_threshold = clamp_finite(
            self.warning_threshold,
            HUD_WARNING_THRESHOLD_MIN,
            HUD_WARNING_THRESHOLD_MAX,
            75.0,
        );
        self.critical_threshold = clamp_finite(
            self.critical_threshold,
            HUD_CRITICAL_THRESHOLD_MIN,
            HUD_CRITICAL_THRESHOLD_MAX,
            90.0,
        );
    }
}

/// Machine-local main window geometry.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowFrame {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    #[serde(default)]
    pub maximized: bool,
}

pub(crate) fn clamp_finite(value: f64, min: f64, max: f64, fallback: f64) -> f64 {
    if value.is_finite() {
        value.clamp(min, max)
    } else {
        fallback
    }
}

fn default_true() -> bool {
    true
}

fn default_hud_warning_threshold() -> f64 {
    75.0
}

fn default_hud_critical_threshold() -> f64 {
    90.0
}
