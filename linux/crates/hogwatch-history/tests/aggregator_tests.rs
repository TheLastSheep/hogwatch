use hogwatch_history::{
    clamp_u64_to_i64, process_ranking_score, HistoryAggregator, HistoryConfig, DEFAULT_GAP_REASON,
};
use hogwatch_model::{
    BatteryTelemetry, CoreKind, CoreLoad, CpuTelemetry, DiskTelemetry, GpuTelemetry,
    MemoryTelemetry, NetworkInterfaceTelemetry, ProcessCategory, ProcessInfo, SystemSnapshot,
};

fn base_snapshot(ts: f64) -> SystemSnapshot {
    SystemSnapshot {
        timestamp_unix: ts,
        ..SystemSnapshot::default()
    }
}

struct ProcArgs<'a> {
    pid: u32,
    name: &'a str,
    cpu_percent: f64,
    memory_bytes: u64,
    disk_read_bps: u64,
    disk_write_bps: u64,
    network_bps: u64,
    gpu_percent: f64,
}

fn make_proc(args: ProcArgs<'_>) -> ProcessInfo {
    ProcessInfo {
        pid: args.pid,
        name: args.name.to_string(),
        display_name: args.name.to_string(),
        category: ProcessCategory::Application,
        cpu_percent: args.cpu_percent,
        memory_bytes: args.memory_bytes,
        disk_read_bps: args.disk_read_bps,
        disk_write_bps: args.disk_write_bps,
        network_bps: args.network_bps,
        gpu_percent: args.gpu_percent,
        ..ProcessInfo::default()
    }
}

#[test]
fn config_clamps_and_u64_to_i64_clamp() {
    let default_cfg = HistoryConfig::default();
    assert_eq!(default_cfg.aggregation_interval_seconds, 5.0);
    assert_eq!(default_cfg.gap_threshold_seconds, 25.0);
    assert_eq!(default_cfg.retention_days, 30);
    assert_eq!(default_cfg.max_top_processes_per_frame, 20);

    let bad = HistoryConfig {
        aggregation_interval_seconds: 0.1,
        gap_threshold_seconds: 2.0,
        retention_days: 999,
        max_top_processes_per_frame: 1,
    }
    .sanitized();
    assert_eq!(bad.aggregation_interval_seconds, 1.0);
    assert_eq!(bad.gap_threshold_seconds, 5.0);
    assert_eq!(bad.retention_days, 365);
    assert_eq!(bad.max_top_processes_per_frame, 5);

    let zero_days = HistoryConfig {
        retention_days: 0,
        aggregation_interval_seconds: f64::NAN,
        gap_threshold_seconds: f64::INFINITY,
        max_top_processes_per_frame: 0,
    }
    .sanitized();
    assert_eq!(zero_days.retention_days, 1);
    assert_eq!(zero_days.aggregation_interval_seconds, 5.0);
    assert_eq!(zero_days.gap_threshold_seconds, 25.0);
    assert_eq!(zero_days.max_top_processes_per_frame, 5);

    assert_eq!(clamp_u64_to_i64(0), 0);
    assert_eq!(clamp_u64_to_i64(i64::MAX as u64), i64::MAX);
    assert_eq!(clamp_u64_to_i64((i64::MAX as u64) + 1), i64::MAX);
    assert_eq!(clamp_u64_to_i64(u64::MAX), i64::MAX);
}

