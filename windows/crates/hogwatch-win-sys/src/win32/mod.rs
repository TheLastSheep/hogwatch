mod disks;
pub mod dwm;
pub mod hardware;
mod host_memory;
pub mod network_files;
pub mod process_control;
mod process_enum;
pub mod services_startup;
mod sockets;
mod startup_items;
pub mod telemetry;
pub(crate) mod util;
mod volumes;

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::Instant;

use hogwatch_model::{
    AppThemeStyle, FileLockHolder, HostSpecs, ServiceInfo, StartupItem, SystemSnapshot,
};

use crate::error::WinSysError;
use crate::traits::{
    FileLockInspector, ProcessController, ServiceController, StartupScanner, TelemetryProvider,
    WindowBackdropController,
};

use self::hardware::PdhGpuMonitor;
use self::telemetry::CpuTopology;

pub(crate) struct ProcDeltaBaseline {
    pub cpu_100ns: u64,
    pub read_bytes: u64,
    pub write_bytes: u64,
}

pub(crate) struct DiskPerfBaseline {
    pub read_bytes: u64,
    pub write_bytes: u64,
    pub read_count: u64,
    pub write_count: u64,
    pub read_time_100ns: u64,
    pub write_time_100ns: u64,
    pub idle_time_100ns: u64,
    pub query_time_100ns: u64,
}

pub(crate) struct NetDeltaBaseline {
    pub rx_bytes: u64,
    pub tx_bytes: u64,
    pub rx_packets: u64,
    pub tx_packets: u64,
}

pub(crate) struct Win32State {
    pub prev_sample_at: Option<Instant>,
    pub prev_sys_times: Option<(u64, u64, u64)>,
    pub prev_core_times: Vec<(u64, u64, u64)>,
    pub prev_procs: HashMap<u32, ProcDeltaBaseline>,
    pub prev_disks: HashMap<String, DiskPerfBaseline>,
    pub prev_nets: HashMap<u64, NetDeltaBaseline>,
    pub topology: Option<CpuTopology>,
    pub host_specs: Option<HostSpecs>,
    pub pdh_gpu: Option<PdhGpuMonitor>,
    pub pdh_initialized: bool,
}

impl Win32State {
    fn new() -> Self {
        Self {
            prev_sample_at: None,
            prev_sys_times: None,
            prev_core_times: Vec::new(),
            prev_procs: HashMap::new(),
            prev_disks: HashMap::new(),
            prev_nets: HashMap::new(),
            topology: None,
            host_specs: None,
            pdh_gpu: None,
            pdh_initialized: false,
        }
    }
}

/// Native Windows telemetry and OS control backend backed by Win32/NTAPI/PDH/DXGI/SCM/RM.
pub struct Win32SystemBackend {
    state: Mutex<Win32State>,
}

impl Default for Win32SystemBackend {
    fn default() -> Self {
        Self::new()
    }
}

impl Win32SystemBackend {
    /// Creates a new [`Win32SystemBackend`] with lazy PDH/topology initialization.
    pub fn new() -> Self {
        Self {
            state: Mutex::new(Win32State::new()),
        }
    }
}

impl TelemetryProvider for Win32SystemBackend {
    fn sample(&self) -> Result<SystemSnapshot, WinSysError> {
        let mut guard = self
            .state
            .lock()
            .map_err(|_| WinSysError::LockPoisoned("Win32SystemBackend".into()))?;
        telemetry::collect_snapshot(&mut guard)
    }
}

impl ProcessController for Win32SystemBackend {
    fn terminate(&self, pid: u32) -> Result<(), WinSysError> {
        process_control::terminate_process(pid)
    }

    fn suspend(&self, pid: u32) -> Result<(), WinSysError> {
        process_control::suspend_process(pid)
    }

    fn resume(&self, pid: u32) -> Result<(), WinSysError> {
        process_control::resume_process(pid)
    }

    fn set_priority(&self, pid: u32, nice: i8) -> Result<(), WinSysError> {
        process_control::set_process_priority(pid, nice)
    }

    fn set_efficiency_mode(&self, pid: u32, enabled: bool) -> Result<(), WinSysError> {
        process_control::set_process_efficiency_mode(pid, enabled)
    }
}

impl ServiceController for Win32SystemBackend {
    fn list_services(&self) -> Result<Vec<ServiceInfo>, WinSysError> {
        services_startup::list_services()
    }

    fn start_service(&self, name: &str) -> Result<(), WinSysError> {
        services_startup::start_service(name)
    }

    fn stop_service(&self, name: &str) -> Result<(), WinSysError> {
        services_startup::stop_service(name)
    }
}

impl StartupScanner for Win32SystemBackend {
    fn list_startup_items(&self) -> Result<Vec<StartupItem>, WinSysError> {
        services_startup::list_startup_items()
    }

    fn set_startup_enabled(&self, id: &str, enabled: bool) -> Result<(), WinSysError> {
        services_startup::set_startup_enabled(id, enabled)
    }

    fn set_launch_at_login(&self, enabled: bool) -> Result<(), WinSysError> {
        services_startup::set_launch_at_login(enabled)
    }
}

impl FileLockInspector for Win32SystemBackend {
    fn find_locks(&self, paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
        network_files::find_locks(paths)
    }
}

impl WindowBackdropController for Win32SystemBackend {
    fn apply_backdrop(
        &self,
        hwnd_raw: isize,
        style: AppThemeStyle,
        is_dark: bool,
    ) -> Result<(), WinSysError> {
        dwm::apply_backdrop(hwnd_raw, style, is_dark)
    }
}
