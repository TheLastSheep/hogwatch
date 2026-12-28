use hogwatch_model::{heat_color, AppThemeStyle, RgbaColor, ThemeRegistry};

#[test]
fn embedded_theme_tokens_load_all_seven_themes_and_geometry_rules() {
    let reg = ThemeRegistry::embedded();
    assert_eq!(reg.schema_version, 1);
    assert_eq!(reg.default_style, AppThemeStyle::AppleVibrancy);
    assert_eq!(reg.typography.roles.hero_value.size_pt, 26.0);
    assert!(reg.typography.roles.mono_code.monospace);

    for style in AppThemeStyle::ALL {
        let spec = reg.style(style);
        assert!(!spec.display_name.is_empty());
        assert!(spec.dark.text_primary.a > 0.99);
        assert!(spec.light.text_primary.a > 0.99);
    }

    assert_eq!(
        reg.style(AppThemeStyle::AppleVibrancy).display_name,
        "Apple HIG Vibrancy"
    );
    assert_eq!(
        reg.style(AppThemeStyle::AppleVibrancy)
            .geometry
            .card_radius(6.0),
        11.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::AppleVibrancy)
            .geometry
            .card_radius(16.0),
        16.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::ObsidianDeck)
            .geometry
            .card_radius(8.0),
        8.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::AuroraGlass)
            .geometry
            .card_radius(8.0),
        13.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::CarbonPrecision)
            .geometry
            .card_radius(10.0),
        2.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::MaterialTonal)
            .geometry
            .card_radius(8.0),
        15.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::SwissEditorial)
            .geometry
            .card_radius(12.0),
        0.0
    );
    assert_eq!(
        reg.style(AppThemeStyle::NeoBrutal)
            .geometry
            .card_radius(12.0),
        4.0
    );

    let aurora_dark = reg.palette(AppThemeStyle::AuroraGlass, true);
    assert_eq!(aurora_dark.ambient_colors.as_ref().unwrap().len(), 3);
}

#[test]
fn rgba_color_parsing_and_formatting() {
    assert_eq!(
        RgbaColor::parse("#5AC8FA").unwrap(),
        RgbaColor::from_rgb(90, 200, 250)
    );
    assert_eq!(
        RgbaColor::parse("rgba(36, 38, 46, 0.78)").unwrap(),
        RgbaColor::from_rgba(36, 38, 46, 0.78)
    );
    assert!(RgbaColor::parse("#FFF").is_err());
    assert!(RgbaColor::parse("rgba(1, 2, 3)").is_err());
    assert!(RgbaColor::parse("hsl(0, 0%, 0%)").is_err());
}

#[test]
fn heat_color_piecewise_thresholds() {
    assert_eq!(heat_color(0.0, true), RgbaColor::TRANSPARENT);
    assert_eq!(heat_color(0.0149, false), RgbaColor::TRANSPARENT);
    assert_eq!(heat_color(-0.5, true), RgbaColor::TRANSPARENT);
    assert_eq!(heat_color(f64::NAN, true), RgbaColor::TRANSPARENT);

    let c_low_dark = heat_color(0.10, true);
    assert_eq!((c_low_dark.r, c_low_dark.g, c_low_dark.b), (245, 158, 11));
    assert!((c_low_dark.a - (0.08 + 0.10 * 0.22) as f32).abs() < 1e-6);

    let c_low_light = heat_color(0.10, false);
    assert!((c_low_light.a - (0.09 + 0.10 * 0.22) as f32).abs() < 1e-6);

    let c_mid_dark = heat_color(0.22, true);
    assert_eq!((c_mid_dark.r, c_mid_dark.g, c_mid_dark.b), (245, 158, 11));
    assert!((c_mid_dark.a - 0.14).abs() < 1e-6);

    let c_mid_light = heat_color(0.40, false);
    assert_eq!(
        (c_mid_light.r, c_mid_light.g, c_mid_light.b),
        (245, 158, 11)
    );
    assert!((c_mid_light.a - (0.16 + (0.40 - 0.22) * 0.30) as f32).abs() < 1e-6);

    let c_high_dark = heat_color(0.55, true);
    assert_eq!((c_high_dark.r, c_high_dark.g, c_high_dark.b), (234, 88, 12));
    assert!((c_high_dark.a - 0.24).abs() < 1e-6);

    let c_max_light = heat_color(1.5, false);
    assert_eq!((c_max_light.r, c_max_light.g, c_max_light.b), (234, 88, 12));
    assert!((c_max_light.a - (0.26 + 0.45 * 0.28) as f32).abs() < 1e-6);
}
