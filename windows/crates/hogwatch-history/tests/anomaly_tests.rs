use hogwatch_history::{
    HistoryBatch, HistoryEventSeverity, HistoryFrameRow, HistoryMetricKind, HistoryProcessRow,
    HistoryStore, ProcessCategory,
};

fn frame(
    ts: f64,
    cpu: f64,
    mem_pct: f64,
    disk_w: u64,
    cpu_temp: Option<f64>,
    battery_pct: Option<f64>,
) -> HistoryFrameRow {
    HistoryFrameRow {
        ts,
        cpu,
        cpu_max: cpu + 5.0,
        kernel_cpu: cpu * 0.25,
        cpu_temp,
        cpu_watts: Some(18.0),
        mem_used_pct: mem_pct,
        mem_used_bytes: 16_000_000_000,
        swap_used_bytes: 0,
        disk_read_bps: 100_000,
        disk_write_bps: disk_w,
        net_rx_bps: 200_000,
        net_tx_bps: 50_000,
        gpu_pct: Some(15.0),
        gpu_temp: Some(52.0),
        battery_pct,
        battery_watts: None,
        process_count: 180,
        thread_count: 1_500,
        fd_count: 8_000,
    }
}

fn proc_item(ts: f64, pid: u32, name: &str, cpu: f64, disk_w: u64) -> HistoryProcessRow {
    HistoryProcessRow {
        ts,
        pid,
        name: name.to_string(),
        display_name: name.to_string(),
        bundle_id: None,
        category: ProcessCategory::Application,
        cpu_percent: cpu,
        memory_bytes: 256_000_000,
        disk_read_bps: 0,
        disk_write_bps: disk_w,
        network_bps: 0,
        gpu_percent: 0.0,
    }
}

#[test]
fn anomalies_detects_spikes_without_false_positives_on_steady_baseline() {
    let store = HistoryStore::open_in_memory().unwrap();
    let t0 = 1_700_000_000.0;

    for i in 0..8_u32 {
        let ts = t0 + f64::from(i * 5);
        store
            .record_batch(&HistoryBatch {
                frame: frame(
                    ts,
                    10.0 + f64::from(i % 3),
                    42.0 + f64::from(i % 2),
                    100_000,
                    Some(45.0 + f64::from(i % 2)),
                    Some(80.0),
                ),
                processes: vec![proc_item(ts, 10, "idle_app", 2.0, 100_000)],
            })
            .unwrap();
    }

    let baseline_events = store.anomalies(None, t0, t0 + 40.0, 20).unwrap();
    assert!(
        baseline_events.is_empty(),
        "steady baseline must not emit false anomalies: {baseline_events:?}"
    );

    let spike_ts = t0 + 40.0;
    store
        .record_batch(&HistoryBatch {
            frame: frame(spike_ts, 96.0, 94.0, 50_000_000, Some(96.0), Some(8.0)),
            processes: vec![proc_item(
                spike_ts,
                999,
                "runaway_indexer",
                92.0,
                50_000_000,
            )],
        })
        .unwrap();

    let all_events = store.anomalies(None, t0, t0 + 50.0, 20).unwrap();
    assert!(all_events.len() >= 4);
    assert!(all_events
        .iter()
        .all(|e| e.peak_process.as_deref() == Some("runaway_indexer")));
    assert!(all_events.iter().any(
        |e| e.metric == HistoryMetricKind::Cpu && e.severity == HistoryEventSeverity::Critical
    ));
    assert!(all_events.iter().any(|e| {
        e.metric == HistoryMetricKind::DiskWriteBps && e.severity == HistoryEventSeverity::Critical
    }));
    assert!(all_events.iter().any(|e| {
        e.metric == HistoryMetricKind::CpuTemp && e.severity == HistoryEventSeverity::Critical
    }));

    let disk_only = store
        .anomalies(Some(HistoryMetricKind::DiskWriteBps), t0, t0 + 50.0, 20)
        .unwrap();
    assert_eq!(disk_only.len(), 1);
    assert_eq!(disk_only[0].metric, HistoryMetricKind::DiskWriteBps);
    assert_eq!(disk_only[0].ts, spike_ts);

    let low_battery = store
        .anomalies(Some(HistoryMetricKind::BatteryPct), t0, t0 + 50.0, 10)
        .unwrap();
    assert_eq!(low_battery.len(), 1);
    assert_eq!(low_battery[0].severity, HistoryEventSeverity::Critical);
}

#[test]
fn anomalies_truncates_before_peak_process_lookup_across_many_frames() {
    let store = HistoryStore::open_in_memory().unwrap();
    let t0 = 1_700_010_000.0;
    let mut batches = Vec::new();
    for i in 0..60_u32 {
        let ts = t0 + f64::from(i * 5);
        let is_hot = i >= 10;
        let cpu = if is_hot { 95.0 } else { 12.0 };
        let mem = if is_hot { 93.0 } else { 40.0 };
        batches.push(HistoryBatch {
            frame: frame(ts, cpu, mem, 200_000, Some(88.0), Some(80.0)),
            processes: vec![proc_item(ts, 4242, "heavy_worker", cpu, 200_000)],
        });
    }
    store.record_batches(&batches).unwrap();

    let top5 = store.anomalies(None, t0, t0 + 400.0, 5).unwrap();
    assert_eq!(top5.len(), 5);
    assert!(top5
        .iter()
        .all(|e| e.peak_process.as_deref() == Some("heavy_worker") && !e.summary.is_empty()));
}
