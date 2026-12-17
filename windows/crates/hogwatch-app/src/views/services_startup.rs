use egui::{Color32, RichText, Sense};
use hogwatch_model::{tr, ServiceInfo, ServiceStatus, StartupItem, WindowsStartupLocation};

use crate::app_state::{startup_target_exists, HogWatchAppState, NoticeKind};
use crate::runtime::TelemetryBuffers;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::widgets::{
    badge, filter_chip, kv_row, service_domain_label, service_status_color, startup_location_label,
    themed_card,
};

pub fn render_services_view(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
) {
    let lang = state.settings.language;

    ui.horizontal_wrapped(|ui| {
        if filter_chip(ui, theme, "All", state.services.status_filter.is_none()).clicked() {
            state.services.status_filter = None;
        }
        for (st, key) in [
            (ServiceStatus::Running, "services.status.running"),
            (ServiceStatus::Stopped, "services.status.stopped"),
            (ServiceStatus::Disabled, "services.status.disabled"),
            (ServiceStatus::Error, "services.status.error"),
        ] {
            if filter_chip(
                ui,
                theme,
                tr(lang, key),
                state.services.status_filter == Some(st),
            )
            .clicked()
            {
                state.services.status_filter = Some(st);
            }
        }
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button(tr(lang, "common.refresh")).clicked() {
                if let Err(err) = state.runtime.refresh_services() {
                    state.push_notice(NoticeKind::Error, err.to_string());
                }
            }
        });
    });

    ui.add_space(6.0);

    let q = state.search_query.trim().to_ascii_lowercase();
    let filtered: Vec<&ServiceInfo> = buffers
        .services
        .iter()
        .filter(|s| state.services.status_filter.is_none_or(|st| s.status == st))
        .filter(|s| state.services.domain_filter.is_none_or(|d| s.domain == d))
        .filter(|s| {
            if q.is_empty() {
                return true;
            }
            s.name.to_ascii_lowercase().contains(&q)
                || s.display_name.to_ascii_lowercase().contains(&q)
                || s.account
                    .as_deref()
                    .is_some_and(|a| a.to_ascii_lowercase().contains(&q))
        })
        .collect();

    themed_card(ui, theme, None, |ui| {
        ui.columns(5, |cols| {
            cols[0].label(RichText::new("Service").size(11.0).strong());
            cols[1].label(RichText::new("Domain").size(11.0).strong());
            cols[2].label(RichText::new("Status").size(11.0).strong());
            cols[3].label(RichText::new("Startup").size(11.0).strong());
            cols[4].label(RichText::new("Actions").size(11.0).strong());
        });
        ui.separator();

        egui::ScrollArea::vertical()
            .auto_shrink([false, false])
            .show_rows(ui, 30.0, filtered.len(), |ui, range| {
                for row_idx in range {
                    let svc = filtered[row_idx];
                    let selected =
                        state.services.selected_service_name.as_deref() == Some(svc.name.as_str());
                    let fill = if selected {
                        rgba_to_color32(theme.palette.row_selected)
                    } else if row_idx % 2 == 1 {
                        rgba_to_color32(theme.palette.elevated)
                    } else {
                        Color32::TRANSPARENT
                    };
                    let resp = egui::Frame::NONE
                        .fill(fill)
                        .corner_radius(theme.badge_corner_radius())
                        .inner_margin(egui::Margin::symmetric(6, 3))
                        .show(ui, |ui| {
                            ui.columns(5, |cols| {
                                cols[0].label(RichText::new(&svc.display_name).size(11.5));
                                cols[1].label(
                                    RichText::new(service_domain_label(svc.domain)).size(11.0),
                                );
                                let st_col = service_status_color(svc.status, theme);
                                badge(
                                    &mut cols[2],
                                    theme,
                                    &format!("{:?}", svc.status),
                                    rgba_to_color32(theme.palette.elevated),
                                    st_col,
                                );
                                cols[3].label(RichText::new(&svc.startup_type).size(11.0));
                                cols[4].horizontal(|ui| {
                                    if svc.status == ServiceStatus::Running {
                                        if ui.small_button(tr(lang, "services.stop")).clicked() {
                                            if let Err(err) = state.runtime.stop_service(&svc.name)
                                            {
                                                state.push_notice(
                                                    NoticeKind::Error,
                                                    err.to_string(),
                                                );
                                            }
                                        }
                                    } else if ui.small_button(tr(lang, "services.start")).clicked()
                                    {
                                        if let Err(err) = state.runtime.start_service(&svc.name) {
                                            state.push_notice(NoticeKind::Error, err.to_string());
                                        }
                                    }
                                });
                            });
                        })
                        .response
                        .interact(Sense::click());
                    if resp.clicked() {
                        state.services.selected_service_name = Some(svc.name.clone());
                        state.inspector_open = true;
                    }
                }
            });
    });
}

