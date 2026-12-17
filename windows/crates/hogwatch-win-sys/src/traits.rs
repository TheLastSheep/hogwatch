use hogwatch_model::{
    AppThemeStyle, FileLockHolder, ProcessInfo, ProcessRule, ProcessRuleMatchType, ServiceInfo,
    StartupItem, SystemSnapshot, ThemeGeometry, ThemeRegistry,
};
use serde::{Deserialize, Serialize};

use crate::error::WinSysError;

/// Windows scheduling priority class mapped from cross-platform `nice` values.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowsPriorityClass {
    Idle,
    BelowNormal,
    Normal,
    AboveNormal,
    High,
    Realtime,
}

impl WindowsPriorityClass {
    /// Returns the raw Win32 `SetPriorityClass` flag constant.
    pub const fn as_win32_flag(self) -> u32 {
        match self {
            Self::Idle => 0x0000_0040,
            Self::BelowNormal => 0x0000_4000,
            Self::Normal => 0x0000_0020,
            Self::AboveNormal => 0x0000_8000,
            Self::High => 0x0000_0080,
            Self::Realtime => 0x0000_0100,
        }
    }

    /// Converts a raw Win32 `GetPriorityClass` return value into [`WindowsPriorityClass`].
    pub const fn from_win32_flag(flag: u32) -> Option<Self> {
        match flag {
            0x0000_0040 => Some(Self::Idle),
            0x0000_4000 => Some(Self::BelowNormal),
            0x0000_0020 => Some(Self::Normal),
            0x0000_8000 => Some(Self::AboveNormal),
            0x0000_0080 => Some(Self::High),
            0x0000_0100 => Some(Self::Realtime),
            _ => None,
        }
    }

    /// Returns a representative POSIX-style `nice` value in `-20..=20` for this class.
    pub const fn canonical_nice(self) -> i8 {
        match self {
            Self::Idle => 15,
            Self::BelowNormal => 5,
            Self::Normal => 0,
            Self::AboveNormal => -5,
            Self::High => -15,
            Self::Realtime => -20,
        }
    }

    /// Returns the human-readable Win32 priority class identifier.
    pub const fn label(self) -> &'static str {
        match self {
            Self::Idle => "Idle",
            Self::BelowNormal => "BelowNormal",
            Self::Normal => "Normal",
            Self::AboveNormal => "AboveNormal",
            Self::High => "High",
            Self::Realtime => "Realtime",
        }
    }
}

/// Maps a POSIX `nice` value (`-20..=20`) into the corresponding safe Win32 priority band.
///
/// Bands:
/// - `<= -11`: [`WindowsPriorityClass::High`]
/// - `-10..=-3`: [`WindowsPriorityClass::AboveNormal`]
/// - `-2..=2`: [`WindowsPriorityClass::Normal`]
/// - `3..=10`: [`WindowsPriorityClass::BelowNormal`]
/// - `>= 11`: [`WindowsPriorityClass::Idle`]
pub const fn nice_to_windows_priority(nice: i8) -> WindowsPriorityClass {
    match nice {
        ..=-11 => WindowsPriorityClass::High,
        -10..=-3 => WindowsPriorityClass::AboveNormal,
        -2..=2 => WindowsPriorityClass::Normal,
        3..=10 => WindowsPriorityClass::BelowNormal,
        11.. => WindowsPriorityClass::Idle,
    }
}

/// Matches a [`ProcessInfo`] against a [`ProcessRule`] using case-insensitive matching.
pub fn match_process_rule(proc: &ProcessInfo, rule: &ProcessRule) -> bool {
    let raw_needle = rule.match_value.trim();
    if raw_needle.is_empty() {
        return false;
    }
    let needle = raw_needle.to_lowercase();
    match rule.match_type {
        ProcessRuleMatchType::Name => match_process_name(proc, &needle),
        ProcessRuleMatchType::BundleId => proc
            .bundle_id
            .as_deref()
            .is_some_and(|id| id.trim().to_lowercase() == needle),
        ProcessRuleMatchType::PathPrefix => proc.executable_path.as_deref().is_some_and(|path| {
            let norm_path = normalize_path_for_match(path);
            let norm_prefix = normalize_path_for_match(&needle);
            !norm_prefix.is_empty() && norm_path.starts_with(&norm_prefix)
        }),
    }
}

fn match_process_name(proc: &ProcessInfo, needle_lower: &str) -> bool {
    let proc_name = proc.name.trim().to_lowercase();
    if proc_name == needle_lower {
        return true;
    }
    if !needle_lower.contains('.') {
        if let Some(stem) = proc_name.strip_suffix(".exe") {
            if stem == needle_lower {
                return true;
            }
        }
    }
    let display = proc.display_name.trim().to_lowercase();
    !display.is_empty() && display == needle_lower
}

fn normalize_path_for_match(path: &str) -> String {
    path.trim().replace('\\', "/").to_lowercase()
}

/// Samples live system telemetry into a platform-neutral [`SystemSnapshot`].
pub trait TelemetryProvider: Send + Sync {
    fn sample(&self) -> Result<SystemSnapshot, WinSysError>;
}

/// Executes process lifecycle, scheduling priority, and EcoQoS mutations.
pub trait ProcessController: Send + Sync {
    fn terminate(&self, pid: u32) -> Result<(), WinSysError>;
    fn suspend(&self, pid: u32) -> Result<(), WinSysError>;
    fn resume(&self, pid: u32) -> Result<(), WinSysError>;
    fn set_priority(&self, pid: u32, nice: i8) -> Result<(), WinSysError>;
    fn set_efficiency_mode(&self, pid: u32, enabled: bool) -> Result<(), WinSysError>;

