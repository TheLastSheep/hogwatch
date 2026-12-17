use std::sync::Mutex;

use hogwatch_model::{
    AppThemeStyle, BatteryTelemetry, CpuTelemetry, FileLockHolder, MemoryPressureLevel,
    MemoryTelemetry, ProcessInfo, ServiceInfo, ServiceStatus, SocketConnection, StartupItem,
    SystemSnapshot, WindowsServiceDomain,
};

use crate::error::WinSysError;
use crate::mock_seed_hw::{
    seed_battery, seed_core_loads, seed_disks, seed_gpus, seed_host_specs, seed_networks,
    MOCK_BASE_TIMESTAMP, MOCK_TOTAL_MEMORY_BYTES,
};
use crate::mock_seed_procs::seed_processes;
use crate::mock_seed_sys::{seed_connections, seed_file_locks, seed_services, seed_startup_items};
use crate::traits::{
    nice_to_windows_priority, FileLockInspector, ProcessController, ServiceController,
    StartupScanner, TelemetryProvider, WindowBackdropController,
};

#[derive(Debug)]
struct MockState {
    tick: u64,
    base_timestamp_unix: f64,
    processes: Vec<ProcessInfo>,
    connections: Vec<SocketConnection>,
    services: Vec<ServiceInfo>,
    startup_items: Vec<StartupItem>,
    file_locks: Vec<FileLockHolder>,
    battery: Option<BatteryTelemetry>,
    last_backdrop: Option<(isize, AppThemeStyle, bool)>,
    launch_at_login: bool,
    next_service_pid: u32,
}

impl MockState {
    fn new(base_timestamp_unix: f64) -> Self {
        Self {
            tick: 0,
            base_timestamp_unix,
            processes: seed_processes(),
            connections: seed_connections(),
            services: seed_services(),
            startup_items: seed_startup_items(),
            file_locks: seed_file_locks(),
            battery: Some(seed_battery()),
            last_backdrop: None,
            launch_at_login: false,
            next_service_pid: 12_400,
        }
    }
}

/// Deterministic, stateful mock implementation of [`crate::traits::SystemBackend`].
///
/// Simulates a 24-core (8P + 16E) Windows 11 workstation with 32 GiB RAM, dual NVMe SMART
/// disks, Ethernet + Wi-Fi interfaces, discrete + integrated GPUs, battery, 18 processes,
/// sockets, SCM services, startup entries, and Restart Manager file locks.
#[derive(Debug)]
pub struct MockSystemBackend {
    state: Mutex<MockState>,
}

impl Default for MockSystemBackend {
    fn default() -> Self {
        Self::new()
    }
}

impl MockSystemBackend {
    /// Creates a deterministic [`MockSystemBackend`] with rich initial Windows state.
    pub fn new() -> Self {
        Self {
            state: Mutex::new(MockState::new(MOCK_BASE_TIMESTAMP)),
        }
    }

    /// Creates a [`MockSystemBackend`] starting from a custom Unix epoch timestamp.
    pub fn with_start_timestamp(timestamp_unix: f64) -> Self {
        Self {
            state: Mutex::new(MockState::new(timestamp_unix)),
        }
    }

    /// Returns the most recent window backdrop tuple applied via [`WindowBackdropController`].
    pub fn last_backdrop(&self) -> Result<Option<(isize, AppThemeStyle, bool)>, WinSysError> {
        Ok(self.lock_state()?.last_backdrop)
    }

    /// Returns whether `launch_at_login` is enabled in mock state.
    pub fn launch_at_login(&self) -> Result<bool, WinSysError> {
        Ok(self.lock_state()?.launch_at_login)
    }

    /// Returns the pre-seeded locked file paths recognized by [`FileLockInspector::find_locks`].
    pub fn sample_locked_paths(&self) -> Result<Vec<String>, WinSysError> {
        Ok(self
            .lock_state()?
            .file_locks
            .iter()
            .map(|l| l.target_path.clone())
            .collect())
    }

    fn lock_state(&self) -> Result<std::sync::MutexGuard<'_, MockState>, WinSysError> {
        self.state
            .lock()
            .map_err(|_| WinSysError::LockPoisoned("MockSystemBackend".into()))
    }

    fn mutate_process(
        &self,
        pid: u32,
        op: &'static str,
        update: impl FnOnce(&mut ProcessInfo),
    ) -> Result<(), WinSysError> {
        ensure_mutable_pid(pid, op)?;
        let mut guard = self.lock_state()?;
        let proc = guard
            .processes
            .iter_mut()
            .find(|p| p.pid == pid)
            .ok_or(WinSysError::ProcessNotFound(pid))?;
        update(proc);
        Ok(())
    }
}

fn ensure_mutable_pid(pid: u32, op: &'static str) -> Result<(), WinSysError> {
    if pid == 0 || pid == 4 {
        return Err(WinSysError::AccessDenied(format!(
            "cannot {op} protected kernel process {pid}"
        )));
    }
    Ok(())
}

