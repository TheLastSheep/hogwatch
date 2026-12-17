use egui::{Color32, Id, Key, RichText, ViewportCommand};
use hogwatch_model::{tr, AppPage, NavPosition, PageGroup, SearchTarget};

use crate::app_state::{
    apply_navigation_shortcut, handle_window_close, HogWatchAppState, NoticeKind,
};
use crate::runtime::TelemetryBuffers;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::tray::{TrayAction, TrayMetrics};
use crate::views::{components, history, network, processes, services_startup};
use crate::widgets::{badge, filter_chip};

pub fn render_navigation_chrome(
    state: &mut HogWatchAppState,
    ctx: &egui::Context,
    theme: &ResolvedTheme,
) {
    let lang = state.settings.language;
    let bar_frame = egui::Frame::NONE
        .fill(rgba_to_color32(theme.palette.surface_card))
        .stroke(egui::Stroke::new(
            theme.geometry().card_border_width.max(0.75),
            rgba_to_color32(theme.palette.subtle_divider),
        ))
        .inner_margin(egui::Margin::symmetric(10, 8));

    match state.settings.nav_position {
        NavPosition::Top => {
            egui::TopBottomPanel::top("hogwatch_top_nav")
                .frame(bar_frame)
                .show(ctx, |ui| {
                    ui.horizontal_wrapped(|ui| {
                        ui.label(
                            RichText::new("HogWatch")
                                .strong()
                                .size(14.0)
                                .color(rgba_to_color32(theme.palette.cpu_cyan)),
                        );
                        ui.separator();
                        for page in AppPage::ALL {
                            let label =
                                format!("{} {}", page.shortcut_digit(), tr(lang, page.title_key()));
                            if filter_chip(ui, theme, &label, state.active_page == page).clicked() {
                                state.active_page = page;
                            }
                        }
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            render_nav_utility_buttons(ui, state, theme);
                        });
                    });
                });
        }
        NavPosition::Sidebar => {
            egui::SidePanel::left("hogwatch_side_nav")
                .resizable(false)
                .exact_width(172.0)
                .frame(bar_frame)
                .show(ctx, |ui| {
                    ui.label(
                        RichText::new("HogWatch")
                            .strong()
                            .size(15.0)
                            .color(rgba_to_color32(theme.palette.cpu_cyan)),
                    );
                    ui.add_space(8.0);
                    ui.label(
                        RichText::new(tr(lang, "nav.group.primary"))
                            .size(10.5)
                            .color(rgba_to_color32(theme.palette.text_muted)),
                    );
                    for page in AppPage::ALL {
                        if page.group() == PageGroup::Primary {
                            render_sidebar_nav_item(ui, state, theme, page);
                        }
                    }
                    ui.add_space(10.0);
                    ui.label(
                        RichText::new(tr(lang, "nav.group.utility"))
                            .size(10.5)
                            .color(rgba_to_color32(theme.palette.text_muted)),
                    );
                    for page in AppPage::ALL {
                        if page.group() == PageGroup::Utility {
                            render_sidebar_nav_item(ui, state, theme, page);
                        }
                    }
                    ui.with_layout(egui::Layout::bottom_up(egui::Align::LEFT), |ui| {
                        render_nav_utility_buttons(ui, state, theme);
                    });
                });
        }
    }
}

fn render_sidebar_nav_item(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    page: AppPage,
) {
    let lang = state.settings.language;
    let selected = state.active_page == page;
    let fill = if selected {
        rgba_to_color32(theme.palette.row_selected)
    } else {
        Color32::TRANSPARENT
    };
    let btn = egui::Button::new(
        RichText::new(format!(
            "{}  {}",
            page.shortcut_digit(),
            tr(lang, page.title_key())
        ))
        .size(12.0)
        .color(rgba_to_color32(theme.palette.text_primary)),
    )
    .min_size(egui::vec2(148.0, 28.0))
    .fill(fill)
    .corner_radius(theme.badge_corner_radius());
    if ui.add(btn).clicked() {
        state.active_page = page;
    }
}

fn render_nav_utility_buttons(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    if state.active_page.has_inspector_pane() {
        let lbl = if state.inspector_open {
            "Hide Inspector"
        } else {
            "Inspector"
        };
        if filter_chip(ui, theme, lbl, state.inspector_open).clicked() {
            state.inspector_open = !state.inspector_open;
        }
    }
    if filter_chip(ui, theme, "HUD", state.settings.desktop_hud.enabled).clicked() {
        state.settings.desktop_hud.enabled = !state.settings.desktop_hud.enabled;
        state.mark_settings_changed(true);
    }
}

