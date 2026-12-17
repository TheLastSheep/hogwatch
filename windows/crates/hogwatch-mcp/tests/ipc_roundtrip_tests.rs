#![cfg(not(windows))]

use std::io::Cursor;
use std::os::unix::fs::PermissionsExt;
use std::sync::Arc;
use std::thread;

use hogwatch_mcp::{
    serve_stdio_with_client, try_acquire_single_instance_at, CallToolResult, IpcClient,
    IpcServerHandle, JsonRpcRequest, JsonRpcResponse, McpError, McpHostState, PrivacyRedactor,
    WireEnvelope, ERR_LINE_TOO_LONG, ERR_NOT_RUNNING, ERR_PARSE_ERROR, JSONRPC_INVALID_REQUEST,
    JSONRPC_PARSE_ERROR, MAX_LINE_BYTES,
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
fn offline_ipc_client_returns_not_running_and_stdio_formats_not_running_error() {
    let dir = tempfile::tempdir().expect("tempdir");
    let sock = dir.path().join("missing.sock");
    let client = IpcClient::unix_at(&sock);

    let env = WireEnvelope {
        client_name: Some("TestClient".to_string()),
        request: JsonRpcRequest {
            jsonrpc: "2.0".to_string(),
            id: Some(json!(1)),
            method: "tools/call".to_string(),
            params: Some(json!({ "name": "system_overview", "arguments": {} })),
        },
    };
    let err = client.send(&env).expect_err("must report not running");
    assert!(matches!(err, McpError::NotRunning));

    let stdin =
        br#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"system_overview"}}"#;
    let mut input = stdin.to_vec();
    input.push(b'\n');
    let mut output = Vec::new();
    serve_stdio_with_client(Cursor::new(input), &mut output, &client).expect("stdio bridge");
    let resp: JsonRpcResponse = serde_json::from_slice(&output).expect("json response");
    let call_res: CallToolResult = serde_json::from_value(resp.result.expect("res")).expect("call");
    assert!(call_res.is_error);
    assert_eq!(call_res.content[0].text, ERR_NOT_RUNNING);
}

#[test]
fn unix_ipc_server_enforces_0600_perms_and_full_stdio_roundtrip() {
    let dir = tempfile::tempdir().expect("tempdir");
    let sock_dir = dir.path().join("secure");
    let sock = sock_dir.join("mcp.sock");

    let state = build_seeded_state();
    let _server = IpcServerHandle::start_unix_at(&sock, state).expect("start unix ipc server");

    let dir_mode = std::fs::metadata(&sock_dir)
        .expect("dir meta")
        .permissions()
        .mode()
        & 0o777;
    let sock_mode = std::fs::metadata(&sock)
        .expect("sock meta")
        .permissions()
        .mode()
        & 0o777;
    assert_eq!(dir_mode, 0o700);
    assert_eq!(sock_mode, 0o600);

    let client = IpcClient::unix_at(&sock);
    let input = concat!(
        r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"Cursor"}}}"#,
        "\n",
        r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"system_overview","arguments":{}}}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"launchd_services","arguments":{"onlyRunning":true}}}"#,
        "\n",
    );
    let mut output = Vec::new();
    serve_stdio_with_client(Cursor::new(input.as_bytes()), &mut output, &client)
        .expect("roundtrip");

    let text = String::from_utf8(output).expect("utf8");
    let lines: Vec<JsonRpcResponse> = text
        .lines()
        .map(|l| serde_json::from_str(l).expect("json line"))
        .collect();
    assert_eq!(lines.len(), 3);

    let overview_res: CallToolResult =
        serde_json::from_value(lines[1].result.clone().expect("overview")).expect("tool res");
    assert!(!overview_res.is_error);
    let overview_json: Value = serde_json::from_str(&overview_res.content[0].text).expect("json");
    assert!(overview_json["cpu"]["totalPercent"].is_number());
    assert!(!overview_res.content[0].text.contains("192.168.1.42"));

    let svc_res: CallToolResult =
        serde_json::from_value(lines[2].result.clone().expect("services")).expect("tool res");
    assert!(!svc_res.is_error);
    assert!(!svc_res.content[0].text.contains(r"HOGWATCH-WIN11\harris"));
}

#[test]
fn unix_ipc_server_handles_malformed_oversized_and_concurrent_clients() {
    use std::io::{BufRead, BufReader, Write};
    use std::os::unix::net::UnixStream;

    let dir = tempfile::tempdir().expect("tempdir");
    let sock = dir.path().join("mcp.sock");
    let state = build_seeded_state();
    let _server = IpcServerHandle::start_unix_at(&sock, state).expect("start server");

    // Malformed JSON -> -32700.
    {
        let mut s = UnixStream::connect(&sock).expect("connect");
        s.write_all(b"{invalid-wire-json\n").expect("write");
        s.flush().expect("flush");
        let mut line = String::new();
        BufReader::new(s).read_line(&mut line).expect("read");
        let resp: JsonRpcResponse = serde_json::from_str(&line).expect("json");
        let err = resp.error.expect("parse error");
        assert_eq!(err.code, JSONRPC_PARSE_ERROR);
        assert_eq!(err.message, ERR_PARSE_ERROR);
    }

    // Oversized frame -> -32600.
    {
        let mut s = UnixStream::connect(&sock).expect("connect");
        let mut oversized = vec![b'a'; MAX_LINE_BYTES + 1];
        oversized.push(b'\n');
        s.write_all(&oversized).expect("write oversized");
        s.flush().expect("flush");
        let mut line = String::new();
        BufReader::new(s).read_line(&mut line).expect("read");
        let resp: JsonRpcResponse = serde_json::from_str(&line).expect("json");
        let err = resp.error.expect("line too long");
        assert_eq!(err.code, JSONRPC_INVALID_REQUEST);
        assert_eq!(err.message, ERR_LINE_TOO_LONG);
    }

    // 12 concurrent clients (> MAX_CONCURRENT_CLIENTS = 8) all succeed cleanly.
    let sock_arc = Arc::new(sock);
    let handles: Vec<_> = (0..12_u64)
        .map(|idx| {
            let path = Arc::clone(&sock_arc);
            thread::spawn(move || {
                let client = IpcClient::unix_at(path.as_ref());
                let env = WireEnvelope {
                    client_name: Some(format!("worker-{idx}")),
                    request: JsonRpcRequest {
                        jsonrpc: "2.0".to_string(),
                        id: Some(json!(idx)),
                        method: "tools/call".to_string(),
                        params: Some(json!({
                            "name": "inspect_process",
                            "arguments": { "pid": 4120 }
                        })),
                    },
                };
                let resp = client.send(&env).expect("concurrent send");
                assert_eq!(resp.id, Some(json!(idx)));
                let res: CallToolResult =
                    serde_json::from_value(resp.result.expect("result")).expect("call res");
                assert!(!res.is_error);
            })
        })
        .collect();
    for h in handles {
        h.join().expect("client thread");
    }
}

#[test]
fn single_instance_lock_blocks_second_holder_until_dropped() {
    let dir = tempfile::tempdir().expect("tempdir");
    let pid_path = dir.path().join("hogwatch.pid");

    let first = try_acquire_single_instance_at(&pid_path)
        .expect("first try")
        .expect("must acquire lock");
    let second = try_acquire_single_instance_at(&pid_path).expect("second try");
    assert!(second.is_none(), "second instance must be rejected");

    drop(first);

    let third = try_acquire_single_instance_at(&pid_path).expect("third try");
    assert!(third.is_some(), "lock must be re-acquirable after drop");
}
