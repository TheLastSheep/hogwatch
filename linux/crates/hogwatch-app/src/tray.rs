use std::time::Instant;

use global_hotkey::hotkey::{Code, HotKey, Modifiers};
use global_hotkey::{GlobalHotKeyEvent, GlobalHotKeyManager, HotKeyState};
use hogwatch_model::{AppSettings, TrayClickMode, TrayStyle};
use tray_icon::menu::{Menu, MenuEvent, MenuId, MenuItem, PredefinedMenuItem};
use tray_icon::{Icon, MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent};

pub use crate::tray_icons::{
    advance_running_cat_phase, render_tray_rgba, running_cat_frame_index, running_cat_step_hz,
    TrayMetrics, RUNNING_CAT_FRAME_COUNT, TRAY_ICON_SIZE, TRAY_RGBA_BYTES,
};

/// User actions emitted from the system tray icon/menu or global hotkey.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayAction {
    None,
    ToggleWindow,
    ToggleHud,
    Quit,
}

/// Manages the OS `tray-icon` handle, context menu, and `Ctrl+Shift+H` global hotkey.
pub struct TrayController {
    tray_icon: Option<TrayIcon>,
    show_hide_id: Option<MenuId>,
    toggle_hud_id: Option<MenuId>,
    quit_id: Option<MenuId>,
    hotkey_manager: Option<GlobalHotKeyManager>,
    toggle_hotkey: Option<HotKey>,
    cat_phase: f64,
    last_frame_at: Instant,
    last_render_at: Instant,
    last_style: Option<TrayStyle>,
    last_is_dark: Option<bool>,
    last_cpu_bucket: i32,
    click_mode: TrayClickMode,
    pub warning: Option<String>,
}

impl Default for TrayController {
    fn default() -> Self {
        Self::new_inactive()
    }
}

impl TrayController {
    /// Creates an inactive tray controller (no OS handles spawned; safe in tests/headless).
    pub fn new_inactive() -> Self {
        let now = Instant::now();
        Self {
            tray_icon: None,
            show_hide_id: None,
            toggle_hud_id: None,
            quit_id: None,
            hotkey_manager: None,
            toggle_hotkey: None,
            cat_phase: 0.0,
            last_frame_at: now,
            last_render_at: now,
            last_style: None,
            last_is_dark: None,
            last_cpu_bucket: -1,
            click_mode: TrayClickMode::Popover,
            warning: None,
        }
    }

    /// Initializes system tray icon and global hotkey according to `settings`, swallowing
    /// headless/display errors into `self.warning` instead of panicking.
    pub fn init(settings: &AppSettings, is_dark: bool) -> Self {
        let mut ctrl = Self::new_inactive();
        ctrl.sync_settings(settings, is_dark);
        ctrl
    }

    pub fn sync_settings(&mut self, settings: &AppSettings, is_dark: bool) {
        self.click_mode = settings.tray_click_mode;
        if settings.show_menu_bar_extra {
            if self.tray_icon.is_none() {
                self.create_tray_icon(settings.tray_style, settings.tray_click_mode, is_dark);
            } else if let Some(tray) = &self.tray_icon {
                tray.set_show_menu_on_left_click(settings.tray_click_mode == TrayClickMode::Menu);
            }
        } else {
            self.tray_icon = None;
            self.show_hide_id = None;
            self.toggle_hud_id = None;
            self.quit_id = None;
        }

        if settings.global_hotkey_enabled {
            if self.hotkey_manager.is_none() {
                self.register_hotkey();
            }
        } else {
            self.unregister_hotkey();
        }
    }

    pub fn update_telemetry(&mut self, style: TrayStyle, metrics: &TrayMetrics, is_dark: bool) {
        let now = Instant::now();
        let dt = now.duration_since(self.last_frame_at).as_secs_f64();
        self.last_frame_at = now;
        self.cat_phase =
            advance_running_cat_phase(self.cat_phase, f64::from(metrics.cpu_percent), dt);

        let Some(tray) = &self.tray_icon else {
            return;
        };

        let cpu_bucket = metrics.cpu_percent.round() as i32;
        let min_refresh = if style == TrayStyle::RunningCat {
            0.08
        } else {
            0.75
        };
        let style_changed = self.last_style != Some(style) || self.last_is_dark != Some(is_dark);
        let value_changed = cpu_bucket != self.last_cpu_bucket;
        let elapsed = now.duration_since(self.last_render_at).as_secs_f64();

        if !style_changed && !value_changed && style != TrayStyle::RunningCat {
            return;
        }
        if !style_changed && elapsed < min_refresh {
            return;
        }

        let rgba = render_tray_rgba(style, metrics, self.cat_phase, is_dark);
        if let Ok(icon) = Icon::from_rgba(rgba, TRAY_ICON_SIZE, TRAY_ICON_SIZE) {
            let _ = tray.set_icon(Some(icon));
            let _ = tray.set_tooltip(Some(format!(
                "HogWatch — CPU {:.0}% | RAM {:.0}%",
                metrics.cpu_percent, metrics.memory_percent
            )));
            self.last_render_at = now;
            self.last_style = Some(style);
            self.last_is_dark = Some(is_dark);
            self.last_cpu_bucket = cpu_bucket;
        }
    }

