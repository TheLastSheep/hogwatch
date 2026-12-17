use std::process::ExitCode;

use hogwatch_app::app_state::HogWatchAppState;
use hogwatch_app::cli::{parse_args, usage_text};
use hogwatch_app::runtime::AppRuntime;
use hogwatch_app::theme_egui::{configure_fonts, resolve_is_dark};
use hogwatch_app::tray::{render_tray_rgba, TrayController, TrayMetrics, TRAY_ICON_SIZE};
use hogwatch_app::views::HogWatchEframeApp;
use hogwatch_history::HistoryStore;
use hogwatch_mcp::{run_mcp_stdio_bridge, try_acquire_single_instance};
use hogwatch_model::{SettingsLoadResult, SettingsStore, TrayStyle};
use hogwatch_win_sys::{create_platform_backend, host_supports_system_backdrop};

fn main() -> ExitCode {
    let opts = match parse_args(std::env::args().skip(1)) {
        Ok(o) => o,
        Err(err) => {
            eprintln!("{err}\n\n{}", usage_text());
            return ExitCode::from(2);
        }
    };

    if opts.help {
        println!("{}", usage_text());
        return ExitCode::SUCCESS;
    }
    if opts.version {
        println!("hogwatch-app {}", env!("CARGO_PKG_VERSION"));
        return ExitCode::SUCCESS;
    }

    if opts.mcp {
        return match run_mcp_stdio_bridge() {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("HogWatch MCP stdio bridge error: {err}");
                ExitCode::from(1)
            }
        };
    }

    let _single_instance_guard = match try_acquire_single_instance() {
        Ok(Some(guard)) => Some(guard),
        Ok(None) => {
            eprintln!("HogWatch is already running for this user session.");
            return ExitCode::SUCCESS;
        }
        Err(err) => {
            eprintln!("Warning: unable to acquire single-instance lock: {err}");
            None
        }
    };

    let (settings_store, settings_load) = load_settings_with_fallback();
    let (history_store, history_fallback_warning) = open_history_with_fallback();
    let backend = create_platform_backend();
    let runtime = AppRuntime::start(
        backend,
        history_store,
        &settings_load.settings,
        !opts.hidden,
    );

    let initial_dark = resolve_is_dark(settings_load.settings.theme_mode, true);
    let tray = TrayController::init(&settings_load.settings, initial_dark);
    let icon_rgba = render_tray_rgba(
        TrayStyle::AppIcon,
        &TrayMetrics::default(),
        0.0,
        initial_dark,
    );

    let mut viewport = egui::ViewportBuilder::default()
        .with_title("HogWatch")
        .with_icon(egui::IconData {
            rgba: icon_rgba,
            width: TRAY_ICON_SIZE,
            height: TRAY_ICON_SIZE,
        })
        .with_inner_size([1240.0_f32, 820.0_f32])
        .with_min_inner_size([860.0_f32, 560.0_f32])
        .with_transparent(host_supports_system_backdrop())
        .with_visible(!opts.hidden);

    if let Some(frame) = &settings_load.settings.window_frame {
        if frame.width >= 600.0 && frame.height >= 400.0 {
            viewport = viewport
                .with_position([frame.x as f32, frame.y as f32])
                .with_inner_size([frame.width as f32, frame.height as f32]);
        }
        if frame.maximized {
            viewport = viewport.with_maximized(true);
        }
    }

    let native_options = eframe::NativeOptions {
        viewport,
        hardware_acceleration: eframe::HardwareAcceleration::Preferred,
        ..Default::default()
    };

    let app_state = HogWatchAppState::new(
        runtime.clone(),
        settings_load,
        settings_store,
        history_fallback_warning,
        tray,
        opts.hidden,
    );

    let gui_res = eframe::run_native(
        "HogWatch",
        native_options,
        Box::new(move |cc| {
            configure_fonts(&cc.egui_ctx);
            Ok(Box::new(HogWatchEframeApp::new(app_state)))
        }),
    );

    runtime.shutdown();

    match gui_res {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("HogWatch GUI error: {err}");
            ExitCode::from(1)
        }
    }
}

fn load_settings_with_fallback() -> (Option<SettingsStore>, SettingsLoadResult) {
    match SettingsStore::with_default_path() {
        Ok(store) => match store.load_with_status() {
            Ok(res) => (Some(store), res),
            Err(err) => {
                eprintln!("Warning: settings load failed ({err}); using defaults.");
                (
                    Some(store),
                    SettingsLoadResult {
                        settings: Default::default(),
                        recovered_from_corrupt: false,
                        corrupt_backup_path: None,
                    },
                )
            }
        },
        Err(err) => {
            eprintln!("Warning: settings path unavailable ({err}); using defaults.");
            (
                None,
                SettingsLoadResult {
                    settings: Default::default(),
                    recovered_from_corrupt: false,
                    corrupt_backup_path: None,
                },
            )
        }
    }
}

fn open_history_with_fallback() -> (Option<HistoryStore>, Option<String>) {
    match HistoryStore::open_default() {
        Ok(store) => (Some(store), None),
        Err(disk_err) => match HistoryStore::open_in_memory() {
            Ok(mem_store) => (
                Some(mem_store),
                Some(format!(
                    "Default SQLite history path failed ({disk_err}); running with temporary in-memory history."
                )),
            ),
            Err(mem_err) => (
                None,
                Some(format!(
                    "History disabled: disk ({disk_err}) and in-memory ({mem_err}) open failed."
                )),
            ),
        },
    }
}
