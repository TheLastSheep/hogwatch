use egui::RichText;
use hogwatch_model::{
    format_bytes, format_temp, tr, CoreKind, MemoryPressureLevel, SystemSnapshot,
};

use crate::app_state::HogWatchAppState;
use crate::runtime::TelemetryBuffers;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::views::performance_io::render_storage_net_battery;
use crate::widgets::{badge, core_kind_label, kv_row, progress_bar, sparkline_chart, themed_card};

pub fn render_performance_view(
    ui: &mut egui::Ui,
    state: &HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
    snapshot: Option<&SystemSnapshot>,
) {
    let lang = state.settings.language;
    let Some(snap) = snapshot else {
        themed_card(ui, theme, None, |ui| {
            ui.label(tr(lang, "status.loading"));
        });
        return;
    };

    let byte_mode = state.settings.byte_unit_mode;
    let temp_f = state.settings.temperature_fahrenheit;

    egui::ScrollArea::vertical().show(ui, |ui| {
        // 1. CPU & Hybrid P/E Core Topology
        themed_card(ui, theme, Some(tr(lang, "perf.cpu_cores")), |ui| {
            ui.horizontal_wrapped(|ui| {
                badge(
                    ui,
                    theme,
                    &format!("{} {}P", tr(lang, "perf.p_cores"), snap.cpu.p_core_count),
                    rgba_to_color32(theme.palette.row_selected),
                    rgba_to_color32(theme.palette.cpu_cyan),
                );
                badge(
                    ui,
                    theme,
                    &format!("{} {}E", tr(lang, "perf.e_cores"), snap.cpu.e_core_count),
                    rgba_to_color32(theme.palette.elevated),
                    rgba_to_color32(theme.palette.e_core_periwinkle),
                );
                if let Some(ghz) = snap.cpu.frequency_ghz {
                    badge(
                        ui,
                        theme,
                        &format!("{ghz:.2} GHz"),
                        rgba_to_color32(theme.palette.elevated),
                        rgba_to_color32(theme.palette.text_primary),
                    );
                }
                if let Some(watts) = snap.cpu.package_watts {
                    badge(
                        ui,
                        theme,
                        &format!("{watts:.1} W"),
                        rgba_to_color32(theme.palette.elevated),
                        rgba_to_color32(theme.palette.disk_amber),
                    );
                }
                if let Some(temp) = snap.cpu.temperature_celsius {
                    badge(
                        ui,
                        theme,
                        &format_temp(temp, temp_f),
                        rgba_to_color32(theme.palette.elevated),
                        rgba_to_color32(theme.palette.gpu_rose),
                    );
                }
            });

            ui.add_space(6.0);
            let cpu_hist: Vec<f32> = buffers.cpu_history.iter().copied().collect();
            let kernel_hist: Vec<f32> = buffers.kernel_cpu_history.iter().copied().collect();
            let overlay = if state.settings.show_kernel_cpu_overlay {
                Some((
                    kernel_hist.as_slice(),
                    rgba_to_color32(theme.palette.destructive_red),
                ))
            } else {
                None
            };
            sparkline_chart(
                ui,
                theme,
                &cpu_hist,
                overlay,
                rgba_to_color32(theme.palette.cpu_cyan),
                100.0,
                72.0,
            );

            ui.add_space(8.0);
            let cols = 6.min(snap.cpu.core_loads.len().max(1));
            egui::Grid::new("hybrid_core_grid")
                .num_columns(cols)
                .spacing([8.0, 6.0])
                .show(ui, |ui| {
                    for (idx, core) in snap.cpu.core_loads.iter().enumerate() {
                        let color = match core.kind {
                            CoreKind::Performance => rgba_to_color32(theme.palette.cpu_cyan),
                            CoreKind::Efficiency => {
                                rgba_to_color32(theme.palette.e_core_periwinkle)
                            }
                            CoreKind::LowPowerEfficiency => {
                                rgba_to_color32(theme.palette.lp_e_core_green)
                            }
                            CoreKind::Standard => rgba_to_color32(theme.palette.text_primary),
                        };
                        ui.vertical(|ui| {
                            ui.set_min_width(96.0);
                            ui.horizontal(|ui| {
                                ui.label(
                                    RichText::new(format!(
                                        "#{} {}",
                                        core.index,
                                        core_kind_label(core.kind)
                                    ))
                                    .size(10.0)
                                    .color(color),
                                );
                                ui.with_layout(
                                    egui::Layout::right_to_left(egui::Align::Center),
                                    |ui| {
                                        ui.label(
                                            RichText::new(format!("{:.0}%", core.percent))
                                                .size(10.0)
                                                .monospace(),
                                        );
                                    },
                                );
                            });
                            progress_bar(ui, theme, (core.percent / 100.0) as f32, color, None);
                        });
                        if (idx + 1) % cols == 0 {
                            ui.end_row();
                        }
                    }
                });
        });

        ui.add_space(10.0);

        // 2. Memory & GPU Row
        ui.columns(2, |cols| {
            themed_card(
                &mut cols[0],
                theme,
                Some(tr(lang, "perf.memory_breakdown")),
                |ui| {
                    let pressure_color = match snap.memory.pressure_level {
                        MemoryPressureLevel::Normal => {
                            rgba_to_color32(theme.palette.network_emerald)
                        }
                        MemoryPressureLevel::Warning => rgba_to_color32(theme.palette.disk_amber),
                        MemoryPressureLevel::Critical => {
                            rgba_to_color32(theme.palette.destructive_red)
                        }
                    };
                    ui.horizontal(|ui| {
                        progress_bar(
                            ui,
                            theme,
                            (snap.memory.used_percent / 100.0) as f32,
                            rgba_to_color32(theme.palette.memory_purple),
                            Some(&format!("{:.1}%", snap.memory.used_percent)),
                        );
                    });
                    ui.add_space(4.0);
                    badge(
                        ui,
                        theme,
                        &format!("Pressure: {:?}", snap.memory.pressure_level),
                        rgba_to_color32(theme.palette.elevated),
                        pressure_color,
                    );
                    kv_row(
                        ui,
                        theme,
                        "Used / Total",
                        &format!(
                            "{} / {}",
                            format_bytes(snap.memory.used_bytes, byte_mode),
                            format_bytes(snap.memory.total_bytes, byte_mode)
                        ),
                    );
                    kv_row(
                        ui,
                        theme,
                        "Available",
                        &format_bytes(snap.memory.available_bytes, byte_mode),
                    );
                    kv_row(
                        ui,
                        theme,
                        "Cached",
                        &format_bytes(snap.memory.cached_bytes, byte_mode),
                    );
                    kv_row(
                        ui,
                        theme,
                        "Committed",
                        &format!(
                            "{} / {}",
                            format_bytes(snap.memory.committed_bytes, byte_mode),
                            format_bytes(snap.memory.commit_limit_bytes, byte_mode)
                        ),
                    );
                    kv_row(
                        ui,
                        theme,
                        "Paged / NonPaged",
                        &format!(
                            "{} / {}",
                            format_bytes(snap.memory.paged_pool_bytes, byte_mode),
                            format_bytes(snap.memory.non_paged_pool_bytes, byte_mode)
                        ),
                    );
                    kv_row(
                        ui,
                        theme,
                        tr(lang, "metric.swap"),
                        &format!(
                            "{} / {}",
                            format_bytes(snap.memory.swap_used_bytes, byte_mode),
                            format_bytes(snap.memory.swap_total_bytes, byte_mode)
                        ),
                    );
                },
            );

            themed_card(&mut cols[1], theme, Some(tr(lang, "perf.gpu_vram")), |ui| {
                if snap.gpus.is_empty() {
                    ui.label(tr(lang, "common.none"));
                }
                for gpu in &snap.gpus {
                    ui.horizontal(|ui| {
                        ui.label(RichText::new(&gpu.name).strong().size(12.0));
                        badge(
                            ui,
                            theme,
                            if gpu.is_integrated { "iGPU" } else { "dGPU" },
                            rgba_to_color32(theme.palette.elevated),
                            rgba_to_color32(theme.palette.gpu_rose),
                        );
                    });
                    if let Some(util) = gpu.utilization_percent {
                        progress_bar(
                            ui,
                            theme,
                            (util / 100.0) as f32,
                            rgba_to_color32(theme.palette.gpu_rose),
                            Some(&format!("{util:.1}%")),
                        );
                    }
                    kv_row(
                        ui,
                        theme,
                        "Dedicated VRAM",
                        &format!(
                            "{} / {}",
                            format_bytes(gpu.dedicated_vram_used_bytes, byte_mode),
                            format_bytes(gpu.dedicated_vram_total_bytes, byte_mode)
                        ),
                    );
                    kv_row(
                        ui,
                        theme,
                        "Shared VRAM",
                        &format!(
                            "{} / {}",
                            format_bytes(gpu.shared_vram_used_bytes, byte_mode),
                            format_bytes(gpu.shared_vram_total_bytes, byte_mode)
                        ),
                    );
                    if let Some(t) = gpu.temperature_celsius {
                        kv_row(
                            ui,
                            theme,
                            tr(lang, "metric.temperature"),
                            &format_temp(t, temp_f),
                        );
                    }
                    if let Some(w) = gpu.power_watts {
                        kv_row(ui, theme, tr(lang, "metric.power"), &format!("{w:.1} W"));
                    }
                    ui.separator();
                }
            });
        });

        ui.add_space(10.0);

        render_storage_net_battery(ui, state, theme, snap);
    });
}