pub fn render_notices_bar(ui: &mut egui::Ui, state: &mut HogWatchAppState, theme: &ResolvedTheme) {
    let notices = state.notices.clone();
    for notice in notices {
        let accent = match notice.kind {
            NoticeKind::Info => rgba_to_color32(theme.palette.cpu_cyan),
            NoticeKind::Warning => rgba_to_color32(theme.palette.disk_amber),
            NoticeKind::Error => rgba_to_color32(theme.palette.destructive_red),
        };
        egui::Frame::NONE
            .fill(rgba_to_color32(theme.palette.elevated))
            .stroke(egui::Stroke::new(1.0_f32, accent))
            .corner_radius(theme.badge_corner_radius())
            .inner_margin(egui::Margin::symmetric(8, 4))
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    badge(
                        ui,
                        theme,
                        match notice.kind {
                            NoticeKind::Info => "INFO",
                            NoticeKind::Warning => "WARN",
                            NoticeKind::Error => "ERR",
                        },
                        rgba_to_color32(theme.palette.surface_card),
                        accent,
                    );
                    ui.label(RichText::new(&notice.text).size(11.5));
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui.small_button("×").clicked() {
                            state.dismiss_notice(notice.id);
                        }
                    });
                });
            });
        ui.add_space(4.0);
    }
}

pub fn render_contextual_search_bar(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    if state.active_page.search_target() == SearchTarget::None {
        return;
    }
    let lang = state.settings.language;
    let search_id = Id::new("hogwatch_contextual_search");
    ui.horizontal(|ui| {
        ui.label(
            RichText::new(tr(lang, "common.search"))
                .size(11.5)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        let edit = egui::TextEdit::singleline(&mut state.search_query)
            .id(search_id)
            .desired_width(280.0)
            .hint_text(tr(lang, "process.search_placeholder"));
        let resp = ui.add(edit);
        if state.focus_search_requested {
            resp.request_focus();
            state.focus_search_requested = false;
        }
        if !state.search_query.is_empty() && ui.small_button("×").clicked() {
            state.search_query.clear();
        }
    });
    ui.add_space(6.0);
}

pub fn render_inspector_panel(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
) {
    let snap = buffers.latest_snapshot.as_ref();
    ui.horizontal(|ui| {
        ui.label(RichText::new("Inspector").strong().size(13.0));
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.small_button("×").clicked() {
                state.inspector_open = false;
            }
        });
    });
    ui.separator();

    match state.active_page {
        AppPage::Processes => processes::render_process_inspector(ui, state, theme, snap),
        AppPage::History => history::render_history_inspector(ui, state, theme),
        AppPage::Network => network::render_network_inspector(ui, state, theme, snap),
        AppPage::Services => services_startup::render_services_inspector(ui, state, theme, buffers),
        AppPage::Startup => services_startup::render_startup_inspector(ui, state, theme, buffers),
        _ => {}
    }
}

pub fn render_terminate_confirm_modal(
    ctx: &egui::Context,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    let Some((pid, name)) = state.processes.pending_terminate.clone() else {
        return;
    };
    let lang = state.settings.language;
    egui::Window::new(tr(lang, "process.terminate"))
        .collapsible(false)
        .resizable(false)
        .anchor(egui::Align2::CENTER_CENTER, [0.0, 0.0])
        .show(ctx, |ui| {
            ui.label(RichText::new(format!("{name} (PID {pid})")).strong());
            ui.label(tr(lang, "process.confirm_terminate"));
            ui.add_space(8.0);
            ui.horizontal(|ui| {
                if ui.button(tr(lang, "common.cancel")).clicked() {
                    state.processes.pending_terminate = None;
                }
                let confirm_btn = egui::Button::new(
                    RichText::new(tr(lang, "common.confirm")).color(Color32::WHITE),
                )
                .fill(rgba_to_color32(theme.palette.destructive_red));
                if ui.add(confirm_btn).clicked() {
                    state.processes.pending_terminate = None;
                    match state.runtime.terminate_process(pid) {
                        Ok(()) => {
                            if state.active_page == AppPage::Components {
                                components::run_lock_query(state);
                            }
                        }
                        Err(err) => state.push_notice(NoticeKind::Error, err.to_string()),
                    }
                }
            });
        });
}