#[test]
fn five_second_aggregation_math_and_rounded_counts() {
    let mut agg = HistoryAggregator::new(HistoryConfig::default());

    let mut s1 = base_snapshot(100.0);
    s1.cpu = CpuTelemetry {
        total_percent: 10.0,
        kernel_percent: 2.0,
        core_loads: vec![
            CoreLoad {
                index: 0,
                kind: CoreKind::Performance,
                percent: 45.0,
                ..CoreLoad::default()
            },
            CoreLoad {
                index: 1,
                kind: CoreKind::Efficiency,
                percent: 12.0,
                ..CoreLoad::default()
            },
        ],
        ..CpuTelemetry::default()
    };
    s1.memory = MemoryTelemetry {
        used_percent: 40.0,
        used_bytes: 1_000,
        swap_used_bytes: 100,
        ..MemoryTelemetry::default()
    };
    s1.disks = vec![
        DiskTelemetry {
            read_bytes_per_sec: 100,
            write_bytes_per_sec: 200,
            ..DiskTelemetry::default()
        },
        DiskTelemetry {
            read_bytes_per_sec: 50,
            write_bytes_per_sec: 25,
            ..DiskTelemetry::default()
        },
    ];
    s1.networks = vec![NetworkInterfaceTelemetry {
        rx_bytes_per_sec: 1_000,
        tx_bytes_per_sec: 500,
        ..NetworkInterfaceTelemetry::default()
    }];
    s1.process_count = 100;
    s1.thread_count = 1_000;
    s1.handle_count = 5_001;

    let mut s2 = base_snapshot(102.5);
    s2.cpu = CpuTelemetry {
        total_percent: 30.0,
        kernel_percent: 6.0,
        core_loads: vec![CoreLoad {
            index: 0,
            kind: CoreKind::Performance,
            percent: 91.5,
            ..CoreLoad::default()
        }],
        ..CpuTelemetry::default()
    };
    s2.memory = MemoryTelemetry {
        used_percent: 50.0,
        used_bytes: 2_000,
        swap_used_bytes: 300,
        ..MemoryTelemetry::default()
    };
    s2.disks = vec![DiskTelemetry {
        read_bytes_per_sec: 350,
        write_bytes_per_sec: 75,
        ..DiskTelemetry::default()
    }];
    s2.networks = vec![NetworkInterfaceTelemetry {
        rx_bytes_per_sec: 3_000,
        tx_bytes_per_sec: 1_500,
        ..NetworkInterfaceTelemetry::default()
    }];
    s2.process_count = 101;
    s2.thread_count = 1_003;
    s2.handle_count = 5_002;

    let mut s3 = base_snapshot(105.0);
    s3.cpu = CpuTelemetry {
        total_percent: 50.0,
        kernel_percent: 10.0,
        ..CpuTelemetry::default()
    };
    s3.memory = MemoryTelemetry {
        used_percent: 60.0,
        used_bytes: 3_000,
        swap_used_bytes: 500,
        ..MemoryTelemetry::default()
    };
    s3.disks = vec![DiskTelemetry {
        read_bytes_per_sec: 100,
        write_bytes_per_sec: 200,
        ..DiskTelemetry::default()
    }];
    s3.networks = vec![NetworkInterfaceTelemetry {
        rx_bytes_per_sec: 2_000,
        tx_bytes_per_sec: 1_000,
        ..NetworkInterfaceTelemetry::default()
    }];
    s3.process_count = 101;
    s3.thread_count = 1_003;
    s3.handle_count = 5_003;

    assert!(agg.ingest(&s1).unwrap().flushed.is_none());
    assert!(agg.ingest(&s2).unwrap().flushed.is_none());
    let outcome = agg.ingest(&s3).unwrap();
    assert!(outcome.gap.is_none());

    let batch = outcome.flushed.expect("5s elapsed should flush");
    let f = batch.frame;
    assert_eq!(f.ts, 105.0);
    assert!((f.cpu - 30.0).abs() < 1e-9);
    assert!((f.cpu_max - 91.5).abs() < 1e-9);
    assert!((f.kernel_cpu - 6.0).abs() < 1e-9);
    assert!((f.mem_used_pct - 50.0).abs() < 1e-9);
    assert_eq!(f.mem_used_bytes, 2_000);
    assert_eq!(f.swap_used_bytes, 300);
    // (150 + 350 + 100) / 3 = 200
    assert_eq!(f.disk_read_bps, 200);
    // (225 + 75 + 200) / 3 = 166.67 -> 167
    assert_eq!(f.disk_write_bps, 167);
    assert_eq!(f.net_rx_bps, 2_000);
    assert_eq!(f.net_tx_bps, 1_000);
    // (100 + 101 + 101) / 3 = 100.67 -> 101
    assert_eq!(f.process_count, 101);
    assert_eq!(f.thread_count, 1_002);
    assert_eq!(f.fd_count, 5_002);
}

