use egui::{Color32, Pos2, Rect, Response, RichText, Sense, Stroke, Vec2};
use hogwatch_model::{
    AppLanguage, ByteUnitMode, CoreKind, NetRateUnitMode, ProcessCategory, ProcessInfo,
    ServiceStatus, SocketProtocol, SocketState, WindowsServiceDomain, WindowsStartupLocation,
};

use crate::theme_egui::{rgba_to_color32, with_alpha, ResolvedTheme};

/// Renders a themed card container honoring `card_radius`, `card_border_width`, `card_shadow`,
/// and `uses_top_specular_rim` from `spec/theme-tokens.json`.
pub fn themed_card(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    title: Option<&str>,
    add_contents: impl FnOnce(&mut egui::Ui),
) {
    let frame = theme.card_frame(10.0);
    let resp = frame.show(ui, |ui| {
        if let Some(t) = title {
            ui.horizontal(|ui| {
                ui.label(
                    RichText::new(t)
                        .size(12.5)
                        .strong()
                        .color(rgba_to_color32(theme.palette.text_primary)),
                );
            });
            ui.add_space(4.0);
        }
        add_contents(ui);
    });
    theme.paint_top_specular_rim(ui.painter(), resp.response.rect);
}

pub fn badge(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    text: &str,
    fill: Color32,
    text_color: Color32,
) {
    egui::Frame::NONE
        .fill(fill)
        .corner_radius(theme.badge_corner_radius())
        .inner_margin(egui::Margin::symmetric(6, 2))
        .show(ui, |ui| {
            ui.label(RichText::new(text).size(10.5).strong().color(text_color));
        });
}

pub fn filter_chip(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    label: &str,
    selected: bool,
) -> Response {
    let fill = if selected {
        rgba_to_color32(theme.palette.row_selected)
    } else {
        rgba_to_color32(theme.palette.elevated)
    };
    let stroke_color = if selected {
        rgba_to_color32(theme.palette.cpu_cyan)
    } else {
        rgba_to_color32(theme.palette.border)
    };
    let text_color = rgba_to_color32(theme.palette.text_primary);
    let btn = egui::Button::new(RichText::new(label).size(11.5).color(text_color))
        .fill(fill)
        .stroke(Stroke::new(
            theme.geometry().card_border_width.max(1.0),
            stroke_color,
        ))
        .corner_radius(theme.badge_corner_radius());
    ui.add(btn)
}

pub fn kv_row(ui: &mut egui::Ui, theme: &ResolvedTheme, label: &str, value: &str) {
    ui.horizontal(|ui| {
        ui.label(
            RichText::new(label)
                .size(11.0)
                .color(rgba_to_color32(theme.palette.text_muted)),
        );
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            ui.label(
                RichText::new(value)
                    .size(11.5)
                    .monospace()
                    .color(rgba_to_color32(theme.palette.text_primary)),
            );
        });
    });
}

pub fn progress_bar(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    fraction: f32,
    fill_color: Color32,
    right_label: Option<&str>,
) {
    let frac = fraction.clamp(0.0, 1.0);
    let desired = Vec2::new(ui.available_width().max(60.0), 14.0);
    let (rect, _resp) = ui.allocate_exact_size(desired, Sense::hover());
    let radius = theme.badge_corner_radius();
    let track = rgba_to_color32(theme.palette.elevated);
    let border = rgba_to_color32(theme.palette.subtle_divider);

    ui.painter().rect(
        rect,
        radius,
        track,
        Stroke::new(0.75_f32, border),
        egui::StrokeKind::Inside,
    );
    if frac > 0.005 {
        let mut fill_rect = rect;
        fill_rect.max.x = rect.min.x + rect.width() * frac;
        ui.painter().rect_filled(fill_rect, radius, fill_color);
    }
    if let Some(txt) = right_label {
        ui.painter().text(
            rect.right_center() - Vec2::new(6.0, 0.0),
            egui::Align2::RIGHT_CENTER,
            txt,
            egui::FontId::monospace(10.5),
            rgba_to_color32(theme.palette.text_primary),
        );
    }
}

pub fn sparkline_chart(
    ui: &mut egui::Ui,
    theme: &ResolvedTheme,
    primary: &[f32],
    overlay: Option<(&[f32], Color32)>,
    primary_color: Color32,
    max_val: f32,
    height: f32,
) {
    let width = ui.available_width().max(80.0);
    let (rect, _resp) = ui.allocate_exact_size(Vec2::new(width, height), Sense::hover());
    let bg = rgba_to_color32(theme.palette.elevated);
    let grid = rgba_to_color32(theme.palette.subtle_divider);
    ui.painter().rect(
        rect,
        theme.card_corner_radius(6.0),
        bg,
        Stroke::new(0.75_f32, rgba_to_color32(theme.palette.border)),
        egui::StrokeKind::Inside,
    );

    for step in 1..4 {
        let y = rect.top() + rect.height() * (step as f32 / 4.0);
        ui.painter().line_segment(
            [
                Pos2::new(rect.left() + 2.0, y),
                Pos2::new(rect.right() - 2.0, y),
            ],
            Stroke::new(0.5_f32, grid),
        );
    }

    let safe_max = if max_val.is_finite() && max_val > 0.0 {
        max_val
    } else {
        1.0
    };

    paint_polyline(ui.painter(), rect, primary, safe_max, primary_color, true);
    if let Some((ov, overlay_color)) = overlay {
        paint_polyline(ui.painter(), rect, ov, safe_max, overlay_color, false);
    }
}

