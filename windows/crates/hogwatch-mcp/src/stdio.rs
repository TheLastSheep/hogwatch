//! Byte-bounded newline-delimited JSON-RPC 2.0 `stdin`/`stdout` bridge (`--mcp`).

use std::io::{self, BufRead, ErrorKind, Write};

use serde_json::{json, Value};

use crate::error::McpError;
use crate::ipc::IpcClient;
use crate::protocol::{
    all_tools, err_method_not_found, JsonRpcRequest, JsonRpcResponse, WireEnvelope,
    ERR_LINE_TOO_LONG, ERR_MISSING_TOOL_NAME, ERR_NOT_RUNNING, ERR_PARSE_ERROR,
    JSONRPC_INVALID_PARAMS, JSONRPC_INVALID_REQUEST, JSONRPC_METHOD_NOT_FOUND, JSONRPC_PARSE_ERROR,
    MAX_LINE_BYTES, PROTOCOL_VERSION, SERVER_NAME, SERVER_VERSION,
};

/// Outcome of reading a single bounded newline-delimited frame.
#[derive(Debug, PartialEq, Eq)]
pub enum BoundedLine {
    Eof,
    Line(Vec<u8>),
    TooLong,
}

/// Stateful JSON-RPC 2.0 MCP stdio session (captures `clientInfo.name` on `initialize`).
#[derive(Debug, Default)]
pub struct McpStdioSession {
    client_name: Option<String>,
}

impl McpStdioSession {
    /// Creates a fresh stdio session.
    pub fn new() -> Self {
        Self::default()
    }

    /// Returns the captured client name from `initialize`, if provided.
    pub fn client_name(&self) -> Option<&str> {
        self.client_name.as_deref()
    }

    /// Processes a single JSON-RPC request line (without trailing `\n`),
    /// returning `Some(response)` or `None` for notifications and blank lines.
    pub fn handle_line<F>(&mut self, raw_line: &[u8], forward: &mut F) -> Option<JsonRpcResponse>
    where
        F: FnMut(&WireEnvelope) -> JsonRpcResponse,
    {
        let trimmed = trim_ascii_whitespace(raw_line);
        if trimmed.is_empty() {
            return None;
        }

        let req: JsonRpcRequest = match serde_json::from_slice(trimmed) {
            Ok(req) => req,
            Err(_) => {
                return Some(JsonRpcResponse::error(
                    None,
                    JSONRPC_PARSE_ERROR,
                    ERR_PARSE_ERROR,
                ));
            }
        };

        match req.method.as_str() {
            "initialize" => {
                if let Some(name) = extract_client_name(req.params.as_ref()) {
                    self.client_name = Some(name);
                }
                Some(JsonRpcResponse::ok(
                    req.id,
                    json!({
                        "protocolVersion": PROTOCOL_VERSION,
                        "capabilities": {
                            "tools": {
                                "listChanged": false
                            }
                        },
                        "serverInfo": {
                            "name": SERVER_NAME,
                            "version": SERVER_VERSION
                        }
                    }),
                ))
            }
            "notifications/initialized" => None,
            "ping" => Some(JsonRpcResponse::ok(req.id, json!({}))),
            "tools/list" => Some(JsonRpcResponse::ok(req.id, json!({ "tools": all_tools() }))),
            "tools/call" => {
                if !has_tool_name(req.params.as_ref()) {
                    return Some(JsonRpcResponse::error(
                        req.id,
                        JSONRPC_INVALID_PARAMS,
                        ERR_MISSING_TOOL_NAME,
                    ));
                }
                let envelope = WireEnvelope {
                    client_name: self.client_name.clone(),
                    request: req,
                };
                Some(forward(&envelope))
            }
            method if method.starts_with("notifications/") && req.id.is_none() => None,
            other => Some(JsonRpcResponse::error(
                req.id,
                JSONRPC_METHOD_NOT_FOUND,
                err_method_not_found(other),
            )),
        }
    }
}

