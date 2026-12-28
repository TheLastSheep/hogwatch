use hogwatch_history::{
    HistoryBatch, HistoryFrameRow, HistoryGapRow, HistoryProcessRow, HistoryStore,
};
use hogwatch_mcp::{
    dispatch_tool_call, CallToolResult, JsonRpcRequest, JsonRpcResponse, McpHostState,
    PrivacyRedactor, WireEnvelope, ERR_AI_ACCESS_OFF, ERR_HISTORY_UNAVAILABLE, ERR_INVALID_METRIC,
    ERR_INVALID_PID, ERR_INVALID_TIMESTAMP, ERR_NO_FIRST_SAMPLE,
};
use hogwatch_model::ProcessCategory;
use hogwatch_win_sys::{MockSystemBackend, ServiceController, StartupScanner, TelemetryProvider};
use serde_json::{json, Value};

fn call_tool(state: &McpHostState, name: &str, arguments: Value) -> (CallToolResult, Value) {
    let env = WireEnvelope {
        client_name: Some("test-client".to_string()),
        request: JsonRpcRequest {
            jsonrpc: "2.0".to_string(),
            id: Some(json!(1)),
            method: "tools/call".to_string(),
            params: Some(json!({
                "name": name,
                "arguments": arguments,
            })),
        },
    };
    let resp: JsonRpcResponse = dispatch_tool_call(state, &env);
    assert!(resp.error.is_none(), "unexpected jsonrpc error: {resp:?}");
    let res_val = resp.result.expect("result");
    let call_res: CallToolResult = serde_json::from_value(res_val).expect("CallToolResult");
    let text = &call_res.content[0].text;
    let parsed = if call_res.is_error {
        Value::String(text.clone())
    } else {
        serde_json::from_str(text).expect("json tool text")
    };
    (call_res, parsed)
}

fn seeded_history_store() -> (HistoryStore, f64) {
    let store = HistoryStore::open_in_memory().expect("in-memory history");
    let base_ts = 1_765_880_000.0;

    let mut batches = Vec::new();
    for i in 0..12_u64 {
        let ts = base_ts + (i as f64) * 5.0;
        let cpu = if i == 10 {
            96.5
        } else {
            18.0 + (i as f64) * 0.5
        };
        batches.push(HistoryBatch {
            frame: HistoryFrameRow {
                ts,
                cpu,
                cpu_max: cpu + 8.0,
                kernel_cpu: 5.0,
                cpu_temp: Some(52.0),
                cpu_watts: Some(40.0),
                mem_used_pct: 55.0,
                mem_used_bytes: 17_000_000_000,
                swap_used_bytes: 0,
                disk_read_bps: 10_000_000,
                disk_write_bps: 3_000_000,
                net_rx_bps: 1_500_000,
                net_tx_bps: 400_000,
                gpu_pct: Some(18.0),
                gpu_temp: Some(46.0),
                battery_pct: Some(88.0),
                battery_watts: Some(12.0),
                process_count: 180,
                thread_count: 2400,
                fd_count: 9000,
            },
            processes: vec![HistoryProcessRow {
                ts,
                pid: 4120,
                name: "Code.exe".to_string(),
                display_name: "Visual Studio Code".to_string(),
                bundle_id: Some("Microsoft.VSCode".to_string()),
                category: ProcessCategory::Application,
                cpu_percent: if i == 10 { 82.0 } else { 12.0 },
                memory_bytes: 1_500_000_000,
                disk_read_bps: 500_000,
                disk_write_bps: 200_000,
                network_bps: 0,
                gpu_percent: 0.0,
            }],
        });
    }
    store.record_batches(&batches).expect("record batches");
    store
        .record_gap(&HistoryGapRow {
            id: "gap-1".to_string(),
            start_ts: base_ts + 60.0,
            end_ts: base_ts + 120.0,
            duration_sec: 60.0,
            reason: r"Sleep while reading C:\Users\harris\doc.txt".to_string(),
        })
        .expect("record gap");

    (store, base_ts)
}

fn seeded_state() -> (McpHostState, f64) {
    let backend = MockSystemBackend::new();
    let snap = backend.sample().expect("mock sample");
    let services = backend.list_services().expect("mock services");
    let startup = backend.list_startup_items().expect("mock startup");
    let (store, base_ts) = seeded_history_store();

    let state = McpHostState::new(true, Some(store))
        .with_redactor(PrivacyRedactor::new(r"C:\Users\harris"));
    state.update_snapshot(snap);
    state.update_services(services);
    state.update_startup_items(startup);
    (state, base_ts)
}

