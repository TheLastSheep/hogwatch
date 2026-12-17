use std::fs;

use serde_json::Value;
use tempfile::TempDir;
use uuid::Uuid;

use hogwatch_model::{
    AppLanguage, AppSettings, AppThemeMode, AppThemeStyle, ByteUnitMode, NavPosition,
    NetRateUnitMode, OverviewStripMode, ProcessRule, ProcessRuleMatchType, SettingsError,
    SettingsStore, TrayClickMode, TrayStyle, WindowFrame, MAX_IMPORT_BYTES,
    SETTINGS_SCHEMA_VERSION,
};

#[test]
fn export_envelope_has_24_fields_and_excludes_machine_local_fields() {
    let dir = TempDir::new().unwrap();
    let store = SettingsStore::new(dir.path().join("settings.json"));

    let mut settings = AppSettings {
        history_folder: Some("D:\\Secret\\HogWatchHistory".to_string()),
        launch_at_login: true,
        ai_access_enabled: true,
        window_frame: Some(WindowFrame {
            x: 100.0,
            y: 200.0,
            width: 1280.0,
            height: 820.0,
            maximized: false,
        }),
        ..Default::default()
    };
    settings.desktop_hud.origin_x = Some(42.0);
    settings.desktop_hud.origin_y = Some(84.0);

    let json_text = store.export_json(&settings).unwrap();
    let val: Value = serde_json::from_str(&json_text).unwrap();

    assert_eq!(val["schemaVersion"], SETTINGS_SCHEMA_VERSION);
    assert!(val["exportedAt"].as_str().is_some());

    let exported_obj = val["settings"].as_object().unwrap();
    assert_eq!(exported_obj.len(), 24);
    assert_eq!(exported_obj["trayClickMode"], "popover");
    assert!(!exported_obj.contains_key("historyFolder"));
    assert!(!exported_obj.contains_key("launchAtLogin"));
    assert!(!exported_obj.contains_key("aiAccessEnabled"));
    assert!(!exported_obj.contains_key("windowFrame"));

    let hud_obj = exported_obj["desktopHud"].as_object().unwrap();
    assert_eq!(hud_obj.len(), 13);
    assert_eq!(hud_obj["showTempPower"], true);
    assert_eq!(hud_obj["warningThreshold"], 75.0);
    assert_eq!(hud_obj["criticalThreshold"], 90.0);
    assert!(!hud_obj.contains_key("originX"));
    assert!(!hud_obj.contains_key("originY"));
}

