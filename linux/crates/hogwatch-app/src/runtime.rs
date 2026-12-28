use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use hogwatch_history::{HistoryAggregator, HistoryStore, PRUNE_INTERVAL_SECONDS};
use hogwatch_mcp::{IpcServerHandle, McpHostState};
use hogwatch_model::{
    AppSettings, AppThemeStyle, FileLockHolder, ProcessRule, ServiceInfo, StartupItem,
};
use hogwatch_win_sys::{SystemBackend, WinSysError};

use crate::runtime_types::history_config_from_runtime;
pub use crate::runtime_types::{IpcStatus, RuntimeConfig, TelemetryBuffers};

const CACHE_REFRESH_INTERVAL_SECS: f64 = 60.0;

/// Coordinates background sampling, `HistoryAggregator`, `HistoryStore`, `McpHostState`,
/// `IpcServerHandle`, and OS control actions via `SystemBackend`.
pub struct AppRuntime {
    backend: Arc<dyn SystemBackend>,
    history_store: Option<HistoryStore>,
    mcp_state: McpHostState,
    ipc_handle: Mutex<Option<IpcServerHandle>>,
    ipc_status: Mutex<IpcStatus>,
    buffers: Arc<Mutex<TelemetryBuffers>>,
    config: Arc<Mutex<RuntimeConfig>>,
    egui_ctx: Arc<Mutex<Option<egui::Context>>>,
    wakeup: Arc<(Mutex<bool>, Condvar)>,
    force_sample: Arc<AtomicBool>,
    stop_flag: Arc<AtomicBool>,
    worker: Mutex<Option<JoinHandle<()>>>,
}

impl AppRuntime {
    pub fn start(
        backend: Box<dyn SystemBackend>,
        history_store: Option<HistoryStore>,
        settings: &AppSettings,
        window_visible: bool,
    ) -> Arc<Self> {
        let mcp_state = McpHostState::new(settings.ai_access_enabled, history_store.clone());
        let initial_cfg = RuntimeConfig::from_settings(settings, window_visible);
        let aggregator = HistoryAggregator::new(history_config_from_runtime(&initial_cfg));
        let backend: Arc<dyn SystemBackend> = Arc::from(backend);
        let runtime = Arc::new(Self {
            backend,
            history_store,
            mcp_state,
            ipc_handle: Mutex::new(None),
            ipc_status: Mutex::new(IpcStatus {
                active: false,
                endpoint: None,
                last_error: None,
            }),
            buffers: Arc::new(Mutex::new(TelemetryBuffers::default())),
            config: Arc::new(Mutex::new(initial_cfg)),
            egui_ctx: Arc::new(Mutex::new(None)),
            wakeup: Arc::new((Mutex::new(false), Condvar::new())),
            force_sample: Arc::new(AtomicBool::new(false)),
            stop_flag: Arc::new(AtomicBool::new(false)),
            worker: Mutex::new(None),
        });

        runtime.sync_ipc_server(settings.ai_access_enabled);

        let worker_rt = Arc::clone(&runtime);
        let handle = thread::Builder::new()
            .name("hogwatch-sampler".into())
            .spawn(move || worker_rt.sampler_loop(aggregator))
            .expect("failed to spawn hogwatch-sampler thread");

        if let Ok(mut guard) = runtime.worker.lock() {
            *guard = Some(handle);
        }
        runtime
    }

    pub fn attach_egui_context(&self, ctx: egui::Context) {
        if let Ok(mut guard) = self.egui_ctx.lock() {
            *guard = Some(ctx);
        }
    }