#[test]
fn ai_access_off_is_checked_first_before_snapshot_history_or_unknown_tool() {
    let state = McpHostState::new(false, None);
    for tool in ["system_overview", "history_catalog", "nonexistent_tool"] {
        let (res, msg) = call_tool(&state, tool, json!({}));
        assert!(res.is_error);
        assert_eq!(msg.as_str(), Some(ERR_AI_ACCESS_OFF));
    }
}

#[test]
fn live_tools_return_no_first_sample_and_history_tools_return_history_unavailable() {
    let state = McpHostState::new(true, None);
    for tool in ["system_overview", "query_processes", "inspect_process"] {
        let (res, msg) = call_tool(&state, tool, json!({ "pid": 4120 }));
        assert!(res.is_error);
        assert_eq!(msg.as_str(), Some(ERR_NO_FIRST_SAMPLE));
    }
    for tool in [
        "history_catalog",
        "history_timeseries",
        "history_anomalies",
        "history_top_processes",
        "history_snapshot_at",
    ] {
        let (res, msg) = call_tool(&state, tool, json!({}));
        assert!(res.is_error);
        assert_eq!(msg.as_str(), Some(ERR_HISTORY_UNAVAILABLE));
    }
    let (res, msg) = call_tool(&state, "does_not_exist", json!({}));
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some("Unknown tool: does_not_exist"));
}

#[test]
fn live_tools_overview_query_processes_and_inspect_process_work_and_validate() {
    let (state, _) = seeded_state();

    let (res, overview) = call_tool(&state, "system_overview", json!({}));
    assert!(!res.is_error);
    assert!(overview.get("cpu").is_some());
    assert!(overview.get("thermalSensors").is_some());
    assert!(overview.get("connections").is_none());
    let overview_str = overview.to_string();
    assert!(!overview_str.contains("192.168.1.42"));
    assert!(!overview_str.contains("00:1B:21:BB:4C:12"));

    let (res, procs) = call_tool(
        &state,
        "query_processes",
        json!({ "category": "application", "search": "vscode", "sortBy": "memory", "limit": 5 }),
    );
    assert!(!res.is_error);
    let list = procs["processes"].as_array().expect("processes");
    assert_eq!(list.len(), 1);
    assert_eq!(list[0]["name"].as_str(), Some("Code.exe"));
    assert!(list[0].get("commandLine").is_none());
    assert!(list[0].get("username").is_none());
    assert_eq!(
        list[0]["executablePath"].as_str(),
        Some(r"~\AppData\Local\Programs\Microsoft VS Code\Code.exe")
    );

    let (res, inspected) = call_tool(&state, "inspect_process", json!({ "pid": 4120 }));
    assert!(!res.is_error);
    assert_eq!(inspected["pid"].as_u64(), Some(4120));
    assert!(inspected.get("commandLine").is_none());

    let (res, msg) = call_tool(&state, "inspect_process", json!({ "pid": -1 }));
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some(ERR_INVALID_PID));

    let (res, msg) = call_tool(&state, "inspect_process", json!({ "pid": 999_999 }));
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some("Process with PID 999999 was not found."));
}

#[test]
fn all_five_history_tools_support_iso8601_epoch_and_validation() {
    let (state, base_ts) = seeded_state();
    let from = base_ts.to_string();
    let to = (base_ts + 130.0).to_string();

    let (res, cat) = call_tool(&state, "history_catalog", json!({ "from": from, "to": to }));
    assert!(!res.is_error);
    assert_eq!(cat["frameCount"].as_u64(), Some(12));
    assert_eq!(cat["gapCount"].as_u64(), Some(1));
    assert_eq!(
        cat["gaps"][0]["reason"].as_str(),
        Some(r"Sleep while reading ~\doc.txt")
    );

    let (res, ts_data) = call_tool(
        &state,
        "history_timeseries",
        json!({ "metric": "cpu", "from": from, "to": to, "buckets": 999 }),
    );
    assert!(!res.is_error);
    assert!(!ts_data["buckets"].as_array().expect("buckets").is_empty());

    let (res, msg) = call_tool(
        &state,
        "history_timeseries",
        json!({ "metric": "notARealMetric" }),
    );
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some(ERR_INVALID_METRIC));

    let (res, anom) = call_tool(
        &state,
        "history_anomalies",
        json!({ "metric": "cpu", "from": from, "to": to, "limit": 10 }),
    );
    assert!(!res.is_error);
    assert!(anom["count"].as_u64().unwrap_or(0) >= 1);

    let (res, top) = call_tool(
        &state,
        "history_top_processes",
        json!({ "from": from, "to": to, "sortBy": "cpu", "limit": 5 }),
    );
    assert!(!res.is_error);
    assert_eq!(top["count"].as_u64(), Some(1));

    // ISO8601 timestamp parsing around base_ts (1765880000 = 2025-12-16T10:13:20Z).
    let iso = chrono::DateTime::from_timestamp(base_ts as i64 + 10, 0)
        .expect("valid timestamp")
        .to_rfc3339();
    let (res, snap_at) = call_tool(
        &state,
        "history_snapshot_at",
        json!({ "timestamp": iso, "toleranceSeconds": 30, "processLimit": 5 }),
    );
    assert!(!res.is_error);
    assert!(snap_at["frame"].is_object());
    assert_eq!(snap_at["processes"][0]["pid"].as_u64(), Some(4120));

    let (res, msg) = call_tool(
        &state,
        "history_snapshot_at",
        json!({ "timestamp": "not-a-timestamp" }),
    );
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some(ERR_INVALID_TIMESTAMP));
}

