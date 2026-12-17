use std::collections::BTreeMap;

use chrono::{DateTime, Local};
use egui::{Pos2, Rect, RichText, Sense, Stroke, Vec2};
use hogwatch_history::HistoryTimeseriesResult;
use hogwatch_model::{format_bytes, heat_color, tr, HistoryEventSeverity};

use crate::app_state::HogWatchAppState;
use crate::theme_egui::{rgba_to_color32, with_alpha, ResolvedTheme};
use crate::widgets::{badge, kv_row};

pub fn render_history_inspector(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    let lang = state.settings.language;
    let byte_mode = state.settings.byte_unit_mode;

    ui.label(
        RichText::new(tr(lang, "history.snapshot_at"))
            .strong()
            .size(13.0),
    );
    ui.horizontal(|ui| {
        ui.add(
            egui::TextEdit::singleline(&mut state.history.snapshot_ts_input)
                .desired_width(120.0)
                .hint_text("Unix epoch s"),
        );
        if ui.button("Query").clicked() {
            if let Ok(ts) = state.history.snapshot_ts_input.trim().parse::<f64>() {
                state.history.snapshot_target_ts = Some(ts);
                state.history.dirty = true;
            }
        }
        if ui.button("Latest").clicked() {
            if let Some(latest) = state.history.catalog.as_ref().and_then(|c| c.latest_ts) {
                state.history.snapshot_target_ts = Some(latest);
                state.history.snapshot_ts_input = format!("{latest:.0}");
                state.history.dirty = true;
            }
        }
    });

    if let Some(snap) = &state.history.snapshot_result {
        ui.add_space(4.0);
        if let Some(gap) = &snap.gap {
            badge(
                ui,
                theme,
                &format!("Gap {:.0}s: {}", gap.duration_sec, gap.reason),
                rgba_to_color32(theme.palette.elevated),
                rgba_to_color32(theme.palette.disk_amber),
            );
        }
        if let Some(f) = &snap.frame {
            kv_row(ui, theme, "Timestamp", &format_unix_local(f.ts));
            if let Some(delta) = snap.delta_seconds {
                kv_row(ui, theme, "Delta", &format!("{delta:.1}s"));
            }
            kv_row(
                ui,
                theme,
                "CPU / Max",
                &format!("{:.1}% / {:.1}%", f.cpu, f.cpu_max),
            );
            kv_row(
                ui,
                theme,
                "Memory",
                &format!(
                    "{:.1}% ({})",
                    f.mem_used_pct,
                    format_bytes(f.mem_used_bytes, byte_mode)
                ),
            );
            kv_row(ui, theme, "Processes", &f.process_count.to_string());
            if !snap.processes.is_empty() {
                ui.add_space(4.0);
                for p in snap.processes.iter().take(8) {
                    kv_row(
                        ui,
                        theme,
                        &p.display_name,
                        &format!(
                            "{:.1}% · {}",
                            p.cpu_percent,
                            format_bytes(p.memory_bytes, byte_mode)
                        ),
                    );
                }
            }
        } else {
            ui.label(
                RichText::new("No frame within tolerance window.")
                    .size(11.0)
                    .color(rgba_to_color32(theme.palette.text_muted)),
            );
        }
    }

    ui.separator();
    ui.label(
        RichText::new(tr(lang, "history.anomalies"))
            .strong()
            .size(13.0),
    );
    if state.history.anomalies.is_empty() {
        ui.label(
            RichText::new("No anomaly spikes detected in window.")
                .size(11.0)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
    } else {
        egui::ScrollArea::vertical().show(ui, |ui| {
            let anomalies = state.history.anomalies.clone();
            for (idx, ev) in anomalies.iter().enumerate() {
                let sev_col = match ev.severity {
                    HistoryEventSeverity::Info => rgba_to_color32(theme.palette.cpu_cyan),
                    HistoryEventSeverity::Elevated => rgba_to_color32(theme.palette.disk_amber),
                    HistoryEventSeverity::Critical => {
                        rgba_to_color32(theme.palette.destructive_red)
                    }
                };
                let selected = state.history.selected_anomaly_idx == Some(idx);
                let resp = theme.elevated_frame(6.0).show(ui, |ui| {
                    ui.horizontal(|ui| {
                        badge(
                            ui,
                            theme,
                            &format!("{:?}", ev.severity),
                            rgba_to_color32(theme.palette.surface_card),
                            sev_col,
                        );
                        ui.label(
                            RichText::new(format_unix_local(ev.ts))
                                .size(10.5)
                                .monospace()
                                .color(rgba_to_color32(theme.palette.text_muted)),
                        );
                    });
                    ui.label(RichText::new(&ev.summary).size(11.0).color(if selected {
                        sev_col
                    } else {
                        rgba_to_color32(theme.palette.text_primary)
                    }));
                });
                if resp.response.interact(Sense::click()).clicked() {
                    state.history.selected_anomaly_idx = Some(idx);
                    state.history.snapshot_target_ts = Some(ev.ts);
                    state.history.snapshot_ts_input = format!("{:.0}", ev.ts);
                    state.history.dirty = true;
                }
                ui.add_space(4.0);
            }
        });
    }
}

pub fn render_timeseries_plot(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    ts: &HistoryTimeseriesResult,
) -> Option<f64> {
    let width = ui.available_width().max(120.0);
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(width, 150.0), Sense::click());
    let bg = rgba_to_color32(theme.palette.elevated);
    let border = rgba_to_color32(theme.palette.border);
    ui.painter().rect(
        rect,
        theme.card_corner_radius(6.0),
        bg,
        Stroke::new(0.75_f32, border),
        egui::StrokeKind::Inside,
    );

    let span = (ts.to_ts - ts.from_ts).max(1.0);
    let inner = rect.shrink2(Vec2::new(8.0, 10.0));

    let gap_fill = with_alpha(theme.palette.disk_amber, 0.18);
    for gap in &ts.gaps {
        let f0 = ((gap.start_ts - ts.from_ts) / span).clamp(0.0, 1.0) as f32;
        let f1 = ((gap.end_ts - ts.from_ts) / span).clamp(0.0, 1.0) as f32;
        let x0 = inner.left() + f0 * inner.width();
        let x1 = (inner.left() + f1 * inner.width()).max(x0 + 2.0);
        ui.painter().rect_filled(
            Rect::from_min_max(Pos2::new(x0, inner.top()), Pos2::new(x1, inner.bottom())),
            egui::CornerRadius::ZERO,
            gap_fill,
        );
    }

    if ts.buckets.is_empty() {
        ui.painter().text(
            rect.center(),
            egui::Align2::CENTER_CENTER,
            "Collecting history frames (5s batches)...",
            egui::FontId::proportional(12.0),
            rgba_to_color32(theme.palette.text_muted),
        );
        return None;
    }

    let max_y = ts.buckets.iter().map(|b| b.max).fold(1.0_f64, f64::max) * 1.08;
    let accent = rgba_to_color32(theme.palette.cpu_cyan);
    let min_col = with_alpha(theme.palette.cpu_cyan, 0.30);

    let mut avg_pts = Vec::with_capacity(ts.buckets.len());
    for b in &ts.buckets {
        let fx = ((b.bucket_ts - ts.from_ts) / span).clamp(0.0, 1.0) as f32;
        let x = inner.left() + fx * inner.width();
        let y_avg = inner.bottom() - ((b.avg / max_y).clamp(0.0, 1.0) as f32) * inner.height();
        let y_min = inner.bottom() - ((b.min / max_y).clamp(0.0, 1.0) as f32) * inner.height();
        let y_max = inner.bottom() - ((b.max / max_y).clamp(0.0, 1.0) as f32) * inner.height();
        ui.painter().line_segment(
            [Pos2::new(x, y_min), Pos2::new(x, y_max)],
            Stroke::new(2.0_f32, min_col),
        );
        avg_pts.push(Pos2::new(x, y_avg));
    }
    for pair in avg_pts.windows(2) {
        ui.painter()
            .line_segment([pair[0], pair[1]], Stroke::new(1.8_f32, accent));
    }

    if resp.clicked() {
        if let Some(pos) = resp.interact_pointer_pos() {
            let frac = ((pos.x - inner.left()) / inner.width().max(1.0)).clamp(0.0, 1.0) as f64;
            return Some(ts.from_ts + frac * span);
        }
    }
    None
}