impl TelemetryProvider for MockSystemBackend {
    fn sample(&self) -> Result<SystemSnapshot, WinSysError> {
        let mut guard = self.lock_state()?;
        let tick = guard.tick;
        guard.tick += 1;

        let timestamp_unix = guard.base_timestamp_unix + (tick as f64);
        let uptime_seconds = 148_320 + tick;
        let core_loads = seed_core_loads(tick);

        let core_count = core_loads.len().max(1) as f64;
        let user_percent = core_loads.iter().map(|c| c.user_percent).sum::<f64>() / core_count;
        let kernel_percent = core_loads.iter().map(|c| c.kernel_percent).sum::<f64>() / core_count;
        let total_percent = (user_percent + kernel_percent).clamp(0.0, 100.0);

        let cpu = CpuTelemetry {
            total_percent,
            user_percent,
            kernel_percent,
            idle_percent: (100.0 - total_percent).clamp(0.0, 100.0),
            frequency_ghz: Some(4.65 + ((tick % 5) as f64) * 0.08),
            package_watts: Some(38.0 + total_percent * 0.75),
            temperature_celsius: Some(52.0 + total_percent * 0.28),
            physical_cores: 24,
            logical_cores: 24,
            p_core_count: 8,
            e_core_count: 16,
            core_loads,
        };

        for proc in &mut guard.processes {
            if proc.is_suspended {
                proc.cpu_percent = 0.0;
                proc.disk_read_bps = 0;
                proc.disk_write_bps = 0;
            } else if tick > 0 {
                let delta_s = if proc.efficiency_mode { 0.04 } else { 0.12 };
                proc.cpu_user_seconds += delta_s;
                proc.cpu_kernel_seconds += delta_s * 0.25;
            }
        }

        let process_mem_sum: u64 = guard.processes.iter().map(|p| p.memory_bytes).sum();
        let used_bytes = process_mem_sum
            .saturating_add(10_500_000_000)
            .min(MOCK_TOTAL_MEMORY_BYTES - 2_147_483_648);
        let available_bytes = MOCK_TOTAL_MEMORY_BYTES.saturating_sub(used_bytes);
        let used_percent = (used_bytes as f64 / MOCK_TOTAL_MEMORY_BYTES as f64) * 100.0;

        let memory = MemoryTelemetry {
            total_bytes: MOCK_TOTAL_MEMORY_BYTES,
            used_bytes,
            available_bytes,
            cached_bytes: 4_831_838_208,
            committed_bytes: used_bytes.saturating_add(3_221_225_472),
            commit_limit_bytes: 42_949_672_960,
            paged_pool_bytes: 754_974_720,
            non_paged_pool_bytes: 402_653_184,
            swap_used_bytes: 1_073_741_824,
            swap_total_bytes: 8_589_934_592,
            used_percent,
            pressure_level: if used_percent >= 90.0 {
                MemoryPressureLevel::Critical
            } else if used_percent >= 75.0 {
                MemoryPressureLevel::Warning
            } else {
                MemoryPressureLevel::Normal
            },
        };

        let thread_count: u32 = guard.processes.iter().map(|p| p.threads).sum();
        let handle_count: u32 = guard.processes.iter().map(|p| p.handle_count).sum();

        Ok(SystemSnapshot {
            timestamp_unix,
            uptime_seconds,
            cpu,
            memory,
            disks: seed_disks(tick),
            networks: seed_networks(tick),
            gpus: seed_gpus(tick),
            battery: guard.battery.clone(),
            processes: guard.processes.clone(),
            connections: guard.connections.clone(),
            process_count: guard.processes.len() as u32,
            thread_count,
            handle_count,
            is_elevated: false,
            host_specs: seed_host_specs(uptime_seconds),
        })
    }
}

impl ProcessController for MockSystemBackend {
    fn terminate(&self, pid: u32) -> Result<(), WinSysError> {
        ensure_mutable_pid(pid, "terminate")?;
        let mut guard = self.lock_state()?;
        let prev_len = guard.processes.len();
        guard.processes.retain(|p| p.pid != pid);
        if guard.processes.len() == prev_len {
            return Err(WinSysError::ProcessNotFound(pid));
        }
        guard.connections.retain(|c| c.pid != pid);
        guard.file_locks.retain(|l| l.pid != pid);
        Ok(())
    }

    fn suspend(&self, pid: u32) -> Result<(), WinSysError> {
        self.mutate_process(pid, "suspend", |proc| {
            proc.is_suspended = true;
            proc.cpu_percent = 0.0;
        })
    }

    fn resume(&self, pid: u32) -> Result<(), WinSysError> {
        self.mutate_process(pid, "resume", |proc| {
            proc.is_suspended = false;
            if proc.cpu_percent == 0.0 {
                proc.cpu_percent = 0.5;
            }
        })
    }

