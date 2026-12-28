use hogwatch_model::AppThemeStyle;

use crate::traits::{backdrop_for_style, WindowsBackdropKind};

/// Windows 10 initial RTM release (version 1507).
pub const WIN10_1507_BUILD: u32 = 10_240;
/// Windows 10 Fall Creators Update (version 1709; introduced `ProcessPowerThrottling` / EcoQoS).
pub const WIN10_1709_BUILD: u32 = 16_299;
/// Windows 10 April 2018 Update (version 1803; introduced `IDXGIFactory6`).
pub const WIN10_1803_BUILD: u32 = 17_134;
/// Windows 10 October 2018 Update (version 1809; undocumented DWM dark attribute 19).
pub const WIN10_1809_BUILD: u32 = 17_763;
/// Windows 10 May 2020 Update (version 2004 / 20H1; documented `DWMWA_USE_IMMERSIVE_DARK_MODE` = 20).
pub const WIN10_20H1_BUILD: u32 = 19_041;
/// Windows 11 initial release (version 21H2).
pub const WIN11_21H2_BUILD: u32 = 22_000;
/// Windows 11 2022 Update (version 22H2; introduced `DWMWA_SYSTEMBACKDROP_TYPE` = 38).
pub const WIN11_22H2_BUILD: u32 = 22_621;

/// DWM dark-mode attribute variant supported on the running Windows build.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WindowsDarkModeAttr {
    None,
    /// Windows 10 1809–1909 undocumented attribute ID `19`.
    Legacy19,
    /// Windows 10 2004+ & Windows 11 documented attribute ID `20`.
    Official20,
}

/// Resolved DWM theming operations safe for the active Windows build number.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WindowsDwmPlan {
    pub dark_mode_attr: WindowsDarkModeAttr,
    pub apply_backdrop: bool,
    pub backdrop: WindowsBackdropKind,
}

/// Computes which DWM attributes should be applied for a Windows build number and theme style.
pub fn plan_dwm_attributes(build: u32, style: AppThemeStyle) -> WindowsDwmPlan {
    let dark_mode_attr = if build >= WIN10_20H1_BUILD {
        WindowsDarkModeAttr::Official20
    } else if build >= WIN10_1809_BUILD {
        WindowsDarkModeAttr::Legacy19
    } else {
        WindowsDarkModeAttr::None
    };

    let apply_backdrop = supports_system_backdrop(build);
    let backdrop = if apply_backdrop {
        backdrop_for_style(style)
    } else {
        WindowsBackdropKind::None
    };

    WindowsDwmPlan {
        dark_mode_attr,
        apply_backdrop,
        backdrop,
    }
}

/// Returns whether the OS build supports `SetProcessInformation(ProcessPowerThrottling)` EcoQoS.
pub const fn supports_eco_qos(build: u32) -> bool {
    build >= WIN10_1709_BUILD
}

/// Returns whether the OS build supports `DWMWA_SYSTEMBACKDROP_TYPE` (Mica / Acrylic).
pub const fn supports_system_backdrop(build: u32) -> bool {
    build >= WIN11_22H2_BUILD
}

/// Normalizes Microsoft's registry `ProductName` (which reports `"Windows 10 ..."` on Windows 11).
pub fn normalize_windows_os_name(product_name: &str, build: u32) -> String {
    let trimmed = product_name.trim();
    if trimmed.is_empty() {
        return if build >= WIN11_21H2_BUILD {
            "Windows 11".to_string()
        } else {
            "Windows 10".to_string()
        };
    }
    if build >= WIN11_21H2_BUILD {
        if let Some(rest) = trimmed.strip_prefix("Windows 10") {
            return format!("Windows 11{rest}");
        }
    }
    trimmed.to_string()
}

/// Returns the architecture of the running `hogwatch` binary (`x86_64`, `aarch64`, `x86`, `arm`).
pub const fn current_process_arch() -> &'static str {
    std::env::consts::ARCH
}

/// Formats host hardware architecture alongside binary emulation state (e.g., 32-bit WOW64 on x64/ARM64).
pub fn format_host_architecture(native_arch: &str, process_arch: &str) -> String {
    if native_arch == process_arch || native_arch == "unknown" {
        return native_arch.to_string();
    }
    format!("{native_arch} ({process_arch} emulated/WOW64)")
}

/// Returns whether the current host supports translucent DWM window backdrops (Win11 22H2+ on Windows).
pub fn host_supports_system_backdrop() -> bool {
    #[cfg(windows)]
    {
        supports_system_backdrop(crate::win32::util::read_windows_build_number())
    }
    #[cfg(not(windows))]
    {
        cfg!(target_os = "macos")
    }
}