#[test]
fn import_envelope_preserves_machine_local_fields_and_applies_clamps() {
    let dir = TempDir::new().unwrap();
    let store = SettingsStore::new(dir.path().join("settings.json"));

    let mut local = AppSettings {
        history_folder: Some("C:\\Users\\Alice\\AppData\\Local\\HogWatch".to_string()),
        launch_at_login: true,
        ai_access_enabled: true,
        window_frame: Some(WindowFrame {
            x: 50.0,
            y: 60.0,
            width: 1400.0,
            height: 900.0,
            maximized: true,
        }),
        ..Default::default()
    };
    local.desktop_hud.origin_x = Some(1200.0);
    local.desktop_hud.origin_y = Some(30.0);

    let incoming = AppSettings {
        language: AppLanguage::En,
        theme_mode: AppThemeMode::Dark,
        theme_style: AppThemeStyle::NeoBrutal,
        nav_position: NavPosition::Sidebar,
        overview_strip_mode: OverviewStripMode::Always,
        byte_unit_mode: ByteUnitMode::Decimal,
        net_rate_unit_mode: NetRateUnitMode::BitsPerSec,
        temperature_fahrenheit: true,
        tray_style: TrayStyle::RunningCat,
        tray_click_mode: TrayClickMode::Menu,
        history_retention_days: 180,
        process_rules: vec![ProcessRule {
            id: Uuid::new_v4(),
            match_value: "heavy.exe".to_string(),
            match_type: ProcessRuleMatchType::Name,
            target_nice: Some(15),
            efficiency_mode: Some(true),
            is_enabled: true,
            note: Some("throttle".to_string()),
        }],
        ..Default::default()
    };

    // Craft JSON directly to test clamping of out-of-range numeric values on import.
    let mut envelope_val: Value = serde_json::to_value(store.export_envelope(&incoming)).unwrap();
    envelope_val["settings"]["sampleIntervalSeconds"] = serde_json::json!(0.05);
    envelope_val["settings"]["backgroundSampleIntervalSeconds"] = serde_json::json!(120.0);
    envelope_val["settings"]["historyRetentionDays"] = serde_json::json!(999);
    envelope_val["settings"]["desktopHud"]["opacity"] = serde_json::json!(0.01);
    envelope_val["settings"]["desktopHud"]["showTempPower"] = serde_json::json!(false);
    envelope_val["settings"]["desktopHud"]["warningThreshold"] = serde_json::json!(12.0);
    envelope_val["settings"]["desktopHud"]["criticalThreshold"] = serde_json::json!(150.0);
    envelope_val["settings"]["processRules"][0]["targetNice"] = serde_json::json!(99);

    let payload = serde_json::to_vec(&envelope_val).unwrap();
    let merged = store.import_envelope(&local, &payload).unwrap();

    // Portable fields updated + clamped
    assert_eq!(merged.language, AppLanguage::En);
    assert_eq!(merged.theme_mode, AppThemeMode::Dark);
    assert_eq!(merged.theme_style, AppThemeStyle::NeoBrutal);
    assert_eq!(merged.nav_position, NavPosition::Sidebar);
    assert_eq!(merged.tray_style, TrayStyle::RunningCat);
    assert_eq!(merged.tray_click_mode, TrayClickMode::Menu);
    assert_eq!(merged.sample_interval_seconds, 0.25);
    assert_eq!(merged.background_sample_interval_seconds, 60.0);
    assert_eq!(merged.history_retention_days, 365);
    assert_eq!(merged.desktop_hud.opacity, 0.2);
    assert!(!merged.desktop_hud.show_temp_power);
    assert_eq!(merged.desktop_hud.warning_threshold, 40.0);
    assert_eq!(merged.desktop_hud.critical_threshold, 99.0);
    assert_eq!(merged.process_rules[0].target_nice, Some(20));

    // All 6 machine-local fields preserved
    assert_eq!(merged.history_folder, local.history_folder);
    assert!(merged.launch_at_login);
    assert!(merged.ai_access_enabled);
    assert_eq!(merged.window_frame, local.window_frame);
    assert_eq!(merged.desktop_hud.origin_x, Some(1200.0));
    assert_eq!(merged.desktop_hud.origin_y, Some(30.0));
}

#[test]
fn import_envelope_rejects_unknown_version_oversized_and_unknown_fields() {
    let dir = TempDir::new().unwrap();
    let store = SettingsStore::new(dir.path().join("settings.json"));
    let current = AppSettings::default();

    let mut val: Value = serde_json::to_value(store.export_envelope(&current)).unwrap();
    val["schemaVersion"] = serde_json::json!(2);
    let err = store
        .import_envelope(&current, &serde_json::to_vec(&val).unwrap())
        .unwrap_err();
    assert!(matches!(err, SettingsError::UnsupportedSchemaVersion(2)));

    // Unknown additional property rejected (additionalProperties: false)
    let mut val2: Value = serde_json::to_value(store.export_envelope(&current)).unwrap();
    val2["settings"]["aiAccessEnabled"] = serde_json::json!(true);
    let err = store
        .import_envelope(&current, &serde_json::to_vec(&val2).unwrap())
        .unwrap_err();
    assert!(matches!(err, SettingsError::Json(_)));

    // Empty process rule matchValue rejected
    let mut with_bad_rule = current.clone();
    with_bad_rule.process_rules.push(ProcessRule {
        id: Uuid::new_v4(),
        match_value: "   ".to_string(),
        match_type: ProcessRuleMatchType::Name,
        target_nice: Some(-30),
        efficiency_mode: None,
        is_enabled: true,
        note: None,
    });
    let bad_rule_bytes = store.export_json(&with_bad_rule).unwrap().into_bytes();
    let err = store
        .import_envelope(&current, &bad_rule_bytes)
        .unwrap_err();
    assert!(matches!(err, SettingsError::InvalidRule(_)));

    // Oversized > 4 MiB payload rejected before parsing
    let huge = vec![b' '; MAX_IMPORT_BYTES + 1];
    let err = store.import_envelope(&current, &huge).unwrap_err();
    assert!(matches!(
        err,
        SettingsError::PayloadTooLarge {
            size,
            max: MAX_IMPORT_BYTES
        } if size == MAX_IMPORT_BYTES + 1
    ));
}