#[test]
fn windows_services_and_launchd_alias_and_startup_items_redact_outputs() {
    let (state, _) = seeded_state();

    let (res_win, win_val) = call_tool(
        &state,
        "windows_services",
        json!({ "domain": "userService", "onlyRunning": true, "limit": 50 }),
    );
    assert!(!res_win.is_error);
    let (res_mac, mac_val) = call_tool(
        &state,
        "launchd_services",
        json!({ "domain": "userService", "onlyRunning": true, "limit": 50 }),
    );
    assert!(!res_mac.is_error);
    assert_eq!(win_val, mac_val);
    assert_eq!(win_val["totalMatched"].as_u64(), Some(1));
    assert!(win_val["services"][0].get("account").is_none());

    let (res, startup) = call_tool(
        &state,
        "login_and_startup_items",
        json!({ "location": "registryCurrentUserRun", "onlyEnabled": true, "limit": 50 }),
    );
    assert!(!res.is_error);
    let items = startup["items"].as_array().expect("startup items");
    assert_eq!(items.len(), 2);
    assert!(items[0].get("command").is_none());
    assert_eq!(
        items[0]["executablePath"].as_str(),
        Some(r"~\AppData\Local\Microsoft\OneDrive\OneDrive.exe")
    );
}

#[test]
fn schema_parameter_validation_handles_bounds_unknown_fields_and_invalid_ranges() {
    let (state, base_ts) = seeded_state();

    // additionalProperties: false rejects unknown fields.
    let (res, msg) = call_tool(&state, "system_overview", json!({ "unexpected": 1 }));
    assert!(res.is_error);
    assert!(msg.as_str().unwrap_or("").contains("Unexpected parameter"));

    // limit=0 clamps to minLimit=1; invalid sortBy is rejected.
    let (res, procs) = call_tool(&state, "query_processes", json!({ "limit": 0 }));
    assert!(!res.is_error);
    assert_eq!(procs["returned"].as_u64(), Some(1));

    let (res, _) = call_tool(&state, "query_processes", json!({ "sortBy": "invalid" }));
    assert!(res.is_error);

    // Reversed from > to returns ERR_INVALID_TIMESTAMP.
    let (res, msg) = call_tool(
        &state,
        "history_catalog",
        json!({
            "from": (base_ts + 100.0).to_string(),
            "to": base_ts.to_string(),
        }),
    );
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some(ERR_INVALID_TIMESTAMP));

    // history_anomalies rejects invalid optional metric.
    let (res, msg) = call_tool(
        &state,
        "history_anomalies",
        json!({ "metric": "bogusMetric" }),
    );
    assert!(res.is_error);
    assert_eq!(msg.as_str(), Some(ERR_INVALID_METRIC));

    // toleranceSeconds=9999 clamps to 3600.
    let (res, snap) = call_tool(
        &state,
        "history_snapshot_at",
        json!({ "timestamp": base_ts.to_string(), "toleranceSeconds": 9999 }),
    );
    assert!(!res.is_error);
    assert_eq!(snap["toleranceSeconds"].as_f64(), Some(3600.0));

    // Invalid domain/status/location values are rejected.
    let (res, _) = call_tool(&state, "windows_services", json!({ "domain": "nope" }));
    assert!(res.is_error);
    let (res, _) = call_tool(&state, "windows_services", json!({ "status": "nope" }));
    assert!(res.is_error);
    let (res, _) = call_tool(
        &state,
        "login_and_startup_items",
        json!({ "location": "nope" }),
    );
    assert!(res.is_error);
}
