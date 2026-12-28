use std::path::Path;

use hogwatch_model::{
    AppThemeStyle, CoreKind, MemoryPressureLevel, ProcessCategory, ServiceStatus, SocketProtocol,
    SocketState, SystemSnapshot, WindowsServiceDomain, WindowsStartupLocation,
};
use hogwatch_win_sys::{
    create_platform_backend, FileLockInspector, MockSystemBackend, ProcessController,
    ServiceController, StartupScanner, TelemetryProvider, WinSysError, WindowBackdropController,
};

#[test]
fn mock_snapshot_exposes_rich_deterministic_hardware_and_18_processes() {
    let a = MockSystemBackend::new();
    let b = MockSystemBackend::new();
    let snap_a = a.sample().expect("sample a");
    let snap_b = b.sample().expect("sample b");
    assert_eq!(snap_a, snap_b);

    // Hybrid 8P + 16E cores
    assert_eq!(snap_a.cpu.p_core_count, 8);
    assert_eq!(snap_a.cpu.e_core_count, 16);
    assert_eq!(snap_a.cpu.physical_cores, 24);
    assert_eq!(snap_a.cpu.logical_cores, 24);
    assert_eq!(snap_a.cpu.core_loads.len(), 24);
    assert_eq!(
        snap_a
            .cpu
            .core_loads
            .iter()
            .filter(|c| c.kind == CoreKind::Performance && c.efficiency_class == 1)
            .count(),
        8
    );
    assert_eq!(
        snap_a
            .cpu
            .core_loads
            .iter()
            .filter(|c| c.kind == CoreKind::Efficiency && c.efficiency_class == 0)
            .count(),
        16
    );
    let cpu_sum = snap_a.cpu.user_percent + snap_a.cpu.kernel_percent + snap_a.cpu.idle_percent;
    assert!((cpu_sum - 100.0).abs() < 1e-6);

    // 32 GiB RAM
    assert_eq!(snap_a.memory.total_bytes, 32 * 1024 * 1024 * 1024);
    assert_eq!(
        snap_a.memory.used_bytes + snap_a.memory.available_bytes,
        snap_a.memory.total_bytes
    );
    assert_eq!(snap_a.memory.pressure_level, MemoryPressureLevel::Normal);

    // 2 NVMe SMART disks
    assert_eq!(snap_a.disks.len(), 2);
    assert!(snap_a.disks.iter().all(|d| d.bus_type == "NVMe"));
    assert!(snap_a
        .disks
        .iter()
        .all(|d| d.smart_status.as_deref() == Some("Healthy")));
    assert!(snap_a.disks.iter().all(|d| d.temperature_celsius.is_some()));

    // Ethernet + Wi-Fi
    assert_eq!(snap_a.networks.len(), 2);
    assert!(snap_a
        .networks
        .iter()
        .any(|n| n.interface_type == "Ethernet"));
    assert!(snap_a.networks.iter().any(|n| n.interface_type == "Wi-Fi"));

    // GPU + VRAM + Battery
    assert!(!snap_a.gpus.is_empty());
    assert!(snap_a
        .gpus
        .iter()
        .any(|g| g.dedicated_vram_total_bytes >= 16 * 1024 * 1024 * 1024));
    let batt = snap_a.battery.as_ref().expect("mock battery present");
    assert!(batt.present && batt.on_ac_power && batt.charge_percent > 0.0);

    // 18 Windows processes across all 3 categories
    assert_eq!(snap_a.processes.len(), 18);
    assert_eq!(snap_a.process_count, 18);
    assert!(snap_a
        .processes
        .iter()
        .any(|p| p.category == ProcessCategory::Application));
    assert!(snap_a
        .processes
        .iter()
        .any(|p| p.category == ProcessCategory::Background));
    assert!(snap_a
        .processes
        .iter()
        .any(|p| p.category == ProcessCategory::System));

    // TCP/UDP sockets
    assert!(snap_a
        .connections
        .iter()
        .any(|c| c.protocol == SocketProtocol::Tcp));
    assert!(snap_a
        .connections
        .iter()
        .any(|c| c.protocol == SocketProtocol::Tcp6));
    assert!(snap_a
        .connections
        .iter()
        .any(|c| c.protocol == SocketProtocol::Udp));
    assert!(snap_a
        .connections
        .iter()
        .any(|c| c.protocol == SocketProtocol::Udp6));
    assert!(snap_a
        .connections
        .iter()
        .any(|c| c.state == SocketState::Established));
    assert!(snap_a
        .connections
        .iter()
        .any(|c| c.state == SocketState::Listen));

    // Monotonic next tick + JSON round-trip
    let tick1 = a.sample().expect("tick 1");
    assert!(tick1.timestamp_unix > snap_a.timestamp_unix);
    let json = serde_json::to_string(&snap_a).expect("serialize snapshot");
    let decoded: SystemSnapshot = serde_json::from_str(&json).expect("deserialize snapshot");
    assert_eq!(decoded.processes.len(), 18);
}