pub fn handle_keyboard_shortcuts(state: &mut HogWatchAppState, ctx: &egui::Context) {
    let (ctrl_or_cmd, digit, f_pressed) = ctx.input(|i| {
        let mod_pressed = i.modifiers.ctrl || i.modifiers.command;
        let d = [
            (Key::Num1, 1),
            (Key::Num2, 2),
            (Key::Num3, 3),
            (Key::Num4, 4),
            (Key::Num5, 5),
            (Key::Num6, 6),
            (Key::Num7, 7),
            (Key::Num8, 8),
            (Key::Num9, 9),
        ]
        .into_iter()
        .find_map(|(k, v)| i.key_pressed(k).then_some(v));
        (mod_pressed, d, i.key_pressed(Key::F))
    });

    apply_navigation_shortcut(
        &mut state.active_page,
        &mut state.focus_search_requested,
        ctrl_or_cmd,
        digit,
        f_pressed,
    );
}

pub fn handle_tray_and_close_events(state: &mut HogWatchAppState, ctx: &egui::Context) {
    for action in state.tray.poll_actions() {
        match action {
            TrayAction::None => {}
            TrayAction::ToggleWindow => {
                state.window_visible = !state.window_visible;
                ctx.send_viewport_cmd(ViewportCommand::Visible(state.window_visible));
                if state.window_visible {
                    ctx.send_viewport_cmd(ViewportCommand::Focus);
                }
                state
                    .runtime
                    .sync_settings(&state.settings, state.window_visible);
            }
            TrayAction::ToggleHud => {
                state.settings.desktop_hud.enabled = !state.settings.desktop_hud.enabled;
                state.mark_settings_changed(true);
            }
            TrayAction::Quit => {
                state.allow_quit = true;
                ctx.send_viewport_cmd(ViewportCommand::Close);
            }
        }
    }

    if ctx.input(|i| i.viewport().close_requested())
        && !handle_window_close(
            state.settings.keep_in_menu_bar_on_close,
            state.allow_quit,
            &mut state.window_visible,
        )
    {
        ctx.send_viewport_cmd(ViewportCommand::CancelClose);
        ctx.send_viewport_cmd(ViewportCommand::Visible(false));
        state
            .runtime
            .sync_settings(&state.settings, state.window_visible);
    }
}

pub fn update_tray_from_buffers(
    state: &mut HogWatchAppState,
    buffers: &TelemetryBuffers,
    theme: &ResolvedTheme,
) {
    state.tray.sync_settings(&state.settings, theme.is_dark);
    let metrics = TrayMetrics {
        cpu_percent: buffers
            .latest_snapshot
            .as_ref()
            .map(|s| s.cpu.total_percent as f32)
            .unwrap_or(0.0),
        memory_percent: buffers
            .latest_snapshot
            .as_ref()
            .map(|s| s.memory.used_percent as f32)
            .unwrap_or(0.0),
        cpu_history: buffers.cpu_history.iter().copied().collect(),
        mem_history: buffers.mem_history.iter().copied().collect(),
    };
    state
        .tray
        .update_telemetry(state.settings.tray_style, &metrics, theme.is_dark);
}

pub fn apply_native_backdrop_if_needed(
    state: &mut HogWatchAppState,
    frame: &eframe::Frame,
    theme: &ResolvedTheme,
) {
    let target = (theme.style, theme.is_dark);
    if state.last_backdrop_applied == Some(target) {
        return;
    }
    if let Some(hwnd) = current_native_hwnd(frame) {
        let _ = state
            .runtime
            .apply_window_backdrop(hwnd, theme.style, theme.is_dark);
        state.last_backdrop_applied = Some(target);
    }
}

#[cfg(windows)]
fn current_native_hwnd(frame: &eframe::Frame) -> Option<isize> {
    use raw_window_handle::{HasWindowHandle, RawWindowHandle};
    let handle = frame.window_handle().ok()?;
    match handle.as_raw() {
        RawWindowHandle::Win32(win32) => Some(win32.hwnd.get()),
        _ => None,
    }
}

#[cfg(not(windows))]
fn current_native_hwnd(_frame: &eframe::Frame) -> Option<isize> {
    None
}

pub fn capture_window_frame(state: &mut HogWatchAppState, ctx: &egui::Context) {
    let (outer, maximized) = ctx.input(|i| {
        (
            i.viewport().outer_rect,
            i.viewport().maximized.unwrap_or(false),
        )
    });
    if let Some(rect) = outer {
        let next = hogwatch_model::WindowFrame {
            x: f64::from(rect.min.x),
            y: f64::from(rect.min.y),
            width: f64::from(rect.width()),
            height: f64::from(rect.height()),
            maximized,
        };
        if state.settings.window_frame.as_ref() != Some(&next) {
            state.settings.window_frame = Some(next);
            state.settings_dirty_at = Some(std::time::Instant::now());
        }
    }
}
