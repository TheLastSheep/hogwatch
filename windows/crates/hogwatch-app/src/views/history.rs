use egui::RichText;
use hogwatch_history::{metric_display_name, metric_unit, HistoryProcessSort};
use hogwatch_model::{format_bytes, tr, HistoryMetricKind, HistoryRangePreset};

use crate::app_state::{current_unix_seconds, HogWatchAppState};
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::views::history_widgets::{render_heatmap_grid, render_timeseries_plot};
use crate::widgets::{badge, filter_chip, themed_card};

pub use crate::views::history_widgets::render_history_inspector;

pub fn render_history_view(ui: &mut egui::Ui, state: &mut HogWatchAppState, theme: &ResolvedTheme) {
    let lang = state.settings.language;
    state.poll_history_results();
    let force_heatmap = state.history.dirty;
    let should_auto_refresh = force_heatmap
        || (!state.history.in_flight
            && state
                .history
                .last_refreshed_at
                .is_none_or(|t| t.elapsed().as_secs_f64() >= 5.0));
    if should_auto_refresh {
        state.request_history_refresh(
            current_unix_seconds(),
            Some(ui.ctx().clone()),
            force_heatmap,
        );
    }

    // Top filter toolbar
    ui.horizontal_wrapped(|ui| {
        for (preset, key) in [
            (HistoryRangePreset::LastHour, "history.range.last_hour"),
            (HistoryRangePreset::Last6Hours, "history.range.last_6_hours"),
            (
                HistoryRangePreset::Last24Hours,
                "history.range.last_24_hours",
            ),
            (HistoryRangePreset::Last7Days, "history.range.last_7_days"),
            (HistoryRangePreset::Last30Days, "history.range.last_30_days"),
            (HistoryRangePreset::Custom, "history.range.custom"),
        ] {
            if filter_chip(
                ui,
                theme,
                tr(lang, key),
                state.history.range_preset == preset,
            )
            .clicked()
            {
                state.history.range_preset = preset;
                state.history.dirty = true;
            }
        }
        if state.history.range_preset == HistoryRangePreset::Custom {
            ui.label("Hours:");
            if ui
                .add(
                    egui::DragValue::new(&mut state.history.custom_hours)
                        .range(0.5..=720.0)
                        .speed(0.5),
                )
                .changed()
            {
                state.history.dirty = true;
            }
        }

        ui.separator();
        egui::ComboBox::from_id_salt("history_metric_picker")
            .selected_text(format!(
                "{} ({})",
                metric_display_name(state.history.selected_metric),
                metric_unit(state.history.selected_metric)
            ))
            .show_ui(ui, |ui| {
                for metric in HistoryMetricKind::ALL {
                    let label =
                        format!("{} ({})", metric_display_name(metric), metric_unit(metric));
                    if ui
                        .selectable_value(&mut state.history.selected_metric, metric, label)
                        .changed()
                    {
                        state.history.dirty = true;
                    }
                }
            });

        if ui.button(tr(lang, "common.refresh")).clicked() {
            state.history.dirty = true;
        }
    });

    if let Some(err) = &state.history.last_query_error {
        ui.label(RichText::new(err).color(rgba_to_color32(theme.palette.destructive_red)));
    }

    ui.add_space(6.0);

    egui::ScrollArea::vertical().show(ui, |ui| {
        // Coverage & Timeseries Plot
        themed_card(
            ui,
            theme,
            Some(&format!(
                "{} ({})",
                metric_display_name(state.history.selected_metric),
                metric_unit(state.history.selected_metric)
            )),
            |ui| {
                if let Some(cat) = &state.history.catalog {
                    ui.horizontal_wrapped(|ui| {
                        badge(
                            ui,
                            theme,
                            &format!("{} frames", cat.frame_count),
                            rgba_to_color32(theme.palette.elevated),
                            rgba_to_color32(theme.palette.cpu_cyan),
                        );
                        badge(
                            ui,
                            theme,
                            &format!("{} gaps ({:.0}s)", cat.gap_count, cat.total_gap_seconds),
                            rgba_to_color32(theme.palette.elevated),
                            rgba_to_color32(theme.palette.disk_amber),
                        );
                        if let Some(sz) = cat.db_size_bytes {
                            badge(
                                ui,
                                theme,
                                &format!("DB {}", format_bytes(sz, state.settings.byte_unit_mode)),
                                rgba_to_color32(theme.palette.elevated),
                                rgba_to_color32(theme.palette.text_secondary),
                            );
                        }
                    });
                    ui.add_space(6.0);
                }

                if let Some(ts) = state.history.timeseries.clone() {
                    if let Some(clicked_ts) = render_timeseries_plot(ui, theme, &ts) {
                        state.history.snapshot_target_ts = Some(clicked_ts);
                        state.history.snapshot_ts_input = format!("{clicked_ts:.0}");
                        state.history.dirty = true;
                        state.inspector_open = true;
                    }
                }
            },
        );

        ui.add_space(10.0);

        // 30x24 Hourly Load Heatmap
        themed_card(ui, theme, Some(tr(lang, "history.heatmap")), |ui| {
            render_heatmap_grid(ui, state, theme);
        });

        ui.add_space(10.0);

        // Top Historical Processes
        themed_card(ui, theme, Some(tr(lang, "history.top_processes")), |ui| {
            ui.horizontal(|ui| {
                for (sort, lbl) in [
                    (HistoryProcessSort::Cpu, "CPU"),
                    (HistoryProcessSort::Memory, "Memory"),
                    (HistoryProcessSort::Disk, "Disk"),
                    (HistoryProcessSort::Network, "Network"),
                    (HistoryProcessSort::Gpu, "GPU"),
                ] {
                    if filter_chip(ui, theme, lbl, state.history.process_sort == sort).clicked() {
                        state.history.process_sort = sort;
                        state.history.dirty = true;
                    }
                }
            });
            ui.separator();

            let q = state.search_query.trim().to_ascii_lowercase();
            let byte_mode = state.settings.byte_unit_mode;
            if state.history.top_processes.is_empty() {
                ui.label(
                    RichText::new("No historical process rows in this range yet.")
                        .color(rgba_to_color32(theme.palette.text_muted)),
                );
            } else {
                for proc in &state.history.top_processes {
                    if !q.is_empty()
                        && !proc.name.to_ascii_lowercase().contains(&q)
                        && !proc.display_name.to_ascii_lowercase().contains(&q)
                    {
                        continue;
                    }
                    ui.columns(5, |cols| {
                        cols[0].label(RichText::new(&proc.display_name).size(11.5));
                        cols[1].label(
                            RichText::new(format!(
                                "{:.1}% (max {:.1}%)",
                                proc.avg_cpu_percent, proc.max_cpu_percent
                            ))
                            .size(11.0)
                            .monospace(),
                        );
                        cols[2].label(
                            RichText::new(format_bytes(proc.avg_memory_bytes as u64, byte_mode))
                                .size(11.0)
                                .monospace(),
                        );
                        cols[3].label(
                            RichText::new(format_bytes(proc.avg_disk_bps as u64, byte_mode) + "/s")
                                .size(11.0)
                                .monospace(),
                        );
                        cols[4].label(
                            RichText::new(format!("{} samples", proc.sample_count))
                                .size(11.0)
                                .color(rgba_to_color32(theme.palette.text_muted)),
                        );
                    });
                }
            }
        });
    });
}
