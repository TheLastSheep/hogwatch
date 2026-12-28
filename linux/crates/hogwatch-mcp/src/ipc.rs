//! Cross-platform IPC facade, Windows pipe/mutex/SDDL naming helpers, and single-instance lock.

use std::path::{Path, PathBuf};

use crate::error::McpError;
use crate::host::McpHostState;
use crate::protocol::{JsonRpcResponse, WireEnvelope};

/// Formats the per-user Windows Named Pipe path: `\\.\pipe\HogWatch-MCP-<USER_SID>`.
pub fn windows_pipe_name(user_sid: &str) -> String {
    format!(r"\\.\pipe\HogWatch-MCP-{}", user_sid.trim())
}

/// Formats the per-user Windows single-instance Mutex name: `Local\HogWatch-SingleInstance-<USER_SID>`.
pub fn windows_instance_mutex_name(user_sid: &str) -> String {
    format!(r"Local\HogWatch-SingleInstance-{}", user_sid.trim())
}

/// Formats the protected SDDL string granting `GENERIC_READ | GENERIC_WRITE` ONLY to `user_sid`.
pub fn windows_user_only_sddl(user_sid: &str) -> String {
    format!("D:P(A;;GRGW;;;{})", user_sid.trim())
}

/// Cross-platform single-instance guard held by the desktop GUI host process.
#[derive(Debug)]
pub struct SingleInstanceGuard {
    _inner: crate::unix_ipc::UnixSingleInstanceGuard,
}

/// Attempts to acquire the user-scoped single-instance advisory lock (`hogwatch.pid`).
///
/// Returns `Ok(Some(guard))` if acquired, or `Ok(None)` if another instance is already running.
pub fn try_acquire_single_instance() -> Result<Option<SingleInstanceGuard>, McpError> {
    let path = crate::unix_ipc::default_pid_file_path()?;
    try_acquire_single_instance_at(path)
}

/// Acquires a single-instance advisory lock at an explicit `pid_path` (for isolated tests on Unix).
pub fn try_acquire_single_instance_at(
    pid_path: impl AsRef<Path>,
) -> Result<Option<SingleInstanceGuard>, McpError> {
    Ok(crate::unix_ipc::try_acquire_single_instance_at(pid_path)?
        .map(|guard| SingleInstanceGuard { _inner: guard }))
}

/// Handle to the running local IPC server inside the HogWatch desktop app.
pub struct IpcServerHandle {
    inner: crate::unix_ipc::UnixIpcServerHandle,
}

impl IpcServerHandle {
    /// Starts the local `AF_UNIX` IPC server on the default user-scoped socket path.
    pub fn start_default(state: McpHostState) -> Result<Self, McpError> {
        let socket_path = crate::unix_ipc::default_unix_socket_path()?;
        Self::start_unix_at(socket_path, state)
    }

    /// Starts an `AF_UNIX` IPC server at an explicit `socket_path` (for isolated tests on Unix).
    pub fn start_unix_at(
        socket_path: impl AsRef<Path>,
        state: McpHostState,
    ) -> Result<Self, McpError> {
        Ok(Self {
            inner: crate::unix_ipc::UnixIpcServerHandle::start_at(socket_path, state)?,
        })
    }

    /// Returns the active Unix socket endpoint path.
    pub fn endpoint_label(&self) -> String {
        self.inner.socket_path().display().to_string()
    }

    /// Gracefully stops the IPC server and cleans up resources.
    pub fn shutdown(&mut self) {
        self.inner.shutdown();
    }
}

/// Client used by `--mcp` stdio bridge to forward `tools/call` envelopes to the running app.
#[derive(Debug, Clone)]
pub struct IpcClient {
    socket_path: PathBuf,
}

impl IpcClient {
    /// Creates an IPC client targeting the platform default user-scoped endpoint.
    pub fn default_client() -> Result<Self, McpError> {
        Ok(Self {
            socket_path: crate::unix_ipc::default_unix_socket_path()?,
        })
    }

    /// Creates an IPC client targeting an explicit `AF_UNIX` socket path (for isolated tests).
    pub fn unix_at(socket_path: impl AsRef<Path>) -> Self {
        Self {
            socket_path: socket_path.as_ref().to_path_buf(),
        }
    }

    /// Sends a [`WireEnvelope`] to the running desktop host and awaits its [`JsonRpcResponse`].
    pub fn send(&self, envelope: &WireEnvelope) -> Result<JsonRpcResponse, McpError> {
        crate::unix_ipc::call_unix_socket(&self.socket_path, envelope)
    }
}

/// Convenience wrapper to start the platform default IPC server.
pub fn start_ipc_server(state: McpHostState) -> Result<IpcServerHandle, McpError> {
    IpcServerHandle::start_default(state)
}
