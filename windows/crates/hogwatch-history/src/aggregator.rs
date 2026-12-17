use std::collections::HashMap;

use hogwatch_model::{ProcessCategory, SystemSnapshot};
use uuid::Uuid;

use crate::config::{process_ranking_score, HistoryConfig, DEFAULT_GAP_REASON};
use crate::error::HistoryError;
use crate::types::{
    HistoryBatch, HistoryFrameRow, HistoryGapRow, HistoryProcessRow, IngestOutcome,
};

#[derive(Debug, Clone)]
struct PendingProcessSample {
    pid: u32,
    name: String,
    display_name: String,
    bundle_id: Option<String>,
    category: ProcessCategory,
    cpu_percent: f64,
    memory_bytes: u64,
    disk_read_bps: u64,
    disk_write_bps: u64,
    network_bps: u64,
    gpu_percent: f64,
}

#[derive(Debug, Clone)]
struct PendingSample {
    ts: f64,
    cpu: f64,
    cpu_max: f64,
    kernel_cpu: f64,
    cpu_temp: Option<f64>,
    cpu_watts: Option<f64>,
    mem_used_pct: f64,
    mem_used_bytes: u64,
    swap_used_bytes: u64,
    disk_read_bps: u64,
    disk_write_bps: u64,
    net_rx_bps: u64,
    net_tx_bps: u64,
    gpu_pct: Option<f64>,
    gpu_temp: Option<f64>,
    battery_pct: Option<f64>,
    battery_watts: Option<f64>,
    process_count: u32,
    thread_count: u32,
    fd_count: u32,
    processes: Vec<PendingProcessSample>,
}

/// Stateful 5-second batch aggregator and sleep/inactivity gap tracker.
#[derive(Debug, Clone)]
pub struct HistoryAggregator {
    config: HistoryConfig,
    pending: Vec<PendingSample>,
    last_sample_ts: Option<f64>,
    window_start_ts: Option<f64>,
}

impl Default for HistoryAggregator {
    fn default() -> Self {
        Self::new(HistoryConfig::default())
    }
}

impl HistoryAggregator {
    pub fn new(config: HistoryConfig) -> Self {
        Self {
            config: config.sanitized(),
            pending: Vec::new(),
            last_sample_ts: None,
            window_start_ts: None,
        }
    }

    pub fn config(&self) -> &HistoryConfig {
        &self.config
    }

    pub fn set_config(&mut self, config: HistoryConfig) {
        self.config = config.sanitized();
    }

    pub fn pending_count(&self) -> usize {
        self.pending.len()
    }

    /// Ingests one `SystemSnapshot`, detecting sleep/inactivity gaps and flushing
    /// when `aggregation_interval_seconds` has elapsed.
    pub fn ingest(&mut self, snapshot: &SystemSnapshot) -> Result<IngestOutcome, HistoryError> {
        let ts = snapshot.timestamp_unix;
        if !ts.is_finite() {
            return Err(HistoryError::InvalidTimestamp(format!("{ts}")));
        }

        let mut outcome = IngestOutcome::default();

        if let Some(prev_ts) = self.last_sample_ts {
            let delta = ts - prev_ts;
            if delta >= self.config.gap_threshold_seconds {
                // Flush pre-gap samples before recording the discontinuity.
                outcome.flushed = self.flush();
                outcome.gap = Some(HistoryGapRow {
                    id: Uuid::new_v4().to_string(),
                    start_ts: prev_ts,
                    end_ts: ts,
                    duration_sec: delta,
                    reason: DEFAULT_GAP_REASON.to_string(),
                });
                self.window_start_ts = Some(ts);
            } else if delta < 0.0 {
                // Backward clock jump: flush existing samples and reset window anchor.
                outcome.flushed = self.flush();
                self.window_start_ts = Some(ts);
            }
        }

        if self.window_start_ts.is_none() {
            self.window_start_ts = Some(ts);
        }

        self.pending.push(extract_sample(snapshot));
        self.last_sample_ts = Some(ts);

        if outcome.flushed.is_none() {
            if let Some(anchor) = self.window_start_ts {
                if ts - anchor >= self.config.aggregation_interval_seconds {
                    outcome.flushed = self.flush();
                }
            }
        }

        Ok(outcome)
    }

