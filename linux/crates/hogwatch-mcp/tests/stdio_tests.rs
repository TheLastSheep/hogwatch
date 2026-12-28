use std::io::Cursor;

use hogwatch_mcp::{
    serve_stdio, JsonRpcResponse, WireEnvelope, ERR_LINE_TOO_LONG, ERR_MISSING_TOOL_NAME,
    ERR_PARSE_ERROR, JSONRPC_INVALID_PARAMS, JSONRPC_INVALID_REQUEST, JSONRPC_METHOD_NOT_FOUND,
    JSONRPC_PARSE_ERROR, MAX_LINE_BYTES, PROTOCOL_VERSION, SERVER_NAME, SERVER_VERSION,
};
use serde_json::{json, Value};

fn run_lines(input: &[u8]) -> (Vec<JsonRpcResponse>, Vec<WireEnvelope>) {
    let mut output = Vec::new();
    let mut forwarded = Vec::new();
    serve_stdio(Cursor::new(input), &mut output, |env| {
        forwarded.push(env.clone());
        JsonRpcResponse::tool_success(
            env.request.id.clone(),
            &json!({ "ok": true, "client": env.client_name }),
        )
    })
    .expect("stdio loop");

    let text = String::from_utf8(output).expect("utf8 stdout");
    let responses = text
        .lines()
        .filter(|l| !l.trim().is_empty())
        .map(|l| serde_json::from_str::<JsonRpcResponse>(l).expect("valid response json"))
        .collect();
    (responses, forwarded)
}

#[test]
fn stdio_handles_initialize_notification_ping_tools_list_and_call() {
    let input = concat!(
        r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"Claude Desktop"}}}"#,
        "\n",
        r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"system_overview","arguments":{}}}"#,
        "\n",
    );

    let (responses, forwarded) = run_lines(input.as_bytes());
    // notifications/initialized emits no reply -> 4 responses total.
    assert_eq!(responses.len(), 4);

    assert_eq!(responses[0].id, Some(json!(1)));
    let init_res = responses[0].result.as_ref().expect("init result");
    assert_eq!(
        init_res.get("protocolVersion").and_then(Value::as_str),
        Some(PROTOCOL_VERSION)
    );
    assert_eq!(init_res["serverInfo"]["name"].as_str(), Some(SERVER_NAME));
    assert_eq!(
        init_res["serverInfo"]["version"].as_str(),
        Some(SERVER_VERSION)
    );

    assert_eq!(responses[1].id, Some(json!(2)));
    assert_eq!(responses[1].result, Some(json!({})));

    assert_eq!(responses[2].id, Some(json!(3)));
    let tools = responses[2].result.as_ref().expect("tools/list")["tools"]
        .as_array()
        .expect("tools array");
    assert_eq!(tools.len(), 10);

    assert_eq!(responses[3].id, Some(json!(4)));
    assert_eq!(forwarded.len(), 1);
    assert_eq!(forwarded[0].client_name.as_deref(), Some("Claude Desktop"));
    assert_eq!(forwarded[0].request.method, "tools/call");
}

#[test]
fn stdio_emits_exact_jsonrpc_errors_for_malformed_json_unknown_method_and_missing_tool() {
    let input = concat!(
        "{bad json\n",
        r#"{"jsonrpc":"2.0","id":10,"method":"bogus/method"}"#,
        "\n",
        r#"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{}}"#,
        "\n",
    );
    let (responses, forwarded) = run_lines(input.as_bytes());
    assert!(forwarded.is_empty());
    assert_eq!(responses.len(), 3);

    assert_eq!(responses[0].id, None);
    let e0 = responses[0].error.as_ref().expect("parse error");
    assert_eq!(e0.code, JSONRPC_PARSE_ERROR);
    assert_eq!(e0.message, ERR_PARSE_ERROR);

    assert_eq!(responses[1].id, Some(json!(10)));
    let e1 = responses[1].error.as_ref().expect("method not found");
    assert_eq!(e1.code, JSONRPC_METHOD_NOT_FOUND);
    assert_eq!(e1.message, "Method not found: bogus/method");

    assert_eq!(responses[2].id, Some(json!(11)));
    let e2 = responses[2].error.as_ref().expect("missing tool name");
    assert_eq!(e2.code, JSONRPC_INVALID_PARAMS);
    assert_eq!(e2.message, ERR_MISSING_TOOL_NAME);
}

#[test]
fn stdio_rejects_oversized_line_at_max_plus_one_and_recovers_for_next_line() {
    // 2_097_153 bytes before '\n' -> must emit -32600 without allocating past limit and drain to '\n'.
    let mut input = vec![b'x'; MAX_LINE_BYTES + 1];
    assert_eq!(input.len(), 2_097_153);
    input.push(b'\n');
    input.extend_from_slice(br#"{"jsonrpc":"2.0","id":99,"method":"ping"}"#);
    input.push(b'\n');

    let (responses, _) = run_lines(&input);
    assert_eq!(responses.len(), 2);

    assert_eq!(responses[0].id, None);
    let err = responses[0].error.as_ref().expect("line too long error");
    assert_eq!(err.code, JSONRPC_INVALID_REQUEST);
    assert_eq!(err.message, ERR_LINE_TOO_LONG);

    assert_eq!(responses[1].id, Some(json!(99)));
    assert_eq!(responses[1].result, Some(json!({})));
}

#[test]
fn stdio_allows_exact_max_line_bytes_payload() {
    let prefix = br#"{"jsonrpc":"2.0","id":7,"method":"ping","params":{"pad":""#;
    let suffix = br#""}}"#;
    let pad_len = MAX_LINE_BYTES - prefix.len() - suffix.len();

    let mut input = Vec::with_capacity(MAX_LINE_BYTES + 1);
    input.extend_from_slice(prefix);
    input.extend(std::iter::repeat_n(b'a', pad_len));
    input.extend_from_slice(suffix);
    assert_eq!(input.len(), MAX_LINE_BYTES);
    input.push(b'\n');

    let (responses, _) = run_lines(&input);
    assert_eq!(responses.len(), 1);
    assert!(responses[0].error.is_none());
    assert_eq!(responses[0].id, Some(json!(7)));
    assert_eq!(responses[0].result, Some(json!({})));
}
