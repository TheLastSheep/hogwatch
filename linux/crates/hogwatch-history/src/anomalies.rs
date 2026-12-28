use std::collections::HashMap;

use hogwatch_model::{HistoryEventSeverity, HistoryMetricKind};
use rusqlite::{params, Connection, OptionalExtension};

use crate::error::HistoryError;
use crate::store::{validate_finite, HistoryStore};
use crate::types::{metric_display_name, metric_unit, HistoryAnomalyEvent};

const DEFAULT_ANOMALY_METRICS: [HistoryMetricKind; 9] = [
    HistoryMetricKind::Cpu,
    HistoryMetricKind::MemUsedPct,
    HistoryMetricKind::CpuTemp,
    HistoryMetricKind::GpuTemp,
    HistoryMetricKind::DiskReadBps,
    HistoryMetricKind::DiskWriteBps,
    HistoryMetricKind::NetRxBps,
    HistoryMetricKind::NetTxBps,
    HistoryMetricKind::GpuPct,
];

impl HistoryStore {
    /// Detects historical CPU, memory, thermal, disk, network, or GPU spike/anomaly events
    /// in `[from_ts, to_ts]` (`limit` clamped `1..=100`).
    pub fn anomalies(
        &self,
        metric_opt: Option<HistoryMetricKind>,
        from_ts: f64,
        to_ts: f64,
        limit: usize,
    ) -> Result<Vec<HistoryAnomalyEvent>, HistoryError> {
        validate_finite(from_ts, "from_ts")?;
        validate_finite(to_ts, "to_ts")?;
        let clamped_limit = limit.clamp(1, 100);

        let metrics: &[HistoryMetricKind] = match &metric_opt {
            Some(m) => std::slice::from_ref(m),
            None => &DEFAULT_ANOMALY_METRICS,
        };

        let guard = self.lock_inner()?;
        let mut candidates: Vec<AnomalyCandidate> = Vec::new();

        for &metric in metrics {
            let series = fetch_metric_series(&guard.conn, metric, from_ts, to_ts)?;
            if series.is_empty() {
                continue;
            }
            detect_metric_anomalies(metric, &series, &mut candidates);
        }

        candidates.sort_by(|a, b| {
            severity_rank(b.severity)
                .cmp(&severity_rank(a.severity))
                .then_with(|| {
                    b.z_score
                        .unwrap_or(0.0)
                        .total_cmp(&a.z_score.unwrap_or(0.0))
                })
                .then_with(|| b.ts.total_cmp(&a.ts))
        });
        candidates.truncate(clamped_limit);

        let mut peak_cache: HashMap<u64, Option<String>> = HashMap::new();
        let mut events = Vec::with_capacity(candidates.len());
        for c in candidates {
            let peak_process = lookup_peak_process(&guard.conn, c.ts, &mut peak_cache)?;
            let summary = format_anomaly_summary(
                c.metric,
                c.value,
                c.baseline_avg,
                c.severity,
                peak_process.as_deref(),
            );
            events.push(HistoryAnomalyEvent {
                ts: c.ts,
                metric: c.metric,
                severity: c.severity,
                value: c.value,
                baseline_avg: c.baseline_avg,
                baseline_stddev: c.baseline_stddev,
                z_score: c.z_score,
                peak_process,
                summary,
            });
        }
        Ok(events)
    }
}

struct AnomalyCandidate {
    ts: f64,
    metric: HistoryMetricKind,
    severity: HistoryEventSeverity,
    value: f64,
    baseline_avg: f64,
    baseline_stddev: f64,
    z_score: Option<f64>,
}

fn fetch_metric_series(
    conn: &Connection,
    metric: HistoryMetricKind,
    from_ts: f64,
    to_ts: f64,
) -> Result<Vec<(f64, f64)>, HistoryError> {
    let col = metric.sql_column();
    let sql = format!(
        "SELECT ts, {col}
         FROM history_frames
         WHERE ts >= ?1 AND ts <= ?2 AND {col} IS NOT NULL
         ORDER BY ts ASC;"
    );
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt.query_map(params![from_ts, to_ts], |r| Ok((r.get(0)?, r.get(1)?)))?;
    let mut points = Vec::new();
    for row in rows {
        let (ts, val): (f64, f64) = row?;
        if ts.is_finite() && val.is_finite() {
            points.push((ts, val));
        }
    }
    Ok(points)
}

