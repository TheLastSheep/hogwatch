//! HogWatch native Linux and cross-platform telemetry collectors and control actions.

pub mod compat;
pub mod error;
#[cfg(target_os = "linux")]
pub mod linux;
pub mod linux_parsers;
pub mod linux_proc_parsers;
pub mod mock;
mod mock_seed_hw;
mod mock_seed_procs;
mod mock_seed_sys;
pub mod traits;

pub use compat::{
    current_process_arch, format_host_architecture, host_supports_system_backdrop,
    normalize_windows_os_name, plan_dwm_attributes, supports_eco_qos, supports_system_backdrop,
    WindowsDarkModeAttr, WindowsDwmPlan, WIN10_1507_BUILD, WIN10_1709_BUILD, WIN10_1803_BUILD,
    WIN10_1809_BUILD, WIN10_20H1_BUILD, WIN11_21H2_BUILD, WIN11_22H2_BUILD,
};
pub use error::WinSysError;
#[cfg(target_os = "linux")]
pub use linux::LinuxSystemBackend;
pub use mock::MockSystemBackend;
pub use traits::{
    backdrop_for_geometry, backdrop_for_style, create_platform_backend, match_process_rule,
    nice_to_windows_priority, FileLockInspector, ProcessController, ServiceController,
    StartupScanner, SystemBackend, TelemetryProvider, WindowBackdropController,
    WindowsBackdropKind, WindowsPriorityClass,
};

/// Expands `%VAR%` environment placeholders (pass-through outside legacy Windows backends).
pub fn expand_windows_env_vars(input: &str) -> String {
    input.to_string()
}
