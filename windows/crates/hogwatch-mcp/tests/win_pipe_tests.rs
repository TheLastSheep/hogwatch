#![cfg(windows)]

use std::io::Cursor;

use hogwatch_mcp::{
    serve_stdio_with_client, try_acquire_single_instance, CallToolResult, IpcClient,
    IpcServerHandle, JsonRpcRequest, JsonRpcResponse, McpError, McpHostState, PrivacyRedactor,
    WireEnvelope,
};
use hogwatch_win_sys::{MockSystemBackend, ServiceController, StartupScanner, TelemetryProvider};
use serde_json::{json, Value};

fn build_seeded_state() -> McpHostState {
    let backend = MockSystemBackend::new();
    let snap = backend.sample().expect("mock sample");
    let services = backend.list_services().expect("mock services");
    let startup = backend.list_startup_items().expect("mock startup");

    let state =
        McpHostState::new(true, None).with_redactor(PrivacyRedactor::new(r"C:\Users\harris"));
    state.update_snapshot(snap);
    state.update_services(services);
    state.update_startup_items(startup);
    state
}

#[test]
fn windows_named_pipe_roundtrip_and_first_instance_guard() {
    let state = build_seeded_state();
    let mut server =
        IpcServerHandle::start_default(state.clone()).expect("start windows named pipe");
    assert!(
        server
            .endpoint_label()
            .starts_with(r"\\.\pipe\HogWatch-MCP-"),
        "unexpected pipe name: {}",
        server.endpoint_label()
    );

    // FILE_FLAG_FIRST_PIPE_INSTANCE must block a second pipe server on the same user SID endpoint.
    assert!(
        IpcServerHandle::start_default(state).is_err(),
        "second pipe server on identical user pipe must fail"
    );

    let client = IpcClient::default_client().expect("default windows ipc client");
    let input = concat!(
        r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"WinCiTest"}}}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"system_overview","arguments":{}}}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"windows_services","arguments":{"limit":5}}}"#,
        "\n",
    );

    let mut output = Vec::new();
    serve_stdio_with_client(Cursor::new(input.as_bytes()), &mut output, &client)
        .expect("stdio over windows named pipe");

    let lines: Vec<JsonRpcResponse> = String::from_utf8(output)
        .expect("utf8")
        .lines()
        .map(|l| serde_json::from_str(l).expect("valid response line"))
        .collect();
    assert_eq!(lines.len(), 5);
    assert!(lines[1].error.is_none());

    let tools_val = lines[2].result.as_ref().expect("tools/list result");
    assert_eq!(tools_val["tools"].as_array().map(Vec::len), Some(10));

    let overview_res: CallToolResult =
        serde_json::from_value(lines[3].result.clone().unwrap()).expect("overview CallToolResult");
    assert!(!overview_res.is_error);
    assert!(!overview_res.content[0].text.contains("192.168.1.42"));

    let svc_res: CallToolResult =
        serde_json::from_value(lines[4].result.clone().unwrap()).expect("services CallToolResult");
    assert!(!svc_res.is_error);
    let parsed_svc: Value = serde_json::from_str(&svc_res.content[0].text).expect("services json");
    assert!(parsed_svc["services"]
        .as_array()
        .is_some_and(|a| !a.is_empty()));

    server.shutdown();

    let after = client.send(&WireEnvelope {
        client_name: Some("WinCiTest".to_string()),
        request: JsonRpcRequest {
            jsonrpc: "2.0".to_string(),
            id: Some(json!(6)),
            method: "tools/call".to_string(),
            params: Some(json!({ "name": "system_overview", "arguments": {} })),
        },
    });
    assert!(
        matches!(after, Err(McpError::NotRunning)),
        "expected NotRunning after pipe shutdown, got {after:?}"
    );
}

#[test]
fn windows_single_instance_mutex_blocks_second_holder() {
    let first = try_acquire_single_instance()
        .expect("acquire mutex")
        .expect("first holder must succeed");
    assert!(
        try_acquire_single_instance()
            .expect("second probe")
            .is_none(),
        "second single-instance acquisition must return None while first is active"
    );
    drop(first);
    assert!(
        try_acquire_single_instance()
            .expect("re-acquire after drop")
            .is_some(),
        "single-instance mutex must become available after drop"
    );
}
