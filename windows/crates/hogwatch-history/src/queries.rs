use std::fs;

use hogwatch_model::HistoryMetricKind;
use rusqlite::{params, Connection, OptionalExtension, Row};

use crate::error::HistoryError;
use crate::store::{validate_finite, HistoryStore};
use crate::types::{
    category_from_str, metric_display_name, metric_unit, HistoryCatalogSummary, HistoryFrameRow,
    HistoryGapRow, HistoryProcessRow, HistoryProcessSort, HistorySnapshotResult,
    HistoryTimeseriesBucket, HistoryTimeseriesResult, HourlyHeatmapCell, MetricCoverage,
    TopHistoricalProcess,
};

impl HistoryStore {
    /// Returns available persisted history metrics and coverage summary for `[from_ts, to_ts]`.
    pub fn catalog(&self, from_ts: f64, to_ts: f64) -> Result<HistoryCatalogSummary, HistoryError> {
        validate_finite(from_ts, "from_ts")?;
        validate_finite(to_ts, "to_ts")?;
        let guard = self.lock_inner()?;

        let (frame_count, earliest_ts, latest_ts): (i64, Option<f64>, Option<f64>) =
            guard.conn.query_row(
                "SELECT COUNT(*), MIN(ts), MAX(ts)
                 FROM history_frames
                 WHERE ts >= ?1 AND ts <= ?2;",
                params![from_ts, to_ts],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )?;

        let process_row_count: i64 = guard.conn.query_row(
            "SELECT COUNT(*) FROM history_processes WHERE ts >= ?1 AND ts <= ?2;",
            params![from_ts, to_ts],
            |r| r.get(0),
        )?;

        let gaps = query_overlapping_gaps(&guard.conn, from_ts, to_ts)?;
        let total_gap_seconds = gaps.iter().map(|g| g.duration_sec.max(0.0)).sum();
        let metrics = query_metric_coverages(&guard.conn, from_ts, to_ts)?;
        let db_size_bytes = guard
            .path
            .as_deref()
            .and_then(|p| fs::metadata(p).ok().map(|m| m.len()));

        Ok(HistoryCatalogSummary {
            from_ts,
            to_ts,
            frame_count: frame_count.max(0) as u64,
            process_row_count: process_row_count.max(0) as u64,
            gap_count: gaps.len() as u64,
            total_gap_seconds,
            earliest_ts,
            latest_ts,
            db_size_bytes,
            metrics,
            gaps,
        })
    }

    /// Queries bucketed min/avg/max time-series for a whitelisted `HistoryMetricKind`
    /// plus overlapping recording gaps (`buckets` clamped `1..=500`).
    pub fn timeseries(
        &self,
        metric: HistoryMetricKind,
        from_ts: f64,
        to_ts: f64,
        buckets: usize,
    ) -> Result<HistoryTimeseriesResult, HistoryError> {
        validate_finite(from_ts, "from_ts")?;
        validate_finite(to_ts, "to_ts")?;
        let clamped_buckets = buckets.clamp(1, 500);
        let bucket_seconds = f64::max(5.0, (to_ts - from_ts) / (clamped_buckets as f64));
        let col = metric.sql_column();

        let sql = format!(
            "SELECT
                MIN(ts) AS bucket_ts,
                MIN({col}),
                AVG({col}),
                MAX({col}),
                COUNT({col})
             FROM history_frames
             WHERE ts >= ?1 AND ts <= ?2 AND {col} IS NOT NULL
             GROUP BY CAST((ts - ?1) / ?3 AS INTEGER)
             ORDER BY bucket_ts ASC;"
        );

        let guard = self.lock_inner()?;
        let mut stmt = guard.conn.prepare(&sql)?;
        let rows = stmt.query_map(params![from_ts, to_ts, bucket_seconds], |r| {
            let count: i64 = r.get(4)?;
            Ok(HistoryTimeseriesBucket {
                bucket_ts: r.get(0)?,
                min: r.get(1)?,
                avg: r.get(2)?,
                max: r.get(3)?,
                sample_count: count.max(0) as u64,
            })
        })?;

        let mut bucket_vec = Vec::new();
        for row in rows {
            bucket_vec.push(row?);
        }
        let gaps = query_overlapping_gaps(&guard.conn, from_ts, to_ts)?;

        Ok(HistoryTimeseriesResult {
            metric,
            display_name: metric_display_name(metric).to_string(),
            unit: metric_unit(metric).to_string(),
            from_ts,
            to_ts,
            bucket_seconds,
            buckets: bucket_vec,
            gaps,
        })
    }