pub fn render_services_inspector(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
) {
    let lang = state.settings.language;
    let Some(name) = state.services.selected_service_name.as_deref() else {
        ui.label(
            RichText::new("Select an SCM service to inspect & control.")
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        return;
    };
    let Some(svc) = buffers.services.iter().find(|s| s.name == name).cloned() else {
        ui.label("Service not found.");
        return;
    };

    ui.label(RichText::new(&svc.display_name).strong().size(14.0));
    ui.label(
        RichText::new(&svc.name)
            .size(11.0)
            .monospace()
            .color(rgba_to_color32(theme.palette.text_muted)),
    );
    ui.separator();

    if let Some(desc) = &svc.description {
        ui.label(RichText::new(desc).size(11.5));
        ui.add_space(4.0);
    }
    kv_row(ui, theme, "Status", &format!("{:?}", svc.status));
    kv_row(ui, theme, "Domain", service_domain_label(svc.domain));
    kv_row(ui, theme, "Startup Type", &svc.startup_type);
    if let Some(pid) = svc.pid {
        kv_row(ui, theme, "PID", &pid.to_string());
    }
    if let Some(acct) = &svc.account {
        kv_row(ui, theme, "Account", acct);
    }
    if let Some(bin) = &svc.binary_path {
        ui.add_space(4.0);
        ui.label(
            RichText::new("Binary Path")
                .size(10.5)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        ui.label(RichText::new(bin).size(10.5).monospace());
    }
    ui.separator();
    ui.horizontal(|ui| {
        if svc.status == ServiceStatus::Running {
            if ui.button(tr(lang, "services.stop")).clicked() {
                if let Err(err) = state.runtime.stop_service(&svc.name) {
                    state.push_notice(NoticeKind::Error, err.to_string());
                }
            }
        } else if ui.button(tr(lang, "services.start")).clicked() {
            if let Err(err) = state.runtime.start_service(&svc.name) {
                state.push_notice(NoticeKind::Error, err.to_string());
            }
        }
    });
}

pub fn render_startup_view(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
) {
    let lang = state.settings.language;

    ui.horizontal_wrapped(|ui| {
        if filter_chip(ui, theme, "All", state.startup.location_filter.is_none()).clicked() {
            state.startup.location_filter = None;
        }
        for loc in [
            WindowsStartupLocation::RegistryCurrentUserRun,
            WindowsStartupLocation::RegistryLocalMachineRun,
            WindowsStartupLocation::StartupFolderUser,
            WindowsStartupLocation::ScheduledTask,
            WindowsStartupLocation::AppxStartupTask,
        ] {
            if filter_chip(
                ui,
                theme,
                startup_location_label(loc),
                state.startup.location_filter == Some(loc),
            )
            .clicked()
            {
                state.startup.location_filter = Some(loc);
            }
        }
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            if ui.button(tr(lang, "common.refresh")).clicked() {
                if let Err(err) = state.runtime.refresh_startup_items() {
                    state.push_notice(NoticeKind::Error, err.to_string());
                }
            }
        });
    });

    ui.add_space(6.0);

    let q = state.search_query.trim().to_ascii_lowercase();
    let filtered: Vec<&StartupItem> = buffers
        .startup_items
        .iter()
        .filter(|i| {
            state
                .startup
                .location_filter
                .is_none_or(|l| i.location == l)
        })
        .filter(|i| {
            if q.is_empty() {
                return true;
            }
            i.name.to_ascii_lowercase().contains(&q)
                || i.command.to_ascii_lowercase().contains(&q)
                || i.publisher
                    .as_deref()
                    .is_some_and(|p| p.to_ascii_lowercase().contains(&q))
        })
        .collect();

    themed_card(ui, theme, None, |ui| {
        ui.columns(5, |cols| {
            cols[0].label(RichText::new("Entry").size(11.0).strong());
            cols[1].label(
                RichText::new(tr(lang, "startup.location"))
                    .size(11.0)
                    .strong(),
            );
            cols[2].label(RichText::new("Target Health").size(11.0).strong());
            cols[3].label(RichText::new("Impact").size(11.0).strong());
            cols[4].label(RichText::new("State").size(11.0).strong());
        });
        ui.separator();

        egui::ScrollArea::vertical()
            .auto_shrink([false, false])
            .show_rows(ui, 30.0, filtered.len(), |ui, range| {
                for row_idx in range {
                    let item = filtered[row_idx];
                    let target_ok = startup_target_exists(item);
                    let selected = state.startup.selected_id.as_deref() == Some(item.id.as_str());
                    let fill = if selected {
                        rgba_to_color32(theme.palette.row_selected)
                    } else if row_idx % 2 == 1 {
                        rgba_to_color32(theme.palette.elevated)
                    } else {
                        Color32::TRANSPARENT
                    };
                    let resp = egui::Frame::NONE
                        .fill(fill)
                        .corner_radius(theme.badge_corner_radius())
                        .inner_margin(egui::Margin::symmetric(6, 3))
                        .show(ui, |ui| {
                            ui.columns(5, |cols| {
                                cols[0].label(RichText::new(&item.name).size(11.5));
                                cols[1].label(
                                    RichText::new(startup_location_label(item.location)).size(11.0),
                                );
                                if target_ok {
                                    badge(
                                        &mut cols[2],
                                        theme,
                                        "Found",
                                        rgba_to_color32(theme.palette.elevated),
                                        rgba_to_color32(theme.palette.network_emerald),
                                    );
                                } else {
                                    badge(
                                        &mut cols[2],
                                        theme,
                                        "Missing Binary",
                                        rgba_to_color32(theme.palette.elevated),
                                        rgba_to_color32(theme.palette.destructive_red),
                                    );
                                }
                                cols[3].label(
                                    RichText::new(item.impact.as_deref().unwrap_or("--"))
                                        .size(11.0),
                                );
                                let toggle_lbl = if item.enabled {
                                    tr(lang, "startup.enabled")
                                } else {
                                    tr(lang, "startup.disabled")
                                };
                                if cols[4].small_button(toggle_lbl).clicked() {
                                    if let Err(err) =
                                        state.runtime.set_startup_enabled(&item.id, !item.enabled)
                                    {
                                        state.push_notice(NoticeKind::Error, err.to_string());
                                    }
                                }
                            });
                        })
                        .response
                        .interact(Sense::click());
                    if resp.clicked() {
                        state.startup.selected_id = Some(item.id.clone());
                        state.inspector_open = true;
                    }
                }
            });
    });
}