    /// Drains pending tray menu, tray click, and global hotkey events without blocking.
    pub fn poll_actions(&self) -> Vec<TrayAction> {
        let mut actions = Vec::new();

        while let Ok(event) = MenuEvent::receiver().try_recv() {
            if Some(&event.id) == self.show_hide_id.as_ref() {
                actions.push(TrayAction::ToggleWindow);
            } else if Some(&event.id) == self.toggle_hud_id.as_ref() {
                actions.push(TrayAction::ToggleHud);
            } else if Some(&event.id) == self.quit_id.as_ref() {
                actions.push(TrayAction::Quit);
            }
        }

        while let Ok(event) = TrayIconEvent::receiver().try_recv() {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                if should_toggle_on_tray_left_click(self.click_mode) {
                    actions.push(TrayAction::ToggleWindow);
                }
            }
        }

        while let Ok(event) = GlobalHotKeyEvent::receiver().try_recv() {
            if let Some(hk) = self.toggle_hotkey {
                if event.id == hk.id() && should_trigger_hotkey(event.state) {
                    actions.push(TrayAction::ToggleWindow);
                }
            }
        }

        actions
    }

    fn create_tray_icon(&mut self, style: TrayStyle, click_mode: TrayClickMode, is_dark: bool) {
        let menu = Menu::new();
        let show_hide = MenuItem::new("Show / Hide HogWatch", true, None);
        let toggle_hud = MenuItem::new("Toggle Desktop HUD", true, None);
        let quit = MenuItem::new("Quit HogWatch", true, None);

        self.show_hide_id = Some(show_hide.id().clone());
        self.toggle_hud_id = Some(toggle_hud.id().clone());
        self.quit_id = Some(quit.id().clone());

        if let Err(err) = menu.append_items(&[
            &show_hide,
            &toggle_hud,
            &PredefinedMenuItem::separator(),
            &quit,
        ]) {
            self.warning = Some(format!("Tray menu error: {err}"));
            return;
        }

        let rgba = render_tray_rgba(style, &TrayMetrics::default(), 0.0, is_dark);
        let icon = match Icon::from_rgba(rgba, TRAY_ICON_SIZE, TRAY_ICON_SIZE) {
            Ok(i) => i,
            Err(err) => {
                self.warning = Some(format!("Tray icon creation failed: {err}"));
                return;
            }
        };

        match TrayIconBuilder::new()
            .with_menu(Box::new(menu))
            .with_menu_on_left_click(click_mode == TrayClickMode::Menu)
            .with_tooltip("HogWatch")
            .with_icon(icon)
            .build()
        {
            Ok(tray) => {
                self.tray_icon = Some(tray);
                self.last_style = Some(style);
                self.last_is_dark = Some(is_dark);
            }
            Err(err) => {
                self.warning = Some(format!("System tray unavailable: {err}"));
            }
        }
    }

    fn register_hotkey(&mut self) {
        let manager = match GlobalHotKeyManager::new() {
            Ok(m) => m,
            Err(err) => {
                self.warning = Some(format!("Global hotkey unavailable: {err}"));
                return;
            }
        };
        let hotkey = HotKey::new(Some(Modifiers::CONTROL | Modifiers::SHIFT), Code::KeyH);
        if let Err(err) = manager.register(hotkey) {
            self.warning = Some(format!("Failed to register Ctrl+Shift+H hotkey: {err}"));
            return;
        }
        self.toggle_hotkey = Some(hotkey);
        self.hotkey_manager = Some(manager);
    }

    fn unregister_hotkey(&mut self) {
        if let (Some(mgr), Some(hk)) = (&self.hotkey_manager, self.toggle_hotkey) {
            let _ = mgr.unregister(hk);
        }
        self.toggle_hotkey = None;
        self.hotkey_manager = None;
    }
}

/// Returns `true` when left-clicking the tray icon should toggle the main window (`Popover` mode).
pub const fn should_toggle_on_tray_left_click(mode: TrayClickMode) -> bool {
    matches!(mode, TrayClickMode::Popover)
}

/// Returns `true` only on key press so Windows `Pressed` + `Released` pairs never double-toggle.
pub const fn should_trigger_hotkey(state: HotKeyState) -> bool {
    matches!(state, HotKeyState::Pressed)
}

impl Drop for TrayController {
    fn drop(&mut self) {
        self.unregister_hotkey();
    }
}
