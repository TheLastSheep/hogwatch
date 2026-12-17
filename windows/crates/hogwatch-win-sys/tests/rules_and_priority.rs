use hogwatch_model::{ProcessCategory, ProcessInfo, ProcessRule, ProcessRuleMatchType};
use hogwatch_win_sys::{
    match_process_rule, nice_to_windows_priority, MockSystemBackend, ProcessController,
    TelemetryProvider, WindowsPriorityClass,
};

fn make_proc(name: &str, display: &str, bundle: Option<&str>, path: Option<&str>) -> ProcessInfo {
    ProcessInfo {
        pid: 4242,
        ppid: 1,
        name: name.to_string(),
        display_name: display.to_string(),
        bundle_id: bundle.map(str::to_string),
        executable_path: path.map(str::to_string),
        category: ProcessCategory::Application,
        ..ProcessInfo::default()
    }
}

fn make_rule(
    match_type: ProcessRuleMatchType,
    match_value: &str,
    target_nice: Option<i32>,
    efficiency_mode: Option<bool>,
    is_enabled: bool,
) -> ProcessRule {
    serde_json::from_value(serde_json::json!({
        "id": "00000000-0000-4000-8000-000000000001",
        "matchValue": match_value,
        "matchType": match_type,
        "targetNice": target_nice,
        "efficiencyMode": efficiency_mode,
        "isEnabled": is_enabled,
        "note": null
    }))
    .expect("valid ProcessRule JSON")
}

#[test]
fn nice_maps_to_expected_windows_priority_bands() {
    for n in -20..=-11 {
        assert_eq!(nice_to_windows_priority(n), WindowsPriorityClass::High);
    }
    for n in -10..=-3 {
        assert_eq!(
            nice_to_windows_priority(n),
            WindowsPriorityClass::AboveNormal
        );
    }
    for n in -2..=2 {
        assert_eq!(nice_to_windows_priority(n), WindowsPriorityClass::Normal);
    }
    for n in 3..=10 {
        assert_eq!(
            nice_to_windows_priority(n),
            WindowsPriorityClass::BelowNormal
        );
    }
    for n in 11..=20 {
        assert_eq!(nice_to_windows_priority(n), WindowsPriorityClass::Idle);
    }
}

#[test]
fn priority_class_roundtrips_win32_flags_and_canonical_nice() {
    let classes = [
        WindowsPriorityClass::Idle,
        WindowsPriorityClass::BelowNormal,
        WindowsPriorityClass::Normal,
        WindowsPriorityClass::AboveNormal,
        WindowsPriorityClass::High,
        WindowsPriorityClass::Realtime,
    ];
    for cls in classes {
        let raw = cls.as_win32_flag();
        assert_eq!(WindowsPriorityClass::from_win32_flag(raw), Some(cls));
        assert!(!cls.label().is_empty());
        if cls != WindowsPriorityClass::Realtime {
            assert_eq!(nice_to_windows_priority(cls.canonical_nice()), cls);
        }
    }
    assert_eq!(WindowsPriorityClass::from_win32_flag(0x1234_5678), None);
}

#[test]
fn match_process_rule_handles_all_variants_case_insensitively() {
    let proc = make_proc(
        "Code.exe",
        "Visual Studio Code",
        Some("Microsoft.VSCode"),
        Some(r"C:\Users\Harris\AppData\Local\Programs\Microsoft VS Code\Code.exe"),
    );

    assert!(match_process_rule(
        &proc,
        &make_rule(ProcessRuleMatchType::Name, "CODE.EXE", None, None, true)
    ));
    assert!(match_process_rule(
        &proc,
        &make_rule(ProcessRuleMatchType::Name, "code", None, None, true)
    ));
    assert!(match_process_rule(
        &proc,
        &make_rule(
            ProcessRuleMatchType::Name,
            "visual studio code",
            None,
            None,
            true
        )
    ));
    assert!(!match_process_rule(
        &proc,
        &make_rule(ProcessRuleMatchType::Name, "code_helper", None, None, true)
    ));
    assert!(!match_process_rule(
        &proc,
        &make_rule(ProcessRuleMatchType::Name, "   ", None, None, true)
    ));

    assert!(match_process_rule(
        &proc,
        &make_rule(
            ProcessRuleMatchType::BundleId,
            "microsoft.vscode",
            None,
            None,
            true
        )
    ));
    assert!(!match_process_rule(
        &proc,
        &make_rule(
            ProcessRuleMatchType::BundleId,
            "com.other",
            None,
            None,
            true
        )
    ));

    assert!(match_process_rule(
        &proc,
        &make_rule(
            ProcessRuleMatchType::PathPrefix,
            r"c:\users\harris\appdata\local",
            None,
            None,
            true,
        )
    ));
    assert!(match_process_rule(
        &proc,
        &make_rule(
            ProcessRuleMatchType::PathPrefix,
            "C:/Users/HARRIS/AppData/Local/Programs/",
            None,
            None,
            true,
        )
    ));
    assert!(!match_process_rule(
        &proc,
        &make_rule(
            ProcessRuleMatchType::PathPrefix,
            r"D:\Apps",
            None,
            None,
            true
        )
    ));

    let no_meta = make_proc("idle", "Idle", None, None);
    assert!(!match_process_rule(
        &no_meta,
        &make_rule(ProcessRuleMatchType::BundleId, "x", None, None, true)
    ));
    assert!(!match_process_rule(
        &no_meta,
        &make_rule(ProcessRuleMatchType::PathPrefix, "C:\\", None, None, true)
    ));
}

