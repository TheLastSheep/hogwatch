use egui::RichText;
use hogwatch_model::{format_bytes, format_rate, format_temp, tr, NetRateUnitMode, SystemSnapshot};

use crate::app_state::HogWatchAppState;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::widgets::{badge, kv_row, progress_bar, themed_card};

pub fn render_storage_net_battery(
    ui: &mut egui::Ui,
    state: &HogWatchAppState,
    theme: &ResolvedTheme,
    snap: &SystemSnapshot,
) {
    let lang = state.settings.language;
    let byte_mode = state.settings.byte_unit_mode;
    let rate_mode = state.settings.net_rate_unit_mode;
    let temp_f = state.settings.temperature_fahrenheit;

    themed_card(ui, theme, Some(tr(lang, "perf.disk_io")), |ui| {
        for disk in &snap.disks {
            ui.horizontal_wrapped(|ui| {
                ui.label(RichText::new(&disk.model).strong().size(12.5));
                badge(
                    ui,
                    theme,
                    &format!("{} · {}", disk.bus_type, disk.media_type),
                    rgba_to_color32(theme.palette.elevated),
                    rgba_to_color32(theme.palette.disk_amber),
                );
                if let Some(smart) = &disk.smart_status {
                    let health = disk
                        .health_percent
                        .map(|h| format!(" ({h:.0}%)"))
                        .unwrap_or_default();
                    badge(
                        ui,
                        theme,
                        &format!("SMART: {smart}{health}"),
                        rgba_to_color32(theme.palette.elevated),
                        rgba_to_color32(theme.palette.network_emerald),
                    );
                }
                if let Some(temp) = disk.temperature_celsius {
                    badge(
                        ui,
                        theme,
                        &format_temp(temp, temp_f),
                        rgba_to_color32(theme.palette.elevated),
                        rgba_to_color32(theme.palette.text_primary),
                    );
                }
            });
            kv_row(
                ui,
                theme,
                "Throughput / IOPS",
                &format!(
                    "R {} ({} IOPS) · W {} ({} IOPS)",
                    format_rate(
                        disk.read_bytes_per_sec,
                        byte_mode,
                        NetRateUnitMode::BytesPerSec
                    ),
                    disk.read_iops,
                    format_rate(
                        disk.write_bytes_per_sec,
                        byte_mode,
                        NetRateUnitMode::BytesPerSec
                    ),
                    disk.write_iops
                ),
            );
            kv_row(
                ui,
                theme,
                "Active / Latency",
                &format!(
                    "{:.1}% · {:.2} ms",
                    disk.active_percent, disk.avg_latency_ms
                ),
            );
            if let (Some(poh), Some(written)) = (disk.power_on_hours, disk.data_written_bytes) {
                kv_row(
                    ui,
                    theme,
                    "SMART Lifetime",
                    &format!("{poh}h · Written {}", format_bytes(written, byte_mode)),
                );
            }
            for vol in &disk.volumes {
                let frac = if vol.total_bytes > 0 {
                    (vol.used_bytes as f64 / vol.total_bytes as f64) as f32
                } else {
                    0.0
                };
                ui.horizontal(|ui| {
                    ui.label(
                        RichText::new(format!(
                            "{} [{}] {}",
                            vol.mount_point, vol.filesystem, vol.label
                        ))
                        .size(11.0)
                        .monospace(),
                    );
                });
                progress_bar(
                    ui,
                    theme,
                    frac,
                    rgba_to_color32(theme.palette.disk_amber),
                    Some(&format!(
                        "{} / {}",
                        format_bytes(vol.used_bytes, byte_mode),
                        format_bytes(vol.total_bytes, byte_mode)
                    )),
                );
            }
            ui.separator();
        }
    });

    ui.add_space(10.0);

    ui.columns(2, |cols| {
        themed_card(
            &mut cols[0],
            theme,
            Some(tr(lang, "perf.network_io")),
            |ui| {
                for iface in &snap.networks {
                    ui.horizontal(|ui| {
                        ui.label(RichText::new(&iface.name).strong().size(12.0));
                        badge(
                            ui,
                            theme,
                            if iface.is_up { "UP" } else { "DOWN" },
                            rgba_to_color32(theme.palette.elevated),
                            if iface.is_up {
                                rgba_to_color32(theme.palette.network_emerald)
                            } else {
                                rgba_to_color32(theme.palette.text_muted)
                            },
                        );
                    });
                    kv_row(
                        ui,
                        theme,
                        "Rx / Tx",
                        &format!(
                            "{} / {}",
                            format_rate(iface.rx_bytes_per_sec, byte_mode, rate_mode),
                            format_rate(iface.tx_bytes_per_sec, byte_mode, rate_mode)
                        ),
                    );
                    kv_row(
                        ui,
                        theme,
                        "Total Rx / Tx",
                        &format!(
                            "{} / {}",
                            format_bytes(iface.total_rx_bytes, byte_mode),
                            format_bytes(iface.total_tx_bytes, byte_mode)
                        ),
                    );
                    if !iface.ip_addresses.is_empty() {
                        kv_row(ui, theme, "IP", &iface.ip_addresses.join(", "));
                    }
                    ui.separator();
                }
            },
        );

        themed_card(
            &mut cols[1],
            theme,
            Some(tr(lang, "perf.battery_health")),
            |ui| {
                if let Some(bat) = &snap.battery {
                    if bat.present {
                        progress_bar(
                            ui,
                            theme,
                            (bat.charge_percent / 100.0) as f32,
                            rgba_to_color32(theme.palette.battery_lime),
                            Some(&format!("{:.0}%", bat.charge_percent)),
                        );
                        kv_row(
                            ui,
                            theme,
                            "Power Source",
                            if bat.is_charging {
                                "AC · Charging"
                            } else if bat.on_ac_power {
                                "AC Power"
                            } else {
                                "On Battery"
                            },
                        );
                        if let Some(w) = bat.power_watts {
                            kv_row(ui, theme, tr(lang, "metric.power"), &format!("{w:.1} W"));
                        }
                        if let Some(rem) = bat.remaining_minutes {
                            kv_row(ui, theme, "Remaining", &format!("{rem} min"));
                        }
                        if let Some(h) = bat.health_percent {
                            kv_row(ui, theme, "Health", &format!("{h:.1}%"));
                        }
                        if let Some(cycles) = bat.cycle_count {
                            kv_row(ui, theme, "Cycle Count", &cycles.to_string());
                        }
                        if let (Some(full), Some(design)) =
                            (bat.full_charge_capacity_mwh, bat.design_capacity_mwh)
                        {
                            kv_row(ui, theme, "Capacity", &format!("{full} / {design} mWh"));
                        }
                        if let Some(t) = bat.temperature_celsius {
                            kv_row(
                                ui,
                                theme,
                                tr(lang, "metric.temperature"),
                                &format_temp(t, temp_f),
                            );
                        }
                    } else {
                        ui.label("No battery detected (Desktop AC)");
                    }
                } else {
                    ui.label("No battery telemetry available");
                }
            },
        );
    });
}
