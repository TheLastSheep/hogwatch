use chrono::{Local, TimeZone, Timelike};
use hogwatch_history::{
    HistoryBatch, HistoryFrameRow, HistoryGapRow, HistoryMetricKind, HistoryProcessRow,
    HistoryProcessSort, HistoryStore, ProcessCategory,
};

fn frame_with(
    ts: f64,
    cpu: f64,
    mem_pct: f64,
    disk_w: u64,
    cpu_temp: Option<f64>,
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
        battery_pct: None,
        battery_watts: None,
        process_count: 180,
        thread_count: 1_500,
        fd_count: 8_000,
    }
}

struct ProcRowSpec<'a> {
    ts: f64,
    pid: u32,
    name: &'a str,
    bundle_id: Option<&'a str>,
    cpu: f64,
    mem: u64,
    disk_r: u64,
    disk_w: u64,
    net: u64,
    gpu: f64,
}

fn proc_row(spec: ProcRowSpec<'_>) -> HistoryProcessRow {
    HistoryProcessRow {
        ts: spec.ts,
        pid: spec.pid,
        name: spec.name.to_string(),
        display_name: spec.name.to_string(),
        bundle_id: spec.bundle_id.map(str::to_string),
        category: ProcessCategory::Application,
        cpu_percent: spec.cpu,
        memory_bytes: spec.mem,
        disk_read_bps: spec.disk_r,
        disk_write_bps: spec.disk_w,
        network_bps: spec.net,
        gpu_percent: spec.gpu,
    }
}

#[test]
fn catalog_reports_19_metrics_coverage_and_gaps() {
    let store = HistoryStore::open_in_memory().unwrap();
    let t0 = 1_700_000_000.0;

    store
        .record_batch(&HistoryBatch {
            frame: frame_with(t0, 20.0, 40.0, 1_000, Some(55.0)),
            processes: vec![proc_row(ProcRowSpec {
                ts: t0,
                pid: 1,
                name: "app",
                bundle_id: None,
                cpu: 20.0,
                mem: 100_000,
                disk_r: 0,
                disk_w: 0,
                net: 0,
                gpu: 0.0,
            })],
        })
        .unwrap();
    store
        .record_batch(&HistoryBatch {
            frame: frame_with(t0 + 5.0, 40.0, 60.0, 3_000, None),
            processes: vec![],
        })
        .unwrap();
    store
        .record_gap(&HistoryGapRow {
            id: "g1".to_string(),
            start_ts: t0 + 10.0,
            end_ts: t0 + 40.0,
            duration_sec: 30.0,
            reason: "Sleep or App Inactive".to_string(),
        })
        .unwrap();

    let cat = store.catalog(t0, t0 + 60.0).unwrap();
    assert_eq!(cat.frame_count, 2);
    assert_eq!(cat.process_row_count, 1);
    assert_eq!(cat.gap_count, 1);
    assert_eq!(cat.total_gap_seconds, 30.0);
    assert_eq!(cat.earliest_ts, Some(t0));
    assert_eq!(cat.latest_ts, Some(t0 + 5.0));
    assert_eq!(cat.metrics.len(), 19);

    let cpu_cov = cat
        .metrics
        .iter()
        .find(|m| m.metric == HistoryMetricKind::Cpu)
        .unwrap();
    assert!(cpu_cov.available);
    assert_eq!(cpu_cov.sample_count, 2);
    assert_eq!(cpu_cov.min_value, Some(20.0));
    assert_eq!(cpu_cov.avg_value, Some(30.0));
    assert_eq!(cpu_cov.max_value, Some(40.0));
    assert_eq!(cpu_cov.display_name, "CPU Usage");
    assert_eq!(cpu_cov.unit, "%");

    let temp_cov = cat
        .metrics
        .iter()
        .find(|m| m.metric == HistoryMetricKind::CpuTemp)
        .unwrap();
    assert!(temp_cov.available);
    assert_eq!(temp_cov.sample_count, 1);

    let bat_cov = cat
        .metrics
        .iter()
        .find(|m| m.metric == HistoryMetricKind::BatteryPct)
        .unwrap();
    assert!(!bat_cov.available);
    assert_eq!(bat_cov.sample_count, 0);
    assert_eq!(bat_cov.avg_value, None);
}

