//! Error types for `hogwatch-mcp`.

use thiserror::Error;

use crate::protocol::MAX_LINE_BYTES;

/// Errors raised by MCP stdio framing, local IPC transport, and single-instance locking.
#[derive(Debug, Error)]
pub enum McpError {
    #[error("HogWatch desktop app is not running")]
    NotRunning,
    #[error("IPC frame exceeded maximum line size ({MAX_LINE_BYTES} bytes)")]
    LineTooLong,
    #[error("IPC operation timed out")]
    Timeout,
    #[error("IPC peer UID does not match current user")]
    UnauthorizedPeer,
    #[error("Unable to resolve local application data directory")]
    NoDefaultDataDir,
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("JSON serialization error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("IPC transport error: {0}")]
    Transport(String),
}
