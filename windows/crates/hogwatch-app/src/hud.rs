use egui::{
    Color32, Pos2, RichText, Stroke, Vec2, ViewportBuilder, ViewportCommand, ViewportId,
    WindowLevel,
};
use hogwatch_model::{
    format_bytes, format_rate, format_temp, tr, AppLanguage, AppSettings, DesktopHudConfig,
    NetRateUnitMode, SystemSnapshot, HUD_CRITICAL_THRESHOLD_MAX, HUD_CRITICAL_THRESHOLD_MIN,
    HUD_WARNING_THRESHOLD_MAX, HUD_WARNING_THRESHOLD_MIN,
};

use crate::theme_egui::{rgba_to_color32, with_alpha, ResolvedTheme};

pub fn hud_viewport_id() -> ViewportId {
    ViewportId::from_hash_of("hogwatch_desktop_hud")
}

/// Resolves HUD metric accent color using `warning_threshold` (`diskAmber`) and
/// `critical_threshold` (`destructiveRed`).
pub fn hud_load_color(
    percent: f64,
    cfg: &DesktopHudConfig,
    theme: &ResolvedTheme,
    normal: Color32,
) -> Color32 {
    if !percent.is_finite() {
        return normal;
    }
    let critical = cfg
        .critical_threshold
        .clamp(HUD_CRITICAL_THRESHOLD_MIN, HUD_CRITICAL_THRESHOLD_MAX);
    let warning = cfg
        .warning_threshold
        .clamp(HUD_WARNING_THRESHOLD_MIN, HUD_WARNING_THRESHOLD_MAX)
        .min(critical);
    if percent >= critical {
        rgba_to_color32(theme.palette.destructive_red)
    } else if percent >= warning {
        rgba_to_color32(theme.palette.disk_amber)
    } else {
        normal
    }
}

/// Computes HUD window size based on `compact_mode` and visible metric rows.
pub fn compute_hud_size(cfg: &DesktopHudConfig) -> Vec2 {
    if cfg.compact_mode {
        Vec2::new(260.0, 96.0)
    } else {
        let mut rows = 1_usize;
        if cfg.show_cpu {
            rows += 1;
        }
        if cfg.show_memory {
            rows += 1;
        }
        if cfg.show_disk {
            rows += 1;
        }
        if cfg.show_network {
            rows += 1;
        }
        if cfg.show_gpu {
            rows += 1;
        }
        if cfg.show_battery {
            rows += 1;
        }
        if cfg.show_temp_power {
            rows += 1;
        }
        let h = 44.0 + (rows as f32) * 24.0;
        Vec2::new(296.0, h.clamp(120.0, 284.0))
    }
}

