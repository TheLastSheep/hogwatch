//! Native Linux telemetry and control backend (`/proc`, `/sys`, `libc`, `systemd`, XDG).

pub mod control;
pub mod io_net;
pub mod startup_locks;
pub mod telemetry;

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::Instant;

use hogwatch_model::{AppThemeStyle, FileLockHolder, ServiceInfo, StartupItem, SystemSnapshot};

use crate::error::WinSysError;
use crate::linux_parsers::{CpuJiffies, DiskStatSample, NetDevSample};
use crate::traits::{
    FileLockInspector, ProcessController, ServiceController, StartupScanner, TelemetryProvider,
    WindowBackdropController,
};

#[derive(Debug, Default)]
pub(crate) struct LinuxDeltaState {
    pub last_sample_at: Option<Instant>,
    pub prev_cpu_total: Option<CpuJiffies>,
    pub prev_cpu_cores: HashMap<u32, CpuJiffies>,
    /// Stores `(starttime_ticks, total_ticks)` keyed by PID so recycled PIDs don't skew CPU%.
    pub prev_proc_ticks: HashMap<u32, (u64, u64)>,
    pub prev_proc_io: HashMap<u32, (u64, u64)>,
    pub prev_disks: HashMap<String, DiskStatSample>,
    pub prev_nets: HashMap<String, NetDevSample>,
    pub prev_rapl_uj: Option<(Instant, u64)>,
    pub passwd_cache: HashMap<u32, String>,
}

/// Native Linux implementation of all HogWatch platform traits.
pub struct LinuxSystemBackend {
    state: Mutex<LinuxDeltaState>,
}

impl Default for LinuxSystemBackend {
    fn default() -> Self {
        Self::new()
    }
}

impl LinuxSystemBackend {
    pub fn new() -> Self {
        let passwd_cache = std::fs::read_to_string("/etc/passwd")
            .map(|raw| crate::linux_parsers::parse_etc_passwd(&raw))
            .unwrap_or_default();
        Self {
            state: Mutex::new(LinuxDeltaState {
                passwd_cache,
                ..Default::default()
            }),
        }
    }
}

impl TelemetryProvider for LinuxSystemBackend {
    fn sample(&self) -> Result<SystemSnapshot, WinSysError> {
        let mut guard = self
            .state
            .lock()
            .map_err(|e| WinSysError::LockPoisoned(e.to_string()))?;
        telemetry::collect_snapshot(&mut guard)
    }
}

impl ProcessController for LinuxSystemBackend {
    fn terminate(&self, pid: u32) -> Result<(), WinSysError> {
        control::send_signal(pid, libc::SIGTERM, "terminate")
    }

    fn suspend(&self, pid: u32) -> Result<(), WinSysError> {
        control::send_signal(pid, libc::SIGSTOP, "suspend")
    }

    fn resume(&self, pid: u32) -> Result<(), WinSysError> {
        control::send_signal(pid, libc::SIGCONT, "resume")
    }

    fn set_priority(&self, pid: u32, nice: i8) -> Result<(), WinSysError> {
        control::set_process_nice(pid, nice)
    }

    fn set_efficiency_mode(&self, pid: u32, enabled: bool) -> Result<(), WinSysError> {
        control::set_process_efficiency(pid, enabled)
    }
}

impl ServiceController for LinuxSystemBackend {
    fn list_services(&self) -> Result<Vec<ServiceInfo>, WinSysError> {
        control::list_systemd_services()
    }

    fn start_service(&self, name: &str) -> Result<(), WinSysError> {
        control::control_systemd_service(name, "start")
    }

    fn stop_service(&self, name: &str) -> Result<(), WinSysError> {
        control::control_systemd_service(name, "stop")
    }
}

impl StartupScanner for LinuxSystemBackend {
    fn list_startup_items(&self) -> Result<Vec<StartupItem>, WinSysError> {
        startup_locks::list_linux_startup_items()
    }

    fn set_startup_enabled(&self, id: &str, enabled: bool) -> Result<(), WinSysError> {
        startup_locks::toggle_linux_startup_item(id, enabled)
    }

    fn set_launch_at_login(&self, enabled: bool) -> Result<(), WinSysError> {
        startup_locks::set_hogwatch_autostart(enabled)
    }
}

impl FileLockInspector for LinuxSystemBackend {
    fn find_locks(&self, paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
        startup_locks::find_linux_file_locks(paths)
    }
}

impl WindowBackdropController for LinuxSystemBackend {
    fn apply_backdrop(
        &self,
        _hwnd_raw: isize,
        _style: AppThemeStyle,
        _is_dark: bool,
    ) -> Result<(), WinSysError> {
        Ok(())
    }
}