#[test]
fn mock_process_mutations_persist_across_samples() {
    let backend = MockSystemBackend::new();
    backend.suspend(4120).expect("suspend Code.exe");
    backend.set_priority(4120, 15).expect("idle priority");
    backend
        .set_efficiency_mode(4120, true)
        .expect("enable EcoQoS");

    let s1 = backend.sample().expect("sample after suspend");
    let code = s1.processes.iter().find(|p| p.pid == 4120).unwrap();
    assert!(code.is_suspended);
    assert_eq!(code.cpu_percent, 0.0);
    assert_eq!(code.priority_nice, 15);
    assert!(code.efficiency_mode);

    backend.resume(4120).expect("resume Code.exe");
    let s2 = backend.sample().expect("sample after resume");
    let code2 = s2.processes.iter().find(|p| p.pid == 4120).unwrap();
    assert!(!code2.is_suspended);
    assert!(code2.cpu_percent > 0.0);

    // Terminate removes process, its sockets, and its file locks
    let locks_before = backend
        .find_locks(&[r"C:\Users\harris\Documents\Q4-Report.docx".to_string()])
        .expect("find_locks");
    assert_eq!(locks_before.len(), 1);
    assert_eq!(locks_before[0].pid, 7312);

    backend.terminate(7312).expect("terminate WINWORD.EXE");
    let s3 = backend.sample().expect("sample after terminate");
    assert_eq!(s3.processes.len(), 17);
    assert!(!s3.processes.iter().any(|p| p.pid == 7312));
    assert!(backend
        .find_locks(&[r"C:\Users\harris\Documents\Q4-Report.docx".to_string()])
        .unwrap()
        .is_empty());

    assert!(matches!(
        backend.terminate(4),
        Err(WinSysError::AccessDenied(_))
    ));
    assert!(matches!(
        backend.terminate(999_999),
        Err(WinSysError::ProcessNotFound(999_999))
    ));
}