pub fn render_startup_inspector(
    ui: &mut egui::Ui,
    state: &mut HogWatchAppState,
    theme: &ResolvedTheme,
    buffers: &TelemetryBuffers,
) {
    let lang = state.settings.language;
    let Some(id) = state.startup.selected_id.as_deref() else {
        ui.label(
            RichText::new("Select a startup entry to inspect or toggle.")
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        return;
    };
    let Some(item) = buffers.startup_items.iter().find(|i| i.id == id).cloned() else {
        ui.label("Startup item not found.");
        return;
    };

    let target_ok = startup_target_exists(&item);
    ui.label(RichText::new(&item.name).strong().size(14.0));
    if let Some(pub_name) = &item.publisher {
        ui.label(
            RichText::new(pub_name)
                .size(11.0)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
    }
    if !target_ok {
        ui.add_space(4.0);
        badge(
            ui,
            theme,
            "targetExists == false (missing executable)",
            rgba_to_color32(theme.palette.elevated),
            rgba_to_color32(theme.palette.destructive_red),
        );
    }
    ui.separator();
    kv_row(
        ui,
        theme,
        tr(lang, "startup.location"),
        startup_location_label(item.location),
    );
    kv_row(
        ui,
        theme,
        "Status",
        if item.enabled {
            tr(lang, "startup.enabled")
        } else {
            tr(lang, "startup.disabled")
        },
    );
    if let Some(impact) = &item.impact {
        kv_row(ui, theme, "Impact", impact);
    }
    ui.add_space(4.0);
    ui.label(
        RichText::new("Command")
            .size(10.5)
            .color(rgba_to_color32(theme.palette.text_muted)),
    );
    ui.label(RichText::new(&item.command).size(10.5).monospace());
    if let Some(exe) = &item.executable_path {
        ui.add_space(4.0);
        ui.label(
            RichText::new("Executable")
                .size(10.5)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        ui.label(RichText::new(exe).size(10.5).monospace());
    }
    ui.separator();
    let action_lbl = if item.enabled { "Disable" } else { "Enable" };
    if ui.button(action_lbl).clicked() {
        if let Err(err) = state.runtime.set_startup_enabled(&item.id, !item.enabled) {
            state.push_notice(NoticeKind::Error, err.to_string());
        }
    }
}
