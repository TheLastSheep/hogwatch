use egui::{ColorImage, RichText, Sense, Stroke, TextureOptions, Vec2};
use hogwatch_model::settings::{HUD_OPACITY_MAX, HUD_OPACITY_MIN};
use hogwatch_model::{
    tr, AppLanguage, AppSettings, AppThemeStyle, ThemeRegistry, TrayStyle,
    HUD_CRITICAL_THRESHOLD_MAX, HUD_CRITICAL_THRESHOLD_MIN, HUD_WARNING_THRESHOLD_MAX,
    HUD_WARNING_THRESHOLD_MIN,
};

use crate::app_state::HogWatchAppState;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::tray::{render_tray_rgba, TrayMetrics, TRAY_ICON_SIZE};
use crate::widgets::{badge, themed_card};

/// Renders the interactive 7-Theme Style live gallery preview cards.
pub fn render_theme_gallery(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    let lang = state.settings.language;
    let registry = ThemeRegistry::embedded();

    themed_card(ui, theme, Some(tr(lang, "settings.theme_style")), |ui| {
        egui::Grid::new("theme_gallery_grid")
            .num_columns(4)
            .spacing([8.0, 8.0])
            .show(ui, |ui| {
                for (idx, style) in AppThemeStyle::ALL.iter().copied().enumerate() {
                    let spec = registry.style(style);
                    let pal = spec.palette(theme.is_dark);
                    let selected = state.settings.theme_style == style;
                    let card_r = spec.geometry.card_radius(8.0).clamp(0.0, 20.0) as u8;
                    let border_col = if selected {
                        rgba_to_color32(theme.palette.cpu_cyan)
                    } else {
                        rgba_to_color32(pal.border)
                    };
                    let border_w = if selected {
                        (spec.geometry.card_border_width + 1.0).max(2.0)
                    } else {
                        spec.geometry.card_border_width.max(0.75)
                    };

                    let resp = egui::Frame::NONE
                        .fill(rgba_to_color32(pal.window_bg))
                        .stroke(Stroke::new(border_w, border_col))
                        .corner_radius(egui::CornerRadius::same(card_r))
                        .inner_margin(egui::Margin::same(8))
                        .show(ui, |ui| {
                            ui.set_min_width(150.0);
                            ui.label(
                                RichText::new(&spec.display_name)
                                    .size(11.5)
                                    .strong()
                                    .color(rgba_to_color32(pal.text_primary)),
                            );
                            ui.add_space(4.0);
                            egui::Frame::NONE
                                .fill(rgba_to_color32(pal.surface_card))
                                .stroke(Stroke::new(
                                    spec.geometry.card_border_width,
                                    rgba_to_color32(pal.border),
                                ))
                                .corner_radius(egui::CornerRadius::same(card_r.min(10)))
                                .inner_margin(egui::Margin::same(6))
                                .show(ui, |ui| {
                                    ui.horizontal(|ui| {
                                        for col in [
                                            pal.cpu_cyan,
                                            pal.memory_purple,
                                            pal.network_emerald,
                                            pal.disk_amber,
                                        ] {
                                            let (rect, _) = ui.allocate_exact_size(
                                                Vec2::new(18.0, 8.0),
                                                Sense::hover(),
                                            );
                                            ui.painter().rect_filled(
                                                rect,
                                                egui::CornerRadius::same(
                                                    spec.geometry.badge_corner_radius.min(8.0)
                                                        as u8,
                                                ),
                                                rgba_to_color32(col),
                                            );
                                        }
                                    });
                                });
                        })
                        .response
                        .interact(Sense::click());

                    if resp.clicked() {
                        state.settings.theme_style = style;
                        state.mark_settings_changed(true);
                    }
                    if (idx + 1) % 4 == 0 {
                        ui.end_row();
                    }
                }
            });
    });
}