#[test]
fn timeseries_buckets_clamping_null_skipping_and_gaps() {
    let store = HistoryStore::open_in_memory().unwrap();
    let t0 = 1_700_000_000.0;

    for i in 0..12_u32 {
        let ts = t0 + f64::from(i * 5);
        let temp = if i % 2 == 0 {
            Some(50.0 + f64::from(i))
        } else {
            None
        };
        store
            .record_batch(&HistoryBatch {
                frame: frame_with(ts, 10.0 + f64::from(i), 50.0, 1_000, temp),
                processes: vec![],
            })
            .unwrap();
    }
    store
        .record_gap(&HistoryGapRow {
            id: "gap-mid".to_string(),
            start_ts: t0 + 22.0,
            end_ts: t0 + 50.0,
            duration_sec: 28.0,
            reason: "Sleep or App Inactive".to_string(),
        })
        .unwrap();

    let res = store
        .timeseries(HistoryMetricKind::Cpu, t0, t0 + 60.0, 3)
        .unwrap();
    assert_eq!(res.bucket_seconds, 20.0);
    assert_eq!(res.buckets.len(), 3);
    assert_eq!(res.gaps.len(), 1);
    assert_eq!(res.buckets[0].bucket_ts, t0);
    assert_eq!(res.buckets[0].min, 10.0);
    assert_eq!(res.buckets[0].avg, 11.5);
    assert_eq!(res.buckets[0].max, 13.0);
    assert_eq!(res.buckets[0].sample_count, 4);

    let temp_res = store
        .timeseries(HistoryMetricKind::CpuTemp, t0, t0 + 60.0, 3)
        .unwrap();
    assert_eq!(temp_res.buckets[0].sample_count, 2);

    let single = store
        .timeseries(HistoryMetricKind::Cpu, t0, t0 + 60.0, 0)
        .unwrap();
    assert_eq!(single.buckets.len(), 1);
    assert_eq!(single.bucket_seconds, 60.0);

    let clamped_hi = store
        .timeseries(HistoryMetricKind::Cpu, t0, t0 + 60.0, 999)
        .unwrap();
    assert_eq!(clamped_hi.bucket_seconds, 5.0);
}

#[test]
fn hourly_heatmap_localtime_grouping() {
    let store = HistoryStore::open_in_memory().unwrap();
    let day1_h10 = Local
        .with_ymd_and_hms(2025, 3, 15, 10, 15, 0)
        .single()
        .unwrap();
    let day1_h10_b = Local
        .with_ymd_and_hms(2025, 3, 15, 10, 45, 0)
        .single()
        .unwrap();
    let day2_h14 = Local
        .with_ymd_and_hms(2025, 3, 16, 14, 20, 0)
        .single()
        .unwrap();

    let ts1 = day1_h10.timestamp() as f64;
    let ts2 = day1_h10_b.timestamp() as f64;
    let ts3 = day2_h14.timestamp() as f64;

    store
        .record_batch(&HistoryBatch {
            frame: frame_with(ts1, 20.0, 40.0, 1_000, None),
            processes: vec![],
        })
        .unwrap();
    store
        .record_batch(&HistoryBatch {
            frame: frame_with(ts2, 40.0, 60.0, 1_000, None),
            processes: vec![],
        })
        .unwrap();
    store
        .record_batch(&HistoryBatch {
            frame: frame_with(ts3, 75.0, 80.0, 1_000, None),
            processes: vec![],
        })
        .unwrap();

    let cells = store.hourly_heatmap(ts1 - 60.0, ts3 + 60.0).unwrap();
    assert_eq!(cells.len(), 2);

    assert_eq!(cells[0].day, day1_h10.format("%Y-%m-%d").to_string());
    assert_eq!(cells[0].hour, day1_h10.hour() as u8);
    assert!((cells[0].avg_cpu - 30.0).abs() < 1e-9);
    assert!((cells[0].max_cpu - 40.0).abs() < 1e-9);
    assert!((cells[0].avg_mem_pct - 50.0).abs() < 1e-9);
    assert_eq!(cells[0].sample_count, 2);

    assert_eq!(cells[1].day, day2_h14.format("%Y-%m-%d").to_string());
    assert_eq!(cells[1].hour, day2_h14.hour() as u8);
    assert!((cells[1].avg_cpu - 75.0).abs() < 1e-9);
    assert_eq!(cells[1].sample_count, 1);
}