    pub fn sync_settings(&self, settings: &AppSettings, window_visible: bool) {
        let next_cfg = RuntimeConfig::from_settings(settings, window_visible);
        let prev_cfg = match self.config.lock() {
            Ok(mut guard) => {
                let prev = guard.clone();
                *guard = next_cfg.clone();
                prev
            }
            Err(_) => RuntimeConfig::from_settings(&AppSettings::default(), true),
        };

        self.mcp_state
            .set_ai_access_enabled(settings.ai_access_enabled);
        if settings.ai_access_enabled != prev_cfg.ai_access_enabled {
            self.sync_ipc_server(settings.ai_access_enabled);
        }

        if settings.history_retention_days != prev_cfg.history_retention_days {
            if let Some(store) = &self.history_store {
                let _ = store.set_config(history_config_from_runtime(&next_cfg));
            }
        }

        if settings.launch_at_login != prev_cfg.launch_at_login {
            let _ = self.backend.set_launch_at_login(settings.launch_at_login);
        }

        if prev_cfg.sampling_schedule_changed(&next_cfg) {
            self.notify_worker();
        }
    }

    pub fn sync_ipc_server(&self, enabled: bool) {
        let mut handle_guard = match self.ipc_handle.lock() {
            Ok(g) => g,
            Err(_) => return,
        };

        if enabled {
            if handle_guard.is_none() {
                match IpcServerHandle::start_default(self.mcp_state.clone()) {
                    Ok(handle) => {
                        let endpoint = handle.endpoint_label();
                        *handle_guard = Some(handle);
                        if let Ok(mut status) = self.ipc_status.lock() {
                            *status = IpcStatus {
                                active: true,
                                endpoint: Some(endpoint),
                                last_error: None,
                            };
                        }
                    }
                    Err(err) => {
                        if let Ok(mut status) = self.ipc_status.lock() {
                            *status = IpcStatus {
                                active: false,
                                endpoint: None,
                                last_error: Some(err.to_string()),
                            };
                        }
                    }
                }
            }
        } else {
            if let Some(mut handle) = handle_guard.take() {
                handle.shutdown();
            }
            if let Ok(mut status) = self.ipc_status.lock() {
                *status = IpcStatus {
                    active: false,
                    endpoint: None,
                    last_error: None,
                };
            }
        }
    }

    pub fn buffers_snapshot(&self) -> TelemetryBuffers {
        self.buffers.lock().map(|g| g.clone()).unwrap_or_default()
    }

    pub fn ipc_status(&self) -> IpcStatus {
        self.ipc_status
            .lock()
            .map(|g| g.clone())
            .unwrap_or(IpcStatus {
                active: false,
                endpoint: None,
                last_error: None,
            })
    }

    pub fn history_store(&self) -> Option<&HistoryStore> {
        self.history_store.as_ref()
    }

    pub fn apply_process_rules_now(&self, rules: &[ProcessRule]) -> usize {
        let procs = self
            .buffers
            .lock()
            .ok()
            .and_then(|b| b.latest_snapshot.as_ref().map(|s| s.processes.clone()))
            .unwrap_or_default();
        if procs.is_empty() || rules.is_empty() {
            return 0;
        }
        let applied = self.backend.apply_process_rules(rules, &procs);
        if let Ok(mut b) = self.buffers.lock() {
            b.last_rules_applied = applied;
        }
        applied
    }

    pub fn terminate_process(&self, pid: u32) -> Result<(), WinSysError> {
        let res = self.backend.terminate(pid);
        if res.is_ok() {
            self.request_immediate_sample();
        }
        res
    }

    pub fn suspend_process(&self, pid: u32) -> Result<(), WinSysError> {
        let res = self.backend.suspend(pid);
        if res.is_ok() {
            self.request_immediate_sample();
        }
        res
    }

    pub fn resume_process(&self, pid: u32) -> Result<(), WinSysError> {
        let res = self.backend.resume(pid);
        if res.is_ok() {
            self.request_immediate_sample();
        }
        res
    }

    pub fn set_process_priority(&self, pid: u32, nice: i8) -> Result<(), WinSysError> {
        let res = self.backend.set_priority(pid, nice);
        if res.is_ok() {
            self.request_immediate_sample();
        }
        res
    }

