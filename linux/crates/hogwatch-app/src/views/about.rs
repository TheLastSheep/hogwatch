use egui::{ColorImage, RichText, TextureHandle, TextureOptions};
use hogwatch_model::{format_bytes, tr, SystemSnapshot, TrayStyle};

use crate::app_state::HogWatchAppState;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::tray::{render_tray_rgba, TrayMetrics, TRAY_ICON_SIZE};
use crate::widgets::{badge, format_duration_hms, kv_row, themed_card};

pub fn render_about_view(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    snapshot: Option<&SystemSnapshot>,
) {
    let lang = state.settings.language;

    egui::ScrollArea::vertical().show(ui, |ui| {
        themed_card(ui, theme, None, |ui| {
            ui.horizontal(|ui| {
                let tex = ensure_app_emblem_texture(ui.ctx(), state, theme.is_dark);
                ui.image((tex.id(), egui::vec2(48.0, 48.0)));
                ui.vertical(|ui| {
                    ui.label(
                        RichText::new("HogWatch for Windows")
                            .size(20.0)
                            .strong()
                            .color(rgba_to_color32(theme.palette.text_primary)),
                    );
                    ui.label(
                        RichText::new(tr(lang, "app.tagline"))
                            .size(12.5)
                            .color(rgba_to_color32(theme.palette.text_secondary)),
                    );
                    ui.horizontal(|ui| {
                        badge(
                            ui,
                            theme,
                            &format!("{}: {}", tr(lang, "about.version"), env!("CARGO_PKG_VERSION")),
                            rgba_to_color32(theme.palette.row_selected),
                            rgba_to_color32(theme.palette.cpu_cyan),
                        );
                        badge(
                            ui,
                            theme,
                            tr(lang, "about.license"),
                            rgba_to_color32(theme.palette.elevated),
                            rgba_to_color32(theme.palette.network_emerald),
                        );
                    });
                });
            });
        });

        ui.add_space(10.0);

        themed_card(ui, theme, Some("GNU AGPL-3.0 & Trademark Notice"), |ui| {
            ui.label(
                RichText::new(
                    "HogWatch is free software released under GNU Affero General Public License v3.0 (AGPL-3.0-only). \
                     You may inspect, compile, modify, and redistribute source code under GNU AGPL-3.0 terms.",
                )
                .size(12.0),
            );
            ui.add_space(6.0);
            ui.label(
                RichText::new(tr(lang, "about.trademark"))
                    .size(12.0)
                    .color(rgba_to_color32(theme.palette.disk_amber)),
            );
            ui.label(
                RichText::new(
                    "Per TRADEMARKS.md (GNU AGPL-3.0 Section 7(e)), the HogWatch wordmark and original cyber-hog mascot \
                     remain reserved trademarks of the HogWatch authors; third-party modified forks or installers must use \
                     distinct branding. This Windows implementation renders a clean-room geometric emblem.",
                )
                .size(11.5)
                .color(rgba_to_color32(theme.palette.text_secondary)),
            );
        });

        ui.add_space(10.0);

        themed_card(ui, theme, Some("Host Hardware & OS Specifications"), |ui| {
            if let Some(snap) = snapshot {
                let specs = &snap.host_specs;
                kv_row(ui, theme, "Hostname", &specs.hostname);
                kv_row(ui, theme, "OS", &format!("{} {} (Build {})", specs.os_name, specs.os_version, specs.os_build));
                kv_row(ui, theme, "Architecture", &specs.architecture);
                kv_row(ui, theme, "CPU Brand", &specs.cpu_brand);
                kv_row(
                    ui,
                    theme,
                    "Cores",
                    &format!("{} physical / {} logical", specs.physical_cores, specs.logical_cores),
                );
                kv_row(
                    ui,
                    theme,
                    "Total Memory",
                    &format_bytes(specs.total_memory_bytes, state.settings.byte_unit_mode),
                );
                kv_row(ui, theme, tr(lang, "metric.uptime"), &format_duration_hms(specs.uptime_seconds));
                kv_row(
                    ui,
                    theme,
                    "Privilege",
                    if snap.is_elevated {
                        tr(lang, "status.elevated")
                    } else {
                        tr(lang, "status.standard")
                    },
                );
            } else {
                ui.label(tr(lang, "status.loading"));
            }
        });
    });
}

fn ensure_app_emblem_texture(
    ctx: &egui::Context,
    state: &mut HogWatchAppState,
    is_dark: bool,
) -> TextureHandle {
    state
        .settings_ui
        .tray_textures
        .entry(TrayStyle::AppIcon)
        .or_insert_with(|| {
            let rgba = render_tray_rgba(TrayStyle::AppIcon, &TrayMetrics::default(), 0.0, is_dark);
            let img = ColorImage::from_rgba_unmultiplied(
                [TRAY_ICON_SIZE as usize, TRAY_ICON_SIZE as usize],
                &rgba,
            );
            ctx.load_texture("hogwatch_about_emblem", img, TextureOptions::NEAREST)
        })
        .clone()
}
