use hogwatch_model::{
    BatteryTelemetry, CoreKind, CoreLoad, DiskTelemetry, DiskVolumeTelemetry, GpuTelemetry,
    HostSpecs, NetworkInterfaceTelemetry,
};

pub const MOCK_TOTAL_MEMORY_BYTES: u64 = 32 * 1024 * 1024 * 1024;
pub const MOCK_BASE_TIMESTAMP: f64 = 1_765_880_000.0;

pub fn seed_host_specs(uptime_seconds: u64) -> HostSpecs {
    HostSpecs {
        hostname: "HOGWATCH-WIN11".to_string(),
        os_name: "Windows 11 Pro".to_string(),
        os_version: "24H2".to_string(),
        os_build: "26100.3476".to_string(),
        architecture: "x86_64".to_string(),
        cpu_brand: "Intel(R) Core(TM) i9-14900K (8P+16E)".to_string(),
        physical_cores: 24,
        logical_cores: 24,
        total_memory_bytes: MOCK_TOTAL_MEMORY_BYTES,
        uptime_seconds,
    }
}

pub fn seed_core_loads(tick: u64) -> Vec<CoreLoad> {
    let phase = (tick as f64) * 0.35;
    (0..24_u32)
        .map(|idx| {
            let is_p = idx < 8;
            let wave = ((phase + f64::from(idx) * 0.45).sin() + 1.0) * 0.5;
            let total = if is_p {
                18.0 + wave * 28.0
            } else {
                6.0 + wave * 15.0
            };
            let kernel = (total * 0.24).min(total);
            CoreLoad {
                index: idx,
                efficiency_class: u8::from(is_p),
                kind: if is_p {
                    CoreKind::Performance
                } else {
                    CoreKind::Efficiency
                },
                percent: total,
                user_percent: (total - kernel).max(0.0),
                kernel_percent: kernel,
            }
        })
        .collect()
}

pub fn seed_disks(tick: u64) -> Vec<DiskTelemetry> {
    let bump = (tick % 7) * 512_000;
    vec![
        DiskTelemetry {
            id: r"\\.\PhysicalDrive0".to_string(),
            device_name: "PhysicalDrive0".to_string(),
            model: "Samsung SSD 990 PRO 2TB".to_string(),
            bus_type: "NVMe".to_string(),
            media_type: "SSD".to_string(),
            capacity_bytes: 2_000_398_934_016,
            read_bytes_per_sec: 18_400_000 + bump,
            write_bytes_per_sec: 7_200_000 + bump / 2,
            read_iops: 620 + (tick % 11) * 14,
            write_iops: 240 + (tick % 9) * 8,
            active_percent: 4.8 + ((tick % 5) as f64) * 0.6,
            avg_latency_ms: 0.14,
            temperature_celsius: Some(39.0 + ((tick % 4) as f64) * 0.5),
            smart_status: Some("Healthy".to_string()),
            health_percent: Some(99.0),
            power_on_hours: Some(1_420),
            data_read_bytes: Some(14_200_000_000_000 + tick * 18_400_000),
            data_written_bytes: Some(8_640_000_000_000 + tick * 7_200_000),
            media_errors: Some(0),
            volumes: vec![DiskVolumeTelemetry {
                mount_point: r"C:\".to_string(),
                label: "Windows".to_string(),
                filesystem: "NTFS".to_string(),
                total_bytes: 1_999_200_000_000,
                available_bytes: 1_180_500_000_000,
                used_bytes: 818_700_000_000,
            }],
        },
        DiskTelemetry {
            id: r"\\.\PhysicalDrive1".to_string(),
            device_name: "PhysicalDrive1".to_string(),
            model: "WD_BLACK SN850X 1TB".to_string(),
            bus_type: "NVMe".to_string(),
            media_type: "SSD".to_string(),
            capacity_bytes: 1_000_204_886_016,
            read_bytes_per_sec: 4_100_000 + bump / 3,
            write_bytes_per_sec: 2_850_000 + bump / 4,
            read_iops: 145 + (tick % 7) * 5,
            write_iops: 98 + (tick % 5) * 4,
            active_percent: 1.9 + ((tick % 3) as f64) * 0.4,
            avg_latency_ms: 0.11,
            temperature_celsius: Some(41.5),
            smart_status: Some("Healthy".to_string()),
            health_percent: Some(97.0),
            power_on_hours: Some(890),
            data_read_bytes: Some(6_450_000_000_000 + tick * 4_100_000),
            data_written_bytes: Some(3_920_000_000_000 + tick * 2_850_000),
            media_errors: Some(0),
            volumes: vec![DiskVolumeTelemetry {
                mount_point: r"D:\".to_string(),
                label: "Projects".to_string(),
                filesystem: "NTFS".to_string(),
                total_bytes: 1_000_000_000_000,
                available_bytes: 620_000_000_000,
                used_bytes: 380_000_000_000,
            }],
        },
    ]
}