    /// Queries the 30x24 localtime hourly load heatmap from `[start_day_ts, end_ts]`.
    pub fn hourly_heatmap(
        &self,
        start_day_ts: f64,
        end_ts: f64,
    ) -> Result<Vec<HourlyHeatmapCell>, HistoryError> {
        validate_finite(start_day_ts, "start_day_ts")?;
        validate_finite(end_ts, "end_ts")?;
        let guard = self.lock_inner()?;
        let mut stmt = guard.conn.prepare_cached(
            "SELECT
                strftime('%Y-%m-%d', ts, 'unixepoch', 'localtime') AS day_str,
                CAST(strftime('%H', ts, 'unixepoch', 'localtime') AS INTEGER) AS hour_num,
                AVG(cpu),
                MAX(cpu),
                AVG(mem_used_pct),
                COUNT(*)
             FROM history_frames
             WHERE ts >= ?1 AND ts <= ?2
             GROUP BY day_str, hour_num
             ORDER BY day_str ASC, hour_num ASC;",
        )?;

        let rows = stmt.query_map(params![start_day_ts, end_ts], |r| {
            let hour_i64: i64 = r.get(1)?;
            let count_i64: i64 = r.get(5)?;
            Ok(HourlyHeatmapCell {
                day: r.get(0)?,
                hour: hour_i64.clamp(0, 23) as u8,
                avg_cpu: r.get(2)?,
                max_cpu: r.get(3)?,
                avg_mem_pct: r.get(4)?,
                sample_count: count_i64.max(0) as u64,
            })
        })?;

        let mut cells = Vec::new();
        for row in rows {
            cells.push(row?);
        }
        Ok(cells)
    }

    /// Aggregates top historical processes in `[from_ts, to_ts]` sorted by `sort_by`
    /// (`limit` clamped `1..=100`).
    pub fn top_processes(
        &self,
        from_ts: f64,
        to_ts: f64,
        sort_by: HistoryProcessSort,
        limit: usize,
    ) -> Result<Vec<TopHistoricalProcess>, HistoryError> {
        validate_finite(from_ts, "from_ts")?;
        validate_finite(to_ts, "to_ts")?;
        let clamped_limit = limit.clamp(1, 100) as i64;
        let order_expr = sort_by.sql_order_expr();

        let sql = format!(
            "SELECT
                name,
                bundle_id,
                category,
                MAX(display_name),
                AVG(cpu_percent),
                MAX(cpu_percent),
                AVG(memory_bytes),
                MAX(memory_bytes),
                AVG(disk_read_bps + disk_write_bps),
                AVG(network_bps),
                AVG(gpu_percent),
                COUNT(*)
             FROM history_processes
             WHERE ts >= ?1 AND ts <= ?2
             GROUP BY name, COALESCE(bundle_id, '')
             ORDER BY {order_expr} DESC, MAX(memory_bytes) DESC, name ASC
             LIMIT ?3;"
        );

        let guard = self.lock_inner()?;
        let mut stmt = guard.conn.prepare(&sql)?;
        let rows = stmt.query_map(params![from_ts, to_ts, clamped_limit], |r| {
            let cat_str: String = r.get(2)?;
            let max_mem: i64 = r.get(7)?;
            let count: i64 = r.get(11)?;
            Ok(TopHistoricalProcess {
                name: r.get(0)?,
                bundle_id: r.get(1)?,
                category: category_from_str(&cat_str),
                display_name: r.get(3)?,
                avg_cpu_percent: r.get(4)?,
                max_cpu_percent: r.get(5)?,
                avg_memory_bytes: r.get(6)?,
                max_memory_bytes: max_mem.max(0) as u64,
                avg_disk_bps: r.get(8)?,
                avg_network_bps: r.get(9)?,
                avg_gpu_percent: r.get(10)?,
                sample_count: count.max(0) as u64,
            })
        })?;

        let mut procs = Vec::new();
        for row in rows {
            procs.push(row?);
        }
        Ok(procs)
    }