    /// Flushes any buffered samples immediately into a `HistoryBatch`.
    pub fn flush(&mut self) -> Option<HistoryBatch> {
        if self.pending.is_empty() {
            return None;
        }

        let samples = std::mem::take(&mut self.pending);
        let batch = aggregate_samples(&samples, self.config.max_top_processes_per_frame);
        self.window_start_ts = Some(batch.frame.ts);
        Some(batch)
    }

    /// Clears buffered samples and resets tracking state.
    pub fn reset(&mut self) {
        self.pending.clear();
        self.last_sample_ts = None;
        self.window_start_ts = None;
    }
}

fn extract_sample(snapshot: &SystemSnapshot) -> PendingSample {
    let cpu = finite_or_zero(snapshot.cpu.total_percent);
    let cpu_max = snapshot
        .cpu
        .core_loads
        .iter()
        .map(|c| finite_or_zero(c.percent))
        .fold(cpu, f64::max);

    let disk_read_bps = sum_u64_saturated(snapshot.disks.iter().map(|d| d.read_bytes_per_sec));
    let disk_write_bps = sum_u64_saturated(snapshot.disks.iter().map(|d| d.write_bytes_per_sec));
    let net_rx_bps = sum_u64_saturated(snapshot.networks.iter().map(|n| n.rx_bytes_per_sec));
    let net_tx_bps = sum_u64_saturated(snapshot.networks.iter().map(|n| n.tx_bytes_per_sec));

    let gpu_pct = max_finite_opt(snapshot.gpus.iter().filter_map(|g| g.utilization_percent));
    let gpu_temp = max_finite_opt(snapshot.gpus.iter().filter_map(|g| g.temperature_celsius));

    let (battery_pct, battery_watts) = match &snapshot.battery {
        Some(b) if b.present || b.charge_percent > 0.0 || b.power_watts.is_some() => (
            finite_opt(Some(b.charge_percent)),
            finite_opt(b.power_watts),
        ),
        _ => (None, None),
    };

    let processes = snapshot
        .processes
        .iter()
        .map(|p| PendingProcessSample {
            pid: p.pid,
            name: p.name.clone(),
            display_name: if p.display_name.is_empty() {
                p.name.clone()
            } else {
                p.display_name.clone()
            },
            bundle_id: p.bundle_id.clone(),
            category: p.category,
            cpu_percent: finite_or_zero(p.cpu_percent),
            memory_bytes: p.memory_bytes,
            disk_read_bps: p.disk_read_bps,
            disk_write_bps: p.disk_write_bps,
            network_bps: p.network_bps,
            gpu_percent: finite_or_zero(p.gpu_percent),
        })
        .collect();

    PendingSample {
        ts: snapshot.timestamp_unix,
        cpu,
        cpu_max,
        kernel_cpu: finite_or_zero(snapshot.cpu.kernel_percent),
        cpu_temp: finite_opt(snapshot.cpu.temperature_celsius),
        cpu_watts: finite_opt(snapshot.cpu.package_watts),
        mem_used_pct: finite_or_zero(snapshot.memory.used_percent),
        mem_used_bytes: snapshot.memory.used_bytes,
        swap_used_bytes: snapshot.memory.swap_used_bytes,
        disk_read_bps,
        disk_write_bps,
        net_rx_bps,
        net_tx_bps,
        gpu_pct,
        gpu_temp,
        battery_pct,
        battery_watts,
        process_count: snapshot.process_count,
        thread_count: snapshot.thread_count,
        fd_count: snapshot.handle_count,
        processes,
    }
}

