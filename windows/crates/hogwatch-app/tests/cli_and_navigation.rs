use hogwatch_app::app_state::{
    apply_navigation_shortcut, handle_window_close, should_show_overview_strip,
    startup_target_exists,
};
use hogwatch_app::cli::{parse_args, CliError, CliOptions};
use hogwatch_app::hud::{compute_hud_size, hud_load_color};
use hogwatch_app::theme_egui::{rgba_to_color32, ResolvedTheme};
use hogwatch_model::{
    AppPage, AppThemeMode, AppThemeStyle, DesktopHudConfig, OverviewStripMode, SearchTarget,
    StartupItem, WindowsStartupLocation,
};

#[test]
fn cli_parses_hidden_mcp_help_version_and_rejects_conflicts() {
    assert_eq!(parse_args::<[&str; 0], &str>([]), Ok(CliOptions::default()));
    assert_eq!(
        parse_args(["--hidden"]),
        Ok(CliOptions {
            hidden: true,
            ..Default::default()
        })
    );
    assert_eq!(
        parse_args(["--mcp"]),
        Ok(CliOptions {
            mcp: true,
            ..Default::default()
        })
    );
    assert_eq!(
        parse_args(["--help"]),
        Ok(CliOptions {
            help: true,
            ..Default::default()
        })
    );
    assert_eq!(
        parse_args(["-V"]),
        Ok(CliOptions {
            version: true,
            ..Default::default()
        })
    );
    assert_eq!(
        parse_args(["--mcp", "--hidden"]),
        Err(CliError::ConflictingFlags)
    );
    assert_eq!(
        parse_args(["--bogus"]),
        Err(CliError::UnknownFlag("--bogus".to_string()))
    );
}

#[test]
fn shortcuts_jump_across_all_9_pages_and_focus_search_contextually() {
    let mut page = AppPage::Processes;
    let mut focus_search = false;

    // Without Ctrl/Cmd modifier, digit/F must not navigate or focus.
    assert!(!apply_navigation_shortcut(
        &mut page,
        &mut focus_search,
        false,
        Some(5),
        false
    ));
    assert_eq!(page, AppPage::Processes);

    let expected = [
        (1, AppPage::Processes, true),
        (2, AppPage::Performance, false),
        (3, AppPage::History, true),
        (4, AppPage::Network, true),
        (5, AppPage::Services, true),
        (6, AppPage::Startup, true),
        (7, AppPage::Components, false),
        (8, AppPage::Settings, false),
        (9, AppPage::About, false),
    ];

    for (digit, target_page, has_search) in expected {
        assert!(apply_navigation_shortcut(
            &mut page,
            &mut focus_search,
            true,
            Some(digit),
            false
        ));
        assert_eq!(page, target_page);

        focus_search = false;
        let triggered = apply_navigation_shortcut(&mut page, &mut focus_search, true, None, true);
        assert_eq!(triggered, has_search);
        assert_eq!(focus_search, has_search);
        assert_eq!(page.search_target() != SearchTarget::None, has_search);
    }

    // Out-of-range digit does not switch active page.
    page = AppPage::Settings;
    assert!(!apply_navigation_shortcut(
        &mut page,
        &mut focus_search,
        true,
        Some(0),
        false
    ));
    assert_eq!(page, AppPage::Settings);
}

#[test]
fn overview_strip_visibility_matches_spec_for_auto_always_and_hidden() {
    let auto_visible = [
        AppPage::Processes,
        AppPage::Performance,
        AppPage::Network,
        AppPage::Services,
        AppPage::Startup,
    ];
    let auto_hidden = [
        AppPage::History,
        AppPage::Components,
        AppPage::Settings,
        AppPage::About,
    ];

    for page in auto_visible {
        assert!(should_show_overview_strip(OverviewStripMode::Auto, page));
        assert!(should_show_overview_strip(OverviewStripMode::Always, page));
        assert!(!should_show_overview_strip(OverviewStripMode::Hidden, page));
    }
    for page in auto_hidden {
        assert!(!should_show_overview_strip(OverviewStripMode::Auto, page));
        assert!(should_show_overview_strip(OverviewStripMode::Always, page));
        assert!(!should_show_overview_strip(OverviewStripMode::Hidden, page));
    }
}

#[test]
fn window_close_respects_keep_in_tray_and_hud_size_scales() {
    let mut visible = true;
    assert!(!handle_window_close(true, false, &mut visible));
    assert!(!visible);

    let mut visible_quit = true;
    assert!(handle_window_close(true, true, &mut visible_quit));
    assert!(handle_window_close(false, false, &mut visible_quit));

    let compact = DesktopHudConfig {
        compact_mode: true,
        ..Default::default()
    };
    let full = DesktopHudConfig {
        compact_mode: false,
        show_gpu: true,
        show_battery: true,
        show_temp_power: true,
        ..Default::default()
    };
    assert!(compute_hud_size(&full).y > compute_hud_size(&compact).y);

    let theme = ResolvedTheme::resolve(AppThemeStyle::AppleVibrancy, AppThemeMode::Dark, true);
    let normal = rgba_to_color32(theme.palette.cpu_cyan);
    let warn = rgba_to_color32(theme.palette.disk_amber);
    let crit = rgba_to_color32(theme.palette.destructive_red);
    assert_eq!(hud_load_color(40.0, &full, &theme, normal), normal);
    assert_eq!(hud_load_color(75.0, &full, &theme, normal), warn);
    assert_eq!(hud_load_color(90.0, &full, &theme, normal), crit);

    let missing_item = StartupItem {
        id: "stale".into(),
        name: "Legacy".into(),
        publisher: None,
        location: WindowsStartupLocation::RegistryCurrentUserRun,
        command: r"C:\missing\missing_sync.exe".into(),
        executable_path: Some(r"C:\missing\missing_sync.exe".into()),
        enabled: true,
        impact: None,
    };
    assert!(!startup_target_exists(&missing_item));
}
