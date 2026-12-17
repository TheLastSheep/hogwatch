use std::thread;

use hogwatch_history::{
    HistoryBatch, HistoryConfig, HistoryFrameRow, HistoryGapRow, HistoryMetricKind,
    HistoryProcessRow, HistoryStore, ProcessCategory,
};
use rusqlite::Connection;
use tempfile::tempdir;

fn sample_frame(ts: f64, cpu: f64) -> HistoryFrameRow {
    HistoryFrameRow {
        ts,
        cpu,
        cpu_max: cpu + 10.0,
        kernel_cpu: cpu * 0.2,
        cpu_temp: Some(50.0),
        cpu_watts: Some(15.0),
        mem_used_pct: 55.0,
        mem_used_bytes: 8_000_000_000,
        swap_used_bytes: 1_000_000,
        disk_read_bps: 10_000,
        disk_write_bps: 20_000,
        net_rx_bps: 30_000,
        net_tx_bps: 40_000,
        gpu_pct: Some(12.0),
        gpu_temp: Some(48.0),
        battery_pct: None,
        battery_watts: None,
        process_count: 150,
        thread_count: 1_200,
        fd_count: 4_000,
    }
}

fn sample_proc(ts: f64, pid: u32, name: &str) -> HistoryProcessRow {
    HistoryProcessRow {
        ts,
        pid,
        name: name.to_string(),
        display_name: name.to_string(),
        bundle_id: None,
        category: ProcessCategory::Application,
        cpu_percent: 25.0,
        memory_bytes: 256_000_000,
        disk_read_bps: 1_000,
        disk_write_bps: 2_000,
        network_bps: 500,
        gpu_percent: 3.0,
    }
}

#[test]
fn wal_pragmas_and_schema_initialized_on_file_store() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("nested").join("history.sqlite");
    let store = HistoryStore::open(&db_path).unwrap();

    let diag = store.diagnostics().unwrap();
    assert_eq!(diag.journal_mode.to_ascii_lowercase(), "wal");
    assert_eq!(diag.synchronous, 1); // NORMAL
    assert_eq!(diag.busy_timeout_ms, 5000);
    assert!(diag.db_size_bytes.is_some());

    let raw = Connection::open(&db_path).unwrap();
    let index_count: i64 = raw
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'index'
             AND name IN ('idx_history_processes_ts', 'idx_history_gaps_range');",
            [],
            |r| r.get(0),
        )
        .unwrap();
    assert_eq!(index_count, 2);
}

#[test]
fn u64_max_counters_clamped_to_i64_max_without_overflow() {
    let store = HistoryStore::open_in_memory().unwrap();
    let ts = 1_700_000_000.0;

    let mut frame = sample_frame(ts, 42.0);
    frame.mem_used_bytes = u64::MAX;
    frame.swap_used_bytes = (i64::MAX as u64) + 123;
    frame.disk_read_bps = u64::MAX;
    frame.disk_write_bps = u64::MAX;
    frame.net_rx_bps = u64::MAX;
    frame.net_tx_bps = u64::MAX;

    let mut proc = sample_proc(ts, 42, "huge");
    proc.memory_bytes = u64::MAX;
    proc.disk_read_bps = u64::MAX;
    proc.disk_write_bps = u64::MAX;
    proc.network_bps = u64::MAX;

    store
        .record_batch(&HistoryBatch {
            frame,
            processes: vec![proc],
        })
        .unwrap();

    let snap = store.snapshot_at(ts, 10.0, 10).unwrap();
    let got_frame = snap.frame.unwrap();
    let expected = i64::MAX as u64;
    assert_eq!(got_frame.mem_used_bytes, expected);
    assert_eq!(got_frame.swap_used_bytes, expected);
    assert_eq!(got_frame.disk_read_bps, expected);
    assert_eq!(got_frame.disk_write_bps, expected);
    assert_eq!(got_frame.net_rx_bps, expected);
    assert_eq!(got_frame.net_tx_bps, expected);

    let got_proc = &snap.processes[0];
    assert_eq!(got_proc.memory_bytes, expected);
    assert_eq!(got_proc.disk_read_bps, expected);
    assert_eq!(got_proc.disk_write_bps, expected);
    assert_eq!(got_proc.network_bps, expected);
}

#[test]
fn prune_retention_and_clear_all_vacuum() {
    let dir = tempdir().unwrap();
    let db_path = dir.path().join("history.sqlite");
    let cfg = HistoryConfig {
        retention_days: 30,
        ..HistoryConfig::default()
    };
    let store = HistoryStore::open_with_config(&db_path, cfg).unwrap();

    let now = 1_750_000_000.0;
    let old_ts = now - (35.0 * 86_400.0);
    let recent_ts = now - (5.0 * 86_400.0);

    store
        .record_batch(&HistoryBatch {
            frame: sample_frame(old_ts, 20.0),
            processes: vec![sample_proc(old_ts, 1, "old_proc")],
        })
        .unwrap();
    store
        .record_batch(&HistoryBatch {
            frame: sample_frame(recent_ts, 35.0),
            processes: vec![sample_proc(recent_ts, 2, "new_proc")],
        })
        .unwrap();

    // One gap strictly older than cutoff, one spanning across cutoff (must be retained)
    store
        .record_gap(&HistoryGapRow {
            id: "old-gap".to_string(),
            start_ts: old_ts - 100.0,
            end_ts: old_ts - 10.0,
            duration_sec: 90.0,
            reason: "Sleep or App Inactive".to_string(),
        })
        .unwrap();
    store
        .record_gap(&HistoryGapRow {
            id: "spanning-gap".to_string(),
            start_ts: old_ts,
            end_ts: recent_ts,
            duration_sec: recent_ts - old_ts,
            reason: "Sleep or App Inactive".to_string(),
        })
        .unwrap();

    let report = store.prune(now).unwrap();
    assert_eq!(report.frames_deleted, 1);
    assert_eq!(report.processes_deleted, 1);
    assert_eq!(report.gaps_deleted, 1);

    let diag = store.diagnostics().unwrap();
    assert_eq!(diag.frame_count, 1);
    assert_eq!(diag.process_row_count, 1);
    assert_eq!(diag.gap_count, 1);

    store.clear_all().unwrap();
    let after_clear = store.diagnostics().unwrap();
    assert_eq!(after_clear.frame_count, 0);
    assert_eq!(after_clear.process_row_count, 0);
    assert_eq!(after_clear.gap_count, 0);
}

#[test]
fn thread_safe_concurrent_writes_and_reads() {
    let store = HistoryStore::open_in_memory().unwrap();
    let base_ts = 1_700_000_000.0;

    let mut handles = Vec::new();
    for worker in 0..4_u32 {
        let s = store.clone();
        handles.push(thread::spawn(move || {
            for step in 0..15_u32 {
                let ts = base_ts + f64::from(worker * 100 + step * 5);
                s.record_batch(&HistoryBatch {
                    frame: sample_frame(ts, 10.0 + f64::from(step)),
                    processes: vec![sample_proc(ts, 100 + worker, "thread_proc")],
                })
                .unwrap();
                let _ = s
                    .timeseries(HistoryMetricKind::Cpu, base_ts, base_ts + 500.0, 20)
                    .unwrap();
            }
        }));
    }

    for h in handles {
        h.join().unwrap();
    }

    let summary = store.catalog(base_ts, base_ts + 500.0).unwrap();
    assert_eq!(summary.frame_count, 60);
    assert_eq!(summary.process_row_count, 60);
}