#[test]
fn nullable_sensors_average_some_only_and_none_when_all_missing() {
    let mut agg = HistoryAggregator::default();

    let mut s1 = base_snapshot(200.0);
    s1.cpu.temperature_celsius = Some(60.0);
    s1.cpu.package_watts = None;
    s1.gpus = vec![GpuTelemetry {
        utilization_percent: Some(20.0),
        temperature_celsius: None,
        ..GpuTelemetry::default()
    }];
    s1.battery = Some(BatteryTelemetry {
        present: true,
        charge_percent: 80.0,
        power_watts: Some(10.0),
        ..BatteryTelemetry::default()
    });

    let mut s2 = base_snapshot(202.0);
    s2.cpu.temperature_celsius = Some(70.0);
    s2.cpu.package_watts = None;
    s2.gpus = vec![GpuTelemetry {
        utilization_percent: None,
        temperature_celsius: Some(55.0),
        ..GpuTelemetry::default()
    }];
    s2.battery = None;

    let mut s3 = base_snapshot(205.0);
    s3.cpu.temperature_celsius = None;
    s3.cpu.package_watts = None;
    s3.gpus = vec![GpuTelemetry {
        utilization_percent: Some(40.0),
        temperature_celsius: Some(65.0),
        ..GpuTelemetry::default()
    }];
    s3.battery = Some(BatteryTelemetry {
        present: false,
        ..BatteryTelemetry::default()
    });

    agg.ingest(&s1).unwrap();
    agg.ingest(&s2).unwrap();
    let batch = agg.ingest(&s3).unwrap().flushed.unwrap();

    assert_eq!(batch.frame.cpu_temp, Some(65.0));
    assert_eq!(batch.frame.cpu_watts, None);
    assert_eq!(batch.frame.gpu_pct, Some(30.0));
    assert_eq!(batch.frame.gpu_temp, Some(60.0));
    assert_eq!(batch.frame.battery_pct, Some(80.0));
    assert_eq!(batch.frame.battery_watts, Some(10.0));
}

