use hogwatch_model::AppThemeStyle;
use hogwatch_win_sys::{
    current_process_arch, format_host_architecture, host_supports_system_backdrop,
    normalize_windows_os_name, plan_dwm_attributes, supports_eco_qos, supports_system_backdrop,
    WindowsBackdropKind, WindowsDarkModeAttr, WIN10_1507_BUILD, WIN10_1709_BUILD, WIN10_1809_BUILD,
    WIN10_20H1_BUILD, WIN11_21H2_BUILD, WIN11_22H2_BUILD,
};

#[test]
fn dwm_plan_adapts_gracefully_across_win10_and_win11_builds() {
    let win10_rtm = plan_dwm_attributes(WIN10_1507_BUILD, AppThemeStyle::AppleVibrancy);
    assert_eq!(win10_rtm.dark_mode_attr, WindowsDarkModeAttr::None);
    assert!(!win10_rtm.apply_backdrop);
    assert_eq!(win10_rtm.backdrop, WindowsBackdropKind::None);

    let win10_1809 = plan_dwm_attributes(WIN10_1809_BUILD, AppThemeStyle::AppleVibrancy);
    assert_eq!(win10_1809.dark_mode_attr, WindowsDarkModeAttr::Legacy19);
    assert!(!win10_1809.apply_backdrop);

    let win10_22h2 = plan_dwm_attributes(19_045, AppThemeStyle::AuroraGlass);
    assert_eq!(win10_22h2.dark_mode_attr, WindowsDarkModeAttr::Official20);
    assert!(!win10_22h2.apply_backdrop);

    let win11_21h2 = plan_dwm_attributes(WIN11_21H2_BUILD, AppThemeStyle::AppleVibrancy);
    assert_eq!(win11_21h2.dark_mode_attr, WindowsDarkModeAttr::Official20);
    assert!(!win11_21h2.apply_backdrop);

    let win11_22h2 = plan_dwm_attributes(WIN11_22H2_BUILD, AppThemeStyle::AppleVibrancy);
    assert_eq!(win11_22h2.dark_mode_attr, WindowsDarkModeAttr::Official20);
    assert!(win11_22h2.apply_backdrop);
    assert_eq!(win11_22h2.backdrop, WindowsBackdropKind::Mica);

    let win11_aurora = plan_dwm_attributes(26_100, AppThemeStyle::AuroraGlass);
    assert!(win11_aurora.apply_backdrop);
    assert_eq!(win11_aurora.backdrop, WindowsBackdropKind::Acrylic);

    let win11_solid = plan_dwm_attributes(26_100, AppThemeStyle::ObsidianDeck);
    assert!(win11_solid.apply_backdrop);
    assert_eq!(win11_solid.backdrop, WindowsBackdropKind::None);
}

#[test]
fn os_name_normalizes_win11_product_name_quirk() {
    assert_eq!(
        normalize_windows_os_name("Windows 10 Pro", 22_631),
        "Windows 11 Pro"
    );
    assert_eq!(
        normalize_windows_os_name("Windows 10 Home", WIN11_21H2_BUILD),
        "Windows 11 Home"
    );
    assert_eq!(
        normalize_windows_os_name("Windows 10 Pro", WIN10_20H1_BUILD),
        "Windows 10 Pro"
    );
    assert_eq!(normalize_windows_os_name("", 26_100), "Windows 11");
    assert_eq!(normalize_windows_os_name("", 19_045), "Windows 10");
}

#[test]
fn arch_formatter_reports_native_and_wow64_emulation() {
    assert_eq!(format_host_architecture("x86_64", "x86_64"), "x86_64");
    assert_eq!(format_host_architecture("aarch64", "aarch64"), "aarch64");
    assert_eq!(format_host_architecture("x86", "x86"), "x86");
    assert_eq!(format_host_architecture("arm", "arm"), "arm");
    assert_eq!(
        format_host_architecture("x86_64", "x86"),
        "x86_64 (x86 emulated/WOW64)"
    );
    assert_eq!(
        format_host_architecture("aarch64", "x86"),
        "aarch64 (x86 emulated/WOW64)"
    );
    assert_eq!(
        format_host_architecture("aarch64", "arm"),
        "aarch64 (arm emulated/WOW64)"
    );
    assert!(!current_process_arch().is_empty());
    let _ = host_supports_system_backdrop();
}

#[test]
fn feature_thresholds_match_windows_releases() {
    assert!(!supports_eco_qos(15_063));
    assert!(supports_eco_qos(WIN10_1709_BUILD));
    assert!(!supports_system_backdrop(WIN11_21H2_BUILD));
    assert!(supports_system_backdrop(WIN11_22H2_BUILD));
}
