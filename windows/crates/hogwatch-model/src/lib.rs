//! Cross-platform contracts, domain telemetry models, settings schema/store,
//! navigation catalog, theme token registry, localization, and unit formatters.

mod history_types;
pub mod i18n;
pub mod navigation;
pub mod settings;
mod settings_store;
mod settings_types;
pub mod telemetry;
pub mod theme;
pub mod units;

pub use i18n::tr;
pub use navigation::{AppPage, PageGroup, SearchTarget};
pub use settings::{
    AppLanguage, AppSettings, AppThemeMode, AppThemeStyle, ByteUnitMode, DesktopHudConfig,
    ExportableSettings, ExportedDesktopHudConfig, NavPosition, NetRateUnitMode, OverviewStripMode,
    ProcessRule, ProcessRuleMatchType, SettingsError, SettingsExportEnvelope, SettingsLoadResult,
    SettingsStore, TrayClickMode, TrayStyle, WindowFrame, HUD_CRITICAL_THRESHOLD_MAX,
    HUD_CRITICAL_THRESHOLD_MIN, HUD_WARNING_THRESHOLD_MAX, HUD_WARNING_THRESHOLD_MIN,
    MAX_IMPORT_BYTES, SETTINGS_SCHEMA_VERSION,
};
pub use telemetry::{
    BatteryTelemetry, CoreKind, CoreLoad, CpuTelemetry, DiskTelemetry, DiskVolumeTelemetry,
    FileLockHolder, GpuTelemetry, HistoryEventSeverity, HistoryMetricKind, HistoryRangePreset,
    HostSpecs, MemoryPressureLevel, MemoryTelemetry, NetworkInterfaceTelemetry, ProcessCategory,
    ProcessInfo, ServiceInfo, ServiceStatus, SocketConnection, SocketProtocol, SocketState,
    StartupItem, SystemSnapshot, WindowsServiceDomain, WindowsStartupLocation,
};
pub use theme::{
    heat_color, CardShadow, RgbaColor, ThemeError, ThemeGeometry, ThemePalette, ThemeRegistry,
    ThemeStyleSpec, ThemeStylesMap, TypographyRole, TypographyRoles, TypographySpec,
};
pub use units::{format_bytes, format_rate, format_temp};