/// Renders live 32x32 RGBA previews for all 5 `TrayStyle`s using `tray::render_tray_rgba`.
pub fn render_tray_style_gallery(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    cpu_pct: f32,
    mem_pct: f32,
) {
    let lang = state.settings.language;
    let metrics = TrayMetrics {
        cpu_percent: cpu_pct,
        memory_percent: mem_pct,
        cpu_history: vec![18.0, 26.0, 42.0, 35.0, 58.0, 48.0, 62.0, cpu_pct],
        mem_history: vec![mem_pct; 8],
    };

    themed_card(ui, theme, Some(tr(lang, "settings.tray_style")), |ui| {
        ui.horizontal_wrapped(|ui| {
            for style in TrayStyle::ALL {
                let rgba = render_tray_rgba(style, &metrics, 1.0, theme.is_dark);
                let img = ColorImage::from_rgba_unmultiplied(
                    [TRAY_ICON_SIZE as usize, TRAY_ICON_SIZE as usize],
                    &rgba,
                );
                let tex = state
                    .settings_ui
                    .tray_textures
                    .entry(style)
                    .or_insert_with(|| {
                        ui.ctx().load_texture(
                            format!("tray_preview_{style:?}"),
                            img.clone(),
                            TextureOptions::NEAREST,
                        )
                    });
                tex.set(img, TextureOptions::NEAREST);

                let selected = state.settings.tray_style == style;
                let frame = if selected {
                    egui::Frame::NONE
                        .fill(rgba_to_color32(theme.palette.row_selected))
                        .stroke(Stroke::new(
                            1.5_f32,
                            rgba_to_color32(theme.palette.cpu_cyan),
                        ))
                        .corner_radius(theme.card_corner_radius(8.0))
                        .inner_margin(egui::Margin::same(8))
                } else {
                    theme.elevated_frame(8.0)
                };

                let resp = frame
                    .show(ui, |ui| {
                        ui.vertical_centered(|ui| {
                            ui.image((tex.id(), Vec2::new(32.0, 32.0)));
                            ui.add_space(4.0);
                            ui.label(RichText::new(tray_style_label(lang, style)).size(11.0));
                        });
                    })
                    .response
                    .interact(Sense::click());
                if resp.clicked() {
                    state.settings.tray_style = style;
                    state.mark_settings_changed(true);
                }
            }
        });
    });
}