#[test]
fn apply_process_rules_skips_disabled_and_updates_matching_processes() {
    let backend = MockSystemBackend::new();
    let snap = backend.sample().expect("initial mock snapshot");

    let rules = vec![
        make_rule(
            ProcessRuleMatchType::Name,
            "msedge.exe",
            Some(18),
            Some(true),
            false,
        ),
        make_rule(
            ProcessRuleMatchType::Name,
            "Code.exe",
            Some(12),
            Some(true),
            true,
        ),
        make_rule(
            ProcessRuleMatchType::BundleId,
            "microsoft.windowsTerminal_8wekyb3d8bbwe",
            Some(-12),
            Some(false),
            true,
        ),
        // Protected kernel process PID 4: fails gracefully with AccessDenied and does not abort.
        make_rule(ProcessRuleMatchType::Name, "System", Some(15), None, true),
    ];

    let updated = backend.apply_process_rules(&rules, &snap.processes);
    assert_eq!(updated, 2);

    let after = backend.sample().expect("post-rule snapshot");
    let code = after.processes.iter().find(|p| p.pid == 4120).unwrap();
    assert_eq!(code.priority_nice, 15);
    assert!(code.efficiency_mode);

    let term = after.processes.iter().find(|p| p.pid == 6104).unwrap();
    assert_eq!(term.priority_nice, -15);
    assert!(!term.efficiency_mode);

    let edge = after.processes.iter().find(|p| p.pid == 5280).unwrap();
    assert_eq!(edge.priority_nice, 0);
    assert!(!edge.efficiency_mode);
}

#[test]
fn windows_backdrop_resolution_handles_embedded_themes_and_hint_keywords() {
    use hogwatch_model::{AppThemeStyle, ThemeGeometry};
    use hogwatch_win_sys::{backdrop_for_geometry, backdrop_for_style, WindowsBackdropKind};

    assert_eq!(
        backdrop_for_style(AppThemeStyle::AppleVibrancy),
        WindowsBackdropKind::Mica
    );
    assert_eq!(WindowsBackdropKind::Mica.as_dwm_raw(), 2);

    assert_eq!(
        backdrop_for_style(AppThemeStyle::AuroraGlass),
        WindowsBackdropKind::Acrylic
    );
    assert_eq!(WindowsBackdropKind::Acrylic.as_dwm_raw(), 3);

    for opaque in [
        AppThemeStyle::ObsidianDeck,
        AppThemeStyle::CarbonPrecision,
        AppThemeStyle::MaterialTonal,
        AppThemeStyle::SwissEditorial,
        AppThemeStyle::NeoBrutal,
    ] {
        assert_eq!(backdrop_for_style(opaque), WindowsBackdropKind::None);
    }
    assert_eq!(WindowsBackdropKind::None.as_dwm_raw(), 1);
    assert_eq!(WindowsBackdropKind::MicaAlt.as_dwm_raw(), 4);

    let custom_tabbed = ThemeGeometry {
        surface_material: "micaAlt".to_string(),
        card_radius_rule: "base".to_string(),
        badge_corner_radius: 4.0,
        card_border_width: 1.0,
        uses_top_specular_rim: false,
        chrome_transparent_backdrop: true,
        windows_backdrop_hint: "Win11 Mica Alt tabbed backdrop".to_string(),
    };
    assert_eq!(
        backdrop_for_geometry(AppThemeStyle::AppleVibrancy, &custom_tabbed),
        WindowsBackdropKind::MicaAlt
    );

    let custom_tabbed_kw = ThemeGeometry {
        windows_backdrop_hint: "tabbed".to_string(),
        ..custom_tabbed.clone()
    };
    assert_eq!(
        backdrop_for_geometry(AppThemeStyle::AppleVibrancy, &custom_tabbed_kw),
        WindowsBackdropKind::MicaAlt
    );

    let custom_acrylic = ThemeGeometry {
        windows_backdrop_hint: "Acrylic transient material".to_string(),
        ..custom_tabbed.clone()
    };
    assert_eq!(
        backdrop_for_geometry(AppThemeStyle::AppleVibrancy, &custom_acrylic),
        WindowsBackdropKind::Acrylic
    );

    let custom_opaque = ThemeGeometry {
        chrome_transparent_backdrop: false,
        windows_backdrop_hint: "Mica ignored when opaque".to_string(),
        ..custom_tabbed
    };
    assert_eq!(
        backdrop_for_geometry(AppThemeStyle::AppleVibrancy, &custom_opaque),
        WindowsBackdropKind::None
    );
}
