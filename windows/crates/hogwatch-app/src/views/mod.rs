pub mod about;
pub mod components;
pub mod history;
mod history_widgets;
pub mod network;
pub mod overview;
pub mod performance;
mod performance_io;
pub mod processes;
pub mod services_startup;
pub mod settings;
mod settings_gallery;
mod shell;

use hogwatch_model::AppPage;

use crate::app_state::{should_show_overview_strip, HogWatchAppState};
use crate::hud::render_desktop_hud_viewport;
use crate::theme_egui::{context_system_is_dark, rgba_to_color32, ResolvedTheme};

/// `eframe::App` host driving HogWatch desktop UI, tray, HUD, and shortcuts.
pub struct HogWatchEframeApp {
    pub state: HogWatchAppState,
    ctx_attached: bool,
}

impl HogWatchEframeApp {
    pub fn new(state: HogWatchAppState) -> Self {
        Self {
            state,
            ctx_attached: false,
        }
    }
}

impl eframe::App for HogWatchEframeApp {
    fn update(&mut self, ctx: &egui::Context, frame: &mut eframe::Frame) {
        if !self.ctx_attached {
            self.state.runtime.attach_egui_context(ctx.clone());
            self.ctx_attached = true;
        }

        let sys_dark = context_system_is_dark(ctx);
        let theme = ResolvedTheme::resolve(
            self.state.settings.theme_style,
            self.state.settings.theme_mode,
            sys_dark,
        );
        ctx.set_visuals(theme.visuals.clone());

        shell::apply_native_backdrop_if_needed(&mut self.state, frame, &theme);
        shell::handle_tray_and_close_events(&mut self.state, ctx);
        shell::handle_keyboard_shortcuts(&mut self.state, ctx);

        let buffers = self.state.runtime.buffers_snapshot();
        shell::update_tray_from_buffers(&mut self.state, &buffers, &theme);

        if render_desktop_hud_viewport(
            ctx,
            &mut self.state.settings,
            &theme,
            buffers.latest_snapshot.as_ref(),
        ) {
            self.state.mark_settings_changed(false);
        }

        self.state.flush_debounced_settings();

        if !self.state.window_visible {
            ctx.request_repaint_after(std::time::Duration::from_millis(500));
            return;
        }

        shell::render_navigation_chrome(&mut self.state, ctx, &theme);

        if self.state.active_page.has_inspector_pane() && self.state.inspector_open {
            egui::SidePanel::right("hogwatch_inspector_panel")
                .resizable(true)
                .default_width(300.0)
                .min_width(240.0)
                .max_width(460.0)
                .frame(
                    egui::Frame::NONE
                        .fill(rgba_to_color32(theme.palette.surface_card))
                        .stroke(egui::Stroke::new(
                            theme.geometry().card_border_width.max(0.75),
                            rgba_to_color32(theme.palette.border),
                        ))
                        .inner_margin(egui::Margin::same(12)),
                )
                .show(ctx, |ui| {
                    shell::render_inspector_panel(ui, &mut self.state, &theme, &buffers);
                });
        }

        egui::CentralPanel::default()
            .frame(egui::Frame::NONE.inner_margin(egui::Margin::same(12)))
            .show(ctx, |ui| {
                let rect = ui.max_rect().expand(12.0);
                theme.paint_window_backdrop(ui.painter(), rect);

                shell::render_notices_bar(ui, &mut self.state, &theme);

                if should_show_overview_strip(
                    self.state.settings.overview_strip_mode,
                    self.state.active_page,
                ) {
                    overview::render_overview_strip(ui, &self.state, &theme, &buffers);
                    ui.add_space(8.0);
                }

                shell::render_contextual_search_bar(ui, &mut self.state, &theme);

                let snap = buffers.latest_snapshot.as_ref();
                match self.state.active_page {
                    AppPage::Processes => {
                        processes::render_processes_view(ui, &mut self.state, &theme, snap);
                    }
                    AppPage::Performance => {
                        performance::render_performance_view(
                            ui,
                            &self.state,
                            &theme,
                            &buffers,
                            snap,
                        );
                    }
                    AppPage::History => {
                        history::render_history_view(ui, &mut self.state, &theme);
                    }
                    AppPage::Network => {
                        network::render_network_view(ui, &mut self.state, &theme, snap);
                    }
                    AppPage::Services => {
                        services_startup::render_services_view(
                            ui,
                            &mut self.state,
                            &theme,
                            &buffers,
                        );
                    }
                    AppPage::Startup => {
                        services_startup::render_startup_view(
                            ui,
                            &mut self.state,
                            &theme,
                            &buffers,
                        );
                    }
                    AppPage::Components => {
                        components::render_components_view(ui, &mut self.state, &theme);
                    }
                    AppPage::Settings => {
                        settings::render_settings_view(ui, &mut self.state, &theme, snap);
                    }
                    AppPage::About => {
                        about::render_about_view(ui, &mut self.state, &theme, snap);
                    }
                }
            });

        shell::render_terminate_confirm_modal(ctx, &mut self.state, &theme);
        shell::capture_window_frame(&mut self.state, ctx);
    }
}