    /// Inspects the frame and top processes closest to `timestamp` within `tolerance_seconds`
    /// (`tolerance_seconds` clamped `1..=3600`, `process_limit` clamped `1..=100`).
    pub fn snapshot_at(
        &self,
        timestamp: f64,
        tolerance_seconds: f64,
        process_limit: usize,
    ) -> Result<HistorySnapshotResult, HistoryError> {
        validate_finite(timestamp, "timestamp")?;
        let tol = if tolerance_seconds.is_finite() {
            tolerance_seconds.clamp(1.0, 3600.0)
        } else {
            30.0
        };
        let proc_limit = process_limit.clamp(1, 100) as i64;
        let min_ts = timestamp - tol;
        let max_ts = timestamp + tol;

        let guard = self.lock_inner()?;
        let frame = guard
            .conn
            .query_row(
                "SELECT
                    ts, cpu, cpu_max, kernel_cpu, cpu_temp, cpu_watts,
                    mem_used_pct, mem_used_bytes, swap_used_bytes,
                    disk_read_bps, disk_write_bps, net_rx_bps, net_tx_bps,
                    gpu_pct, gpu_temp, battery_pct, battery_watts,
                    process_count, thread_count, fd_count
                 FROM history_frames
                 WHERE ts >= ?1 AND ts <= ?2
                 ORDER BY ABS(ts - ?3) ASC, ts DESC
                 LIMIT 1;",
                params![min_ts, max_ts, timestamp],
                read_frame_row,
            )
            .optional()?;

        let (delta_seconds, processes) = match &frame {
            Some(f) => {
                let mut stmt = guard.conn.prepare_cached(
                    "SELECT
                        ts, pid, name, display_name, bundle_id, category,
                        cpu_percent, memory_bytes, disk_read_bps, disk_write_bps,
                        network_bps, gpu_percent
                     FROM history_processes
                     WHERE ts = ?1
                     ORDER BY (cpu_percent * 10.0 + (memory_bytes / 104857600.0)) DESC, pid ASC
                     LIMIT ?2;",
                )?;
                let rows = stmt.query_map(params![f.ts, proc_limit], read_process_row)?;
                let mut list = Vec::new();
                for row in rows {
                    list.push(row?);
                }
                (Some((f.ts - timestamp).abs()), list)
            }
            None => (None, Vec::new()),
        };

        let gap = guard
            .conn
            .query_row(
                "SELECT id, start_ts, end_ts, duration_sec, reason
                 FROM history_gaps
                 WHERE start_ts <= ?1 AND end_ts >= ?1
                 ORDER BY duration_sec DESC
                 LIMIT 1;",
                params![timestamp],
                read_gap_row,
            )
            .optional()?;

        Ok(HistorySnapshotResult {
            target_ts: timestamp,
            tolerance_seconds: tol,
            frame,
            delta_seconds,
            processes,
            gap,
        })
    }
}

fn query_metric_coverages(
    conn: &Connection,
    from_ts: f64,
    to_ts: f64,
) -> Result<Vec<MetricCoverage>, HistoryError> {
    let select_parts: Vec<String> = HistoryMetricKind::ALL
        .iter()
        .map(|m| {
            let c = m.sql_column();
            format!("COUNT({c}), MIN({c}), AVG({c}), MAX({c})")
        })
        .collect();
    let sql = format!(
        "SELECT {} FROM history_frames WHERE ts >= ?1 AND ts <= ?2;",
        select_parts.join(", ")
    );

    let coverages = conn.query_row(&sql, params![from_ts, to_ts], |row| {
        let mut list = Vec::with_capacity(HistoryMetricKind::ALL.len());
        for (i, &metric) in HistoryMetricKind::ALL.iter().enumerate() {
            let base = i * 4;
            let count_i64: i64 = row.get(base)?;
            let sample_count = count_i64.max(0) as u64;
            let min_value: Option<f64> = row.get(base + 1)?;
            let avg_value: Option<f64> = row.get(base + 2)?;
            let max_value: Option<f64> = row.get(base + 3)?;
            list.push(MetricCoverage {
                metric,
                display_name: metric_display_name(metric).to_string(),
                unit: metric_unit(metric).to_string(),
                available: sample_count > 0,
                sample_count,
                min_value,
                avg_value,
                max_value,
            });
        }
        Ok(list)
    })?;
    Ok(coverages)
}

