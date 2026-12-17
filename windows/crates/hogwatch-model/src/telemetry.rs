use serde::{Deserialize, Serialize};

/// Process grouping matching `spec/settings-schema.json` and `spec/mcp-tools.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProcessCategory {
    Application,
    #[default]
    Background,
    System,
}

/// Transport socket protocol.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SocketProtocol {
    Tcp,
    Tcp6,
    Udp,
    Udp6,
}

/// All 12 socket states defined in `spec/settings-schema.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SocketState {
    Listen,
    Established,
    SynSent,
    SynReceived,
    FinWait1,
    FinWait2,
    TimeWait,
    CloseWait,
    LastAck,
    Closing,
    Closed,
    #[default]
    Unknown,
}

/// Background service runtime state.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ServiceStatus {
    Running,
    Stopped,
    Error,
    Disabled,
    #[default]
    Unknown,
}

/// Windows SCM service classification from `spec/mcp-tools.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowsServiceDomain {
    Win32OwnProcess,
    Win32ShareProcess,
    KernelDriver,
    FileSystemDriver,
    UserService,
}

/// Windows startup item provenance from `spec/mcp-tools.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WindowsStartupLocation {
    RegistryCurrentUserRun,
    RegistryLocalMachineRun,
    StartupFolderUser,
    StartupFolderCommon,
    ScheduledTask,
    AppxStartupTask,
}

/// Hybrid CPU core topology classification.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum CoreKind {
    Performance,
    Efficiency,
    LowPowerEfficiency,
    #[default]
    Standard,
}

/// Memory pressure tier for UI indicators and alerts.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum MemoryPressureLevel {
    #[default]
    Normal,
    Warning,
    Critical,
}

pub use crate::history_types::{HistoryEventSeverity, HistoryMetricKind, HistoryRangePreset};

/// Per-logical-core CPU load telemetry.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CoreLoad {
    pub index: u32,
    pub efficiency_class: u8,
    pub kind: CoreKind,
    pub percent: f64,
    pub user_percent: f64,
    pub kernel_percent: f64,
}

/// System-wide CPU metrics and hybrid P/E topology summary.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CpuTelemetry {
    pub total_percent: f64,
    pub user_percent: f64,
    pub kernel_percent: f64,
    pub idle_percent: f64,
    pub frequency_ghz: Option<f64>,
    pub package_watts: Option<f64>,
    pub temperature_celsius: Option<f64>,
    pub physical_cores: u32,
    pub logical_cores: u32,
    pub p_core_count: u32,
    pub e_core_count: u32,
    pub core_loads: Vec<CoreLoad>,
}

/// System physical and commit/swap memory telemetry.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MemoryTelemetry {
    pub total_bytes: u64,
    pub used_bytes: u64,
    pub available_bytes: u64,
    pub cached_bytes: u64,
    pub committed_bytes: u64,
    pub commit_limit_bytes: u64,
    pub paged_pool_bytes: u64,
    pub non_paged_pool_bytes: u64,
    pub swap_used_bytes: u64,
    pub swap_total_bytes: u64,
    pub used_percent: f64,
    pub pressure_level: MemoryPressureLevel,
}

/// Mounted logical volume capacity telemetry.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiskVolumeTelemetry {
    pub mount_point: String,
    pub label: String,
    pub filesystem: String,
    pub total_bytes: u64,
    pub available_bytes: u64,
    pub used_bytes: u64,
}

/// Physical storage device performance, SMART health, and mounted volumes.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiskTelemetry {
    pub id: String,
    pub device_name: String,
    pub model: String,
    pub bus_type: String,
    pub media_type: String,
    pub capacity_bytes: u64,
    pub read_bytes_per_sec: u64,
    pub write_bytes_per_sec: u64,
    pub read_iops: u64,
    pub write_iops: u64,
    pub active_percent: f64,
    pub avg_latency_ms: f64,
    pub temperature_celsius: Option<f64>,
    pub smart_status: Option<String>,
    pub health_percent: Option<f64>,
    pub power_on_hours: Option<u64>,
    pub data_read_bytes: Option<u64>,
    pub data_written_bytes: Option<u64>,
    pub media_errors: Option<u64>,
    pub volumes: Vec<DiskVolumeTelemetry>,
}

/// Network adapter throughput and interface metadata.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NetworkInterfaceTelemetry {
    pub id: String,
    pub name: String,
    pub description: String,
    pub interface_type: String,
    pub is_up: bool,
    pub link_speed_bps: Option<u64>,
    pub rx_bytes_per_sec: u64,
    pub tx_bytes_per_sec: u64,
    pub total_rx_bytes: u64,
    pub total_tx_bytes: u64,
    pub rx_packets_per_sec: u64,
    pub tx_packets_per_sec: u64,
    pub mtu: Option<u32>,
    pub ip_addresses: Vec<String>,
    pub mac_address: Option<String>,
}