fn detect_metric_anomalies(
    metric: HistoryMetricKind,
    points: &[(f64, f64)],
    out: &mut Vec<AnomalyCandidate>,
) {
    let n = points.len();
    let sum: f64 = points.iter().map(|p| p.1).sum();
    let mean = sum / (n as f64);
    let s2: f64 = points.iter().map(|p| (p.1 - mean).powi(2)).sum();
    let stddev = (s2 / (n as f64)).sqrt();

    for &(ts, val) in points {
        let z_global = if stddev > 1e-9 {
            Some((val - mean) / stddev)
        } else {
            None
        };

        let sev = if metric == HistoryMetricKind::BatteryPct {
            low_battery_severity(val)
        } else {
            let abs_sev = absolute_threshold_severity(metric, val);
            let spike_sev = statistical_spike_severity(metric, val, n, mean, stddev, s2);
            max_severity(abs_sev, spike_sev)
        };

        let Some(severity) = sev else {
            continue;
        };

        out.push(AnomalyCandidate {
            ts,
            metric,
            severity,
            value: val,
            baseline_avg: mean,
            baseline_stddev: stddev,
            z_score: z_global,
        });
    }
}

fn low_battery_severity(charge_pct: f64) -> Option<HistoryEventSeverity> {
    if charge_pct <= 10.0 {
        Some(HistoryEventSeverity::Critical)
    } else if charge_pct <= 20.0 {
        Some(HistoryEventSeverity::Elevated)
    } else {
        None
    }
}

fn absolute_threshold_severity(
    metric: HistoryMetricKind,
    value: f64,
) -> Option<HistoryEventSeverity> {
    match metric {
        HistoryMetricKind::Cpu | HistoryMetricKind::CpuMax | HistoryMetricKind::GpuPct => {
            if value >= 90.0 {
                Some(HistoryEventSeverity::Critical)
            } else if value >= 75.0 {
                Some(HistoryEventSeverity::Elevated)
            } else {
                None
            }
        }
        HistoryMetricKind::MemUsedPct => {
            if value >= 92.0 {
                Some(HistoryEventSeverity::Critical)
            } else if value >= 85.0 {
                Some(HistoryEventSeverity::Elevated)
            } else {
                None
            }
        }
        HistoryMetricKind::CpuTemp | HistoryMetricKind::GpuTemp => {
            if value >= 95.0 {
                Some(HistoryEventSeverity::Critical)
            } else if value >= 85.0 {
                Some(HistoryEventSeverity::Elevated)
            } else {
                None
            }
        }
        _ => None,
    }
}

fn statistical_spike_severity(
    metric: HistoryMetricKind,
    val: f64,
    n: usize,
    mean: f64,
    stddev: f64,
    s2: f64,
) -> Option<HistoryEventSeverity> {
    if n < 3 {
        return None;
    }
    let dx = val - mean;
    let (base_mean, base_std) = if n >= 4 {
        let nf = n as f64;
        let om = mean - dx / (nf - 1.0);
        let os2 = (s2 - dx * dx * nf / (nf - 1.0)).max(0.0);
        (om, (os2 / (nf - 1.0)).sqrt())
    } else {
        (mean, stddev)
    };

    let delta = val - base_mean;
    if delta < min_practical_delta(metric, base_mean) {
        return None;
    }

    let z_global = if stddev > 1e-9 { dx / stddev } else { 0.0 };
    let floored_std = base_std.max(min_noise_floor(metric, base_mean));
    let z_loo = if n >= 4 {
        delta / floored_std
    } else {
        z_global
    };
    let ratio = if base_mean > 0.0 {
        val / base_mean
    } else {
        f64::INFINITY
    };

    let raw = if z_global >= 3.0 || z_loo >= 5.0 || ratio >= 4.0 {
        Some(HistoryEventSeverity::Critical)
    } else if z_global >= 2.0 || z_loo >= 3.5 || ratio >= 2.5 {
        Some(HistoryEventSeverity::Elevated)
    } else if z_global >= 1.7 || z_loo >= 2.8 {
        Some(HistoryEventSeverity::Info)
    } else {
        None
    };

    if matches!(
        metric,
        HistoryMetricKind::CpuTemp | HistoryMetricKind::GpuTemp
    ) && val < 75.0
    {
        return raw.map(|s| match s {
            HistoryEventSeverity::Critical => HistoryEventSeverity::Elevated,
            other => other,
        });
    }
    raw
}

