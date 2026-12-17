//! JSON-RPC 2.0 / MCP `2024-11-05` protocol constants, wire types, and error helpers.

use serde::{Deserialize, Serialize};
use serde_json::Value;

pub use crate::schemas::{all_tools, McpToolDefinition};

/// Supported Model Context Protocol version from `spec/mcp-tools.json`.
pub const PROTOCOL_VERSION: &str = "2024-11-05";
/// MCP server identity name.
pub const SERVER_NAME: &str = "HogWatch";
/// MCP server identity version.
pub const SERVER_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Hard maximum byte limit for one newline-delimited JSON-RPC frame (2 MiB).
pub const MAX_LINE_BYTES: usize = 2_097_152;
/// Maximum simultaneous IPC clients served by the desktop host bridge.
pub const MAX_CONCURRENT_CLIENTS: usize = 8;
/// IPC server read timeout in seconds.
pub const SERVER_RECV_TIMEOUT_SECS: u64 = 5;
/// IPC server write timeout in seconds.
pub const SERVER_SEND_TIMEOUT_SECS: u64 = 5;
/// IPC client read timeout in seconds.
pub const CLIENT_RECV_TIMEOUT_SECS: u64 = 10;
/// IPC client write timeout in seconds.
pub const CLIENT_SEND_TIMEOUT_SECS: u64 = 5;

/// JSON-RPC 2.0 error code for malformed JSON payloads.
pub const JSONRPC_PARSE_ERROR: i32 = -32700;
/// JSON-RPC 2.0 error code for invalid requests (including oversized lines).
pub const JSONRPC_INVALID_REQUEST: i32 = -32600;
/// JSON-RPC 2.0 error code for unsupported methods.
pub const JSONRPC_METHOD_NOT_FOUND: i32 = -32601;
/// JSON-RPC 2.0 error code for missing or invalid method parameters.
pub const JSONRPC_INVALID_PARAMS: i32 = -32602;

/// JSON-RPC error message for `-32700`.
pub const ERR_PARSE_ERROR: &str = "Parse error";
/// JSON-RPC error message for `-32600` when a frame exceeds [`MAX_LINE_BYTES`].
pub const ERR_LINE_TOO_LONG: &str = "Request exceeds maximum line size";
/// JSON-RPC error message for `-32602` when `params.name` is missing in `tools/call`.
pub const ERR_MISSING_TOOL_NAME: &str = "Missing tool name";

/// Runtime MCP tool error message when the GUI host app is not running.
pub const ERR_NOT_RUNNING: &str =
    "HogWatch desktop app is currently offline. Launch HogWatch to query live telemetry.";
/// Runtime MCP tool error message when AI Access is disabled in settings.
pub const ERR_AI_ACCESS_OFF: &str =
    "Local MCP bridge is disabled in HogWatch Settings (AI Access).";
/// Runtime MCP tool error message before the first live snapshot is sampled.
pub const ERR_NO_FIRST_SAMPLE: &str =
    "HogWatch is initializing its first telemetry sample; retry shortly.";
/// Runtime MCP tool error message when SQLite history storage is unavailable.
pub const ERR_HISTORY_UNAVAILABLE: &str = "Local SQLite history store is not initialized.";
/// Runtime MCP tool error message when `pid` is missing, non-integer, or `< 0`.
pub const ERR_INVALID_PID: &str = "Missing or out-of-range integer parameter `pid`.";
/// Runtime MCP tool error message when `metric` is missing or unrecognized.
pub const ERR_INVALID_METRIC: &str = "Invalid or missing `metric`.";
/// Runtime MCP tool error message when `timestamp` (or `from`/`to`) is missing or invalid.
pub const ERR_INVALID_TIMESTAMP: &str = "Missing or invalid `timestamp`.";

/// Formats `-32601 Method not found: <method>`.
pub fn err_method_not_found(method: &str) -> String {
    format!("Method not found: {method}")
}

/// Formats `Unknown tool: <toolName>`.
pub fn err_unknown_tool(tool_name: &str) -> String {
    format!("Unknown tool: {tool_name}")
}

/// Formats `Process with PID <pid> was not found.`.
pub fn err_pid_not_found(pid: u32) -> String {
    format!("Process with PID {pid} was not found.")
}

fn default_jsonrpc_version() -> String {
    "2.0".to_string()
}

/// JSON-RPC 2.0 request frame.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct JsonRpcRequest {
    #[serde(default = "default_jsonrpc_version")]
    pub jsonrpc: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub id: Option<Value>,
    pub method: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub params: Option<Value>,
}

/// JSON-RPC 2.0 error object.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct JsonRpcError {
    pub code: i32,
    pub message: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub data: Option<Value>,
}

/// Text content entry inside an MCP `tools/call` result.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ToolContent {
    #[serde(rename = "type")]
    pub content_type: String,
    pub text: String,
}

impl ToolContent {
    /// Creates a plain text MCP content block.
    pub fn text(text: impl Into<String>) -> Self {
        Self {
            content_type: "text".to_string(),
            text: text.into(),
        }
    }
}

/// MCP `tools/call` result payload (`content` + `isError`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CallToolResult {
    pub content: Vec<ToolContent>,
    pub is_error: bool,
}

/// JSON-RPC 2.0 response frame.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct JsonRpcResponse {
    pub jsonrpc: String,
    pub id: Option<Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub result: Option<Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<JsonRpcError>,
}

impl JsonRpcResponse {
    /// Builds a successful JSON-RPC 2.0 response with the given `result`.
    pub fn ok(id: Option<Value>, result: Value) -> Self {
        Self {
            jsonrpc: default_jsonrpc_version(),
            id,
            result: Some(result),
            error: None,
        }
    }

    /// Builds a JSON-RPC 2.0 protocol error response.
    pub fn error(id: Option<Value>, code: i32, message: impl Into<String>) -> Self {
        Self {
            jsonrpc: default_jsonrpc_version(),
            id,
            result: None,
            error: Some(JsonRpcError {
                code,
                message: message.into(),
                data: None,
            }),
        }
    }

    /// Builds an MCP `tools/call` success response carrying serialized JSON payload text.
    pub fn tool_success<T: Serialize>(id: Option<Value>, payload: &T) -> Self {
        match serde_json::to_string(payload) {
            Ok(text) => Self::tool_text(id, text, false),
            Err(err) => Self::tool_error(id, format!("Failed to serialize tool payload: {err}")),
        }
    }

    /// Builds an MCP `tools/call` error result (`isError: true`).
    pub fn tool_error(id: Option<Value>, message: impl Into<String>) -> Self {
        Self::tool_text(id, message, true)
    }

    fn tool_text(id: Option<Value>, text: impl Into<String>, is_error: bool) -> Self {
        let call_result = CallToolResult {
            content: vec![ToolContent::text(text)],
            is_error,
        };
        let result = serde_json::to_value(call_result).unwrap_or(Value::Null);
        Self::ok(id, result)
    }
}

/// IPC envelope sent between `--mcp` stdio bridge and the running desktop host.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireEnvelope {
    pub client_name: Option<String>,
    pub request: JsonRpcRequest,
}