    fn set_priority(&self, pid: u32, nice: i8) -> Result<(), WinSysError> {
        let canonical = i32::from(nice_to_windows_priority(nice).canonical_nice());
        self.mutate_process(pid, "set priority on", |proc| {
            proc.priority_nice = canonical;
        })
    }

    fn set_efficiency_mode(&self, pid: u32, enabled: bool) -> Result<(), WinSysError> {
        self.mutate_process(pid, "set efficiency mode on", |proc| {
            proc.efficiency_mode = enabled;
        })
    }
}

impl ServiceController for MockSystemBackend {
    fn list_services(&self) -> Result<Vec<ServiceInfo>, WinSysError> {
        Ok(self.lock_state()?.services.clone())
    }

    fn start_service(&self, name: &str) -> Result<(), WinSysError> {
        let mut guard = self.lock_state()?;
        let next_pid = guard.next_service_pid;
        let svc = guard
            .services
            .iter_mut()
            .find(|s| s.name.eq_ignore_ascii_case(name))
            .ok_or_else(|| WinSysError::ServiceNotFound(name.to_string()))?;
        if svc.status == ServiceStatus::Disabled {
            return Err(WinSysError::AccessDenied(format!(
                "service `{}` is disabled",
                svc.name
            )));
        }
        if svc.status != ServiceStatus::Running {
            svc.status = ServiceStatus::Running;
            if !matches!(
                svc.domain,
                WindowsServiceDomain::KernelDriver | WindowsServiceDomain::FileSystemDriver
            ) {
                svc.pid = Some(next_pid);
                guard.next_service_pid += 4;
            }
        }
        Ok(())
    }

    fn stop_service(&self, name: &str) -> Result<(), WinSysError> {
        let mut guard = self.lock_state()?;
        let svc = guard
            .services
            .iter_mut()
            .find(|s| s.name.eq_ignore_ascii_case(name))
            .ok_or_else(|| WinSysError::ServiceNotFound(name.to_string()))?;
        if matches!(
            svc.domain,
            WindowsServiceDomain::KernelDriver | WindowsServiceDomain::FileSystemDriver
        ) {
            return Err(WinSysError::AccessDenied(format!(
                "cannot stop kernel driver `{}`",
                svc.name
            )));
        }
        svc.status = ServiceStatus::Stopped;
        svc.pid = None;
        Ok(())
    }
}

impl StartupScanner for MockSystemBackend {
    fn list_startup_items(&self) -> Result<Vec<StartupItem>, WinSysError> {
        Ok(self.lock_state()?.startup_items.clone())
    }

    fn set_startup_enabled(&self, id: &str, enabled: bool) -> Result<(), WinSysError> {
        let mut guard = self.lock_state()?;
        let item = guard
            .startup_items
            .iter_mut()
            .find(|item| item.id == id)
            .ok_or_else(|| WinSysError::StartupItemNotFound(id.to_string()))?;
        item.enabled = enabled;
        Ok(())
    }

    fn set_launch_at_login(&self, enabled: bool) -> Result<(), WinSysError> {
        self.lock_state()?.launch_at_login = enabled;
        Ok(())
    }
}

impl FileLockInspector for MockSystemBackend {
    fn find_locks(&self, paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
        if paths.is_empty() {
            return Ok(Vec::new());
        }
        let guard = self.lock_state()?;
        let live_pids: Vec<u32> = guard.processes.iter().map(|p| p.pid).collect();
        let mut matches = Vec::new();
        for lock in &guard.file_locks {
            if !live_pids.contains(&lock.pid) {
                continue;
            }
            let lock_norm = normalize_win_path(&lock.target_path);
            let lock_file = lock_norm.rsplit('/').next().unwrap_or("");
            let hit = paths.iter().any(|query| {
                let q = normalize_win_path(query);
                !q.is_empty()
                    && (lock_norm == q
                        || lock_norm.starts_with(&format!("{}/", q.trim_end_matches('/')))
                        || (!lock_file.is_empty() && lock_file == q))
            });
            if hit {
                matches.push(lock.clone());
            }
        }
        Ok(matches)
    }
}

impl WindowBackdropController for MockSystemBackend {
    fn apply_backdrop(
        &self,
        hwnd_raw: isize,
        style: AppThemeStyle,
        is_dark: bool,
    ) -> Result<(), WinSysError> {
        if hwnd_raw == 0 {
            return Err(WinSysError::InvalidHandle("HWND cannot be 0".into()));
        }
        let mut guard = self.lock_state()?;
        guard.last_backdrop = Some((hwnd_raw, style, is_dark));
        Ok(())
    }
}

fn normalize_win_path(path: &str) -> String {
    path.trim().replace('\\', "/").to_lowercase()
}
