use egui::{Color32, RichText, Sense};
use hogwatch_model::{tr, SocketConnection, SocketProtocol, SocketState, SystemSnapshot};

use crate::app_state::HogWatchAppState;
use crate::theme_egui::{rgba_to_color32, ResolvedTheme};
use crate::widgets::{badge, filter_chip, kv_row, protocol_label, socket_state_label, themed_card};

const ALL_SOCKET_STATES: [SocketState; 12] = [
    SocketState::Listen,
    SocketState::Established,
    SocketState::SynSent,
    SocketState::SynReceived,
    SocketState::FinWait1,
    SocketState::FinWait2,
    SocketState::TimeWait,
    SocketState::CloseWait,
    SocketState::LastAck,
    SocketState::Closing,
    SocketState::Closed,
    SocketState::Unknown,
];

pub fn render_network_view(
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
        if filter_chip(ui, theme, "All", state.network.protocol_filter.is_none()).clicked() {
            state.network.protocol_filter = None;
        }
        for proto in [
            SocketProtocol::Tcp,
            SocketProtocol::Tcp6,
            SocketProtocol::Udp,
            SocketProtocol::Udp6,
        ] {
            if filter_chip(
                ui,
                theme,
                protocol_label(proto),
                state.network.protocol_filter == Some(proto),
            )
            .clicked()
            {
                state.network.protocol_filter = Some(proto);
            }
        }

        ui.separator();
        let state_label = state
            .network
            .state_filter
            .map(socket_state_label)
            .unwrap_or("All States");
        egui::ComboBox::from_id_salt("socket_state_filter")
            .selected_text(state_label)
            .show_ui(ui, |ui| {
                ui.selectable_value(&mut state.network.state_filter, None, "All States");
                for st in ALL_SOCKET_STATES {
                    ui.selectable_value(
                        &mut state.network.state_filter,
                        Some(st),
                        socket_state_label(st),
                    );
                }
            });
    });

    ui.add_space(6.0);

    let q = state.search_query.trim().to_ascii_lowercase();
    let filtered: Vec<(usize, &SocketConnection)> = snap
        .connections
        .iter()
        .enumerate()
        .filter(|(_, c)| {
            state
                .network
                .protocol_filter
                .is_none_or(|p| c.protocol == p)
        })
        .filter(|(_, c)| state.network.state_filter.is_none_or(|s| c.state == s))
        .filter(|(_, c)| {
            if q.is_empty() {
                return true;
            }
            c.process_name.to_ascii_lowercase().contains(&q)
                || c.local_address.to_ascii_lowercase().contains(&q)
                || c.remote_address
                    .as_deref()
                    .is_some_and(|r| r.to_ascii_lowercase().contains(&q))
                || c.pid.to_string().contains(&q)
                || c.local_port.to_string().contains(&q)
        })
        .collect();

    themed_card(ui, theme, Some(tr(lang, "network.connections")), |ui| {
        ui.columns(5, |cols| {
            cols[0].label(
                RichText::new(tr(lang, "network.protocol"))
                    .size(11.0)
                    .strong(),
            );
            cols[1].label(RichText::new(tr(lang, "network.state")).size(11.0).strong());
            cols[2].label(RichText::new(tr(lang, "network.local")).size(11.0).strong());
            cols[3].label(
                RichText::new(tr(lang, "network.remote"))
                    .size(11.0)
                    .strong(),
            );
            cols[4].label(RichText::new(tr(lang, "process.name")).size(11.0).strong());
        });
        ui.separator();

        egui::ScrollArea::vertical()
            .auto_shrink([false, false])
            .show_rows(ui, 26.0, filtered.len(), |ui, range| {
                for row_pos in range {
                    let (orig_idx, conn) = filtered[row_pos];
                    let selected = state.network.selected_conn_idx == Some(orig_idx);
                    let fill = if selected {
                        rgba_to_color32(theme.palette.row_selected)
                    } else if row_pos % 2 == 1 {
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
                                cols[0].label(
                                    RichText::new(protocol_label(conn.protocol))
                                        .size(11.0)
                                        .monospace(),
                                );
                                cols[1].label(
                                    RichText::new(socket_state_label(conn.state))
                                        .size(11.0)
                                        .monospace(),
                                );
                                cols[2].label(
                                    RichText::new(format!(
                                        "{}:{}",
                                        conn.local_address, conn.local_port
                                    ))
                                    .size(11.0)
                                    .monospace(),
                                );
                                let remote = match (&conn.remote_address, conn.remote_port) {
                                    (Some(a), Some(p)) => format!("{a}:{p}"),
                                    (Some(a), None) => a.clone(),
                                    _ => "*:*".to_string(),
                                };
                                cols[3].label(RichText::new(remote).size(11.0).monospace());
                                cols[4].label(
                                    RichText::new(format!("{} ({})", conn.process_name, conn.pid))
                                        .size(11.0),
                                );
                            });
                        })
                        .response
                        .interact(Sense::click());
                    if resp.clicked() {
                        state.network.selected_conn_idx = Some(orig_idx);
                        state.inspector_open = true;
                    }
                }
            });
    });
}

pub fn render_network_inspector(
    ui: &mut egui::Ui,
    state: &HogWatchAppState,
    theme: &ResolvedTheme,
    snapshot: Option<&SystemSnapshot>,
) {
    let lang = state.settings.language;
    let Some(snap) = snapshot else {
        return;
    };
    let Some(idx) = state.network.selected_conn_idx else {
        ui.label(
            RichText::new("Select a socket row to inspect endpoint & owning process.")
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        return;
    };
    let Some(conn) = snap.connections.get(idx) else {
        ui.label("Selected connection closed.");
        return;
    };

    ui.horizontal(|ui| {
        badge(
            ui,
            theme,
            protocol_label(conn.protocol),
            rgba_to_color32(theme.palette.row_selected),
            rgba_to_color32(theme.palette.cpu_cyan),
        );
        badge(
            ui,
            theme,
            socket_state_label(conn.state),
            rgba_to_color32(theme.palette.elevated),
            rgba_to_color32(theme.palette.network_emerald),
        );
    });
    ui.separator();
    kv_row(
        ui,
        theme,
        tr(lang, "network.local"),
        &format!("{}:{}", conn.local_address, conn.local_port),
    );
    let remote = match (&conn.remote_address, conn.remote_port) {
        (Some(a), Some(p)) => format!("{a}:{p}"),
        (Some(a), None) => a.clone(),
        _ => "*:*".to_string(),
    };
    kv_row(ui, theme, tr(lang, "network.remote"), &remote);
    kv_row(ui, theme, "Process", &conn.process_name);
    kv_row(ui, theme, "PID", &conn.pid.to_string());
}
