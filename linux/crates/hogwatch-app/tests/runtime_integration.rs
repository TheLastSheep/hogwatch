use std::fs;
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use hogwatch_app::app_state::{HogWatchAppState, NoticeKind};
use hogwatch_app::runtime::{AppRuntime, RuntimeConfig};
use hogwatch_app::tray::TrayController;
use hogwatch_history::HistoryStore;
use hogwatch_model::{
    AppLanguage, AppThemeStyle, FileLockHolder, ProcessRule, ProcessRuleMatchType, ServiceInfo,
    SettingsStore, StartupItem, SystemSnapshot,
};
use hogwatch_win_sys::{
    FileLockInspector, MockSystemBackend, ProcessController, ServiceController, StartupScanner,
    TelemetryProvider, WinSysError, WindowBackdropController,
};
use tempfile::tempdir;
use uuid::Uuid;

struct SharedMockBackend(Arc<MockSystemBackend>);

impl TelemetryProvider for SharedMockBackend {
    fn sample(&self) -> Result<SystemSnapshot, WinSysError> {
        self.0.sample()
    }
}

impl ProcessController for SharedMockBackend {
    fn terminate(&self, pid: u32) -> Result<(), WinSysError> {
        self.0.terminate(pid)
    }
    fn suspend(&self, pid: u32) -> Result<(), WinSysError> {
        self.0.suspend(pid)
    }
    fn resume(&self, pid: u32) -> Result<(), WinSysError> {
        self.0.resume(pid)
    }
    fn set_priority(&self, pid: u32, nice: i8) -> Result<(), WinSysError> {
        self.0.set_priority(pid, nice)
    }
    fn set_efficiency_mode(&self, pid: u32, enabled: bool) -> Result<(), WinSysError> {
        self.0.set_efficiency_mode(pid, enabled)
    }
}

impl ServiceController for SharedMockBackend {
    fn list_services(&self) -> Result<Vec<ServiceInfo>, WinSysError> {
        self.0.list_services()
    }
    fn start_service(&self, name: &str) -> Result<(), WinSysError> {
        self.0.start_service(name)
    }
    fn stop_service(&self, name: &str) -> Result<(), WinSysError> {
        self.0.stop_service(name)
    }
}

impl StartupScanner for SharedMockBackend {
    fn list_startup_items(&self) -> Result<Vec<StartupItem>, WinSysError> {
        self.0.list_startup_items()
    }
    fn set_startup_enabled(&self, id: &str, enabled: bool) -> Result<(), WinSysError> {
        self.0.set_startup_enabled(id, enabled)
    }
    fn set_launch_at_login(&self, enabled: bool) -> Result<(), WinSysError> {
        self.0.set_launch_at_login(enabled)
    }
}

impl FileLockInspector for SharedMockBackend {
    fn find_locks(&self, paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
        self.0.find_locks(paths)
    }
}

impl WindowBackdropController for SharedMockBackend {
    fn apply_backdrop(
        &self,
        hwnd_raw: isize,
        style: AppThemeStyle,
        is_dark: bool,
    ) -> Result<(), WinSysError> {
        self.0.apply_backdrop(hwnd_raw, style, is_dark)
    }
}

#[test]
fn settings_export_import_preserves_machine_local_fields_through_app_store() {
    let dir = tempdir().expect("tempdir");
    let store = SettingsStore::new(dir.path().join("settings.json"));
    let mut local = hogwatch_model::AppSettings {
        history_folder: Some(r"D:\HogWatchHistory".into()),
        launch_at_login: true,
        ai_access_enabled: true,
        window_frame: Some(hogwatch_model::WindowFrame {
            x: 100.0,
            y: 80.0,
            width: 1280.0,
            height: 840.0,
            maximized: false,
        }),
        ..Default::default()
    };
    local.desktop_hud.origin_x = Some(420.0);
    local.desktop_hud.origin_y = Some(64.0);

    let mut remote = hogwatch_model::AppSettings {
        language: hogwatch_model::AppLanguage::En,
        theme_style: hogwatch_model::AppThemeStyle::NeoBrutal,
        ..Default::default()
    };
    remote.desktop_hud.opacity = 0.65;
    let exported = store.export_json(&remote).expect("export");

    let merged = store
        .import_envelope(&local, exported.as_bytes())
        .expect("import");
    assert_eq!(merged.language, hogwatch_model::AppLanguage::En);
    assert_eq!(merged.theme_style, hogwatch_model::AppThemeStyle::NeoBrutal);
    assert_eq!(merged.desktop_hud.opacity, 0.65);
    assert_eq!(
        merged.history_folder.as_deref(),
        Some(r"D:\HogWatchHistory")
    );
    assert!(merged.launch_at_login);
    assert!(merged.ai_access_enabled);
    assert_eq!(merged.desktop_hud.origin_x, Some(420.0));
    assert_eq!(merged.desktop_hud.origin_y, Some(64.0));
    assert!(merged.window_frame.is_some());
}