#[test]
fn mock_services_startup_locks_and_backdrop_state_work() {
    let backend = MockSystemBackend::new();

    // Services across all 5 WindowsServiceDomains
    let services = backend.list_services().expect("list services");
    assert!(services
        .iter()
        .any(|s| s.domain == WindowsServiceDomain::Win32OwnProcess));
    assert!(services
        .iter()
        .any(|s| s.domain == WindowsServiceDomain::Win32ShareProcess));
    assert!(services
        .iter()
        .any(|s| s.domain == WindowsServiceDomain::KernelDriver));
    assert!(services
        .iter()
        .any(|s| s.domain == WindowsServiceDomain::FileSystemDriver));
    assert!(services
        .iter()
        .any(|s| s.domain == WindowsServiceDomain::UserService));

    backend
        .start_service("wuauserv")
        .expect("start stopped service");
    let after_start = backend.list_services().unwrap();
    let wua = after_start.iter().find(|s| s.name == "wuauserv").unwrap();
    assert_eq!(wua.status, ServiceStatus::Running);
    assert!(wua.pid.is_some());

    backend.stop_service("wuauserv").expect("stop service");
    let after_stop = backend.list_services().unwrap();
    let wua_stopped = after_stop.iter().find(|s| s.name == "wuauserv").unwrap();
    assert_eq!(wua_stopped.status, ServiceStatus::Stopped);
    assert_eq!(wua_stopped.pid, None);

    assert!(matches!(
        backend.start_service("RemoteRegistry"),
        Err(WinSysError::AccessDenied(_))
    ));
    assert!(matches!(
        backend.stop_service("Tcpip"),
        Err(WinSysError::AccessDenied(_))
    ));
    assert!(matches!(
        backend.start_service("NoSuchService"),
        Err(WinSysError::ServiceNotFound(_))
    ));

    // Startup items across all 6 locations + stale missing binary
    let items = backend.list_startup_items().expect("list startup");
    assert!(items
        .iter()
        .any(|i| i.location == WindowsStartupLocation::RegistryCurrentUserRun));
    assert!(items
        .iter()
        .any(|i| i.location == WindowsStartupLocation::RegistryLocalMachineRun));
    assert!(items
        .iter()
        .any(|i| i.location == WindowsStartupLocation::StartupFolderUser));
    assert!(items
        .iter()
        .any(|i| i.location == WindowsStartupLocation::StartupFolderCommon));
    assert!(items
        .iter()
        .any(|i| i.location == WindowsStartupLocation::ScheduledTask));
    assert!(items
        .iter()
        .any(|i| i.location == WindowsStartupLocation::AppxStartupTask));

    let stale = items
        .iter()
        .find(|i| i.id.contains("LegacySyncAgent"))
        .expect("stale missing binary startup entry");
    assert!(!Path::new(stale.executable_path.as_deref().unwrap()).exists());

    backend
        .set_startup_enabled(&stale.id, false)
        .expect("disable startup item");
    let updated_items = backend.list_startup_items().unwrap();
    assert!(
        !updated_items
            .iter()
            .find(|i| i.id == stale.id)
            .unwrap()
            .enabled
    );
    assert!(matches!(
        backend.set_startup_enabled("unknown:id", true),
        Err(WinSysError::StartupItemNotFound(_))
    ));

    // Launch-at-login toggle on mock backend
    assert!(!backend.launch_at_login().unwrap());
    backend.set_launch_at_login(true).unwrap();
    assert!(backend.launch_at_login().unwrap());
    backend.set_launch_at_login(false).unwrap();
    assert!(!backend.launch_at_login().unwrap());

    // File locks: directory prefix + filename + unlocked negative
    assert!(backend.find_locks(&[]).unwrap().is_empty());
    assert!(backend
        .find_locks(&[r"C:\Temp\no_lock_here.txt".to_string()])
        .unwrap()
        .is_empty());
    let dir_locks = backend
        .find_locks(&[r"c:\users\harris\documents".to_string()])
        .unwrap();
    assert_eq!(dir_locks.len(), 1);
    assert_eq!(dir_locks[0].process_name, "WINWORD.EXE");

    // Backdrop + platform factory
    assert!(matches!(
        backend.apply_backdrop(0, AppThemeStyle::AuroraGlass, true),
        Err(WinSysError::InvalidHandle(_))
    ));
    backend
        .apply_backdrop(0x1024, AppThemeStyle::AuroraGlass, true)
        .expect("apply backdrop");
    assert_eq!(
        backend.last_backdrop().unwrap(),
        Some((0x1024, AppThemeStyle::AuroraGlass, true))
    );

    let boxed = create_platform_backend();
    let boxed_snap = boxed.sample().expect("platform backend sample");
    #[cfg(not(any(windows, target_os = "linux")))]
    assert_eq!(boxed_snap.processes.len(), 18);
    #[cfg(any(windows, target_os = "linux"))]
    assert!(!boxed_snap.processes.is_empty());
}