/// Reads at most `max_bytes` from `reader` until `\n` or EOF without ever allocating past `max_bytes`.
///
/// If a line exceeds `max_bytes` before `\n`, buffered bytes are dropped, the remainder of the
/// line up to `\n` (or EOF) is drained without allocation, and [`BoundedLine::TooLong`] is returned.
pub fn read_bounded_line<R: BufRead>(reader: &mut R, max_bytes: usize) -> io::Result<BoundedLine> {
    let mut buf = Vec::new();
    loop {
        let available = match reader.fill_buf() {
            Ok(slice) => slice,
            Err(err) if err.kind() == ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        };
        if available.is_empty() {
            return if buf.is_empty() {
                Ok(BoundedLine::Eof)
            } else {
                Ok(BoundedLine::Line(buf))
            };
        }

        if let Some(nl_idx) = available.iter().position(|&b| b == b'\n') {
            if buf.len() + nl_idx > max_bytes {
                reader.consume(nl_idx + 1);
                return Ok(BoundedLine::TooLong);
            }
            buf.extend_from_slice(&available[..nl_idx]);
            reader.consume(nl_idx + 1);
            return Ok(BoundedLine::Line(buf));
        }

        let chunk_len = available.len();
        if buf.len() + chunk_len > max_bytes {
            drop(buf);
            reader.consume(chunk_len);
            drain_until_newline(reader)?;
            return Ok(BoundedLine::TooLong);
        }
        buf.extend_from_slice(available);
        reader.consume(chunk_len);
    }
}

fn drain_until_newline<R: BufRead>(reader: &mut R) -> io::Result<()> {
    loop {
        let available = match reader.fill_buf() {
            Ok(slice) => slice,
            Err(err) if err.kind() == ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        };
        if available.is_empty() {
            return Ok(());
        }
        if let Some(nl_idx) = available.iter().position(|&b| b == b'\n') {
            reader.consume(nl_idx + 1);
            return Ok(());
        }
        let chunk_len = available.len();
        reader.consume(chunk_len);
    }
}

/// Runs the newline-delimited JSON-RPC 2.0 stdio loop using a caller-supplied `tools/call` handler.
pub fn serve_stdio<R, W, F>(
    mut reader: R,
    mut writer: W,
    mut forward_tool_call: F,
) -> Result<(), McpError>
where
    R: BufRead,
    W: Write,
    F: FnMut(&WireEnvelope) -> JsonRpcResponse,
{
    let mut session = McpStdioSession::new();
    loop {
        let response = match read_bounded_line(&mut reader, MAX_LINE_BYTES)? {
            BoundedLine::Eof => break,
            BoundedLine::TooLong => Some(JsonRpcResponse::error(
                None,
                JSONRPC_INVALID_REQUEST,
                ERR_LINE_TOO_LONG,
            )),
            BoundedLine::Line(bytes) => session.handle_line(&bytes, &mut forward_tool_call),
        };

        if let Some(resp) = response {
            serde_json::to_writer(&mut writer, &resp)?;
            writer.write_all(b"\n")?;
            writer.flush()?;
        }
    }
    Ok(())
}

/// Runs the stdio MCP loop, forwarding `tools/call` envelopes through [`IpcClient`].
pub fn serve_stdio_with_client<R, W>(
    reader: R,
    writer: W,
    client: &IpcClient,
) -> Result<(), McpError>
where
    R: BufRead,
    W: Write,
{
    serve_stdio(reader, writer, |envelope| match client.send(envelope) {
        Ok(resp) => resp,
        Err(McpError::NotRunning) => {
            JsonRpcResponse::tool_error(envelope.request.id.clone(), ERR_NOT_RUNNING)
        }
        Err(err) => JsonRpcResponse::tool_error(
            envelope.request.id.clone(),
            format!("IPC request failed: {err}"),
        ),
    })
}

/// Entrypoint for `hogwatch.exe --mcp` / `HogWatch --mcp`.
///
/// Serves newline-delimited JSON-RPC 2.0 over `stdin`/`stdout` and forwards `tools/call`
/// requests to the running desktop instance over user-scoped local IPC.
pub fn run_mcp_stdio_bridge() -> Result<(), McpError> {
    let client = IpcClient::default_client()?;
    let stdin = io::stdin();
    let stdout = io::stdout();
    serve_stdio_with_client(stdin.lock(), stdout.lock(), &client)
}

fn extract_client_name(params: Option<&Value>) -> Option<String> {
    params
        .and_then(Value::as_object)
        .and_then(|obj| obj.get("clientInfo"))
        .and_then(Value::as_object)
        .and_then(|info| info.get("name"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|name| !name.is_empty())
        .map(ToOwned::to_owned)
}

fn has_tool_name(params: Option<&Value>) -> bool {
    params
        .and_then(Value::as_object)
        .and_then(|obj| obj.get("name"))
        .and_then(Value::as_str)
        .map(str::trim)
        .is_some_and(|name| !name.is_empty())
}

fn trim_ascii_whitespace(bytes: &[u8]) -> &[u8] {
    let start = bytes
        .iter()
        .position(|b| !b.is_ascii_whitespace())
        .unwrap_or(bytes.len());
    let end = bytes
        .iter()
        .rposition(|b| !b.is_ascii_whitespace())
        .map_or(start, |i| i + 1);
    &bytes[start..end]
}