pub fn render_heatmap_grid(ui: &mut egui::Ui, state: &HogWatchAppState, theme: &ResolvedTheme) {
    if state.history.heatmap.is_empty() {
        ui.label(
            RichText::new("No heatmap buckets yet — frames aggregate every 5s.")
                .size(11.0)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        return;
    }

    let mut by_day: BTreeMap<&str, [Option<&hogwatch_history::HourlyHeatmapCell>; 24]> =
        BTreeMap::new();
    for cell in &state.history.heatmap {
        let row = by_day.entry(cell.day.as_str()).or_insert([None; 24]);
        if (cell.hour as usize) < 24 {
            row[cell.hour as usize] = Some(cell);
        }
    }

    let cell_size = Vec2::new(16.0, 14.0);
    let empty_col = rgba_to_color32(theme.palette.elevated);
    for (day, hours) in by_day.iter().rev().take(30) {
        ui.horizontal(|ui| {
            ui.spacing_mut().item_spacing = Vec2::new(2.0, 2.0);
            ui.label(
                RichText::new(*day)
                    .size(10.0)
                    .monospace()
                    .color(rgba_to_color32(theme.palette.text_muted)),
            );
            for (h, slot) in hours.iter().enumerate() {
                let (rect, resp) = ui.allocate_exact_size(cell_size, Sense::hover());
                let fill = match slot {
                    Some(c) => {
                        let heat = heat_color((c.avg_cpu / 100.0).clamp(0.0, 1.0), theme.is_dark);
                        if heat.a <= 0.01 {
                            with_alpha(theme.palette.cpu_cyan, 0.25)
                        } else {
                            rgba_to_color32(heat)
                        }
                    }
                    None => empty_col,
                };
                ui.painter()
                    .rect_filled(rect, egui::CornerRadius::same(2), fill);
                if let Some(c) = slot {
                    resp.on_hover_text(format!(
                        "{day} {h:02}:00 — Avg CPU {:.1}% (Max {:.1}%) · Mem {:.1}% · {} frames",
                        c.avg_cpu, c.max_cpu, c.avg_mem_pct, c.sample_count
                    ));
                }
            }
        });
    }
}

fn format_unix_local(ts: f64) -> String {
    let secs = ts.trunc() as i64;
    let nanos = ((ts.fract().abs()) * 1e9) as u32;
    DateTime::from_timestamp(secs, nanos)
        .map(|dt| {
            dt.with_timezone(&Local)
                .format("%Y-%m-%d %H:%M:%S")
                .to_string()
        })
        .unwrap_or_else(|| format!("{ts:.0}"))
}
