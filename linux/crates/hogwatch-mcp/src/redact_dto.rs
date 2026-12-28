//! Privacy-redacted output DTOs returned by MCP tool handlers.

use hogwatch_model::{
    BatteryTelemetry, CpuTelemetry, DiskTelemetry, DiskVolumeTelemetry, GpuTelemetry, HostSpecs,
    MemoryTelemetry, NetworkInterfaceTelemetry, ProcessCategory, ProcessInfo, ServiceInfo,
    ServiceStatus, StartupItem, SystemSnapshot, WindowsServiceDomain, WindowsStartupLocation,
};
use serde::Serialize;

use crate::redact::PrivacyRedactor;

/// Redacted logical disk volume telemetry.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedDiskVolumeTelemetry {
    pub mount_point: String,
    pub label: String,
    pub filesystem: String,
    pub total_bytes: u64,
    pub available_bytes: u64,
    pub used_bytes: u64,
}

/// Redacted physical disk telemetry (mount points and identifiers redacted; serials omitted).
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedDiskTelemetry {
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
    pub volumes: Vec<RedactedDiskVolumeTelemetry>,
}

/// Redacted network interface telemetry (IP and MAC addresses omitted).
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedNetworkInterfaceTelemetry {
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
}

/// Redacted thermal sensor summary reading.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ThermalSensorReading {
    pub source: String,
    pub label: String,
    pub celsius: f64,
}

/// Redacted response payload for `system_overview`.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedSystemOverview {
    pub timestamp_unix: f64,
    pub uptime_seconds: u64,
    pub cpu: CpuTelemetry,
    pub memory: MemoryTelemetry,
    pub disks: Vec<RedactedDiskTelemetry>,
    pub networks: Vec<RedactedNetworkInterfaceTelemetry>,
    pub gpus: Vec<GpuTelemetry>,
    pub battery: Option<BatteryTelemetry>,
    pub thermal_sensors: Vec<ThermalSensorReading>,
    pub process_count: u32,
    pub thread_count: u32,
    pub handle_count: u32,
    pub is_elevated: bool,
    pub host_specs: HostSpecs,
}

