use hogwatch_mcp::{
    all_tools, windows_instance_mutex_name, windows_pipe_name, windows_user_only_sddl,
    PrivacyRedactor, RedactedProcessInfo, RedactedServiceInfo, RedactedStartupItem,
    RedactedSystemOverview, CLIENT_RECV_TIMEOUT_SECS, CLIENT_SEND_TIMEOUT_SECS,
    MAX_CONCURRENT_CLIENTS, MAX_LINE_BYTES, PROTOCOL_VERSION, SERVER_NAME,
    SERVER_RECV_TIMEOUT_SECS, SERVER_SEND_TIMEOUT_SECS, SERVER_VERSION,
};
use hogwatch_win_sys::{MockSystemBackend, ServiceController, StartupScanner, TelemetryProvider};
use serde_json::{json, Value};

#[test]
fn redactor_replaces_userprofile_and_other_user_segments_case_insensitively() {
    let redactor = PrivacyRedactor::new(r"C:\Users\harris\");
    assert_eq!(redactor.user_profile(), r"C:\Users\harris");

    assert_eq!(redactor.redact_path(r"C:\Users\harris"), "~");
    assert_eq!(redactor.redact_path(r"c:\users\HARRIS"), "~");
    assert_eq!(redactor.redact_path("C:/Users/harris"), "~");

    assert_eq!(
        redactor.redact_path(r"C:\Users\harris\Documents\Q4.docx"),
        r"~\Documents\Q4.docx"
    );
    assert_eq!(
        redactor.redact_path("c:/users/harris/AppData/Local/app.exe"),
        r"~\AppData/Local/app.exe"
    );

    // Must respect segment boundaries (harrisburg != harris).
    assert_eq!(
        redactor.redact_path(r"C:\Users\harrisburg\notes.txt"),
        r"C:\Users\<user>\notes.txt"
    );

    // Other Windows drive letters & Unix /Users/<other> segments.
    assert_eq!(
        redactor.redact_path(r"D:\Users\Alice\Desktop\plan.md"),
        r"C:\Users\<user>\Desktop\plan.md"
    );
    assert_eq!(redactor.redact_path("d:/users/bob"), r"C:\Users\<user>");
    assert_eq!(
        redactor.redact_path("/Users/charlie/Projects/hogwatch"),
        r"C:\Users\<user>/Projects/hogwatch"
    );
    assert_eq!(redactor.redact_path("/users/dana"), r"C:\Users\<user>");
    assert_eq!(
        redactor.redact_path("/home/linuxuser/.ssh/id_ed25519"),
        "/home/<user>/.ssh/id_ed25519"
    );
    assert_eq!(redactor.redact_path("/home/bob"), "/home/<user>");
}

#[test]
fn redactor_strips_sids_and_sensitive_json_keys() {
    let redactor = PrivacyRedactor::new(r"C:\Users\harris");
    let text = redactor.redact_text(
        r#"User S-1-5-21-3623811015-3361044348-30300820-1013 opened "C:\Users\harris\secret.txt" and D:\Users\bob\db.sqlite"#,
    );
    assert!(!text.contains("S-1-5-21"));
    assert!(text.contains("<sid>"));
    assert!(text.contains(r#"~\secret.txt"#));
    assert!(text.contains(r"C:\Users\<user>\db.sqlite"));

    let raw = json!({
        "name": "Code.exe",
        "commandLine": "Code.exe --token=abc",
        "cmdline": "--secret",
        "username": "HOGWATCH\\harris",
        "uid": 501,
        "sid": "S-1-5-21-1-2-3-1001",
        "ipAddresses": ["192.168.1.42"],
        "macAddress": "00:1B:21:BB:4C:12",
        "serialNumber": "SN-998877",
        "openFiles": ["C:\\Users\\harris\\a.txt"],
        "windowTitle": "Secret Doc - Word",
        "executablePath": r"C:\Users\harris\bin\Code.exe"
    });
    let redacted = redactor.redact_json_value(raw);
    let obj = redacted.as_object().expect("object");
    for forbidden in [
        "commandLine",
        "cmdline",
        "username",
        "uid",
        "sid",
        "ipAddresses",
        "macAddress",
        "serialNumber",
        "openFiles",
        "windowTitle",
    ] {
        assert!(!obj.contains_key(forbidden), "leaked key {forbidden}");
    }
    assert_eq!(
        obj.get("executablePath").and_then(Value::as_str),
        Some(r"~\bin\Code.exe")
    );
}

#[test]
fn redacted_dtos_omit_cmdlines_ips_macs_accounts_and_serials() {
    let backend = MockSystemBackend::new();
    let snap = backend.sample().expect("mock sample");
    let services = backend.list_services().expect("mock services");
    let startup = backend.list_startup_items().expect("mock startup");
    let redactor = PrivacyRedactor::new(r"C:\Users\harris");

    let overview = RedactedSystemOverview::from_snapshot(&snap, &redactor);
    let overview_json = serde_json::to_string(&overview).expect("serialize overview");
    assert!(!overview_json.contains("192.168.1.42"));
    assert!(!overview_json.contains("00:1B:21:BB:4C:12"));
    assert!(!overview_json.contains("ipAddresses"));
    assert!(!overview_json.contains("macAddress"));
    assert!(!overview_json.contains("connections"));
    assert!(!overview_json.contains("--enable-crashpad"));

    let code_proc = snap
        .processes
        .iter()
        .find(|p| p.name == "Code.exe")
        .expect("Code.exe");
    let proc_dto = RedactedProcessInfo::from_process(code_proc, &redactor);
    let proc_val = serde_json::to_value(&proc_dto).expect("proc value");
    assert!(proc_val.get("commandLine").is_none());
    assert!(proc_val.get("username").is_none());
    assert_eq!(
        proc_val.get("executablePath").and_then(Value::as_str),
        Some(r"~\AppData\Local\Programs\Microsoft VS Code\Code.exe")
    );

    let user_svc = services
        .iter()
        .find(|s| s.account.as_deref() == Some(r"HOGWATCH-WIN11\harris"))
        .expect("user service");
    let svc_dto = RedactedServiceInfo::from_service(user_svc, &redactor);
    let svc_val = serde_json::to_value(&svc_dto).expect("svc value");
    assert!(svc_val.get("account").is_none());
    assert!(!svc_val.to_string().contains(r"HOGWATCH-WIN11\harris"));

    // Service `lpBinaryPathName` command-line arguments must be stripped while paths are redacted.
    let mut arg_svc = user_svc.clone();
    arg_svc.binary_path = Some(
        r#""C:\Users\harris\AppData\Local\Svc\agent.exe" --api-key=secret-token --user=harris"#
            .to_string(),
    );
    let arg_dto = RedactedServiceInfo::from_service(&arg_svc, &redactor);
    assert_eq!(
        arg_dto.binary_path.as_deref(),
        Some(r"~\AppData\Local\Svc\agent.exe")
    );

    let mut unquoted_svc = user_svc.clone();
    unquoted_svc.binary_path =
        Some(r"C:\Program Files\Vendor App\svc.exe -k netsvcs --secret=xyz".to_string());
    let unquoted_dto = RedactedServiceInfo::from_service(&unquoted_svc, &redactor);
    assert_eq!(
        unquoted_dto.binary_path.as_deref(),
        Some(r"C:\Program Files\Vendor App\svc.exe")
    );

    let mut plain_svc = user_svc.clone();
    plain_svc.binary_path = Some(r"C:\Windows\System32\svchost.exe -k LocalService".to_string());
    let plain_dto = RedactedServiceInfo::from_service(&plain_svc, &redactor);
    assert_eq!(
        plain_dto.binary_path.as_deref(),
        Some(r"C:\Windows\System32\svchost.exe")
    );

    let onedrive = startup
        .iter()
        .find(|i| i.name == "OneDrive")
        .expect("OneDrive startup item");
    let startup_dto = RedactedStartupItem::from_item(onedrive, &redactor);
    let startup_val = serde_json::to_value(&startup_dto).expect("startup value");
    assert!(startup_val.get("command").is_none());
    assert!(!startup_val.to_string().contains("/background"));
    assert_eq!(
        startup_val.get("executablePath").and_then(Value::as_str),
        Some(r"~\AppData\Local\Microsoft\OneDrive\OneDrive.exe")
    );
}

#[test]
fn protocol_constants_schemas_and_windows_naming_helpers_match_spec() {
    assert_eq!(PROTOCOL_VERSION, "2024-11-05");
    assert_eq!(SERVER_NAME, "HogWatch");
    assert_eq!(SERVER_VERSION, "0.1.0");
    assert_eq!(MAX_LINE_BYTES, 2_097_152);
    assert_eq!(MAX_CONCURRENT_CLIENTS, 8);
    assert_eq!(SERVER_RECV_TIMEOUT_SECS, 5);
    assert_eq!(SERVER_SEND_TIMEOUT_SECS, 5);
    assert_eq!(CLIENT_RECV_TIMEOUT_SECS, 10);
    assert_eq!(CLIENT_SEND_TIMEOUT_SECS, 5);

    let tools = all_tools();
    assert_eq!(tools.len(), 10);
    let names: Vec<&str> = tools.iter().map(|t| t.name.as_str()).collect();
    assert_eq!(
        names,
        vec![
            "system_overview",
            "query_processes",
            "inspect_process",
            "history_catalog",
            "history_timeseries",
            "history_anomalies",
            "history_top_processes",
            "history_snapshot_at",
            "windows_services",
            "login_and_startup_items",
        ]
    );
    for t in &tools {
        assert_eq!(
            t.input_schema
                .get("additionalProperties")
                .and_then(Value::as_bool),
            Some(false),
            "tool {} must set additionalProperties=false",
            t.name
        );
    }

    let sid = "S-1-5-21-1111111111-2222222222-3333333333-1001";
    assert_eq!(
        windows_pipe_name(sid),
        r"\\.\pipe\HogWatch-MCP-S-1-5-21-1111111111-2222222222-3333333333-1001"
    );
    assert_eq!(
        windows_instance_mutex_name(sid),
        r"Local\HogWatch-SingleInstance-S-1-5-21-1111111111-2222222222-3333333333-1001"
    );
    assert_eq!(
        windows_user_only_sddl(sid),
        "D:P(A;;GRGW;;;S-1-5-21-1111111111-2222222222-3333333333-1001)"
    );
}