/// Renders the floating Desktop HUD viewport when `settings.desktop_hud.enabled` is true,
/// and persists updated `origin_x` / `origin_y` when moved.
pub fn render_desktop_hud_viewport(
    ctx: &egui::Context,
    settings: &mut AppSettings,
    theme: &ResolvedTheme,
    snapshot: Option<&SystemSnapshot>,
) -> bool {
    let lang = settings.language;
    let byte_mode = settings.byte_unit_mode;
    let rate_mode = settings.net_rate_unit_mode;
    let temp_fahrenheit = settings.temperature_fahrenheit;
    let cfg = &mut settings.desktop_hud;

    if !cfg.enabled {
        return false;
    }

    let size = compute_hud_size(cfg);
    let mut builder = ViewportBuilder::default()
        .with_title("HogWatch HUD")
        .with_decorations(false)
        .with_transparent(true)
        .with_resizable(false)
        .with_taskbar(false)
        .with_inner_size(size)
        .with_window_level(if cfg.always_on_top {
            WindowLevel::AlwaysOnTop
        } else {
            WindowLevel::Normal
        });

    if let (Some(x), Some(y)) = (cfg.origin_x, cfg.origin_y) {
        if x.is_finite() && y.is_finite() {
            builder = builder.with_position(Pos2::new(x as f32, y as f32));
        }
    }

    let mut changed = false;
    ctx.show_viewport_immediate(hud_viewport_id(), builder, |hud_ctx, _class| {
        hud_ctx.set_visuals(theme.visuals.clone());
        if hud_ctx.input(|i| i.viewport().close_requested()) {
            cfg.enabled = false;
            changed = true;
            return;
        }

        if let Some(outer) = hud_ctx.input(|i| i.viewport().outer_rect) {
            let nx = f64::from(outer.min.x);
            let ny = f64::from(outer.min.y);
            if cfg.origin_x != Some(nx) || cfg.origin_y != Some(ny) {
                cfg.origin_x = Some(nx);
                cfg.origin_y = Some(ny);
                changed = true;
            }
        }

        let opacity = cfg.opacity.clamp(0.2, 1.0) as f32;
        let bg = with_alpha(theme.palette.surface_card, opacity);
        let border = with_alpha(theme.palette.border, (opacity + 0.15).min(1.0));
        let frame = egui::Frame::NONE
            .fill(bg)
            .stroke(Stroke::new(
                theme.geometry().card_border_width.max(1.0),
                border,
            ))
            .corner_radius(theme.card_corner_radius(10.0))
            .inner_margin(egui::Margin::same(10));

        egui::CentralPanel::default()
            .frame(frame)
            .show(hud_ctx, |ui| {
                let title_color = rgba_to_color32(theme.palette.text_primary);
                let muted = rgba_to_color32(theme.palette.text_muted);

                let header = ui.horizontal(|ui| {
                    ui.label(
                        RichText::new("HogWatch HUD")
                            .strong()
                            .size(12.0)
                            .color(title_color),
                    );
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui.small_button("×").clicked() {
                            cfg.enabled = false;
                            changed = true;
                        }
                        let mode_label = if cfg.compact_mode { "⤢" } else { "⤡" };
                        if ui.small_button(mode_label).clicked() {
                            cfg.compact_mode = !cfg.compact_mode;
                            changed = true;
                        }
                        let pin_label = if cfg.always_on_top { "📌" } else { "○" };
                        if ui.small_button(pin_label).clicked() {
                            cfg.always_on_top = !cfg.always_on_top;
                            changed = true;
                        }
                    });
                });

                if header.response.interact(egui::Sense::drag()).dragged() {
                    hud_ctx.send_viewport_cmd(ViewportCommand::StartDrag);
                }

                ui.separator();

                let Some(snap) = snapshot else {
                    ui.label(
                        RichText::new(tr(lang, "status.loading"))
                            .color(muted)
                            .size(11.0),
                    );
                    return;
                };

                if cfg.compact_mode {
                    ui.horizontal_wrapped(|ui| {
                        if cfg.show_cpu {
                            hud_chip(
                                ui,
                                "CPU",
                                &format!("{:.1}%", snap.cpu.total_percent),
                                hud_load_color(
                                    snap.cpu.total_percent,
                                    cfg,
                                    theme,
                                    rgba_to_color32(theme.palette.cpu_cyan),
                                ),
                            );
                        }
                        if cfg.show_memory {
                            hud_chip(
                                ui,
                                "RAM",
                                &format!("{:.0}%", snap.memory.used_percent),
                                hud_load_color(
                                    snap.memory.used_percent,
                                    cfg,
                                    theme,
                                    rgba_to_color32(theme.palette.memory_purple),
                                ),
                            );
                        }
                        if cfg.show_gpu {
                            let gpu_pct = snap
                                .gpus
                                .first()
                                .and_then(|g| g.utilization_percent)
                                .unwrap_or(0.0);
                            hud_chip(
                                ui,
                                "GPU",
                                &format!("{gpu_pct:.0}%"),
                                hud_load_color(
                                    gpu_pct,
                                    cfg,
                                    theme,
                                    rgba_to_color32(theme.palette.gpu_rose),
                                ),
                            );
                        }
                        if cfg.show_battery {
                            if let Some(bat) = &snap.battery {
                                if bat.present {
                                    hud_chip(
                                        ui,
                                        "BAT",
                                        &format!("{:.0}%", bat.charge_percent),
                                        rgba_to_color32(theme.palette.battery_lime),
                                    );
                                }
                            }
                        }
                    });
                } else {
                    if cfg.show_cpu {
                        hud_row(
                            ui,
                            tr(lang, "metric.cpu"),
                            &format!("{:.1}%", snap.cpu.total_percent),
                            hud_load_color(
                                snap.cpu.total_percent,
                                cfg,
                                theme,
                                rgba_to_color32(theme.palette.cpu_cyan),
                            ),
                            muted,
                        );
                    }
                    if cfg.show_memory {
                        hud_row(
                            ui,
                            tr(lang, "metric.memory"),
                            &format!(
                                "{} / {} ({:.0}%)",
                                format_bytes(snap.memory.used_bytes, byte_mode),
                                format_bytes(snap.memory.total_bytes, byte_mode),
                                snap.memory.used_percent
                            ),
                            hud_load_color(
                                snap.memory.used_percent,
                                cfg,
                                theme,
                                rgba_to_color32(theme.palette.memory_purple),
                            ),
                            muted,
                        );
                    }
                    if cfg.show_disk {
                        let read: u64 = snap.disks.iter().map(|d| d.read_bytes_per_sec).sum();
                        let write: u64 = snap.disks.iter().map(|d| d.write_bytes_per_sec).sum();
                        hud_row(
                            ui,
                            tr(lang, "metric.disk"),
                            &format!(
                                "R {} · W {}",
                                format_rate(read, byte_mode, NetRateUnitMode::BytesPerSec),
                                format_rate(write, byte_mode, NetRateUnitMode::BytesPerSec)
                            ),
                            rgba_to_color32(theme.palette.disk_amber),
                            muted,
                        );
                    }
                    if cfg.show_network {
                        let rx: u64 = snap.networks.iter().map(|n| n.rx_bytes_per_sec).sum();
                        let tx: u64 = snap.networks.iter().map(|n| n.tx_bytes_per_sec).sum();
                        hud_row(
                            ui,
                            tr(lang, "metric.network"),
                            &format!(
                                "↓{} ↑{}",
                                format_rate(rx, byte_mode, rate_mode),
                                format_rate(tx, byte_mode, rate_mode)
                            ),
                            rgba_to_color32(theme.palette.network_emerald),
                            muted,
                        );
                    }
                    if cfg.show_gpu {
                        let gpu_pct = snap
                            .gpus
                            .first()
                            .and_then(|g| g.utilization_percent)
                            .unwrap_or(0.0);
                        let vram = snap
                            .gpus
                            .first()
                            .map(|g| format_bytes(g.dedicated_vram_used_bytes, byte_mode))
                            .unwrap_or_default();
                        hud_row(
                            ui,
                            tr(lang, "metric.gpu"),
                            &format!("{gpu_pct:.0}% · {vram}"),
                            hud_load_color(
                                gpu_pct,
                                cfg,
                                theme,
                                rgba_to_color32(theme.palette.gpu_rose),
                            ),
                            muted,
                        );
                    }
                    if cfg.show_temp_power {
                        let mut parts = Vec::new();
                        if let Some(t) = snap.cpu.temperature_celsius {
                            parts.push(format_temp(t, temp_fahrenheit));
                        }
                        if let Some(w) = snap.cpu.package_watts {
                            parts.push(format!("{w:.1} W"));
                        }
                        if !parts.is_empty() {
                            let label = match lang {
                                AppLanguage::ZhHans => "温度 / 功耗",
                                AppLanguage::En => "Temp / Power",
                            };
                            hud_row(
                                ui,
                                label,
                                &parts.join(" · "),
                                rgba_to_color32(theme.palette.disk_amber),
                                muted,
                            );
                        }
                    }
                    if cfg.show_battery {
                        if let Some(bat) = &snap.battery {
                            if bat.present {
                                let state = if bat.is_charging {
                                    "⚡"
                                } else if bat.on_ac_power {
                                    "AC"
                                } else {
                                    ""
                                };
                                hud_row(
                                    ui,
                                    tr(lang, "metric.battery"),
                                    &format!("{:.0}% {state}", bat.charge_percent),
                                    rgba_to_color32(theme.palette.battery_lime),
                                    muted,
                                );
                            }
                        }
                    }
                }
            });
    });

    changed
}

fn hud_chip(ui: &mut egui::Ui, label: &str, value: &str, color: Color32) {
    ui.horizontal(|ui| {
        ui.spacing_mut().item_spacing.x = 4.0;
        ui.label(RichText::new(label).size(10.0).color(color).strong());
        ui.label(RichText::new(value).size(12.0).monospace().strong());
    });
}

fn hud_row(ui: &mut egui::Ui, label: &str, value: &str, accent: Color32, muted: Color32) {
    ui.horizontal(|ui| {
        ui.label(RichText::new(label).size(11.0).color(muted));
        ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
            ui.label(RichText::new(value).size(11.5).monospace().color(accent));
        });
    });
}