#[test]
fn corrupt_settings_surfaces_banner_notice_and_runtime_operates_cleanly() {
    let dir = tempdir().expect("tempdir");
    let settings_path = dir.path().join("settings.json");
    fs::write(&settings_path, "{ not valid json !!!").expect("write corrupt file");

    let store = SettingsStore::new(&settings_path);
    let load_res = store.load_with_status().expect("recover corrupt settings");
    assert!(load_res.recovered_from_corrupt);
    assert!(load_res.corrupt_backup_path.is_some());

    let mut settings = load_res.settings.clone();
    settings.ai_access_enabled = false;
    settings.sample_interval_seconds = 1.5;
    settings.background_sample_interval_seconds = 12.0;

    let fg_cfg = RuntimeConfig::from_settings(&settings, true);
    assert_eq!(fg_cfg.effective_interval_seconds(), 1.5);
    let bg_cfg = RuntimeConfig::from_settings(&settings, false);
    assert_eq!(bg_cfg.effective_interval_seconds(), 12.0);

    // Use a long interval so spurious wakeups from non-sampling settings can be asserted deterministically.
    settings.sample_interval_seconds = 30.0;
    let history = HistoryStore::open_in_memory().expect("in-memory history");
    let history_check = history.clone();
    let mock = Arc::new(MockSystemBackend::new());
    let runtime = AppRuntime::start(
        Box::new(SharedMockBackend(Arc::clone(&mock))),
        Some(history),
        &settings,
        true,
    );

    let deadline = Instant::now() + Duration::from_secs(2);
    let buffers = loop {
        let b = runtime.buffers_snapshot();
        if b.latest_snapshot.is_some() && !b.services.is_empty() && !b.startup_items.is_empty() {
            break b;
        }
        assert!(
            Instant::now() < deadline,
            "timed out waiting for async initial sample"
        );
        thread::sleep(Duration::from_millis(10));
    };
    let snap = buffers
        .latest_snapshot
        .expect("initial snapshot sampled in background");
    assert!(!snap.processes.is_empty());
    assert!(!buffers.services.is_empty());
    assert!(!buffers.startup_items.is_empty());
    let initial_uptime = snap.uptime_seconds;

    // Updating UI-only fields or launch_at_login must not trigger an extra sample.
    settings.language = AppLanguage::En;
    settings.launch_at_login = true;
    runtime.sync_settings(&settings, true);
    assert!(mock.launch_at_login().unwrap());
    settings.launch_at_login = false;
    runtime.sync_settings(&settings, true);
    assert!(!mock.launch_at_login().unwrap());
    thread::sleep(Duration::from_millis(80));
    assert_eq!(
        runtime
            .buffers_snapshot()
            .latest_snapshot
            .unwrap()
            .uptime_seconds,
        initial_uptime
    );

    let locks = runtime
        .find_locks(&[r"C:\Users\harris\Documents\Q4-Report.docx".to_string()])
        .expect("find_locks");
    assert!(!locks.is_empty());

    let rule = ProcessRule {
        id: Uuid::new_v4(),
        match_value: snap.processes[0].name.clone(),
        match_type: ProcessRuleMatchType::Name,
        target_nice: Some(10),
        efficiency_mode: Some(true),
        is_enabled: true,
        note: Some("test rule".into()),
    };
    let applied = runtime.apply_process_rules_now(&[rule]);
    assert!(applied >= 1);

    let mut state = HogWatchAppState::new(
        runtime.clone(),
        load_res,
        Some(store),
        Some("Fallback history notice".into()),
        TrayController::new_inactive(),
        false,
    );
    assert_eq!(state.notices.len(), 2);
    assert_eq!(state.notices[0].kind, NoticeKind::Warning);
    assert!(state.notices[0].text.contains("settings.json.corrupt"));
    assert_eq!(state.notices[1].text, "Fallback history notice");

    // Clean shutdown must flush <5s buffered snapshot into SQLite HistoryStore.
    runtime.shutdown();
    let cat = history_check
        .catalog(0.0, 3_000_000_000.0)
        .expect("history catalog after shutdown");
    assert!(
        cat.frame_count >= 1,
        "shutdown must flush pending aggregated samples into HistoryStore"
    );

    // Verify async HistoryQueryWorker serves catalog/timeseries without blocking UI.
    state.request_history_refresh(snap.timestamp_unix, None, true);
    let q_deadline = Instant::now() + Duration::from_secs(2);
    while state.history.catalog.is_none() && Instant::now() < q_deadline {
        state.poll_history_results();
        thread::sleep(Duration::from_millis(10));
    }
    assert!(state.history.catalog.is_some());
}