/// Redacted per-process telemetry (command line and username omitted; paths redacted).
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedProcessInfo {
    pub pid: u32,
    pub ppid: u32,
    pub name: String,
    pub display_name: String,
    pub bundle_id: Option<String>,
    pub executable_path: Option<String>,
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

/// Redacted Windows service entry (service account omitted; paths redacted).
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedServiceInfo {
    pub name: String,
    pub display_name: String,
    pub description: Option<String>,
    pub domain: WindowsServiceDomain,
    pub status: ServiceStatus,
    pub startup_type: String,
    pub pid: Option<u32>,
    pub binary_path: Option<String>,
}

/// Redacted login/startup item (raw command line omitted; paths redacted).
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RedactedStartupItem {
    pub id: String,
    pub name: String,
    pub publisher: Option<String>,
    pub location: WindowsStartupLocation,
    pub executable_path: Option<String>,
    pub enabled: bool,
    pub impact: Option<String>,
}

impl RedactedSystemOverview {
    /// Builds a redacted overview from a live [`SystemSnapshot`].
    pub fn from_snapshot(snap: &SystemSnapshot, redactor: &PrivacyRedactor) -> Self {
        let disks: Vec<RedactedDiskTelemetry> = snap
            .disks
            .iter()
            .map(|d| redact_disk(d, redactor))
            .collect();
        let networks: Vec<RedactedNetworkInterfaceTelemetry> = snap
            .networks
            .iter()
            .map(|n| redact_network(n, redactor))
            .collect();
        let thermal_sensors = collect_thermals(snap, &disks);

        let mut host_specs = snap.host_specs.clone();
        host_specs.hostname = redactor.redact_text(&host_specs.hostname);

        Self {
            timestamp_unix: snap.timestamp_unix,
            uptime_seconds: snap.uptime_seconds,
            cpu: snap.cpu.clone(),
            memory: snap.memory.clone(),
            disks,
            networks,
            gpus: snap.gpus.clone(),
            battery: snap.battery.clone(),
            thermal_sensors,
            process_count: snap.process_count,
            thread_count: snap.thread_count,
            handle_count: snap.handle_count,
            is_elevated: snap.is_elevated,
            host_specs,
        }
    }
}

impl RedactedProcessInfo {
    /// Builds a redacted process DTO from [`ProcessInfo`].
    pub fn from_process(proc: &ProcessInfo, redactor: &PrivacyRedactor) -> Self {
        Self {
            pid: proc.pid,
            ppid: proc.ppid,
            name: redactor.redact_text(&proc.name),
            display_name: redactor.redact_text(&proc.display_name),
            bundle_id: proc.bundle_id.as_deref().map(|s| redactor.redact_text(s)),
            executable_path: proc
                .executable_path
                .as_deref()
                .map(|p| redactor.redact_path(p)),
            category: proc.category,
            cpu_percent: proc.cpu_percent,
            cpu_user_seconds: proc.cpu_user_seconds,
            cpu_kernel_seconds: proc.cpu_kernel_seconds,
            memory_bytes: proc.memory_bytes,
            private_bytes: proc.private_bytes,
            disk_read_bps: proc.disk_read_bps,
            disk_write_bps: proc.disk_write_bps,
            network_bps: proc.network_bps,
            gpu_percent: proc.gpu_percent,
            threads: proc.threads,
            handle_count: proc.handle_count,
            priority_nice: proc.priority_nice,
            efficiency_mode: proc.efficiency_mode,
            is_suspended: proc.is_suspended,
            is_elevated: proc.is_elevated,
            start_time_unix: proc.start_time_unix,
        }
    }
}

impl RedactedServiceInfo {
    /// Builds a redacted service DTO from [`ServiceInfo`].
    pub fn from_service(svc: &ServiceInfo, redactor: &PrivacyRedactor) -> Self {
        Self {
            name: redactor.redact_text(&svc.name),
            display_name: redactor.redact_text(&svc.display_name),
            description: svc.description.as_deref().map(|s| redactor.redact_text(s)),
            domain: svc.domain,
            status: svc.status,
            startup_type: svc.startup_type.clone(),
            pid: svc.pid,
            binary_path: svc
                .binary_path
                .as_deref()
                .map(extract_binary_path)
                .filter(|s| !s.is_empty())
                .map(|p| redactor.redact_path(p)),
        }
    }
}

/// Strips Windows command-line arguments from SCM `lpBinaryPathName`, keeping only the binary path.
fn extract_binary_path(raw: &str) -> &str {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return "";
    }
    if let Some(after_quote) = trimmed.strip_prefix('"') {
        return after_quote.split('"').next().map(str::trim).unwrap_or("");
    }
    let lower = trimmed.to_ascii_lowercase();
    let mut best_end: Option<usize> = None;
    for ext in [".exe", ".dll", ".sys", ".com", ".bat", ".cmd"] {
        if let Some(idx) = lower.find(ext) {
            let end = idx + ext.len();
            if end == trimmed.len() || trimmed.as_bytes()[end].is_ascii_whitespace() {
                best_end = Some(best_end.map_or(end, |prev| prev.min(end)));
            }
        }
    }
    if let Some(end) = best_end {
        return trimmed[..end].trim();
    }
    trimmed.split_whitespace().next().unwrap_or("")
}

impl RedactedStartupItem {
    /// Builds a redacted startup item DTO from [`StartupItem`].
    pub fn from_item(item: &StartupItem, redactor: &PrivacyRedactor) -> Self {
        Self {
            id: redactor.redact_text(&item.id),
            name: redactor.redact_text(&item.name),
            publisher: item.publisher.as_deref().map(|s| redactor.redact_text(s)),
            location: item.location,
            executable_path: item
                .executable_path
                .as_deref()
                .map(|p| redactor.redact_path(p)),
            enabled: item.enabled,
            impact: item.impact.clone(),
        }
    }
}