#[test]
fn per_process_aggregation_max_mem_and_score_ranking_top_n() {
    let cfg = HistoryConfig {
        max_top_processes_per_frame: 5,
        ..HistoryConfig::default()
    };
    let mut agg = HistoryAggregator::new(cfg);

    let low_procs = |count: usize| -> Vec<ProcessInfo> {
        (1..=count)
            .map(|i| {
                make_proc(ProcArgs {
                    pid: (20 + i * 10) as u32,
                    name: &format!("low{i}"),
                    cpu_percent: 0.1 * (i as f64),
                    memory_bytes: 10_000_000,
                    disk_read_bps: 0,
                    disk_write_bps: 0,
                    network_bps: 0,
                    gpu_percent: 0.0,
                })
            })
            .collect()
    };

    let mut s1 = base_snapshot(300.0);
    s1.processes = vec![
        make_proc(ProcArgs {
            pid: 10,
            name: "worker",
            cpu_percent: 10.0,
            memory_bytes: 100_000_000,
            disk_read_bps: 100,
            disk_write_bps: 200,
            network_bps: 50,
            gpu_percent: 5.0,
        }),
        // High RAM, 0% CPU -> 0*10 + 2 GiB / 100 MiB = 20.48
        make_proc(ProcArgs {
            pid: 20,
            name: "cache",
            cpu_percent: 0.0,
            memory_bytes: 2_147_483_648,
            disk_read_bps: 0,
            disk_write_bps: 0,
            network_bps: 0,
            gpu_percent: 0.0,
        }),
    ];
    s1.processes.extend(low_procs(5));

    let mut s2 = base_snapshot(305.0);
    s2.processes = vec![
        make_proc(ProcArgs {
            pid: 10,
            name: "worker",
            cpu_percent: 30.0,
            memory_bytes: 500_000_000,
            disk_read_bps: 300,
            disk_write_bps: 400,
            network_bps: 150,
            gpu_percent: 15.0,
        }),
        make_proc(ProcArgs {
            pid: 20,
            name: "cache",
            cpu_percent: 0.0,
            memory_bytes: 1_073_741_824,
            disk_read_bps: 0,
            disk_write_bps: 0,
            network_bps: 0,
            gpu_percent: 0.0,
        }),
    ];
    s2.processes.extend(low_procs(5));

    agg.ingest(&s1).unwrap();
    let batch = agg.ingest(&s2).unwrap().flushed.unwrap();

    // Truncated to max_top_processes_per_frame = 5
    assert_eq!(batch.processes.len(), 5);
    assert_eq!(batch.processes[0].pid, 10);
    assert!((batch.processes[0].cpu_percent - 20.0).abs() < 1e-9);
    assert_eq!(batch.processes[0].memory_bytes, 500_000_000);
    assert_eq!(batch.processes[0].disk_read_bps, 200);
    assert_eq!(batch.processes[0].disk_write_bps, 300);
    assert_eq!(batch.processes[0].network_bps, 100);
    assert!((batch.processes[0].gpu_percent - 10.0).abs() < 1e-9);

    // Second should be pid 20 (score ~20.48) ahead of pid 70 (score ~5.10)
    assert_eq!(batch.processes[1].pid, 20);
    assert_eq!(batch.processes[1].memory_bytes, 2_147_483_648);
    assert!(
        process_ranking_score(0.0, 2_147_483_648)
            > process_ranking_score(
                batch.processes[2].cpu_percent,
                batch.processes[2].memory_bytes
            )
    );
    // Low1 (pid 30) and Low2 (pid 40) were truncated
    assert!(batch.processes.iter().all(|p| p.pid != 30 && p.pid != 40));
}

#[test]
fn sleep_gap_detection_flushes_pre_gap_and_records_gap() {
    let mut agg = HistoryAggregator::new(HistoryConfig::default());

    let mut s1 = base_snapshot(1_000.0);
    s1.cpu.total_percent = 12.0;
    let mut s2 = base_snapshot(1_002.0);
    s2.cpu.total_percent = 18.0;

    assert!(agg.ingest(&s1).unwrap().flushed.is_none());
    assert!(agg.ingest(&s2).unwrap().flushed.is_none());
    assert_eq!(agg.pending_count(), 2);

    // 25s sleep jump (>= default 25s gap threshold)
    let mut s3 = base_snapshot(1_027.0);
    s3.cpu.total_percent = 90.0;
    let outcome = agg.ingest(&s3).unwrap();

    let flushed = outcome
        .flushed
        .expect("pending pre-gap samples must flush cleanly");
    assert_eq!(flushed.frame.ts, 1_002.0);
    assert!((flushed.frame.cpu - 15.0).abs() < 1e-9);

    let gap = outcome.gap.expect("25s gap must be recorded");
    assert_eq!(gap.start_ts, 1_002.0);
    assert_eq!(gap.end_ts, 1_027.0);
    assert_eq!(gap.duration_sec, 25.0);
    assert_eq!(gap.reason, DEFAULT_GAP_REASON);

    // Post-gap sample remains buffered without mixing pre-gap values
    assert_eq!(agg.pending_count(), 1);
    let post = agg.flush().unwrap();
    assert_eq!(post.frame.ts, 1_027.0);
    assert!((post.frame.cpu - 90.0).abs() < 1e-9);
}
