use hogwatch_model::{
    format_bytes, format_rate, format_temp, tr, AppLanguage, AppPage, ByteUnitMode,
    HistoryMetricKind, NetRateUnitMode, PageGroup, SearchTarget, SocketProtocol, SocketState,
    SystemSnapshot, WindowsServiceDomain, WindowsStartupLocation,
};

#[test]
fn app_page_exact_order_and_shortcuts() {
    let expected = [
        (
            AppPage::Processes,
            1,
            "processes",
            PageGroup::Primary,
            true,
            SearchTarget::Processes,
            true,
            true,
        ),
        (
            AppPage::Performance,
            2,
            "performance",
            PageGroup::Primary,
            false,
            SearchTarget::None,
            true,
            false,
        ),
        (
            AppPage::History,
            3,
            "history",
            PageGroup::Primary,
            false,
            SearchTarget::History,
            false,
            true,
        ),
        (
            AppPage::Network,
            4,
            "network",
            PageGroup::Primary,
            false,
            SearchTarget::Connections,
            true,
            true,
        ),
        (
            AppPage::Services,
            5,
            "services",
            PageGroup::Primary,
            false,
            SearchTarget::Services,
            true,
            true,
        ),
        (
            AppPage::Startup,
            6,
            "startup",
            PageGroup::Primary,
            false,
            SearchTarget::StartupItems,
            true,
            true,
        ),
        (
            AppPage::Components,
            7,
            "components",
            PageGroup::Utility,
            false,
            SearchTarget::None,
            false,
            false,
        ),
        (
            AppPage::Settings,
            8,
            "settings",
            PageGroup::Utility,
            false,
            SearchTarget::None,
            false,
            false,
        ),
        (
            AppPage::About,
            9,
            "about",
            PageGroup::Utility,
            false,
            SearchTarget::None,
            false,
            false,
        ),
    ];

    assert_eq!(AppPage::ALL.len(), 9);
    assert_eq!(AppPage::default(), AppPage::Processes);
    assert_eq!(AppPage::from_shortcut_digit(0), None);
    assert_eq!(AppPage::from_shortcut_digit(10), None);

    for (idx, item) in expected.iter().enumerate() {
        let page = AppPage::ALL[idx];
        assert_eq!(page, item.0);
        assert_eq!(page.shortcut_digit(), item.1);
        assert_eq!(AppPage::from_shortcut_digit(item.1), Some(page));
        assert_eq!(page.id(), item.2);
        assert_eq!(page.group(), item.3);
        assert_eq!(page.starts_on_launch(), item.4);
        assert_eq!(page.search_target(), item.5);
        assert_eq!(page.shows_auto_overview_strip(), item.6);
        assert_eq!(page.has_inspector_pane(), item.7);
        assert_ne!(tr(AppLanguage::ZhHans, page.title_key()), page.title_key());
        assert_ne!(tr(AppLanguage::En, page.title_key()), page.title_key());
    }
}

#[test]
fn i18n_fallback_and_core_keys() {
    assert_eq!(tr(AppLanguage::ZhHans, "nav.processes"), "进程");
    assert_eq!(tr(AppLanguage::En, "nav.processes"), "Processes");
    assert_eq!(tr(AppLanguage::En, "nonexistent.key"), "nonexistent.key");
}

#[test]
fn byte_rate_and_temperature_formatters() {
    assert_eq!(format_bytes(0, ByteUnitMode::Iec), "0 B");
    assert_eq!(format_bytes(512, ByteUnitMode::Iec), "512 B");
    assert_eq!(format_bytes(1024, ByteUnitMode::Iec), "1.00 KiB");
    assert_eq!(format_bytes(1024, ByteUnitMode::Binary), "1.00 KB");
    assert_eq!(format_bytes(1000, ByteUnitMode::Decimal), "1.00 KB");
    assert_eq!(
        format_bytes(15 * 1024 * 1024, ByteUnitMode::Iec),
        "15.0 MiB"
    );
    assert_eq!(
        format_bytes(256 * 1024 * 1024, ByteUnitMode::Iec),
        "256 MiB"
    );

    assert_eq!(
        format_rate(1024, ByteUnitMode::Iec, NetRateUnitMode::BytesPerSec),
        "1.00 KiB/s"
    );
    assert_eq!(
        format_rate(125_000_000, ByteUnitMode::Iec, NetRateUnitMode::BitsPerSec),
        "1.00 Gbps"
    );
    assert_eq!(
        format_rate(u64::MAX, ByteUnitMode::Decimal, NetRateUnitMode::BitsPerSec),
        "147574 Pbps"
    );

    assert_eq!(format_temp(42.5, false), "42.5°C");
    assert_eq!(format_temp(100.0, true), "212.0°F");
    assert_eq!(format_temp(f64::NAN, false), "--");
    assert_eq!(format_temp(f64::INFINITY, true), "--");
}

#[test]
fn telemetry_enums_and_snapshot_serde() {
    let states = [
        (SocketState::Listen, "\"listen\""),
        (SocketState::Established, "\"established\""),
        (SocketState::SynSent, "\"synSent\""),
        (SocketState::SynReceived, "\"synReceived\""),
        (SocketState::FinWait1, "\"finWait1\""),
        (SocketState::FinWait2, "\"finWait2\""),
        (SocketState::TimeWait, "\"timeWait\""),
        (SocketState::CloseWait, "\"closeWait\""),
        (SocketState::LastAck, "\"lastAck\""),
        (SocketState::Closing, "\"closing\""),
        (SocketState::Closed, "\"closed\""),
        (SocketState::Unknown, "\"unknown\""),
    ];
    for (state, json) in states {
        assert_eq!(serde_json::to_string(&state).unwrap(), json);
        assert_eq!(serde_json::from_str::<SocketState>(json).unwrap(), state);
    }

    assert_eq!(
        serde_json::to_string(&SocketProtocol::Tcp6).unwrap(),
        "\"tcp6\""
    );
    assert_eq!(
        serde_json::to_string(&WindowsServiceDomain::Win32OwnProcess).unwrap(),
        "\"win32OwnProcess\""
    );
    assert_eq!(
        serde_json::to_string(&WindowsStartupLocation::AppxStartupTask).unwrap(),
        "\"appxStartupTask\""
    );

    assert_eq!(HistoryMetricKind::ALL.len(), 19);
    for m in HistoryMetricKind::ALL {
        assert_eq!(HistoryMetricKind::from_key(m.as_key()), Some(m));
        assert!(!m.sql_column().is_empty());
    }

    let snap = SystemSnapshot::default();
    let encoded = serde_json::to_string(&snap).unwrap();
    let decoded: SystemSnapshot = serde_json::from_str(&encoded).unwrap();
    assert_eq!(decoded, snap);
}