fn paint_polyline(
    painter: &egui::Painter,
    rect: Rect,
    values: &[f32],
    max_val: f32,
    color: Color32,
    fill_under: bool,
) {
    if values.len() < 2 {
        return;
    }
    let inner = rect.shrink2(Vec2::new(4.0, 4.0));
    let n = values.len() as f32 - 1.0;
    let pts: Vec<Pos2> = values
        .iter()
        .enumerate()
        .map(|(i, v)| {
            let x = inner.left() + (i as f32 / n) * inner.width();
            let frac = (v / max_val).clamp(0.0, 1.0);
            let y = inner.bottom() - frac * inner.height();
            Pos2::new(x, y)
        })
        .collect();

    if fill_under {
        let mut poly = pts.clone();
        poly.push(Pos2::new(inner.right(), inner.bottom()));
        poly.push(Pos2::new(inner.left(), inner.bottom()));
        painter.add(egui::Shape::convex_polygon(
            poly,
            Color32::from_rgba_unmultiplied(color.r(), color.g(), color.b(), 36),
            Stroke::NONE,
        ));
    }

    for pair in pts.windows(2) {
        painter.line_segment([pair[0], pair[1]], Stroke::new(1.6_f32, color));
    }
}

pub fn format_duration_hms(seconds: u64) -> String {
    let days = seconds / 86_400;
    let hours = (seconds % 86_400) / 3_600;
    let mins = (seconds % 3_600) / 60;
    let secs = seconds % 60;
    if days > 0 {
        format!("{days}d {hours:02}:{mins:02}:{secs:02}")
    } else {
        format!("{hours:02}:{mins:02}:{secs:02}")
    }
}

pub fn category_label(lang: AppLanguage, cat: ProcessCategory) -> &'static str {
    match (lang, cat) {
        (AppLanguage::ZhHans, ProcessCategory::Application) => "应用",
        (AppLanguage::ZhHans, ProcessCategory::Background) => "后台",
        (AppLanguage::ZhHans, ProcessCategory::System) => "系统",
        (AppLanguage::En, ProcessCategory::Application) => "App",
        (AppLanguage::En, ProcessCategory::Background) => "Background",
        (AppLanguage::En, ProcessCategory::System) => "System",
    }
}

pub fn core_kind_label(kind: CoreKind) -> &'static str {
    match kind {
        CoreKind::Performance => "P",
        CoreKind::Efficiency => "E",
        CoreKind::LowPowerEfficiency => "LP-E",
        CoreKind::Standard => "Std",
    }
}

pub fn protocol_label(p: SocketProtocol) -> &'static str {
    match p {
        SocketProtocol::Tcp => "TCP",
        SocketProtocol::Tcp6 => "TCP6",
        SocketProtocol::Udp => "UDP",
        SocketProtocol::Udp6 => "UDP6",
    }
}

pub fn socket_state_label(s: SocketState) -> &'static str {
    match s {
        SocketState::Listen => "LISTEN",
        SocketState::Established => "ESTABLISHED",
        SocketState::SynSent => "SYN_SENT",
        SocketState::SynReceived => "SYN_RECV",
        SocketState::FinWait1 => "FIN_WAIT_1",
        SocketState::FinWait2 => "FIN_WAIT_2",
        SocketState::TimeWait => "TIME_WAIT",
        SocketState::CloseWait => "CLOSE_WAIT",
        SocketState::LastAck => "LAST_ACK",
        SocketState::Closing => "CLOSING",
        SocketState::Closed => "CLOSED",
        SocketState::Unknown => "UNKNOWN",
    }
}

pub fn service_status_color(status: ServiceStatus, theme: &ResolvedTheme) -> Color32 {
    match status {
        ServiceStatus::Running => rgba_to_color32(theme.palette.network_emerald),
        ServiceStatus::Stopped => rgba_to_color32(theme.palette.text_muted),
        ServiceStatus::Error => rgba_to_color32(theme.palette.destructive_red),
        ServiceStatus::Disabled => rgba_to_color32(theme.palette.disk_amber),
        ServiceStatus::Unknown => rgba_to_color32(theme.palette.text_secondary),
    }
}

pub fn service_domain_label(domain: WindowsServiceDomain) -> &'static str {
    match domain {
        WindowsServiceDomain::Win32OwnProcess => "Win32 Own",
        WindowsServiceDomain::Win32ShareProcess => "Win32 Share",
        WindowsServiceDomain::KernelDriver => "Kernel Driver",
        WindowsServiceDomain::FileSystemDriver => "FS Driver",
        WindowsServiceDomain::UserService => "User Service",
    }
}

pub fn startup_location_label(loc: WindowsStartupLocation) -> &'static str {
    match loc {
        WindowsStartupLocation::RegistryCurrentUserRun => "HKCU\\Run",
        WindowsStartupLocation::RegistryLocalMachineRun => "HKLM\\Run",
        WindowsStartupLocation::StartupFolderUser => "User Startup",
        WindowsStartupLocation::StartupFolderCommon => "Common Startup",
        WindowsStartupLocation::ScheduledTask => "Scheduled Task",
        WindowsStartupLocation::AppxStartupTask => "AppX Startup",
    }
}

pub fn process_row_subtitle(
    proc: &ProcessInfo,
    byte_mode: ByteUnitMode,
    rate_mode: NetRateUnitMode,
) -> String {
    format!(
        "PID {} · {} · Net {}",
        proc.pid,
        hogwatch_model::format_bytes(proc.memory_bytes, byte_mode),
        hogwatch_model::format_rate(proc.network_bps, byte_mode, rate_mode),
    )
}

pub fn subtle_accent_fill(theme: &ResolvedTheme, color: hogwatch_model::RgbaColor) -> Color32 {
    with_alpha(color, if theme.is_dark { 0.16 } else { 0.12 })
}