    pub fn set_process_efficiency(&self, pid: u32, enabled: bool) -> Result<(), WinSysError> {
        let res = self.backend.set_efficiency_mode(pid, enabled);
        if res.is_ok() {
            self.request_immediate_sample();
        }
        res
    }

    pub fn refresh_services(&self) -> Result<Vec<ServiceInfo>, WinSysError> {
        let list = self.backend.list_services()?;
        self.mcp_state.update_services(list.clone());
        if let Ok(mut b) = self.buffers.lock() {
            b.services = list.clone();
        }
        Ok(list)
    }

    pub fn start_service(&self, name: &str) -> Result<(), WinSysError> {
        self.backend.start_service(name)?;
        let _ = self.refresh_services();
        Ok(())
    }

    pub fn stop_service(&self, name: &str) -> Result<(), WinSysError> {
        self.backend.stop_service(name)?;
        let _ = self.refresh_services();
        Ok(())
    }

    pub fn refresh_startup_items(&self) -> Result<Vec<StartupItem>, WinSysError> {
        let list = self.backend.list_startup_items()?;
        self.mcp_state.update_startup_items(list.clone());
        if let Ok(mut b) = self.buffers.lock() {
            b.startup_items = list.clone();
        }
        Ok(list)
    }

    pub fn set_startup_enabled(&self, id: &str, enabled: bool) -> Result<(), WinSysError> {
        self.backend.set_startup_enabled(id, enabled)?;
        let _ = self.refresh_startup_items();
        Ok(())
    }

    pub fn find_locks(&self, paths: &[String]) -> Result<Vec<FileLockHolder>, WinSysError> {
        self.backend.find_locks(paths)
    }

    pub fn apply_window_backdrop(
        &self,
        hwnd_raw: isize,
        style: AppThemeStyle,
        is_dark: bool,
    ) -> Result<(), WinSysError> {
        self.backend.apply_backdrop(hwnd_raw, style, is_dark)
    }

    pub fn request_immediate_sample(&self) {
        self.force_sample.store(true, Ordering::SeqCst);
        self.notify_worker();
    }

    pub fn sample_once_now(&self) {
        if let Ok(snapshot) = self.backend.sample() {
            self.mcp_state.update_snapshot(snapshot.clone());
            if let Ok(mut b) = self.buffers.lock() {
                b.push_snapshot(&snapshot);
            }
            self.request_ui_repaint();
        }
    }

    pub fn shutdown(&self) {
        self.stop_flag.store(true, Ordering::SeqCst);
        self.notify_worker();
        if let Ok(mut guard) = self.worker.lock() {
            if let Some(handle) = guard.take() {
                let _ = handle.join();
            }
        }
        self.sync_ipc_server(false);
    }

    fn current_config(&self) -> RuntimeConfig {
        self.config
            .lock()
            .map(|g| g.clone())
            .unwrap_or_else(|_| RuntimeConfig::from_settings(&AppSettings::default(), true))
    }

    fn notify_worker(&self) {
        let (lock, cvar) = &*self.wakeup;
        if let Ok(mut woken) = lock.lock() {
            *woken = true;
            cvar.notify_all();
        }
    }

    fn request_ui_repaint(&self) {
        if let Ok(guard) = self.egui_ctx.lock() {
            if let Some(ctx) = &*guard {
                ctx.request_repaint();
            }
        }
    }