/// Renders portable JSON export/import (`SettingsExportEnvelope` v1) & Reset controls.
pub fn render_export_import_panel(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    let lang = state.settings.language;

    themed_card(
        ui,
        theme,
        Some("Settings Portability (SettingsExportEnvelope v1)"),
        |ui| {
            ui.horizontal_wrapped(|ui| {
                if ui.button(tr(lang, "settings.export")).clicked() {
                    if let Some(store) = &state.settings_store {
                        match store.export_json(&state.settings) {
                            Ok(json) => {
                                state.settings_ui.export_json = json;
                                state.settings_ui.status_message =
                                    Some((true, "Exported v1 envelope JSON.".into()));
                            }
                            Err(err) => {
                                state.settings_ui.status_message = Some((false, err.to_string()));
                            }
                        }
                    } else {
                        let env = hogwatch_model::SettingsExportEnvelope {
                            schema_version: hogwatch_model::SETTINGS_SCHEMA_VERSION,
                            exported_at: chrono::Utc::now(),
                            settings: hogwatch_model::ExportableSettings::from(&state.settings),
                        };
                        if let Ok(json) = serde_json::to_string_pretty(&env) {
                            state.settings_ui.export_json = json;
                        }
                    }
                }

                if !state.settings_ui.export_json.is_empty()
                    && ui.button(tr(lang, "common.copy")).clicked()
                {
                    ui.ctx().copy_text(state.settings_ui.export_json.clone());
                    state.settings_ui.status_message =
                        Some((true, "Copied exported JSON to clipboard.".into()));
                }

                if ui.button(tr(lang, "settings.import")).clicked() {
                    let bytes = state.settings_ui.import_json.as_bytes();
                    let res = if let Some(store) = &state.settings_store {
                        store.import_envelope(&state.settings, bytes)
                    } else {
                        hogwatch_model::SettingsStore::new("memory.json")
                            .import_envelope(&state.settings, bytes)
                    };
                    match res {
                        Ok(merged) => {
                            state.settings = merged;
                            state.mark_settings_changed(true);
                            state.settings_ui.status_message = Some((
                                true,
                                "Imported settings (6 machine-local fields preserved).".into(),
                            ));
                        }
                        Err(err) => {
                            state.settings_ui.status_message = Some((false, err.to_string()));
                        }
                    }
                }

                if ui.button(tr(lang, "settings.reset")).clicked() {
                    let preserved = state.settings.clone();
                    let mut defaults = AppSettings {
                        history_folder: preserved.history_folder,
                        launch_at_login: preserved.launch_at_login,
                        ai_access_enabled: preserved.ai_access_enabled,
                        window_frame: preserved.window_frame,
                        ..Default::default()
                    };
                    defaults.desktop_hud.origin_x = preserved.desktop_hud.origin_x;
                    defaults.desktop_hud.origin_y = preserved.desktop_hud.origin_y;
                    state.settings = defaults;
                    state.mark_settings_changed(true);
                    state.settings_ui.status_message =
                        Some((true, "Restored default settings.".into()));
                }
            });

            if let Some((ok, msg)) = &state.settings_ui.status_message {
                ui.add_space(4.0);
                badge(
                    ui,
                    theme,
                    msg,
                    rgba_to_color32(theme.palette.elevated),
                    if *ok {
                        rgba_to_color32(theme.palette.network_emerald)
                    } else {
                        rgba_to_color32(theme.palette.destructive_red)
                    },
                );
            }

            if !state.settings_ui.export_json.is_empty() {
                ui.add_space(6.0);
                ui.label(RichText::new("Exported JSON:").size(11.0));
                egui::ScrollArea::vertical()
                    .id_salt("export_json_scroll")
                    .max_height(110.0)
                    .show(ui, |ui| {
                        ui.add(
                            egui::TextEdit::multiline(&mut state.settings_ui.export_json)
                                .code_editor()
                                .desired_width(f32::INFINITY),
                        );
                    });
            }

            ui.add_space(6.0);
            ui.label(RichText::new("Paste SettingsExportEnvelope v1 JSON to import:").size(11.0));
            egui::ScrollArea::vertical()
                .id_salt("import_json_scroll")
                .max_height(110.0)
                .show(ui, |ui| {
                    ui.add(
                        egui::TextEdit::multiline(&mut state.settings_ui.import_json)
                            .code_editor()
                            .desired_width(f32::INFINITY)
                            .hint_text(
                                r#"{"schemaVersion": 1, "exportedAt": "...", "settings": {...}}"#,
                            ),
                    );
                });
        },
    );
}

