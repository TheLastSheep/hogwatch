#![cfg(windows)]

use std::path::Path;

use hogwatch_win_sys::{
    expand_windows_env_vars, ServiceController, StartupScanner, TelemetryProvider,
    Win32SystemBackend,
};

#[test]
fn win32_backend_samples_live_host_telemetry() {
    let backend = Win32SystemBackend::new();
    let snap = backend.sample().expect("live Win32 sample");

    assert!(snap.cpu.logical_cores >= 1);
    assert!(snap.cpu.physical_cores >= 1);
    assert!(snap.memory.total_bytes > 0);
    assert!(!snap.processes.is_empty());
    assert!(!snap.host_specs.os_name.is_empty());
    assert!(!snap.host_specs.architecture.is_empty());
    assert!(snap.disks.iter().all(|d| d.smart_status.is_none()));
}

#[test]
fn win32_backend_enumerates_services_startup_env_and_autostart() {
    let backend = Win32SystemBackend::new();

    let services = backend.list_services().expect("live list_services");
    assert!(
        !services.is_empty(),
        "expected active Windows SCM services on runner"
    );

    let _startup = backend
        .list_startup_items()
        .expect("live list_startup_items");

    let sys_root = expand_windows_env_vars("%SystemRoot%");
    assert!(
        !sys_root.contains("%SystemRoot%"),
        "expected %SystemRoot% expansion, got {sys_root}"
    );
    assert!(
        Path::new(&sys_root).exists(),
        "expanded SystemRoot must exist: {sys_root}"
    );

    backend
        .set_launch_at_login(true)
        .expect("enable HKCU Run launch_at_login");
    backend
        .set_launch_at_login(false)
        .expect("cleanup HKCU Run launch_at_login");
}