fn min_noise_floor(metric: HistoryMetricKind, baseline_mean: f64) -> f64 {
    let base = baseline_mean.max(0.0);
    match metric {
        HistoryMetricKind::Cpu
        | HistoryMetricKind::CpuMax
        | HistoryMetricKind::KernelCpu
        | HistoryMetricKind::MemUsedPct
        | HistoryMetricKind::GpuPct
        | HistoryMetricKind::BatteryPct => 5.0,
        HistoryMetricKind::CpuTemp | HistoryMetricKind::GpuTemp => 3.0,
        HistoryMetricKind::CpuWatts | HistoryMetricKind::BatteryWatts => (base * 0.1).max(2.0),
        HistoryMetricKind::DiskReadBps
        | HistoryMetricKind::DiskWriteBps
        | HistoryMetricKind::NetRxBps
        | HistoryMetricKind::NetTxBps => (base * 0.25).max(16_384.0),
        HistoryMetricKind::MemUsedBytes | HistoryMetricKind::SwapUsedBytes => {
            (base * 0.1).max(16_777_216.0)
        }
        HistoryMetricKind::ProcessCount
        | HistoryMetricKind::ThreadCount
        | HistoryMetricKind::FdCount => (base * 0.1).max(5.0),
    }
}

fn min_practical_delta(metric: HistoryMetricKind, baseline_mean: f64) -> f64 {
    let base = baseline_mean.max(0.0);
    match metric {
        HistoryMetricKind::Cpu
        | HistoryMetricKind::CpuMax
        | HistoryMetricKind::KernelCpu
        | HistoryMetricKind::MemUsedPct
        | HistoryMetricKind::GpuPct
        | HistoryMetricKind::BatteryPct => 15.0,
        HistoryMetricKind::CpuTemp | HistoryMetricKind::GpuTemp => 12.0,
        HistoryMetricKind::CpuWatts | HistoryMetricKind::BatteryWatts => (base * 0.5).max(5.0),
        HistoryMetricKind::DiskReadBps
        | HistoryMetricKind::DiskWriteBps
        | HistoryMetricKind::NetRxBps
        | HistoryMetricKind::NetTxBps => (base * 1.5).max(65_536.0),
        HistoryMetricKind::MemUsedBytes | HistoryMetricKind::SwapUsedBytes => {
            (base * 0.25).max(67_108_864.0)
        }
        HistoryMetricKind::ProcessCount
        | HistoryMetricKind::ThreadCount
        | HistoryMetricKind::FdCount => (base * 0.25).max(20.0),
    }
}

fn lookup_peak_process(
    conn: &Connection,
    ts: f64,
    cache: &mut HashMap<u64, Option<String>>,
) -> Result<Option<String>, HistoryError> {
    let key = ts.to_bits();
    if let Some(cached) = cache.get(&key) {
        return Ok(cached.clone());
    }
    let name: Option<String> = conn
        .query_row(
            "SELECT display_name
             FROM history_processes
             WHERE ts = ?1
             ORDER BY (cpu_percent * 10.0 + (memory_bytes / 104857600.0)) DESC, pid ASC
             LIMIT 1;",
            params![ts],
            |r| r.get(0),
        )
        .optional()?;
    cache.insert(key, name.clone());
    Ok(name)
}

fn format_anomaly_summary(
    metric: HistoryMetricKind,
    value: f64,
    baseline_avg: f64,
    severity: HistoryEventSeverity,
    peak_process: Option<&str>,
) -> String {
    let name = metric_display_name(metric);
    let unit = metric_unit(metric);
    let sev_label = match severity {
        HistoryEventSeverity::Info => "Info",
        HistoryEventSeverity::Elevated => "Elevated",
        HistoryEventSeverity::Critical => "Critical",
    };
    match peak_process {
        Some(proc_name) => format!(
            "[{sev_label}] {name}: {value:.1} {unit} (avg {baseline_avg:.1} {unit}, top process: {proc_name})"
        ),
        None => format!("[{sev_label}] {name}: {value:.1} {unit} (avg {baseline_avg:.1} {unit})"),
    }
}

const fn severity_rank(s: HistoryEventSeverity) -> u8 {
    match s {
        HistoryEventSeverity::Info => 1,
        HistoryEventSeverity::Elevated => 2,
        HistoryEventSeverity::Critical => 3,
    }
}

fn max_severity(
    a: Option<HistoryEventSeverity>,
    b: Option<HistoryEventSeverity>,
) -> Option<HistoryEventSeverity> {
    match (a, b) {
        (Some(sa), Some(sb)) => Some(if severity_rank(sa) >= severity_rank(sb) {
            sa
        } else {
            sb
        }),
        (Some(sa), None) | (None, Some(sa)) => Some(sa),
        (None, None) => None,
    }
}