fn aggregate_samples(samples: &[PendingSample], max_top_processes: usize) -> HistoryBatch {
    let count = samples.len();
    let count_f = count as f64;
    let latest_ts = samples
        .iter()
        .map(|s| s.ts)
        .fold(f64::NEG_INFINITY, f64::max);

    let mut cpu_sum = 0.0;
    let mut cpu_max = f64::NEG_INFINITY;
    let mut kernel_cpu_sum = 0.0;
    let mut mem_pct_sum = 0.0;

    let mut mem_bytes_sum: u128 = 0;
    let mut swap_bytes_sum: u128 = 0;
    let mut disk_read_sum: u128 = 0;
    let mut disk_write_sum: u128 = 0;
    let mut net_rx_sum: u128 = 0;
    let mut net_tx_sum: u128 = 0;

    let mut proc_count_sum: u128 = 0;
    let mut thread_count_sum: u128 = 0;
    let mut fd_count_sum: u128 = 0;

    let mut cpu_temp_acc = OptMean::default();
    let mut cpu_watts_acc = OptMean::default();
    let mut gpu_pct_acc = OptMean::default();
    let mut gpu_temp_acc = OptMean::default();
    let mut battery_pct_acc = OptMean::default();
    let mut battery_watts_acc = OptMean::default();

    for s in samples {
        cpu_sum += s.cpu;
        if s.cpu_max > cpu_max {
            cpu_max = s.cpu_max;
        }
        kernel_cpu_sum += s.kernel_cpu;
        mem_pct_sum += s.mem_used_pct;

        mem_bytes_sum += u128::from(s.mem_used_bytes);
        swap_bytes_sum += u128::from(s.swap_used_bytes);
        disk_read_sum += u128::from(s.disk_read_bps);
        disk_write_sum += u128::from(s.disk_write_bps);
        net_rx_sum += u128::from(s.net_rx_bps);
        net_tx_sum += u128::from(s.net_tx_bps);

        proc_count_sum += u128::from(s.process_count);
        thread_count_sum += u128::from(s.thread_count);
        fd_count_sum += u128::from(s.fd_count);

        cpu_temp_acc.push(s.cpu_temp);
        cpu_watts_acc.push(s.cpu_watts);
        gpu_pct_acc.push(s.gpu_pct);
        gpu_temp_acc.push(s.gpu_temp);
        battery_pct_acc.push(s.battery_pct);
        battery_watts_acc.push(s.battery_watts);
    }

    let frame = HistoryFrameRow {
        ts: latest_ts,
        cpu: cpu_sum / count_f,
        cpu_max,
        kernel_cpu: kernel_cpu_sum / count_f,
        cpu_temp: cpu_temp_acc.mean(),
        cpu_watts: cpu_watts_acc.mean(),
        mem_used_pct: mem_pct_sum / count_f,
        mem_used_bytes: rounded_mean_u64(mem_bytes_sum, count),
        swap_used_bytes: rounded_mean_u64(swap_bytes_sum, count),
        disk_read_bps: rounded_mean_u64(disk_read_sum, count),
        disk_write_bps: rounded_mean_u64(disk_write_sum, count),
        net_rx_bps: rounded_mean_u64(net_rx_sum, count),
        net_tx_bps: rounded_mean_u64(net_tx_sum, count),
        gpu_pct: gpu_pct_acc.mean(),
        gpu_temp: gpu_temp_acc.mean(),
        battery_pct: battery_pct_acc.mean(),
        battery_watts: battery_watts_acc.mean(),
        process_count: rounded_mean_u32(proc_count_sum, count),
        thread_count: rounded_mean_u32(thread_count_sum, count),
        fd_count: rounded_mean_u32(fd_count_sum, count),
    };

    let processes = aggregate_processes(samples, latest_ts, max_top_processes);
    HistoryBatch { frame, processes }
}

struct ProcessAccum {
    pid: u32,
    name: String,
    display_name: String,
    bundle_id: Option<String>,
    category: ProcessCategory,
    count: usize,
    cpu_sum: f64,
    max_memory_bytes: u64,
    disk_read_sum: u128,
    disk_write_sum: u128,
    network_sum: u128,
    gpu_sum: f64,
}