/// Renders Desktop Floating HUD configuration controls including `show_temp_power` and thresholds.
/// Returns `(changed_immediate, changed_debounced)`.
pub fn render_hud_settings_card(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) -> (bool, bool) {
    let lang = state.settings.language;
    let mut changed_immediate = false;
    let mut changed_debounced = false;

    let (lbl_enable, lbl_top, lbl_compact, lbl_reset, lbl_temp_power, lbl_warn, lbl_crit) =
        match lang {
            AppLanguage::ZhHans => (
                "启用桌面悬浮 HUD",
                "始终置顶",
                "紧凑模式",
                "重置 HUD 位置",
                "温度与功耗",
                "警告阈值 (%)",
                "严重阈值 (%)",
            ),
            AppLanguage::En => (
                "Enable HUD",
                "Always on Top",
                "Compact Mode",
                "Reset HUD Position",
                "Temp & Power",
                "Warning Threshold (%)",
                "Critical Threshold (%)",
            ),
        };

    themed_card(ui, theme, Some(tr(lang, "settings.desktop_hud")), |ui| {
        ui.horizontal_wrapped(|ui| {
            changed_immediate |= ui
                .checkbox(&mut state.settings.desktop_hud.enabled, lbl_enable)
                .changed();
            changed_immediate |= ui
                .checkbox(&mut state.settings.desktop_hud.always_on_top, lbl_top)
                .changed();
            changed_immediate |= ui
                .checkbox(&mut state.settings.desktop_hud.compact_mode, lbl_compact)
                .changed();
            if ui.button(lbl_reset).clicked() {
                state.settings.desktop_hud.origin_x = None;
                state.settings.desktop_hud.origin_y = None;
                changed_immediate = true;
            }
        });
        ui.horizontal(|ui| {
            ui.label(tr(lang, "settings.hud_opacity"));
            if ui
                .add(egui::Slider::new(
                    &mut state.settings.desktop_hud.opacity,
                    HUD_OPACITY_MIN..=HUD_OPACITY_MAX,
                ))
                .changed()
            {
                changed_debounced = true;
            }
        });
        ui.horizontal(|ui| {
            ui.label(lbl_warn);
            if ui
                .add(
                    egui::Slider::new(
                        &mut state.settings.desktop_hud.warning_threshold,
                        HUD_WARNING_THRESHOLD_MIN..=HUD_WARNING_THRESHOLD_MAX,
                    )
                    .suffix("%"),
                )
                .changed()
            {
                if state.settings.desktop_hud.critical_threshold
                    < state.settings.desktop_hud.warning_threshold
                {
                    state.settings.desktop_hud.critical_threshold = state
                        .settings
                        .desktop_hud
                        .warning_threshold
                        .max(HUD_CRITICAL_THRESHOLD_MIN);
                }
                changed_debounced = true;
            }
        });
        ui.horizontal(|ui| {
            ui.label(lbl_crit);
            if ui
                .add(
                    egui::Slider::new(
                        &mut state.settings.desktop_hud.critical_threshold,
                        HUD_CRITICAL_THRESHOLD_MIN..=HUD_CRITICAL_THRESHOLD_MAX,
                    )
                    .suffix("%"),
                )
                .changed()
            {
                if state.settings.desktop_hud.warning_threshold
                    > state.settings.desktop_hud.critical_threshold
                {
                    state.settings.desktop_hud.warning_threshold = state
                        .settings
                        .desktop_hud
                        .critical_threshold
                        .min(HUD_WARNING_THRESHOLD_MAX);
                }
                changed_debounced = true;
            }
        });
        ui.horizontal_wrapped(|ui| {
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_cpu,
                    tr(lang, "metric.cpu"),
                )
                .changed();
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_memory,
                    tr(lang, "metric.memory"),
                )
                .changed();
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_disk,
                    tr(lang, "metric.disk"),
                )
                .changed();
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_network,
                    tr(lang, "metric.network"),
                )
                .changed();
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_gpu,
                    tr(lang, "metric.gpu"),
                )
                .changed();
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_battery,
                    tr(lang, "metric.battery"),
                )
                .changed();
            changed_immediate |= ui
                .checkbox(
                    &mut state.settings.desktop_hud.show_temp_power,
                    lbl_temp_power,
                )
                .changed();
        });
    });

    (changed_immediate, changed_debounced)
}

fn tray_style_label(lang: hogwatch_model::AppLanguage, style: TrayStyle) -> &'static str {
    let key = match style {
        TrayStyle::AppIcon => "tray.appIcon",
        TrayStyle::SparkColumns => "tray.sparkColumns",
        TrayStyle::RingGauge => "tray.ringGauge",
        TrayStyle::PercentNumber => "tray.percentNumber",
        TrayStyle::RunningCat => "tray.runningCat",
    };
    tr(lang, key)
}
