use egui::{Color32, RichText};
use hogwatch_model::{tr, ProcessRule, ProcessRuleMatchType};
use uuid::Uuid;

use crate::app_state::{HogWatchAppState, NoticeKind};
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::widgets::{badge, filter_chip, themed_card};

pub fn render_components_view(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
) {
    let lang = state.settings.language;

    // Accept drag-and-dropped file paths onto the Components view
    let dropped: Vec<String> = ui.ctx().input(|i| {
        i.raw
            .dropped_files
            .iter()
            .filter_map(|f| f.path.as_ref().map(|p| p.display().to_string()))
            .collect()
    });
    if !dropped.is_empty() {
        state.components.lock_path_input = dropped.join("; ");
        run_lock_query(state);
    }

    egui::ScrollArea::vertical().show(ui, |ui| {
        ui.columns(2, |cols| {
            // Left: File Lock Inspector
            themed_card(
                &mut cols[0],
                theme,
                Some(tr(lang, "components.file_locks")),
                |ui| {
                    ui.label(
                        RichText::new(
                            "Enter path(s) or drop files onto window to detect locking processes.",
                        )
                        .size(11.5)
                        .color(rgba_to_color32(theme.palette.text_secondary)),
                    );
                    ui.add_space(6.0);
                    ui.horizontal(|ui| {
                        let edit =
                            egui::TextEdit::singleline(&mut state.components.lock_path_input)
                                .desired_width((ui.available_width() - 120.0).max(120.0))
                                .hint_text(tr(lang, "components.path_placeholder"));
                        let resp = ui.add(edit);
                        let enter =
                            resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
                        if ui.button(tr(lang, "components.check_locks")).clicked() || enter {
                            run_lock_query(state);
                        }
                    });

                    ui.add_space(4.0);
                    ui.horizontal_wrapped(|ui| {
                        ui.label(
                            RichText::new("Quick samples:")
                                .size(10.5)
                                .color(rgba_to_color32(theme.palette.text_muted)),
                        );
                        for sample in [
                            r"%USERPROFILE%\Documents\Q4-Report.docx",
                            r"C:\ProgramData\DockerDesktop\vm-data\DockerDesktop.vhdx",
                            r"C:\Projects\hogwatch\target\debug\hogwatch.exe",
                        ] {
                            if ui
                                .small_button(sample.rsplit('\\').next().unwrap_or(sample))
                                .clicked()
                            {
                                state.components.lock_path_input = sample.to_string();
                                run_lock_query(state);
                            }
                        }
                    });

                    if let Some(err) = &state.components.lock_error {
                        ui.add_space(4.0);
                        ui.label(
                            RichText::new(err)
                                .color(rgba_to_color32(theme.palette.destructive_red)),
                        );
                    }

                    ui.separator();
                    if !state.components.lock_checked {
                        ui.label(
                            RichText::new("No path inspected yet.")
                                .size(11.0)
                                .color(rgba_to_color32(theme.palette.text_muted)),
                        );
                    } else if state.components.lock_results.is_empty() {
                        ui.label(
                            RichText::new("No active file lock holders found for target path(s).")
                                .size(11.5)
                                .color(rgba_to_color32(theme.palette.network_emerald)),
                        );
                    } else {
                        let holders = state.components.lock_results.clone();
                        for holder in holders {
                            theme.elevated_frame(6.0).show(ui, |ui| {
                                ui.horizontal(|ui| {
                                    ui.label(RichText::new(&holder.app_name).strong().size(12.0));
                                    badge(
                                        ui,
                                        theme,
                                        &format!("PID {}", holder.pid),
                                        rgba_to_color32(theme.palette.surface_card),
                                        rgba_to_color32(theme.palette.cpu_cyan),
                                    );
                                    badge(
                                        ui,
                                        theme,
                                        if holder.restartable {
                                            "Restartable"
                                        } else {
                                            "Non-Restartable"
                                        },
                                        rgba_to_color32(theme.palette.surface_card),
                                        if holder.restartable {
                                            rgba_to_color32(theme.palette.network_emerald)
                                        } else {
                                            rgba_to_color32(theme.palette.disk_amber)
                                        },
                                    );
                                });
                                ui.label(
                                    RichText::new(format!(
                                        "{} [{}] · {}",
                                        holder.process_name, holder.app_type, holder.target_path
                                    ))
                                    .size(10.5)
                                    .monospace()
                                    .color(rgba_to_color32(theme.palette.text_secondary)),
                                );
                                ui.horizontal(|ui| {
                                    let term_btn = egui::Button::new(
                                        RichText::new(tr(lang, "process.terminate"))
                                            .color(Color32::WHITE),
                                    )
                                    .fill(rgba_to_color32(theme.palette.destructive_red));
                                    if ui.add(term_btn).clicked() {
                                        if state.settings.confirm_process_termination {
                                            state.processes.pending_terminate =
                                                Some((holder.pid, holder.app_name.clone()));
                                        } else {
                                            match state.runtime.terminate_process(holder.pid) {
                                                Ok(()) => run_lock_query(state),
                                                Err(err) => state.push_notice(
                                                    NoticeKind::Error,
                                                    err.to_string(),
                                                ),
                                            }
                                        }
                                    }
                                });
                            });
                            ui.add_space(4.0);
                        }
                    }
                },
            );

            // Right: Process Automation Rules Editor
            themed_card(
                &mut cols[1],
                theme,
                Some(tr(lang, "settings.process_rules")),
                |ui| {
                    ui.horizontal_wrapped(|ui| {
                        for (mt, lbl) in [
                            (ProcessRuleMatchType::Name, "Name"),
                            (ProcessRuleMatchType::BundleId, "Bundle / Package ID"),
                            (ProcessRuleMatchType::PathPrefix, "Path Prefix"),
                        ] {
                            if filter_chip(ui, theme, lbl, state.components.rule_match_type == mt)
                                .clicked()
                            {
                                state.components.rule_match_type = mt;
                            }
                        }
                    });

                    ui.add_space(4.0);
                    ui.horizontal(|ui| {
                        ui.label("Match:");
                        ui.add(
                            egui::TextEdit::singleline(&mut state.components.rule_match_value)
                                .desired_width(180.0)
                                .hint_text("e.g. code.exe or C:\\Dev\\"),
                        );
                    });

                    ui.horizontal(|ui| {
                        ui.checkbox(&mut state.components.rule_enable_nice, "Target Nice:");
                        if state.components.rule_enable_nice {
                            ui.add(egui::Slider::new(
                                &mut state.components.rule_target_nice,
                                -20..=20,
                            ));
                        }
                    });

                    ui.horizontal(|ui| {
                        ui.label("EcoQoS:");
                        egui::ComboBox::from_id_salt("rule_ecoqos_combo")
                            .selected_text(match state.components.rule_efficiency {
                                None => "Unchanged",
                                Some(true) => "Enable EcoQoS",
                                Some(false) => "Disable EcoQoS",
                            })
                            .show_ui(ui, |ui| {
                                ui.selectable_value(
                                    &mut state.components.rule_efficiency,
                                    None,
                                    "Unchanged",
                                );
                                ui.selectable_value(
                                    &mut state.components.rule_efficiency,
                                    Some(true),
                                    "Enable EcoQoS",
                                );
                                ui.selectable_value(
                                    &mut state.components.rule_efficiency,
                                    Some(false),
                                    "Disable EcoQoS",
                                );
                            });
                    });

                    ui.horizontal(|ui| {
                        ui.label("Note:");
                        ui.add(
                            egui::TextEdit::singleline(&mut state.components.rule_note)
                                .desired_width(180.0)
                                .hint_text("Optional note"),
                        );
                        if ui.button(tr(lang, "process.add_rule")).clicked() {
                            let val = state.components.rule_match_value.trim().to_string();
                            if val.is_empty() {
                                state.push_notice(
                                    NoticeKind::Warning,
                                    "Rule match value cannot be empty.",
                                );
                            } else {
                                let note = state.components.rule_note.trim();
                                let rule = ProcessRule {
                                    id: Uuid::new_v4(),
                                    match_value: val,
                                    match_type: state.components.rule_match_type,
                                    target_nice: state
                                        .components
                                        .rule_enable_nice
                                        .then_some(state.components.rule_target_nice),
                                    efficiency_mode: state.components.rule_efficiency,
                                    is_enabled: true,
                                    note: (!note.is_empty()).then(|| note.to_string()),
                                };
                                state.settings.process_rules.push(rule);
                                state.components.rule_match_value.clear();
                                state.components.rule_note.clear();
                                state.mark_settings_changed(true);
                                state
                                    .runtime
                                    .apply_process_rules_now(&state.settings.process_rules);
                            }
                        }
                    });

                    ui.separator();
                    ui.horizontal(|ui| {
                        ui.label(
                            RichText::new(format!(
                                "{} configured rules",
                                state.settings.process_rules.len()
                            ))
                            .size(11.5)
                            .color(rgba_to_color32(theme.palette.text_secondary)),
                        );
                        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                            if ui.button("Apply Enabled Rules Now").clicked() {
                                let applied = state
                                    .runtime
                                    .apply_process_rules_now(&state.settings.process_rules);
                                state.push_notice(
                                    NoticeKind::Info,
                                    format!("Applied automation rules to {applied} process(es)."),
                                );
                            }
                        });
                    });

                    ui.add_space(4.0);
                    let mut changed = false;
                    let mut remove_id: Option<Uuid> = None;
                    for rule in &mut state.settings.process_rules {
                        theme.elevated_frame(6.0).show(ui, |ui| {
                            ui.horizontal(|ui| {
                                if ui.checkbox(&mut rule.is_enabled, "").changed() {
                                    changed = true;
                                }
                                ui.label(RichText::new(&rule.match_value).strong().size(12.0));
                                badge(
                                    ui,
                                    theme,
                                    match rule.match_type {
                                        ProcessRuleMatchType::Name => "Name",
                                        ProcessRuleMatchType::BundleId => "BundleId",
                                        ProcessRuleMatchType::PathPrefix => "PathPrefix",
                                    },
                                    rgba_to_color32(theme.palette.surface_card),
                                    rgba_to_color32(theme.palette.cpu_cyan),
                                );
                                if let Some(nice) = rule.target_nice {
                                    badge(
                                        ui,
                                        theme,
                                        &format!("Nice {nice}"),
                                        rgba_to_color32(theme.palette.surface_card),
                                        rgba_to_color32(theme.palette.disk_amber),
                                    );
                                }
                                if let Some(eff) = rule.efficiency_mode {
                                    badge(
                                        ui,
                                        theme,
                                        if eff { "EcoQoS On" } else { "EcoQoS Off" },
                                        rgba_to_color32(theme.palette.surface_card),
                                        rgba_to_color32(theme.palette.network_emerald),
                                    );
                                }
                                ui.with_layout(
                                    egui::Layout::right_to_left(egui::Align::Center),
                                    |ui| {
                                        if ui.small_button(tr(lang, "common.delete")).clicked() {
                                            remove_id = Some(rule.id);
                                        }
                                    },
                                );
                            });
                            if let Some(note) = &rule.note {
                                ui.label(
                                    RichText::new(note)
                                        .size(10.5)
                                        .color(rgba_to_color32(theme.palette.text_muted)),
                                );
                            }
                        });
                        ui.add_space(4.0);
                    }
                    if let Some(id) = remove_id {
                        state.settings.process_rules.retain(|r| r.id != id);
                        changed = true;
                    }
                    if changed {
                        state.mark_settings_changed(true);
                    }
                },
            );
        });
    });
}

pub fn run_lock_query(state: &mut HogWatchAppState) {
    let paths: Vec<String> = state
        .components
        .lock_path_input
        .split([';', ',', '\n'])
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(hogwatch_win_sys::expand_windows_env_vars)
        .collect();
    state.components.lock_checked = true;
    match state.runtime.find_locks(&paths) {
        Ok(list) => {
            state.components.lock_results = list;
            state.components.lock_error = None;
        }
        Err(err) => {
            state.components.lock_results.clear();
            state.components.lock_error = Some(err.to_string());
        }
    }
}