pub fn seed_networks(tick: u64) -> Vec<NetworkInterfaceTelemetry> {
    let eth_rx = 2_450_000 + (tick % 9) * 125_000;
    let eth_tx = 680_000 + (tick % 7) * 42_000;
    let wifi_rx = 185_000 + (tick % 5) * 18_000;
    let wifi_tx = 64_000 + (tick % 4) * 9_000;
    vec![
        NetworkInterfaceTelemetry {
            id: "if-eth-12".to_string(),
            name: "Ethernet".to_string(),
            description: "Intel(R) Ethernet Controller I226-V".to_string(),
            interface_type: "Ethernet".to_string(),
            is_up: true,
            link_speed_bps: Some(2_500_000_000),
            rx_bytes_per_sec: eth_rx,
            tx_bytes_per_sec: eth_tx,
            total_rx_bytes: 48_920_000_000 + tick * eth_rx,
            total_tx_bytes: 12_340_000_000 + tick * eth_tx,
            rx_packets_per_sec: eth_rx / 1200,
            tx_packets_per_sec: eth_tx / 900,
            mtu: Some(1500),
            ip_addresses: vec!["192.168.1.42".into(), "fe80::21b:21ff:febb:4c12".into()],
            mac_address: Some("00:1B:21:BB:4C:12".to_string()),
        },
        NetworkInterfaceTelemetry {
            id: "if-wifi-19".to_string(),
            name: "Wi-Fi".to_string(),
            description: "Intel(R) Wi-Fi 7 BE200 320MHz".to_string(),
            interface_type: "Wi-Fi".to_string(),
            is_up: true,
            link_speed_bps: Some(2_400_000_000),
            rx_bytes_per_sec: wifi_rx,
            tx_bytes_per_sec: wifi_tx,
            total_rx_bytes: 6_180_000_000 + tick * wifi_rx,
            total_tx_bytes: 1_940_000_000 + tick * wifi_tx,
            rx_packets_per_sec: wifi_rx / 1100,
            tx_packets_per_sec: wifi_tx / 850,
            mtu: Some(1500),
            ip_addresses: vec!["192.168.1.88".into(), "fe80::a66b:b6ff:fe11:9f30".into()],
            mac_address: Some("A4:6B:B6:11:9F:30".to_string()),
        },
    ]
}

pub fn seed_gpus(tick: u64) -> Vec<GpuTelemetry> {
    let util_offset = ((tick % 8) as f64) * 1.4;
    vec![
        GpuTelemetry {
            id: "gpu-0-nvidia".to_string(),
            name: "NVIDIA GeForce RTX 4080 SUPER".to_string(),
            vendor: "NVIDIA".to_string(),
            utilization_percent: Some(16.5 + util_offset),
            temperature_celsius: Some(46.0 + ((tick % 5) as f64) * 0.5),
            dedicated_vram_used_bytes: 3_650_722_201 + (tick % 4) * 33_554_432,
            dedicated_vram_total_bytes: 17_179_869_184,
            shared_vram_used_bytes: 536_870_912,
            shared_vram_total_bytes: 17_179_869_184,
            power_watts: Some(54.2 + util_offset * 1.1),
            is_integrated: false,
        },
        GpuTelemetry {
            id: "gpu-1-intel".to_string(),
            name: "Intel(R) UHD Graphics 770".to_string(),
            vendor: "Intel".to_string(),
            utilization_percent: Some(3.2 + (tick % 3) as f64 * 0.4),
            temperature_celsius: Some(43.0),
            dedicated_vram_used_bytes: 67_108_864,
            dedicated_vram_total_bytes: 134_217_728,
            shared_vram_used_bytes: 402_653_184,
            shared_vram_total_bytes: 17_179_869_184,
            power_watts: Some(6.4),
            is_integrated: true,
        },
    ]
}

pub fn seed_battery() -> BatteryTelemetry {
    BatteryTelemetry {
        present: true,
        is_charging: false,
        on_ac_power: true,
        charge_percent: 87.0,
        power_watts: Some(14.2),
        voltage_mv: Some(15_400),
        remaining_minutes: Some(245),
        design_capacity_mwh: Some(90_000),
        full_charge_capacity_mwh: Some(84_600),
        cycle_count: Some(64),
        health_percent: Some(94.0),
        temperature_celsius: Some(31.5),
    }
}
