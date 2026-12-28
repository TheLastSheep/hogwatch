use egui::epaint::Shadow;
use egui::FontDefinitions;
use global_hotkey::HotKeyState;
use hogwatch_app::theme_egui::{
    build_egui_visuals, load_available_system_fonts, resolve_is_dark, rgba_to_color32,
    ResolvedTheme,
};
use hogwatch_app::tray::{
    advance_running_cat_phase, render_tray_rgba, running_cat_frame_index, running_cat_step_hz,
    should_toggle_on_tray_left_click, should_trigger_hotkey, TrayMetrics, RUNNING_CAT_FRAME_COUNT,
    TRAY_RGBA_BYTES,
};
use hogwatch_model::{AppThemeMode, AppThemeStyle, ThemeRegistry, TrayClickMode, TrayStyle};

#[test]
fn all_5_tray_styles_generate_valid_32x32_rgba_bitmaps_without_os_handles() {
    let low_metrics = TrayMetrics {
        cpu_percent: 8.0,
        memory_percent: 32.0,
        cpu_history: vec![6.0, 8.0, 9.0, 7.0, 8.0, 10.0, 9.0, 8.0],
        mem_history: vec![32.0; 8],
    };
    let high_metrics = TrayMetrics {
        cpu_percent: 94.0,
        memory_percent: 88.0,
        cpu_history: vec![75.0, 82.0, 88.0, 91.0, 95.0, 92.0, 96.0, 94.0],
        mem_history: vec![88.0; 8],
    };

    let mut rendered_dark = Vec::new();
    for style in TrayStyle::ALL {
        let dark_low = render_tray_rgba(style, &low_metrics, 0.0, true);
        let dark_high = render_tray_rgba(style, &high_metrics, 1.5, true);
        let light_high = render_tray_rgba(style, &high_metrics, 1.5, false);

        assert_eq!(dark_low.len(), TRAY_RGBA_BYTES);
        assert_eq!(dark_high.len(), TRAY_RGBA_BYTES);
        assert_eq!(light_high.len(), TRAY_RGBA_BYTES);

        // Must have non-transparent foreground pixels
        assert!(dark_low.as_chunks::<4>().0.iter().any(|px| px[3] > 0));
        assert!(light_high.as_chunks::<4>().0.iter().any(|px| px[3] > 0));

        if style != TrayStyle::AppIcon {
            assert_ne!(
                dark_low, dark_high,
                "dynamic tray style {style:?} must reflect CPU/memory/phase changes"
            );
        }
        rendered_dark.push(dark_high);
    }

    // All 5 styles must be visually distinct from one another.
    for i in 0..rendered_dark.len() {
        for j in (i + 1)..rendered_dark.len() {
            assert_ne!(rendered_dark[i], rendered_dark[j]);
        }
    }
}

#[test]
fn running_cat_cadence_scales_monotonically_with_cpu_and_advances_frames() {
    let mut prev_hz = 0.0_f64;
    for cpu in [0.0, 5.0, 20.0, 45.0, 60.0, 85.0, 100.0] {
        let hz = running_cat_step_hz(cpu);
        assert!(hz > prev_hz, "cadence must increase strictly at cpu={cpu}");
        prev_hz = hz;
    }

    assert_eq!(running_cat_step_hz(f64::NAN), running_cat_step_hz(0.0));
    assert_eq!(running_cat_step_hz(-15.0), running_cat_step_hz(0.0));
    assert_eq!(running_cat_step_hz(150.0), running_cat_step_hz(100.0));

    let low_phase = advance_running_cat_phase(0.0, 10.0, 0.2);
    let high_phase = advance_running_cat_phase(0.0, 95.0, 0.2);
    assert!(high_phase > low_phase);

    let frames: Vec<Vec<u8>> = (0..RUNNING_CAT_FRAME_COUNT)
        .map(|idx| {
            assert_eq!(running_cat_frame_index(idx as f64 + 0.1), idx);
            render_tray_rgba(
                TrayStyle::RunningCat,
                &TrayMetrics::default(),
                idx as f64,
                true,
            )
        })
        .collect();
    for i in 0..frames.len() {
        for j in (i + 1)..frames.len() {
            assert_ne!(frames[i], frames[j], "cat frames {i} and {j} must differ");
        }
    }
}

