use std::time::Instant;

use egui::RichText;
use hogwatch_model::settings::{
    BACKGROUND_SAMPLE_INTERVAL_MAX, BACKGROUND_SAMPLE_INTERVAL_MIN, HISTORY_RETENTION_MAX_DAYS,
    HISTORY_RETENTION_MIN_DAYS, SAMPLE_INTERVAL_MAX, SAMPLE_INTERVAL_MIN,
};
use hogwatch_model::{
    tr, AppLanguage, AppThemeMode, ByteUnitMode, NavPosition, NetRateUnitMode, OverviewStripMode,
    SystemSnapshot, TrayClickMode,
};

use crate::app_state::{
    current_unix_seconds, mcp_client_config_snippet, HogWatchAppState, NoticeKind,
};
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::views::settings_gallery::{
    render_export_import_panel, render_hud_settings_card, render_theme_gallery,
    render_tray_style_gallery,
};
use crate::widgets::{badge, filter_chip, themed_card};

pub fn render_settings_view(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    snapshot: Option<&SystemSnapshot>,
) {
    let lang = state.settings.language;
    let cpu_pct = snapshot.map(|s| s.cpu.total_percent as f32).unwrap_or(24.0);
    let mem_pct = snapshot
        .map(|s| s.memory.used_percent as f32)
        .unwrap_or(52.0);
    let mut changed_immediate = false;
    let mut changed_debounced = false;

    egui::ScrollArea::vertical().show(ui, |ui| {
        // 1. General & Units
        themed_card(ui, theme, Some("General, Units & Layout"), |ui| {
            ui.horizontal_wrapped(|ui| {
                ui.label(tr(lang, "settings.language"));
                for (l, label) in [
                    (AppLanguage::ZhHans, "简体中文"),
                    (AppLanguage::En, "English"),
                ] {
                    if filter_chip(ui, theme, label, state.settings.language == l).clicked() {
                        state.settings.language = l;
                        changed_immediate = true;
                    }
                }
                ui.separator();
                ui.label(tr(lang, "settings.theme_mode"));
                for (m, key) in [
                    (AppThemeMode::System, "theme.mode.system"),
                    (AppThemeMode::Dark, "theme.mode.dark"),
                    (AppThemeMode::Light, "theme.mode.light"),
                ] {
                    if filter_chip(ui, theme, tr(lang, key), state.settings.theme_mode == m)
                        .clicked()
                    {
                        state.settings.theme_mode = m;
                        changed_immediate = true;
                    }
                }
            });

            ui.add_space(6.0);
            ui.horizontal_wrapped(|ui| {
                ui.label(tr(lang, "settings.nav_position"));
                for (pos, key) in [
                    (NavPosition::Top, "nav_pos.top"),
                    (NavPosition::Sidebar, "nav_pos.sidebar"),
                ] {
                    if filter_chip(ui, theme, tr(lang, key), state.settings.nav_position == pos)
                        .clicked()
                    {
                        state.settings.nav_position = pos;
                        changed_immediate = true;
                    }
                }
                ui.separator();
                ui.label(tr(lang, "settings.overview_strip"));
                for (mode, key) in [
                    (OverviewStripMode::Auto, "strip.auto"),
                    (OverviewStripMode::Always, "strip.always"),
                    (OverviewStripMode::Hidden, "strip.hidden"),
                ] {
                    if filter_chip(
                        ui,
                        theme,
                        tr(lang, key),
                        state.settings.overview_strip_mode == mode,
                    )
                    .clicked()
                    {
                        state.settings.overview_strip_mode = mode;
                        changed_immediate = true;
                    }
                }
            });

            ui.add_space(6.0);
            ui.horizontal_wrapped(|ui| {
                ui.label(tr(lang, "settings.byte_unit"));
                for (bm, lbl) in [
                    (ByteUnitMode::Iec, "IEC (KiB/MiB)"),
                    (ByteUnitMode::Binary, "Binary (KB/1024)"),
                    (ByteUnitMode::Decimal, "Decimal (KB/1000)"),
                ] {
                    if filter_chip(ui, theme, lbl, state.settings.byte_unit_mode == bm).clicked() {
                        state.settings.byte_unit_mode = bm;
                        changed_immediate = true;
                    }
                }
                ui.separator();
                ui.label(tr(lang, "settings.net_rate_unit"));
                for (rm, lbl) in [
                    (NetRateUnitMode::BytesPerSec, "B/s"),
                    (NetRateUnitMode::BitsPerSec, "bps"),
                ] {
                    if filter_chip(ui, theme, lbl, state.settings.net_rate_unit_mode == rm)
                        .clicked()
                    {
                        state.settings.net_rate_unit_mode = rm;
                        changed_immediate = true;
                    }
                }
                if ui
                    .checkbox(
                        &mut state.settings.temperature_fahrenheit,
                        tr(lang, "settings.temp_fahrenheit"),
                    )
                    .changed()
                {
                    changed_immediate = true;
                }
            });
        });

        ui.add_space(10.0);

        // 2. Sampling, Tray & Behaviour
        themed_card(ui, theme, Some("Sampling, Tray & Window Behaviour"), |ui| {
            ui.horizontal(|ui| {
                ui.label(tr(lang, "settings.sample_interval"));
                if ui
                    .add(
                        egui::Slider::new(
                            &mut state.settings.sample_interval_seconds,
                            SAMPLE_INTERVAL_MIN..=SAMPLE_INTERVAL_MAX,
                        )
                        .logarithmic(true)
                        .suffix(" s"),
                    )
                    .changed()
                {
                    changed_debounced = true;
                }
            });
            ui.horizontal(|ui| {
                ui.label(tr(lang, "settings.bg_sample_interval"));
                if ui
                    .add(
                        egui::Slider::new(
                            &mut state.settings.background_sample_interval_seconds,
                            BACKGROUND_SAMPLE_INTERVAL_MIN..=BACKGROUND_SAMPLE_INTERVAL_MAX,
                        )
                        .logarithmic(true)
                        .suffix(" s"),
                    )
                    .changed()
                {
                    changed_debounced = true;
                }
            });
            ui.horizontal_wrapped(|ui| {
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.show_menu_bar_extra,
                        tr(lang, "settings.show_tray"),
                    )
                    .changed();
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.keep_in_menu_bar_on_close,
                        tr(lang, "settings.keep_in_tray"),
                    )
                    .changed();
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.global_hotkey_enabled,
                        tr(lang, "settings.global_hotkey"),
                    )
                    .changed();
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.launch_at_login,
                        tr(lang, "settings.launch_at_login"),
                    )
                    .changed();
            });
            ui.horizontal_wrapped(|ui| {
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.show_kernel_cpu_overlay,
                        tr(lang, "settings.show_kernel_cpu"),
                    )
                    .changed();
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.compact_process_rows,
                        tr(lang, "settings.compact_rows"),
                    )
                    .changed();
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.confirm_process_termination,
                        tr(lang, "settings.confirm_terminate"),
                    )
                    .changed();
            });
            ui.add_space(4.0);
            ui.horizontal_wrapped(|ui| {
                let (lbl_click, lbl_popover, lbl_menu) = match lang {
                    AppLanguage::ZhHans => ("托盘点击行为", "弹出 / 切换主窗", "直接打开菜单"),
                    AppLanguage::En => ("Tray Click Mode", "Popover / Toggle", "Menu"),
                };
                ui.label(lbl_click);
                for (mode, lbl) in [
                    (TrayClickMode::Popover, lbl_popover),
                    (TrayClickMode::Menu, lbl_menu),
                ] {
                    if filter_chip(ui, theme, lbl, state.settings.tray_click_mode == mode).clicked()
                    {
                        state.settings.tray_click_mode = mode;
                        changed_immediate = true;
                    }
                }
            });
        });

        ui.add_space(10.0);

        // 3. 7-Theme Style Live Gallery
        render_theme_gallery(ui, state, theme);

        ui.add_space(10.0);

        // 4. 5-Tray Style Live Previews
        render_tray_style_gallery(ui, state, theme, cpu_pct, mem_pct);

        ui.add_space(10.0);

        // 5. Desktop Floating HUD Config
        let (hud_imm, hud_deb) = render_hud_settings_card(ui, state, theme);
        changed_immediate |= hud_imm;
        changed_debounced |= hud_deb;

        ui.add_space(10.0);

        // 6. AI MCP Bridge & History Maintenance
        ui.columns(2, |cols| {
            themed_card(
                &mut cols[0],
                theme,
                Some(tr(lang, "settings.ai_access")),
                |ui| {
                    if ui
                        .checkbox(
                            &mut state.settings.ai_access_enabled,
                            tr(lang, "settings.ai_access"),
                        )
                        .changed()
                    {
                        changed_immediate = true;
                    }
                    let ipc = state.runtime.ipc_status();
                    ui.horizontal(|ui| {
                        badge(
                            ui,
                            theme,
                            if ipc.active {
                                "IPC Active"
                            } else {
                                "IPC Offline"
                            },
                            rgba_to_color32(theme.palette.elevated),
                            if ipc.active {
                                rgba_to_color32(theme.palette.network_emerald)
                            } else {
                                rgba_to_color32(theme.palette.text_muted)
                            },
                        );
                        if let Some(ep) = &ipc.endpoint {
                            ui.label(RichText::new(ep).size(10.5).monospace());
                        }
                    });
                    if let Some(err) = &ipc.last_error {
                        ui.label(
                            RichText::new(err)
                                .size(10.5)
                                .color(rgba_to_color32(theme.palette.destructive_red)),
                        );
                    }
                    let snippet = mcp_client_config_snippet();
                    ui.add_space(4.0);
                    ui.label(RichText::new(snippet.clone()).size(10.5).monospace());
                    ui.horizontal(|ui| {
                        if ui.button("Copy MCP Snippet").clicked() {
                            ui.ctx().copy_text(snippet);
                            state.settings_ui.mcp_copied_at = Some(Instant::now());
                        }
                        if state
                            .settings_ui
                            .mcp_copied_at
                            .is_some_and(|t| t.elapsed().as_secs_f32() < 3.0)
                        {
                            ui.label(
                                RichText::new("Copied!")
                                    .size(11.0)
                                    .color(rgba_to_color32(theme.palette.network_emerald)),
                            );
                        }
                    });
                },
            );

            themed_card(&mut cols[1], theme, Some("SQLite History Storage"), |ui| {
                changed_immediate |= ui
                    .checkbox(
                        &mut state.settings.history_enabled,
                        tr(lang, "settings.history_enabled"),
                    )
                    .changed();
                ui.horizontal(|ui| {
                    ui.label(tr(lang, "settings.history_retention"));
                    let mut days = state.settings.history_retention_days as i32;
                    if ui
                        .add(egui::DragValue::new(&mut days).range(
                            HISTORY_RETENTION_MIN_DAYS as i32..=HISTORY_RETENTION_MAX_DAYS as i32,
                        ))
                        .changed()
                    {
                        state.settings.history_retention_days = days as u32;
                        changed_immediate = true;
                    }
                });
                ui.horizontal(|ui| {
                    if ui.button("Prune Expired Now").clicked() {
                        if let Some(store) = state.runtime.history_store() {
                            match store.prune(current_unix_seconds()) {
                                Ok(rep) => {
                                    state.history.dirty = true;
                                    state.push_notice(
                                        NoticeKind::Info,
                                        format!(
                                            "Pruned {} frames, {} process rows, {} gaps.",
                                            rep.frames_deleted,
                                            rep.processes_deleted,
                                            rep.gaps_deleted
                                        ),
                                    );
                                }
                                Err(err) => state.push_notice(NoticeKind::Error, err.to_string()),
                            }
                        }
                    }
                    if ui.button(tr(lang, "history.clear_all")).clicked() {
                        if let Some(store) = state.runtime.history_store() {
                            match store.clear_all() {
                                Ok(()) => {
                                    state.history.dirty = true;
                                    state.push_notice(
                                        NoticeKind::Info,
                                        "Cleared all history tables.",
                                    );
                                }
                                Err(err) => state.push_notice(NoticeKind::Error, err.to_string()),
                            }
                        }
                    }
                });
            });
        });

        ui.add_space(10.0);

        // 7. Export / Import
        render_export_import_panel(ui, state, theme);
    });

    if changed_immediate {
        state.mark_settings_changed(true);
    } else if changed_debounced {
        state.mark_settings_changed(false);
    }
}
