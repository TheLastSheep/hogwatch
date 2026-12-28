use serde::{Deserialize, Serialize};

/// History time range presets from `spec/settings-schema.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HistoryRangePreset {
    #[default]
    LastHour,
    Last6Hours,
    Last24Hours,
    Last7Days,
    Last30Days,
    Custom,
}

/// Historical anomaly/spike severity from `spec/settings-schema.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HistoryEventSeverity {
    #[default]
    Info,
    Elevated,
    Critical,
}

/// All 19 persisted time-series metrics defined in `spec/history-schema.sql`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HistoryMetricKind {
    Cpu,
    CpuMax,
    KernelCpu,
    CpuTemp,
    CpuWatts,
    MemUsedPct,
    MemUsedBytes,
    SwapUsedBytes,
    DiskReadBps,
    DiskWriteBps,
    NetRxBps,
    NetTxBps,
    GpuPct,
    GpuTemp,
    BatteryPct,
    BatteryWatts,
    ProcessCount,
    ThreadCount,
    FdCount,
}

impl HistoryMetricKind {
    pub const ALL: [Self; 19] = [
        Self::Cpu,
        Self::CpuMax,
        Self::KernelCpu,
        Self::CpuTemp,
        Self::CpuWatts,
        Self::MemUsedPct,
        Self::MemUsedBytes,
        Self::SwapUsedBytes,
        Self::DiskReadBps,
        Self::DiskWriteBps,
        Self::NetRxBps,
        Self::NetTxBps,
        Self::GpuPct,
        Self::GpuTemp,
        Self::BatteryPct,
        Self::BatteryWatts,
        Self::ProcessCount,
        Self::ThreadCount,
        Self::FdCount,
    ];

    pub const fn as_key(self) -> &'static str {
        match self {
            Self::Cpu => "cpu",
            Self::CpuMax => "cpuMax",
            Self::KernelCpu => "kernelCpu",
            Self::CpuTemp => "cpuTemp",
            Self::CpuWatts => "cpuWatts",
            Self::MemUsedPct => "memUsedPct",
            Self::MemUsedBytes => "memUsedBytes",
            Self::SwapUsedBytes => "swapUsedBytes",
            Self::DiskReadBps => "diskReadBps",
            Self::DiskWriteBps => "diskWriteBps",
            Self::NetRxBps => "netRxBps",
            Self::NetTxBps => "netTxBps",
            Self::GpuPct => "gpuPct",
            Self::GpuTemp => "gpuTemp",
            Self::BatteryPct => "batteryPct",
            Self::BatteryWatts => "batteryWatts",
            Self::ProcessCount => "processCount",
            Self::ThreadCount => "threadCount",
            Self::FdCount => "fdCount",
        }
    }

    pub const fn sql_column(self) -> &'static str {
        match self {
            Self::Cpu => "cpu",
            Self::CpuMax => "cpu_max",
            Self::KernelCpu => "kernel_cpu",
            Self::CpuTemp => "cpu_temp",
            Self::CpuWatts => "cpu_watts",
            Self::MemUsedPct => "mem_used_pct",
            Self::MemUsedBytes => "mem_used_bytes",
            Self::SwapUsedBytes => "swap_used_bytes",
            Self::DiskReadBps => "disk_read_bps",
            Self::DiskWriteBps => "disk_write_bps",
            Self::NetRxBps => "net_rx_bps",
            Self::NetTxBps => "net_tx_bps",
            Self::GpuPct => "gpu_pct",
            Self::GpuTemp => "gpu_temp",
            Self::BatteryPct => "battery_pct",
            Self::BatteryWatts => "battery_watts",
            Self::ProcessCount => "process_count",
            Self::ThreadCount => "thread_count",
            Self::FdCount => "fd_count",
        }
    }

    pub fn from_key(key: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|m| m.as_key() == key)
    }
}
