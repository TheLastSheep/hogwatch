//! HogWatch read-only local MCP JSON-RPC 2.0 stdio server, IPC bridge, and privacy redactor.

pub mod error;
pub mod host;
pub mod ipc;
pub mod protocol;
pub mod redact;
pub mod redact_dto;
pub mod schemas;
pub mod stdio;
pub mod tools;
mod tools_history;
mod tools_live;
#[cfg(not(windows))]
pub mod unix_ipc;
#[cfg(windows)]
pub mod win_pipe;
#[cfg(windows)]
mod win_pipe_io;

pub use error::McpError;
pub use host::{dispatch_envelope, McpHostState};
#[cfg(not(windows))]
pub use ipc::try_acquire_single_instance_at;
pub use ipc::{
    start_ipc_server, try_acquire_single_instance, windows_instance_mutex_name, windows_pipe_name,
    windows_user_only_sddl, IpcClient, IpcServerHandle, SingleInstanceGuard,
};
pub use protocol::{
    all_tools, err_method_not_found, err_pid_not_found, err_unknown_tool, CallToolResult,
    JsonRpcError, JsonRpcRequest, JsonRpcResponse, McpToolDefinition, ToolContent, WireEnvelope,
    CLIENT_RECV_TIMEOUT_SECS, CLIENT_SEND_TIMEOUT_SECS, ERR_AI_ACCESS_OFF, ERR_HISTORY_UNAVAILABLE,
    ERR_INVALID_METRIC, ERR_INVALID_PID, ERR_INVALID_TIMESTAMP, ERR_LINE_TOO_LONG,
    ERR_MISSING_TOOL_NAME, ERR_NOT_RUNNING, ERR_NO_FIRST_SAMPLE, ERR_PARSE_ERROR,
    JSONRPC_INVALID_PARAMS, JSONRPC_INVALID_REQUEST, JSONRPC_METHOD_NOT_FOUND, JSONRPC_PARSE_ERROR,
    MAX_CONCURRENT_CLIENTS, MAX_LINE_BYTES, PROTOCOL_VERSION, SERVER_NAME,
    SERVER_RECV_TIMEOUT_SECS, SERVER_SEND_TIMEOUT_SECS, SERVER_VERSION,
};
pub use redact::PrivacyRedactor;
pub use redact_dto::{
    RedactedDiskTelemetry, RedactedDiskVolumeTelemetry, RedactedNetworkInterfaceTelemetry,
    RedactedProcessInfo, RedactedServiceInfo, RedactedStartupItem, RedactedSystemOverview,
    ThermalSensorReading,
};
pub use schemas::{LAUNCHD_SERVICES_TOOL, WINDOWS_SERVICES_TOOL};
pub use stdio::{
    read_bounded_line, run_mcp_stdio_bridge, serve_stdio, serve_stdio_with_client, BoundedLine,
    McpStdioSession,
};
pub use tools::dispatch_tool_call;