#[test]
fn all_7_themes_map_dark_and_light_into_egui_visuals_accurately() {
    let registry = ThemeRegistry::embedded();
    assert_eq!(registry.default_style, AppThemeStyle::AppleVibrancy);

    assert!(resolve_is_dark(AppThemeMode::System, true));
    assert!(!resolve_is_dark(AppThemeMode::System, false));
    assert!(resolve_is_dark(AppThemeMode::Dark, false));
    assert!(!resolve_is_dark(AppThemeMode::Light, true));

    for style in AppThemeStyle::ALL {
        for is_dark in [true, false] {
            let mode = if is_dark {
                AppThemeMode::Dark
            } else {
                AppThemeMode::Light
            };
            let resolved = ResolvedTheme::resolve(style, mode, false);
            let visuals = build_egui_visuals(style, is_dark);
            let expected_palette = registry.palette(style, is_dark);

            assert_eq!(visuals.dark_mode, is_dark);
            assert_eq!(
                visuals.window_fill,
                rgba_to_color32(expected_palette.window_bg)
            );
            assert_eq!(
                visuals.panel_fill,
                rgba_to_color32(expected_palette.window_bg)
            );
            assert_eq!(
                visuals.faint_bg_color,
                rgba_to_color32(expected_palette.surface_card)
            );
            assert_eq!(
                visuals.override_text_color,
                Some(rgba_to_color32(expected_palette.text_primary))
            );
            assert_eq!(
                visuals.selection.bg_fill,
                rgba_to_color32(expected_palette.row_selected)
            );

            match style {
                AppThemeStyle::NeoBrutal => {
                    assert_eq!(resolved.geometry().card_border_width, 2.0);
                    assert_eq!(visuals.window_stroke.width, 2.0);
                    assert_eq!(visuals.window_shadow.offset, [3, 3]);
                    assert_eq!(visuals.window_shadow.blur, 0);
                }
                AppThemeStyle::SwissEditorial => {
                    assert_eq!(resolved.card_radius_px(10.0), 0.0);
                    assert_eq!(visuals.window_corner_radius, egui::CornerRadius::ZERO);
                    assert_eq!(visuals.window_shadow, Shadow::NONE);
                }
                AppThemeStyle::MaterialTonal => {
                    assert_eq!(visuals.window_shadow, Shadow::NONE);
                    assert!(resolved.card_radius_px(10.0) >= 15.0);
                }
                AppThemeStyle::AppleVibrancy => {
                    assert!(resolved.card_radius_px(6.0) >= 11.0);
                    assert!(resolved.geometry().uses_top_specular_rim);
                }
                AppThemeStyle::AuroraGlass => {
                    assert!(resolved.card_radius_px(8.0) >= 13.0);
                    assert_eq!(
                        expected_palette.ambient_colors.as_ref().map(|v| v.len()),
                        Some(3)
                    );
                }
                AppThemeStyle::CarbonPrecision => {
                    assert!(resolved.card_radius_px(10.0) <= 2.0);
                }
                AppThemeStyle::ObsidianDeck => {
                    assert_eq!(resolved.card_radius_px(10.0), 10.0);
                }
            }
        }
    }

    // Font loader handles present/missing system fonts smoothly without panicking.
    let mut defs = FontDefinitions::default();
    let _loaded = load_available_system_fonts(&mut defs);
}

#[test]
fn tray_click_mode_and_hotkey_state_guards_prevent_double_toggles() {
    assert!(should_toggle_on_tray_left_click(TrayClickMode::Popover));
    assert!(!should_toggle_on_tray_left_click(TrayClickMode::Menu));

    assert!(should_trigger_hotkey(HotKeyState::Pressed));
    assert!(!should_trigger_hotkey(HotKeyState::Released));
}