fn redact_disk(disk: &DiskTelemetry, redactor: &PrivacyRedactor) -> RedactedDiskTelemetry {
    RedactedDiskTelemetry {
        id: redactor.redact_text(&disk.id),
        device_name: redactor.redact_text(&disk.device_name),
        model: redactor.redact_text(&disk.model),
        bus_type: disk.bus_type.clone(),
        media_type: disk.media_type.clone(),
        capacity_bytes: disk.capacity_bytes,
        read_bytes_per_sec: disk.read_bytes_per_sec,
        write_bytes_per_sec: disk.write_bytes_per_sec,
        read_iops: disk.read_iops,
        write_iops: disk.write_iops,
        active_percent: disk.active_percent,
        avg_latency_ms: disk.avg_latency_ms,
        temperature_celsius: disk.temperature_celsius,
        smart_status: disk.smart_status.clone(),
        health_percent: disk.health_percent,
        power_on_hours: disk.power_on_hours,
        data_read_bytes: disk.data_read_bytes,
        data_written_bytes: disk.data_written_bytes,
        media_errors: disk.media_errors,
        volumes: disk
            .volumes
            .iter()
            .map(|v| redact_volume(v, redactor))
            .collect(),
    }
}

fn redact_volume(
    vol: &DiskVolumeTelemetry,
    redactor: &PrivacyRedactor,
) -> RedactedDiskVolumeTelemetry {
    RedactedDiskVolumeTelemetry {
        mount_point: redactor.redact_path(&vol.mount_point),
        label: redactor.redact_text(&vol.label),
        filesystem: vol.filesystem.clone(),
        total_bytes: vol.total_bytes,
        available_bytes: vol.available_bytes,
        used_bytes: vol.used_bytes,
    }
}

fn redact_network(
    net: &NetworkInterfaceTelemetry,
    redactor: &PrivacyRedactor,
) -> RedactedNetworkInterfaceTelemetry {
    RedactedNetworkInterfaceTelemetry {
        id: redactor.redact_text(&net.id),
        name: redactor.redact_text(&net.name),
        description: redactor.redact_text(&net.description),
        interface_type: net.interface_type.clone(),
        is_up: net.is_up,
        link_speed_bps: net.link_speed_bps,
        rx_bytes_per_sec: net.rx_bytes_per_sec,
        tx_bytes_per_sec: net.tx_bytes_per_sec,
        total_rx_bytes: net.total_rx_bytes,
        total_tx_bytes: net.total_tx_bytes,
        rx_packets_per_sec: net.rx_packets_per_sec,
        tx_packets_per_sec: net.tx_packets_per_sec,
        mtu: net.mtu,
    }
}

fn collect_thermals(
    snap: &SystemSnapshot,
    disks: &[RedactedDiskTelemetry],
) -> Vec<ThermalSensorReading> {
    let mut readings = Vec::new();
    if let Some(cpu_temp) = snap.cpu.temperature_celsius {
        readings.push(ThermalSensorReading {
            source: "cpu".to_string(),
            label: "CPU Package".to_string(),
            celsius: cpu_temp,
        });
    }
    for gpu in &snap.gpus {
        if let Some(celsius) = gpu.temperature_celsius {
            readings.push(ThermalSensorReading {
                source: "gpu".to_string(),
                label: gpu.name.clone(),
                celsius,
            });
        }
    }
    for disk in disks {
        if let Some(celsius) = disk.temperature_celsius {
            readings.push(ThermalSensorReading {
                source: "disk".to_string(),
                label: disk.device_name.clone(),
                celsius,
            });
        }
    }
    if let Some(bat) = &snap.battery {
        if let Some(celsius) = bat.temperature_celsius {
            readings.push(ThermalSensorReading {
                source: "battery".to_string(),
                label: "Battery".to_string(),
                celsius,
            });
        }
    }
    readings
}