/// GPU adapter utilization and DXGI video memory telemetry.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GpuTelemetry {
    pub id: String,
    pub name: String,
    pub vendor: String,
    pub utilization_percent: Option<f64>,
    pub temperature_celsius: Option<f64>,
    pub dedicated_vram_used_bytes: u64,
    pub dedicated_vram_total_bytes: u64,
    pub shared_vram_used_bytes: u64,
    pub shared_vram_total_bytes: u64,
    pub power_watts: Option<f64>,
    pub is_integrated: bool,
}

/// Battery charge, power draw, and wear telemetry.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatteryTelemetry {
    pub present: bool,
    pub is_charging: bool,
    pub on_ac_power: bool,
    pub charge_percent: f64,
    pub power_watts: Option<f64>,
    pub voltage_mv: Option<u32>,
    pub remaining_minutes: Option<u32>,
    pub design_capacity_mwh: Option<u32>,
    pub full_charge_capacity_mwh: Option<u32>,
    pub cycle_count: Option<u32>,
    pub health_percent: Option<f64>,
    pub temperature_celsius: Option<f64>,
}

/// Static host hardware and operating system specification.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostSpecs {
    pub hostname: String,
    pub os_name: String,
    pub os_version: String,
    pub os_build: String,
    pub architecture: String,
    pub cpu_brand: String,
    pub physical_cores: u32,
    pub logical_cores: u32,
    pub total_memory_bytes: u64,
    pub uptime_seconds: u64,
}

/// Live per-process resource metrics and metadata.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessInfo {
    pub pid: u32,
    pub ppid: u32,
    pub name: String,
    pub display_name: String,
    pub bundle_id: Option<String>,
    pub executable_path: Option<String>,
    pub command_line: Option<String>,
    pub username: Option<String>,
    pub category: ProcessCategory,
    pub cpu_percent: f64,
    pub cpu_user_seconds: f64,
    pub cpu_kernel_seconds: f64,
    pub memory_bytes: u64,
    pub private_bytes: u64,
    pub disk_read_bps: u64,
    pub disk_write_bps: u64,
    pub network_bps: u64,
    pub gpu_percent: f64,
    pub threads: u32,
    pub handle_count: u32,
    pub priority_nice: i32,
    pub efficiency_mode: bool,
    pub is_suspended: bool,
    pub is_elevated: bool,
    pub start_time_unix: Option<i64>,
}

/// Active TCP/UDP socket entry mapped to its owning process.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SocketConnection {
    pub protocol: SocketProtocol,
    pub state: SocketState,
    pub local_address: String,
    pub local_port: u16,
    pub remote_address: Option<String>,
    pub remote_port: Option<u16>,
    pub pid: u32,
    pub process_name: String,
}

/// Windows Service Control Manager (SCM) service entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ServiceInfo {
    pub name: String,
    pub display_name: String,
    pub description: Option<String>,
    pub domain: WindowsServiceDomain,
    pub status: ServiceStatus,
    pub startup_type: String,
    pub pid: Option<u32>,
    pub binary_path: Option<String>,
    pub account: Option<String>,
}

/// Windows login/startup item entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StartupItem {
    pub id: String,
    pub name: String,
    pub publisher: Option<String>,
    pub location: WindowsStartupLocation,
    pub command: String,
    pub executable_path: Option<String>,
    pub enabled: bool,
    pub impact: Option<String>,
}

/// Process holding a file lock reported by Windows Restart Manager.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FileLockHolder {
    pub pid: u32,
    pub process_name: String,
    pub app_name: String,
    pub app_type: String,
    pub target_path: String,
    pub restartable: bool,
}

/// Complete single-tick system telemetry snapshot shared across UI, history, and MCP.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SystemSnapshot {
    pub timestamp_unix: f64,
    pub uptime_seconds: u64,
    pub cpu: CpuTelemetry,
    pub memory: MemoryTelemetry,
    pub disks: Vec<DiskTelemetry>,
    pub networks: Vec<NetworkInterfaceTelemetry>,
    pub gpus: Vec<GpuTelemetry>,
    pub battery: Option<BatteryTelemetry>,
    pub processes: Vec<ProcessInfo>,
    pub connections: Vec<SocketConnection>,
    pub process_count: u32,
    pub thread_count: u32,
    pub handle_count: u32,
    pub is_elevated: bool,
    pub host_specs: HostSpecs,
}
