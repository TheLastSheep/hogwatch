use std::cmp::Ordering;

use egui::{Color32, RichText, Sense, Stroke};
use hogwatch_model::{
    format_bytes, format_rate, heat_color, tr, NetRateUnitMode, ProcessCategory, ProcessInfo,
    SystemSnapshot,
};

use crate::app_state::{HogWatchAppState, NoticeKind, ProcessSortColumn};
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::widgets::{badge, category_label, filter_chip, kv_row, themed_card};

pub fn render_processes_view(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    snapshot: Option<&SystemSnapshot>,
) {
    let lang = state.settings.language;
    let Some(snap) = snapshot else {
        themed_card(ui, theme, None, |ui| {
            ui.label(tr(lang, "status.loading"));
        });
        return;
    };

    ui.horizontal_wrapped(|ui| {
        if filter_chip(
            ui,
            theme,
            if lang == hogwatch_model::AppLanguage::ZhHans {
                "全部"
            } else {
                "All"
            },
            state.processes.category_filter.is_none(),
        )
        .clicked()
        {
            state.processes.category_filter = None;
        }
        for cat in [
            ProcessCategory::Application,
            ProcessCategory::Background,
            ProcessCategory::System,
        ] {
            if filter_chip(
                ui,
                theme,
                category_label(lang, cat),
                state.processes.category_filter == Some(cat),
            )
            .clicked()
            {
                state.processes.category_filter = Some(cat);
            }
        }

        ui.separator();
        let compact_lbl = tr(lang, "settings.compact_rows");
        if ui
            .checkbox(&mut state.settings.compact_process_rows, compact_lbl)
            .changed()
        {
            state.mark_settings_changed(true);
        }

        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            badge(
                ui,
                theme,
                &format!("{} {}", snap.processes.len(), tr(lang, "nav.processes")),
                rgba_to_color32(theme.palette.row_selected),
                rgba_to_color32(theme.palette.cpu_cyan),
            );
        });
    });

    ui.add_space(6.0);

    let q = state.search_query.trim().to_ascii_lowercase();
    let mut rows: Vec<&ProcessInfo> = snap
        .processes
        .iter()
        .filter(|p| {
            state
                .processes
                .category_filter
                .is_none_or(|c| p.category == c)
        })
        .filter(|p| {
            if q.is_empty() {
                return true;
            }
            p.name.to_ascii_lowercase().contains(&q)
                || p.display_name.to_ascii_lowercase().contains(&q)
                || p.pid.to_string().contains(&q)
                || p.bundle_id
                    .as_deref()
                    .is_some_and(|b| b.to_ascii_lowercase().contains(&q))
        })
        .collect();

    sort_processes(
        &mut rows,
        state.processes.sort_column,
        state.processes.sort_descending,
    );

    let row_height = if state.settings.compact_process_rows {
        22.0
    } else {
        28.0
    };
    let byte_mode = state.settings.byte_unit_mode;
    let total_mem = snap.memory.total_bytes.max(1) as f64;

    themed_card(ui, theme, None, |ui| {
        render_sort_header(ui, state, theme);
        ui.separator();
        egui::ScrollArea::vertical()
            .auto_shrink([false, false])
            .show_rows(ui, row_height, rows.len(), |ui, row_range| {
                for idx in row_range {
                    let proc = rows[idx];
                    let selected = state.processes.selected_pid == Some(proc.pid);
                    let row_bg = if selected {
                        rgba_to_color32(theme.palette.row_selected)
                    } else if idx % 2 == 1 {
                        rgba_to_color32(theme.palette.elevated)
                    } else {
                        Color32::TRANSPARENT
                    };

                    let cpu_heat = rgba_to_color32(heat_color(
                        (proc.cpu_percent / 100.0).clamp(0.0, 1.0),
                        theme.is_dark,
                    ));
                    let mem_intensity =
                        (proc.memory_bytes as f64 / total_mem * 4.0).clamp(0.0, 1.0);
                    let mem_heat = rgba_to_color32(heat_color(mem_intensity, theme.is_dark));

                    let resp = egui::Frame::NONE
                        .fill(row_bg)
                        .corner_radius(theme.badge_corner_radius())
                        .inner_margin(egui::Margin::symmetric(6, 2))
                        .show(ui, |ui| {
                            ui.set_min_height(row_height - 4.0);
                            ui.columns(8, |cols| {
                                let name_label = if proc.display_name.is_empty() {
                                    proc.name.as_str()
                                } else {
                                    proc.display_name.as_str()
                                };
                                let prefix = if proc.is_suspended { "⏸ " } else { "" };
                                cols[0].label(
                                    RichText::new(format!("{prefix}{name_label}"))
                                        .size(12.0)
                                        .color(rgba_to_color32(theme.palette.text_primary)),
                                );
                                cols[1].label(
                                    RichText::new(proc.pid.to_string())
                                        .size(11.5)
                                        .monospace()
                                        .color(rgba_to_color32(theme.palette.text_secondary)),
                                );
                                cols[2].label(
                                    RichText::new(category_label(lang, proc.category))
                                        .size(11.0)
                                        .color(rgba_to_color32(theme.palette.text_muted)),
                                );

                                paint_heat_cell(
                                    &mut cols[3],
                                    &format!("{:.1}%", proc.cpu_percent),
                                    cpu_heat,
                                    theme,
                                );
                                paint_heat_cell(
                                    &mut cols[4],
                                    &format_bytes(proc.memory_bytes, byte_mode),
                                    mem_heat,
                                    theme,
                                );

                                cols[5].label(
                                    RichText::new(format_rate(
                                        proc.disk_read_bps + proc.disk_write_bps,
                                        byte_mode,
                                        NetRateUnitMode::BytesPerSec,
                                    ))
                                    .size(11.5)
                                    .monospace(),
                                );
                                cols[6].label(
                                    RichText::new(format!(
                                        "{}/{}",
                                        proc.threads, proc.handle_count
                                    ))
                                    .size(11.0)
                                    .monospace(),
                                );
                                let eco = if proc.efficiency_mode { " Eco" } else { "" };
                                cols[7].label(
                                    RichText::new(format!("{}{eco}", proc.priority_nice))
                                        .size(11.0)
                                        .monospace(),
                                );
                            });
                        })
                        .response
                        .interact(Sense::click());

                    if resp.clicked() {
                        state.processes.selected_pid = Some(proc.pid);
                        state.inspector_open = true;
                    }
                }
            });
    });
}

