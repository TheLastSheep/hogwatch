use std::collections::VecDeque;

use hogwatch_history::{
    HistoryConfig, PruneReport, DEFAULT_AGGREGATION_INTERVAL_SECONDS,
    DEFAULT_GAP_THRESHOLD_SECONDS, DEFAULT_MAX_TOP_PROCESSES_PER_FRAME,
};
use hogwatch_model::{AppSettings, ProcessRule, ServiceInfo, StartupItem, SystemSnapshot};

const HISTORY_RING_CAPACITY: usize = 120;

#[derive(Debug, Clone)]
pub struct RuntimeConfig {
    pub sample_interval_seconds: f64,
    pub background_sample_interval_seconds: f64,
    pub window_visible: bool,
    pub hud_enabled: bool,
    pub history_enabled: bool,
    pub history_retention_days: u32,
    pub process_rules: Vec<ProcessRule>,
    pub ai_access_enabled: bool,
    pub launch_at_login: bool,
}

impl RuntimeConfig {
    pub fn from_settings(settings: &AppSettings, window_visible: bool) -> Self {
        Self {
            sample_interval_seconds: settings.sample_interval_seconds.clamp(0.25, 60.0),
            background_sample_interval_seconds: settings
                .background_sample_interval_seconds
                .clamp(1.0, 60.0),
            window_visible,
            hud_enabled: settings.desktop_hud.enabled,
            history_enabled: settings.history_enabled,
            history_retention_days: settings.history_retention_days.clamp(1, 365),
            process_rules: settings.process_rules.clone(),
            ai_access_enabled: settings.ai_access_enabled,
            launch_at_login: settings.launch_at_login,
        }
    }

    pub fn sampling_schedule_changed(&self, other: &Self) -> bool {
        (self.sample_interval_seconds - other.sample_interval_seconds).abs() > f64::EPSILON
            || (self.background_sample_interval_seconds - other.background_sample_interval_seconds)
                .abs()
                > f64::EPSILON
            || self.window_visible != other.window_visible
            || self.hud_enabled != other.hud_enabled
            || self.process_rules != other.process_rules
    }

    pub fn effective_interval_seconds(&self) -> f64 {
        if self.window_visible || self.hud_enabled {
            self.sample_interval_seconds.clamp(0.25, 60.0)
        } else {
            self.background_sample_interval_seconds.clamp(1.0, 60.0)
        }
    }
}

#[derive(Debug, Default, Clone)]
pub struct TelemetryBuffers {
    pub latest_snapshot: Option<SystemSnapshot>,
    pub services: Vec<ServiceInfo>,
    pub startup_items: Vec<StartupItem>,
    pub cpu_history: VecDeque<f32>,
    pub kernel_cpu_history: VecDeque<f32>,
    pub mem_history: VecDeque<f32>,
    pub disk_read_history: VecDeque<f64>,
    pub disk_write_history: VecDeque<f64>,
    pub net_rx_history: VecDeque<f64>,
    pub net_tx_history: VecDeque<f64>,
    pub gpu_history: VecDeque<f32>,
    pub last_sample_error: Option<String>,
    pub last_rules_applied: usize,
    pub last_prune_report: Option<PruneReport>,
}

impl TelemetryBuffers {
    pub(crate) fn push_snapshot(&mut self, snapshot: &SystemSnapshot) {
        push_ring(&mut self.cpu_history, snapshot.cpu.total_percent as f32);
        push_ring(
            &mut self.kernel_cpu_history,
            snapshot.cpu.kernel_percent as f32,
        );
        push_ring(&mut self.mem_history, snapshot.memory.used_percent as f32);

        let disk_read: f64 = snapshot
            .disks
            .iter()
            .map(|d| d.read_bytes_per_sec as f64)
            .sum();
        let disk_write: f64 = snapshot
            .disks
            .iter()
            .map(|d| d.write_bytes_per_sec as f64)
            .sum();
        push_ring(&mut self.disk_read_history, disk_read);
        push_ring(&mut self.disk_write_history, disk_write);

        let net_rx: f64 = snapshot
            .networks
            .iter()
            .map(|n| n.rx_bytes_per_sec as f64)
            .sum();
        let net_tx: f64 = snapshot
            .networks
            .iter()
            .map(|n| n.tx_bytes_per_sec as f64)
            .sum();
        push_ring(&mut self.net_rx_history, net_rx);
        push_ring(&mut self.net_tx_history, net_tx);

        let gpu_max = snapshot
            .gpus
            .iter()
            .filter_map(|g| g.utilization_percent)
            .fold(0.0_f64, f64::max) as f32;
        push_ring(&mut self.gpu_history, gpu_max);

        self.latest_snapshot = Some(snapshot.clone());
        self.last_sample_error = None;
    }
}

fn push_ring<T>(deque: &mut VecDeque<T>, value: T) {
    if deque.len() >= HISTORY_RING_CAPACITY {
        deque.pop_front();
    }
    deque.push_back(value);
}

#[derive(Debug, Clone)]
pub struct IpcStatus {
    pub active: bool,
    pub endpoint: Option<String>,
    pub last_error: Option<String>,
}

pub(crate) fn history_config_from_runtime(cfg: &RuntimeConfig) -> HistoryConfig {
    HistoryConfig {
        aggregation_interval_seconds: DEFAULT_AGGREGATION_INTERVAL_SECONDS,
        gap_threshold_seconds: DEFAULT_GAP_THRESHOLD_SECONDS,
        retention_days: cfg.history_retention_days,
        max_top_processes_per_frame: DEFAULT_MAX_TOP_PROCESSES_PER_FRAME,
    }
}