#[test]
fn atomic_save_and_corrupt_backup_recovery() {
    let dir = TempDir::new().unwrap();
    let settings_path = dir.path().join("nested").join("settings.json");
    let store = SettingsStore::new(&settings_path);

    // Missing file returns defaults cleanly
    let initial = store.load_with_status().unwrap();
    assert!(!initial.recovered_from_corrupt);
    assert_eq!(initial.settings, AppSettings::default());

    // Save with out-of-range fields and overwrite atomically
    let mut custom = AppSettings {
        sample_interval_seconds: 99.0,
        background_sample_interval_seconds: 0.1,
        history_retention_days: 0,
        ai_access_enabled: true,
        ..Default::default()
    };
    custom.desktop_hud.opacity = 5.0;
    store.save(&custom).unwrap();

    let loaded = store.load().unwrap();
    assert_eq!(loaded.sample_interval_seconds, 60.0);
    assert_eq!(loaded.background_sample_interval_seconds, 1.0);
    assert_eq!(loaded.history_retention_days, 1);
    assert_eq!(loaded.desktop_hud.opacity, 1.0);
    assert!(loaded.ai_access_enabled);

    // Corrupt file gets moved to settings.json.corrupt
    fs::write(&settings_path, b"{not valid json!!!").unwrap();
    let recovered = store.load_with_status().unwrap();
    assert!(recovered.recovered_from_corrupt);
    assert_eq!(recovered.settings, AppSettings::default());

    let corrupt_path = store.corrupt_backup_path();
    assert_eq!(corrupt_path.file_name().unwrap(), "settings.json.corrupt");
    assert_eq!(fs::read(&corrupt_path).unwrap(), b"{not valid json!!!");
    assert!(!settings_path.exists());

    // Oversized on-disk settings.json (> 4 MiB) also triggers corrupt backup
    fs::write(&settings_path, vec![b' '; MAX_IMPORT_BYTES + 1]).unwrap();
    let oversized_recovered = store.load_with_status().unwrap();
    assert!(oversized_recovered.recovered_from_corrupt);
    assert_eq!(oversized_recovered.settings, AppSettings::default());
    assert_eq!(
        fs::metadata(&corrupt_path).unwrap().len() as usize,
        MAX_IMPORT_BYTES + 1
    );
}

#[test]
fn import_envelope_applies_optional_defaults_and_resolves_default_path() {
    let dir = TempDir::new().unwrap();
    let store = SettingsStore::new(dir.path().join("settings.json"));
    let current = AppSettings::default();

    let mut val: Value = serde_json::to_value(store.export_envelope(&current)).unwrap();
    let obj = val["settings"].as_object_mut().unwrap();
    obj.remove("themeStyle");
    obj.remove("backgroundSampleIntervalSeconds");
    obj.remove("trayClickMode");
    let hud_obj = obj["desktopHud"].as_object_mut().unwrap();
    hud_obj.remove("showTempPower");
    hud_obj.remove("warningThreshold");
    hud_obj.remove("criticalThreshold");

    let imported = store
        .import_envelope(&current, &serde_json::to_vec(&val).unwrap())
        .unwrap();
    assert_eq!(imported.theme_style, AppThemeStyle::AppleVibrancy);
    assert_eq!(imported.background_sample_interval_seconds, 5.0);
    assert_eq!(imported.tray_click_mode, TrayClickMode::Popover);
    assert!(imported.desktop_hud.show_temp_power);
    assert_eq!(imported.desktop_hud.warning_threshold, 75.0);
    assert_eq!(imported.desktop_hud.critical_threshold, 90.0);

    let default_path = SettingsStore::default_path().unwrap();
    assert!(default_path.ends_with("HogWatch/settings.json"));
}