pub fn render_process_inspector(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    snapshot: Option<&SystemSnapshot>,
) {
    let lang = state.settings.language;
    let Some(snap) = snapshot else {
        return;
    };
    let Some(pid) = state.processes.selected_pid else {
        ui.label(
            RichText::new(if lang == hogwatch_model::AppLanguage::ZhHans {
                "点击任意进程行以查看详情与控制操作"
            } else {
                "Select a process row to inspect details & controls"
            })
            .color(rgba_to_color32(theme.palette.text_muted)),
        );
        return;
    };
    let Some(proc) = snap.processes.iter().find(|p| p.pid == pid).cloned() else {
        ui.label(
            RichText::new(format!("PID {pid} exited"))
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        return;
    };

    let byte_mode = state.settings.byte_unit_mode;
    ui.label(
        RichText::new(&proc.display_name)
            .size(15.0)
            .strong()
            .color(rgba_to_color32(theme.palette.text_primary)),
    );
    ui.label(
        RichText::new(format!("{} · PID {}", proc.name, proc.pid))
            .size(11.0)
            .monospace()
            .color(rgba_to_color32(theme.palette.text_muted)),
    );
    ui.separator();

    kv_row(ui, theme, "PPID", &proc.ppid.to_string());
    kv_row(
        ui,
        theme,
        tr(lang, "process.cpu"),
        &format!("{:.1}%", proc.cpu_percent),
    );
    kv_row(
        ui,
        theme,
        "CPU Time (U/K)",
        &format!(
            "{:.1}s / {:.1}s",
            proc.cpu_user_seconds, proc.cpu_kernel_seconds
        ),
    );
    kv_row(
        ui,
        theme,
        tr(lang, "process.memory"),
        &format_bytes(proc.memory_bytes, byte_mode),
    );
    kv_row(
        ui,
        theme,
        "Private Bytes",
        &format_bytes(proc.private_bytes, byte_mode),
    );
    kv_row(
        ui,
        theme,
        tr(lang, "process.disk"),
        &format!(
            "R {} / W {}",
            format_rate(proc.disk_read_bps, byte_mode, NetRateUnitMode::BytesPerSec),
            format_rate(proc.disk_write_bps, byte_mode, NetRateUnitMode::BytesPerSec),
        ),
    );
    kv_row(
        ui,
        theme,
        tr(lang, "process.threads"),
        &proc.threads.to_string(),
    );
    kv_row(
        ui,
        theme,
        tr(lang, "process.handles"),
        &proc.handle_count.to_string(),
    );
    kv_row(
        ui,
        theme,
        "Elevated",
        if proc.is_elevated { "Yes" } else { "No" },
    );
    if let Some(user) = &proc.username {
        kv_row(ui, theme, "User", user);
    }
    if let Some(bundle) = &proc.bundle_id {
        kv_row(ui, theme, "ID", bundle);
    }
    if let Some(path) = &proc.executable_path {
        ui.add_space(4.0);
        ui.label(
            RichText::new("Path")
                .size(10.5)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        ui.label(RichText::new(path).size(10.5).monospace());
    }

    ui.separator();
    ui.label(
        RichText::new(tr(lang, "process.priority"))
            .size(11.5)
            .strong(),
    );

    ui.horizontal_wrapped(|ui| {
        for (label, nice_val) in [
            ("High (-15)", -15_i8),
            ("Above (-5)", -5_i8),
            ("Normal (0)", 0_i8),
            ("Below (5)", 5_i8),
            ("Idle (15)", 15_i8),
        ] {
            let active = proc.priority_nice == i32::from(nice_val);
            if filter_chip(ui, theme, label, active).clicked() {
                if let Err(err) = state.runtime.set_process_priority(proc.pid, nice_val) {
                    state.push_notice(NoticeKind::Error, err.to_string());
                }
            }
        }
    });

    ui.add_space(6.0);
    let mut eco = proc.efficiency_mode;
    if ui
        .checkbox(
            &mut eco,
            format!("{} (EcoQoS)", tr(lang, "process.efficiency_mode")),
        )
        .changed()
    {
        if let Err(err) = state.runtime.set_process_efficiency(proc.pid, eco) {
            state.push_notice(NoticeKind::Error, err.to_string());
        }
    }

    ui.add_space(8.0);
    ui.horizontal(|ui| {
        let susp_label = if proc.is_suspended {
            tr(lang, "process.resume")
        } else {
            tr(lang, "process.suspend")
        };
        if ui.button(susp_label).clicked() {
            let res = if proc.is_suspended {
                state.runtime.resume_process(proc.pid)
            } else {
                state.runtime.suspend_process(proc.pid)
            };
            if let Err(err) = res {
                state.push_notice(NoticeKind::Error, err.to_string());
            }
        }

        let term_btn =
            egui::Button::new(RichText::new(tr(lang, "process.terminate")).color(Color32::WHITE))
                .fill(rgba_to_color32(theme.palette.destructive_red));
        if ui.add(term_btn).clicked() {
            if state.settings.confirm_process_termination {
                state.processes.pending_terminate = Some((proc.pid, proc.display_name.clone()));
            } else if let Err(err) = state.runtime.terminate_process(proc.pid) {
                state.push_notice(NoticeKind::Error, err.to_string());
            }
        }
    });
}

fn render_sort_header(ui: &mut egui::Ui, state: &mut HogWatchAppState, theme: &ResolvedTheme) {
    let lang = state.settings.language;
    ui.columns(8, |cols| {
        let headers = [
            (0, tr(lang, "process.name"), ProcessSortColumn::Name),
            (1, tr(lang, "process.pid"), ProcessSortColumn::Pid),
            (3, tr(lang, "process.cpu"), ProcessSortColumn::Cpu),
            (4, tr(lang, "process.memory"), ProcessSortColumn::Memory),
            (5, tr(lang, "process.disk"), ProcessSortColumn::Disk),
            (6, tr(lang, "process.threads"), ProcessSortColumn::Threads),
            (7, tr(lang, "process.priority"), ProcessSortColumn::Priority),
        ];
        cols[2].label(
            RichText::new("Type")
                .size(11.0)
                .strong()
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        for (col_idx, title, sort_col) in headers {
            let arrow = if state.processes.sort_column == sort_col {
                if state.processes.sort_descending {
                    " ▼"
                } else {
                    " ▲"
                }
            } else {
                ""
            };
            if cols[col_idx]
                .button(RichText::new(format!("{title}{arrow}")).size(11.0).strong())
                .clicked()
            {
                if state.processes.sort_column == sort_col {
                    state.processes.sort_descending = !state.processes.sort_descending;
                } else {
                    state.processes.sort_column = sort_col;
                    state.processes.sort_descending = !matches!(sort_col, ProcessSortColumn::Name);
                }
            }
        }
    });
}

fn paint_heat_cell(ui: &mut egui::Ui, text: &str, heat: Color32, theme: &ResolvedTheme) {
    egui::Frame::NONE
        .fill(heat)
        .stroke(Stroke::NONE)
        .corner_radius(theme.badge_corner_radius())
        .inner_margin(egui::Margin::symmetric(4, 1))
        .show(ui, |ui| {
            ui.label(
                RichText::new(text)
                    .size(11.5)
                    .monospace()
                    .color(rgba_to_color32(theme.palette.text_primary)),
            );
        });
}

fn sort_processes(rows: &mut [&ProcessInfo], col: ProcessSortColumn, desc: bool) {
    rows.sort_by(|a, b| {
        let ord = match col {
            ProcessSortColumn::Name => a
                .display_name
                .bytes()
                .map(|c| c.to_ascii_lowercase())
                .cmp(b.display_name.bytes().map(|c| c.to_ascii_lowercase())),
            ProcessSortColumn::Pid => a.pid.cmp(&b.pid),
            ProcessSortColumn::Cpu => a.cpu_percent.total_cmp(&b.cpu_percent),
            ProcessSortColumn::Memory => a.memory_bytes.cmp(&b.memory_bytes),
            ProcessSortColumn::Disk => {
                (a.disk_read_bps + a.disk_write_bps).cmp(&(b.disk_read_bps + b.disk_write_bps))
            }
            ProcessSortColumn::Threads => a.threads.cmp(&b.threads),
            ProcessSortColumn::Handles => a.handle_count.cmp(&b.handle_count),
            ProcessSortColumn::Priority => a.priority_nice.cmp(&b.priority_nice),
        };
        let ordered = if desc { ord.reverse() } else { ord };
        if ordered == Ordering::Equal {
            a.pid.cmp(&b.pid)
        } else {
            ordered
        }
    });
}