pub(crate) fn query_overlapping_gaps(
    conn: &Connection,
    from_ts: f64,
    to_ts: f64,
) -> Result<Vec<HistoryGapRow>, HistoryError> {
    let mut stmt = conn.prepare_cached(
        "SELECT id, start_ts, end_ts, duration_sec, reason
         FROM history_gaps
         WHERE end_ts >= ?1 AND start_ts <= ?2
         ORDER BY start_ts ASC;",
    )?;
    let rows = stmt.query_map(params![from_ts, to_ts], read_gap_row)?;
    let mut gaps = Vec::new();
    for row in rows {
        gaps.push(row?);
    }
    Ok(gaps)
}

fn read_frame_row(row: &Row<'_>) -> rusqlite::Result<HistoryFrameRow> {
    Ok(HistoryFrameRow {
        ts: row.get(0)?,
        cpu: row.get(1)?,
        cpu_max: row.get(2)?,
        kernel_cpu: row.get(3)?,
        cpu_temp: row.get(4)?,
        cpu_watts: row.get(5)?,
        mem_used_pct: row.get(6)?,
        mem_used_bytes: row.get::<_, i64>(7)?.max(0) as u64,
        swap_used_bytes: row.get::<_, i64>(8)?.max(0) as u64,
        disk_read_bps: row.get::<_, i64>(9)?.max(0) as u64,
        disk_write_bps: row.get::<_, i64>(10)?.max(0) as u64,
        net_rx_bps: row.get::<_, i64>(11)?.max(0) as u64,
        net_tx_bps: row.get::<_, i64>(12)?.max(0) as u64,
        gpu_pct: row.get(13)?,
        gpu_temp: row.get(14)?,
        battery_pct: row.get(15)?,
        battery_watts: row.get(16)?,
        process_count: row.get::<_, i64>(17)?.clamp(0, i64::from(u32::MAX)) as u32,
        thread_count: row.get::<_, i64>(18)?.clamp(0, i64::from(u32::MAX)) as u32,
        fd_count: row.get::<_, i64>(19)?.clamp(0, i64::from(u32::MAX)) as u32,
    })
}

fn read_process_row(row: &Row<'_>) -> rusqlite::Result<HistoryProcessRow> {
    let cat_str: String = row.get(5)?;
    Ok(HistoryProcessRow {
        ts: row.get(0)?,
        pid: row.get::<_, i64>(1)?.clamp(0, i64::from(u32::MAX)) as u32,
        name: row.get(2)?,
        display_name: row.get(3)?,
        bundle_id: row.get(4)?,
        category: category_from_str(&cat_str),
        cpu_percent: row.get(6)?,
        memory_bytes: row.get::<_, i64>(7)?.max(0) as u64,
        disk_read_bps: row.get::<_, i64>(8)?.max(0) as u64,
        disk_write_bps: row.get::<_, i64>(9)?.max(0) as u64,
        network_bps: row.get::<_, i64>(10)?.max(0) as u64,
        gpu_percent: row.get(11)?,
    })
}

fn read_gap_row(row: &Row<'_>) -> rusqlite::Result<HistoryGapRow> {
    Ok(HistoryGapRow {
        id: row.get(0)?,
        start_ts: row.get(1)?,
        end_ts: row.get(2)?,
        duration_sec: row.get(3)?,
        reason: row.get(4)?,
    })
}