#[test]
fn top_processes_grouping_and_all_five_sort_modes() {
    let store = HistoryStore::open_in_memory().unwrap();
    let t0 = 1_700_000_000.0;

    store
        .record_batch(&HistoryBatch {
            frame: frame_with(t0, 50.0, 50.0, 1_000, None),
            processes: vec![
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 1,
                    name: "compiler",
                    bundle_id: Some("org.llvm"),
                    cpu: 80.0,
                    mem: 200_000,
                    disk_r: 10,
                    disk_w: 20,
                    net: 5,
                    gpu: 1.0,
                }),
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 2,
                    name: "db",
                    bundle_id: None,
                    cpu: 10.0,
                    mem: 9_000_000,
                    disk_r: 100,
                    disk_w: 200,
                    net: 10,
                    gpu: 0.0,
                }),
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 3,
                    name: "backup",
                    bundle_id: None,
                    cpu: 5.0,
                    mem: 100_000,
                    disk_r: 50_000,
                    disk_w: 50_000,
                    net: 100,
                    gpu: 0.0,
                }),
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 4,
                    name: "browser",
                    bundle_id: None,
                    cpu: 15.0,
                    mem: 500_000,
                    disk_r: 5,
                    disk_w: 5,
                    net: 900_000,
                    gpu: 2.0,
                }),
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 5,
                    name: "renderer",
                    bundle_id: None,
                    cpu: 20.0,
                    mem: 400_000,
                    disk_r: 0,
                    disk_w: 0,
                    net: 0,
                    gpu: 95.0,
                }),
            ],
        })
        .unwrap();
    store
        .record_batch(&HistoryBatch {
            frame: frame_with(t0 + 5.0, 60.0, 50.0, 1_000, None),
            processes: vec![proc_row(ProcRowSpec {
                ts: t0 + 5.0,
                pid: 99,
                name: "compiler",
                bundle_id: Some("org.llvm"),
                cpu: 60.0,
                mem: 300_000,
                disk_r: 30,
                disk_w: 40,
                net: 15,
                gpu: 3.0,
            })],
        })
        .unwrap();

    let by_cpu = store
        .top_processes(t0, t0 + 10.0, HistoryProcessSort::Cpu, 10)
        .unwrap();
    assert_eq!(by_cpu[0].name, "compiler");
    assert_eq!(by_cpu[0].sample_count, 2);
    assert!((by_cpu[0].avg_cpu_percent - 70.0).abs() < 1e-9);
    assert!((by_cpu[0].max_cpu_percent - 80.0).abs() < 1e-9);
    assert_eq!(by_cpu[0].max_memory_bytes, 300_000);

    assert_eq!(
        store
            .top_processes(t0, t0 + 10.0, HistoryProcessSort::Memory, 1)
            .unwrap()[0]
            .name,
        "db"
    );
    assert_eq!(
        store
            .top_processes(t0, t0 + 10.0, HistoryProcessSort::Disk, 1)
            .unwrap()[0]
            .name,
        "backup"
    );
    assert_eq!(
        store
            .top_processes(t0, t0 + 10.0, HistoryProcessSort::Network, 1)
            .unwrap()[0]
            .name,
        "browser"
    );
    assert_eq!(
        store
            .top_processes(t0, t0 + 10.0, HistoryProcessSort::Gpu, 1)
            .unwrap()[0]
            .name,
        "renderer"
    );

    assert_eq!(
        store
            .top_processes(t0, t0 + 10.0, HistoryProcessSort::Cpu, 0)
            .unwrap()
            .len(),
        1
    );
    assert_eq!(
        HistoryProcessSort::from_key("disk"),
        Some(HistoryProcessSort::Disk)
    );
}

#[test]
fn snapshot_at_finds_closest_frame_and_reports_covering_gap() {
    let store = HistoryStore::open_in_memory().unwrap();
    let t0 = 1_700_000_000.0;

    store
        .record_batch(&HistoryBatch {
            frame: frame_with(t0, 25.0, 50.0, 1_000, None),
            processes: vec![
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 1,
                    name: "low",
                    bundle_id: None,
                    cpu: 1.0,
                    mem: 1_000,
                    disk_r: 0,
                    disk_w: 0,
                    net: 0,
                    gpu: 0.0,
                }),
                proc_row(ProcRowSpec {
                    ts: t0,
                    pid: 2,
                    name: "hot",
                    bundle_id: None,
                    cpu: 75.0,
                    mem: 1_000,
                    disk_r: 0,
                    disk_w: 0,
                    net: 0,
                    gpu: 0.0,
                }),
            ],
        })
        .unwrap();
    store
        .record_batch(&HistoryBatch {
            frame: frame_with(t0 + 20.0, 80.0, 60.0, 2_000, None),
            processes: vec![],
        })
        .unwrap();
    store
        .record_gap(&HistoryGapRow {
            id: "sleep-gap".to_string(),
            start_ts: t0 + 50.0,
            end_ts: t0 + 200.0,
            duration_sec: 150.0,
            reason: "Sleep or App Inactive".to_string(),
        })
        .unwrap();

    let hit = store.snapshot_at(t0 + 4.0, 30.0, 1).unwrap();
    assert_eq!(hit.frame.as_ref().unwrap().ts, t0);
    assert_eq!(hit.delta_seconds, Some(4.0));
    assert_eq!(hit.processes.len(), 1);
    assert_eq!(hit.processes[0].name, "hot");
    assert!(hit.gap.is_none());

    let in_gap = store.snapshot_at(t0 + 100.0, 10.0, 15).unwrap();
    assert!(in_gap.frame.is_none());
    assert!(in_gap.delta_seconds.is_none());
    assert!(in_gap.processes.is_empty());
    assert_eq!(in_gap.gap.unwrap().id, "sleep-gap");
}
