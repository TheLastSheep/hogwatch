#![cfg(target_os = "linux")]

use hogwatch_win_sys::{
    create_platform_backend, FileLockInspector, LinuxSystemBackend, ServiceController,
    StartupScanner, TelemetryProvider,
};

#[test]
fn linux_live_telemetry_and_file_lock_work() {
    let backend = LinuxSystemBackend::new();
    let snap = backend.sample().expect("live linux telemetry");
    assert!(snap.cpu.logical_cores >= 1);
    assert!(snap.memory.total_bytes > 0);
    assert!(!snap.host_specs.hostname.is_empty());
    assert!(!snap.processes.is_empty());

    let my_pid = std::process::id();
    assert!(snap.processes.iter().any(|p| p.pid == my_pid));

    // Hold an open file handle in this process and confirm FileLockInspector finds our PID.
    let tmp_path = std::env::temp_dir().join(format!("hogwatch-lock-test-{my_pid}.tmp"));
    let _file = std::fs::OpenOptions::new()
        .create(true)
        .truncate(true)
        .read(true)
        .write(true)
        .open(&tmp_path)
        .expect("open temp file");

    let locks = backend
        .find_locks(&[tmp_path.to_string_lossy().into_owned()])
        .expect("find_locks");
    let _ = std::fs::remove_file(&tmp_path);
    assert!(
        locks.iter().any(|h| h.pid == my_pid),
        "expected my pid {my_pid} in locks: {locks:?}"
    );

    // Service & startup calls should not error even on minimal containers without systemd.
    let _services = backend.list_services().expect("list_services");
    let _startup = backend.list_startup_items().expect("list_startup_items");

    let boxed = create_platform_backend();
    let s2 = boxed.sample().expect("platform backend sample");
    assert!(!s2.processes.is_empty());
}