    /// Evaluates enabled [`ProcessRule`]s against `procs` and applies priority/EcoQoS updates.
    ///
    /// Returns the number of processes for which at least one control operation succeeded.
    fn apply_process_rules(&self, rules: &[ProcessRule], procs: &[ProcessInfo]) -> usize {
        let mut updated_processes = 0_usize;
        for proc in procs {
            let mut target_nice: Option<i32> = None;
            let mut target_efficiency: Option<bool> = None;

            for rule in rules {
                if !rule.is_enabled || !match_process_rule(proc, rule) {
                    continue;
                }
                if let Some(nice) = rule.target_nice {
                    target_nice = Some(nice.clamp(-20, 20));
                }
                if let Some(eff) = rule.efficiency_mode {
                    target_efficiency = Some(eff);
                }
            }

            let mut applied = false;
            if let Some(nice) = target_nice {
                if self.set_priority(proc.pid, nice as i8).is_ok() {
                    applied = true;
                }
            }
            if let Some(enabled) = target_efficiency {
                if self.set_efficiency_mode(proc.pid, enabled).is_ok() {
                    applied = true;
                }
            }
            if applied {
                updated_processes += 1;
            }
        }
        updated_processes
    }
}

/// Inspects and controls Windows SCM services.
pub trait ServiceController: Send + Sync {
    fn list_services(&self) -> Result<Vec<ServiceInfo>, WinSysError>;
    fn start_service(&self, name: &str) -> Result<(), WinSysError>;
    fn stop_service(&self, name: &str) -> Result<(), WinSysError>;
}

/// Enumerates and toggles Windows login/startup entries.
pub trait StartupScanner: Send + Sync {
    fn list_startup_items(&self) -> Result<Vec<StartupItem>, WinSysError>;
    fn set_startup_enabled(&self, id: &str, enabled: bool) -> Result<(), WinSysError>;
    fn set_launch_at_login(&self, enabled: bool) -> Result<(), WinSysError>;
}

/// Queries OS file lock holders for target paths (Windows Restart Manager).
pub trait FileLockInspector: Send + Sync {
    fn find_locks(&self, paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError>;
}

/// Native Windows 11 DWM backdrop material (`DWM_SYSTEMBACKDROP_TYPE`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowsBackdropKind {
    None,
    Mica,
    Acrylic,
    MicaAlt,
}

impl WindowsBackdropKind {
    /// Returns the raw Win32 `DWM_SYSTEMBACKDROP_TYPE` constant (`DWMSBT_*`).
    pub const fn as_dwm_raw(self) -> i32 {
        match self {
            Self::None => 1,
            Self::Mica => 2,
            Self::Acrylic => 3,
            Self::MicaAlt => 4,
        }
    }
}

/// Resolves the Windows 11 DWM backdrop material for an [`AppThemeStyle`] using embedded tokens.
pub fn backdrop_for_style(style: AppThemeStyle) -> WindowsBackdropKind {
    let geom = &ThemeRegistry::embedded().style(style).geometry;
    backdrop_for_geometry(style, geom)
}

/// Resolves a [`WindowsBackdropKind`] from a [`ThemeGeometry`] spec and [`AppThemeStyle`].
pub fn backdrop_for_geometry(style: AppThemeStyle, geom: &ThemeGeometry) -> WindowsBackdropKind {
    if !geom.chrome_transparent_backdrop {
        return WindowsBackdropKind::None;
    }
    let hint = geom.windows_backdrop_hint.to_ascii_lowercase();
    if hint.contains("mica alt") || hint.contains("micaalt") || hint.contains("tabbed") {
        return WindowsBackdropKind::MicaAlt;
    }
    if hint.contains("mica") {
        return WindowsBackdropKind::Mica;
    }
    if hint.contains("acrylic")
        || matches!(style, AppThemeStyle::AuroraGlass)
        || geom.surface_material.eq_ignore_ascii_case("auroraGlass")
    {
        return WindowsBackdropKind::Acrylic;
    }
    WindowsBackdropKind::Mica
}

/// Applies native DWM window framing and Mica/Acrylic backdrop attributes.
pub trait WindowBackdropController: Send + Sync {
    fn apply_backdrop(
        &self,
        hwnd_raw: isize,
        style: AppThemeStyle,
        is_dark: bool,
    ) -> Result<(), WinSysError>;
}

/// Unified OS backend combining all telemetry and control traits.
pub trait SystemBackend:
    TelemetryProvider
    + ProcessController
    + ServiceController
    + StartupScanner
    + FileLockInspector
    + WindowBackdropController
{
}

impl<T> SystemBackend for T where
    T: TelemetryProvider
        + ProcessController
        + ServiceController
        + StartupScanner
        + FileLockInspector
        + WindowBackdropController
{
}

/// Instantiates the platform-appropriate [`SystemBackend`] implementation.
pub fn create_platform_backend() -> Box<dyn SystemBackend> {
    #[cfg(windows)]
    {
        Box::new(crate::win32::Win32SystemBackend::new())
    }
    #[cfg(target_os = "linux")]
    {
        Box::new(crate::linux::LinuxSystemBackend::new())
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        Box::new(crate::mock::MockSystemBackend::new())
    }
}