fn aggregate_processes(
    samples: &[PendingSample],
    frame_ts: f64,
    max_top_processes: usize,
) -> Vec<HistoryProcessRow> {
    let mut by_pid: HashMap<u32, ProcessAccum> = HashMap::new();

    for sample in samples {
        for p in &sample.processes {
            match by_pid.get_mut(&p.pid) {
                Some(acc) => {
                    acc.name.clone_from(&p.name);
                    acc.display_name.clone_from(&p.display_name);
                    acc.bundle_id.clone_from(&p.bundle_id);
                    acc.category = p.category;
                    acc.count += 1;
                    acc.cpu_sum += p.cpu_percent;
                    if p.memory_bytes > acc.max_memory_bytes {
                        acc.max_memory_bytes = p.memory_bytes;
                    }
                    acc.disk_read_sum += u128::from(p.disk_read_bps);
                    acc.disk_write_sum += u128::from(p.disk_write_bps);
                    acc.network_sum += u128::from(p.network_bps);
                    acc.gpu_sum += p.gpu_percent;
                }
                None => {
                    by_pid.insert(
                        p.pid,
                        ProcessAccum {
                            pid: p.pid,
                            name: p.name.clone(),
                            display_name: p.display_name.clone(),
                            bundle_id: p.bundle_id.clone(),
                            category: p.category,
                            count: 1,
                            cpu_sum: p.cpu_percent,
                            max_memory_bytes: p.memory_bytes,
                            disk_read_sum: u128::from(p.disk_read_bps),
                            disk_write_sum: u128::from(p.disk_write_bps),
                            network_sum: u128::from(p.network_bps),
                            gpu_sum: p.gpu_percent,
                        },
                    );
                }
            }
        }
    }

    let mut rows: Vec<HistoryProcessRow> = by_pid
        .into_values()
        .map(|acc| {
            let n = acc.count as f64;
            HistoryProcessRow {
                ts: frame_ts,
                pid: acc.pid,
                name: acc.name,
                display_name: acc.display_name,
                bundle_id: acc.bundle_id,
                category: acc.category,
                cpu_percent: acc.cpu_sum / n,
                memory_bytes: acc.max_memory_bytes,
                disk_read_bps: rounded_mean_u64(acc.disk_read_sum, acc.count),
                disk_write_bps: rounded_mean_u64(acc.disk_write_sum, acc.count),
                network_bps: rounded_mean_u64(acc.network_sum, acc.count),
                gpu_percent: acc.gpu_sum / n,
            }
        })
        .collect();

    rows.sort_by(|a, b| {
        let sa = process_ranking_score(a.cpu_percent, a.memory_bytes);
        let sb = process_ranking_score(b.cpu_percent, b.memory_bytes);
        sb.total_cmp(&sa)
            .then_with(|| b.memory_bytes.cmp(&a.memory_bytes))
            .then_with(|| a.pid.cmp(&b.pid))
    });
    rows.truncate(max_top_processes);
    rows
}

#[derive(Default)]
struct OptMean {
    sum: f64,
    count: usize,
}

impl OptMean {
    fn push(&mut self, value: Option<f64>) {
        if let Some(v) = value.filter(|v| v.is_finite()) {
            self.sum += v;
            self.count += 1;
        }
    }

    fn mean(self) -> Option<f64> {
        if self.count == 0 {
            None
        } else {
            Some(self.sum / (self.count as f64))
        }
    }
}

fn rounded_mean_u64(sum: u128, count: usize) -> u64 {
    let c = count.max(1) as u128;
    let avg = (sum + (c / 2)) / c;
    avg.min(u128::from(u64::MAX)) as u64
}

fn rounded_mean_u32(sum: u128, count: usize) -> u32 {
    let c = count.max(1) as u128;
    let avg = (sum + (c / 2)) / c;
    avg.min(u128::from(u32::MAX)) as u32
}

fn sum_u64_saturated(iter: impl Iterator<Item = u64>) -> u64 {
    let total: u128 = iter.map(u128::from).sum();
    total.min(u128::from(u64::MAX)) as u64
}

fn finite_or_zero(v: f64) -> f64 {
    if v.is_finite() {
        v
    } else {
        0.0
    }
}

fn finite_opt(v: Option<f64>) -> Option<f64> {
    v.filter(|x| x.is_finite())
}

fn max_finite_opt(iter: impl Iterator<Item = f64>) -> Option<f64> {
    let mut best: Option<f64> = None;
    for v in iter.filter(|x| x.is_finite()) {
        best = Some(match best {
            Some(cur) => cur.max(v),
            None => v,
        });
    }
    best
}
