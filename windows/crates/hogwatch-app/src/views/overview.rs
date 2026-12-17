use egui::RichText;
use hogwatch_model::{format_bytes, format_rate, format_temp, tr, NetRateUnitMode};

use crate::app_state::HogWatchAppState;
use crate::runtime::TelemetryBuffers;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::widgets::{badge, format_duration_hms, sparkline_chart};

/// Renders the compact live telemetry strip across primary monitor pages.
pub fn render_overview_strip(
    ui: &mut egui::Ui,
    state: &HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
) {
    let lang = state.settings.language;
    let byte_mode = state.settings.byte_unit_mode;
    let rate_mode = state.settings.net_rate_unit_mode;
    let temp_f = state.settings.temperature_fahrenheit;

    let Some(snap) = buffers.latest_snapshot.as_ref() else {
        theme.card_frame(8.0).show(ui, |ui| {
            ui.label(
                RichText::new(tr(lang, "status.loading"))
                    .color(rgba_to_color32(theme.palette.text_muted)),
            );
        });
        return;
    };

    let cpu_hist: Vec<f32> = buffers.cpu_history.iter().copied().collect();
    let mem_hist: Vec<f32> = buffers.mem_history.iter().copied().collect();
    let disk_read: u64 = snap.disks.iter().map(|d| d.read_bytes_per_sec).sum();
    let disk_write: u64 = snap.disks.iter().map(|d| d.write_bytes_per_sec).sum();
    let net_rx: u64 = snap.networks.iter().map(|n| n.rx_bytes_per_sec).sum();
    let net_tx: u64 = snap.networks.iter().map(|n| n.tx_bytes_per_sec).sum();
    let gpu_pct = snap
        .gpus
        .iter()
        .filter_map(|g| g.utilization_percent)
        .fold(0.0_f64, f64::max);

    ui.columns(6, |cols| {
        render_strip_tile(
            &mut cols[0],
            theme,
            tr(lang, "metric.cpu"),
            &format!("{:.1}%", snap.cpu.total_percent),
            &format!(
                "U {:.0}% · K {:.0}%{}",
                snap.cpu.user_percent,
                snap.cpu.kernel_percent,
                snap.cpu
                    .temperature_celsius
                    .map(|t| format!(" · {}", format_temp(t, temp_f)))
                    .unwrap_or_default()
            ),
            rgba_to_color32(theme.palette.cpu_cyan),
            Some(&cpu_hist),
        );

        render_strip_tile(
            &mut cols[1],
            theme,
            tr(lang, "metric.memory"),
            &format!("{:.0}%", snap.memory.used_percent),
            &format!(
                "{} / {}",
                format_bytes(snap.memory.used_bytes, byte_mode),
                format_bytes(snap.memory.total_bytes, byte_mode)
            ),
            rgba_to_color32(theme.palette.memory_purple),
            Some(&mem_hist),
        );

        render_strip_tile(
            &mut cols[2],
            theme,
            tr(lang, "metric.disk"),
            &format_rate(
                disk_read + disk_write,
                byte_mode,
                NetRateUnitMode::BytesPerSec,
            ),
            &format!(
                "R {} · W {}",
                format_rate(disk_read, byte_mode, NetRateUnitMode::BytesPerSec),
                format_rate(disk_write, byte_mode, NetRateUnitMode::BytesPerSec)
            ),
            rgba_to_color32(theme.palette.disk_amber),
            None,
        );

        render_strip_tile(
            &mut cols[3],
            theme,
            tr(lang, "metric.network"),
            &format_rate(net_rx, byte_mode, rate_mode),
            &format!(
                "↓{}  ↑{}",
                format_rate(net_rx, byte_mode, rate_mode),
                format_rate(net_tx, byte_mode, rate_mode)
            ),
            rgba_to_color32(theme.palette.network_emerald),
            None,
        );

        render_strip_tile(
            &mut cols[4],
            theme,
            tr(lang, "metric.gpu"),
            &format!("{gpu_pct:.0}%"),
            &snap
                .gpus
                .first()
                .map(|g| format_bytes(g.dedicated_vram_used_bytes, byte_mode))
                .unwrap_or_else(|| tr(lang, "common.none").to_string()),
            rgba_to_color32(theme.palette.gpu_rose),
            None,
        );

        theme.elevated_frame(8.0).show(&mut cols[5], |ui| {
            let bat_text = snap
                .battery
                .as_ref()
                .filter(|b| b.present)
                .map(|b| {
                    let tag = if b.is_charging {
                        "⚡"
                    } else if b.on_ac_power {
                        "AC"
                    } else {
                        "BAT"
                    };
                    format!("{:.0}% {tag}", b.charge_percent)
                })
                .unwrap_or_else(|| "AC".to_string());
            ui.horizontal(|ui| {
                ui.label(
                    RichText::new(tr(lang, "metric.uptime"))
                        .size(10.5)
                        .color(rgba_to_color32(theme.palette.text_muted)),
                );
                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    badge(
                        ui,
                        theme,
                        &bat_text,
                        rgba_to_color32(theme.palette.row_selected),
                        rgba_to_color32(theme.palette.battery_lime),
                    );
                });
            });
            ui.label(
                RichText::new(format_duration_hms(snap.uptime_seconds))
                    .size(14.0)
                    .strong()
                    .monospace()
                    .color(rgba_to_color32(theme.palette.text_primary)),
            );
            ui.label(
                RichText::new(format!(
                    "{}P · {}T · {}H",
                    snap.process_count, snap.thread_count, snap.handle_count
                ))
                .size(10.5)
                .monospace()
                .color(rgba_to_color32(theme.palette.text_secondary)),
            );
        });
    });
}

fn render_strip_tile(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    title: &str,
    hero: &str,
    sub: &str,
    accent: egui::Color32,
    spark: Option<&[f32]>,
) {
    theme.elevated_frame(8.0).show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label(
                RichText::new(title)
                    .size(10.5)
                    .color(rgba_to_color32(theme.palette.text_muted)),
            );
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    RichText::new(hero)
                        .size(15.0)
                        .strong()
                        .monospace()
                        .color(accent),
                );
            });
        });
        ui.label(
            RichText::new(sub)
                .size(10.5)
                .monospace()
                .color(rgba_to_color32(theme.palette.text_secondary)),
        );
        if let Some(series) = spark {
            if series.len() >= 2 {
                sparkline_chart(ui, theme, series, None, accent, 100.0, 22.0);
            }
        }
    });
}