    fn sampler_loop(&self, mut aggregator: HistoryAggregator) {
        let mut last_prune_ts: Option<f64> = None;
        let mut last_aux_refresh_ts: Option<f64> = None;

        // First telemetry/service/startup sample executes off the main GUI thread so COM/SCM never stall startup.
        self.run_single_tick(
            &mut aggregator,
            &mut last_prune_ts,
            &mut last_aux_refresh_ts,
        );
        let mut last_tick_at = Instant::now();

        while !self.stop_flag.load(Ordering::SeqCst) {
            let cfg = self.current_config();
            let wait = (last_tick_at + Duration::from_secs_f64(cfg.effective_interval_seconds()))
                .saturating_duration_since(Instant::now());

            if !self.force_sample.load(Ordering::SeqCst) && !wait.is_zero() {
                let (lock, cvar) = &*self.wakeup;
                if let Ok(woken) = lock.lock() {
                    if let Ok((mut guard, _)) = cvar.wait_timeout_while(woken, wait, |flag| {
                        !*flag && !self.stop_flag.load(Ordering::SeqCst)
                    }) {
                        *guard = false;
                    }
                } else {
                    thread::sleep(wait);
                }
            }

            if self.stop_flag.load(Ordering::SeqCst) {
                break;
            }

            let forced = self.force_sample.swap(false, Ordering::SeqCst);
            let latest_interval =
                Duration::from_secs_f64(self.current_config().effective_interval_seconds());
            if !forced && last_tick_at.elapsed() < latest_interval {
                continue;
            }

            self.run_single_tick(
                &mut aggregator,
                &mut last_prune_ts,
                &mut last_aux_refresh_ts,
            );
            last_tick_at = Instant::now();
        }

        if self.current_config().history_enabled {
            if let Some(store) = &self.history_store {
                if let Some(batch) = aggregator.flush() {
                    let _ = store.record_batch(&batch);
                }
            }
        }
    }

    fn run_single_tick(
        &self,
        aggregator: &mut HistoryAggregator,
        last_prune_ts: &mut Option<f64>,
        last_aux_refresh_ts: &mut Option<f64>,
    ) {
        let cfg = self.current_config();

        let hist_cfg = history_config_from_runtime(&cfg);
        if aggregator.config() != &hist_cfg {
            aggregator.set_config(hist_cfg);
        }

        let snapshot = match self.backend.sample() {
            Ok(s) => s,
            Err(err) => {
                if let Ok(mut b) = self.buffers.lock() {
                    b.last_sample_error = Some(err.to_string());
                }
                self.request_ui_repaint();
                return;
            }
        };

        let applied_count = if cfg.process_rules.iter().any(|r| r.is_enabled) {
            self.backend
                .apply_process_rules(&cfg.process_rules, &snapshot.processes)
        } else {
            0
        };

        self.mcp_state.update_snapshot(snapshot.clone());
        if let Ok(mut b) = self.buffers.lock() {
            b.push_snapshot(&snapshot);
            b.last_rules_applied = applied_count;
        }

        let now_ts = snapshot.timestamp_unix;
        if cfg.history_enabled {
            if let Some(store) = &self.history_store {
                if let Ok(outcome) = aggregator.ingest(&snapshot) {
                    let _ = store.record_outcome(&outcome);
                }
                let should_prune = last_prune_ts
                    .map(|prev| now_ts - prev >= PRUNE_INTERVAL_SECONDS)
                    .unwrap_or(false);
                if last_prune_ts.is_none() {
                    *last_prune_ts = Some(now_ts);
                }
                if should_prune {
                    if let Ok(report) = store.prune(now_ts) {
                        if let Ok(mut b) = self.buffers.lock() {
                            b.last_prune_report = Some(report);
                        }
                    }
                    *last_prune_ts = Some(now_ts);
                }
            }
        }

        let should_refresh_aux = last_aux_refresh_ts
            .map(|prev| now_ts - prev >= CACHE_REFRESH_INTERVAL_SECS)
            .unwrap_or(true);
        if should_refresh_aux {
            *last_aux_refresh_ts = Some(now_ts);
            let _ = self.refresh_services();
            let _ = self.refresh_startup_items();
        }

        self.request_ui_repaint();
    }
}

impl Drop for AppRuntime {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::SeqCst);
        self.notify_worker();
        if let Ok(mut guard) = self.worker.lock() {
            if let Some(handle) = guard.take() {
                let _ = handle.join();
            }
        }
        if let Ok(mut guard) = self.ipc_handle.lock() {
            if let Some(mut handle) = guard.take() {
                handle.shutdown();
            }
        }
    }
}
