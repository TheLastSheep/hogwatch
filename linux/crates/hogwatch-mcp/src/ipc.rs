//! Cross-platform IPC facade, Windows pipe/mutex/SDDL naming helpers, and single-instance lock.

#[cfg(not(windows))]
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
    #[cfg(windows)]
    _inner: crate::win_pipe::WinSingleInstanceGuard,
    #[cfg(not(windows))]
    _inner: crate::unix_ipc::UnixSingleInstanceGuard,
}

/// Attempts to acquire the user-scoped single-instance lock (`Local\HogWatch-SingleInstance-<USER_SID>`
/// on Windows, `hogwatch.pid` advisory lock on Unix).
///
/// Returns `Ok(Some(guard))` if acquired, or `Ok(None)` if another instance is already running.
pub fn try_acquire_single_instance() -> Result<Option<SingleInstanceGuard>, McpError> {
    #[cfg(windows)]
    {
        Ok(crate::win_pipe::try_acquire_single_instance_mutex()?
            .map(|guard| SingleInstanceGuard { _inner: guard }))
    }
    #[cfg(not(windows))]
    {
        let path = crate::unix_ipc::default_pid_file_path()?;
        try_acquire_single_instance_at(path)
    }
}

/// Acquires a single-instance advisory lock at an explicit `pid_path` (for isolated tests on Unix).
#[cfg(not(windows))]
pub fn try_acquire_single_instance_at(
    pid_path: impl AsRef<Path>,
) -> Result<Option<SingleInstanceGuard>, McpError> {
    Ok(crate::unix_ipc::try_acquire_single_instance_at(pid_path)?
        .map(|guard| SingleInstanceGuard { _inner: guard }))
}

/// Handle to the running local IPC server inside the HogWatch desktop app.
pub struct IpcServerHandle {
    #[cfg(windows)]
    inner: crate::win_pipe::WinPipeServerHandle,
    #[cfg(not(windows))]
    inner: crate::unix_ipc::UnixIpcServerHandle,
}

impl IpcServerHandle {
    /// Starts the local IPC server on the platform default endpoint (`\\.\pipe\HogWatch-MCP-<USER_SID>`
    /// on Windows, `~/Library/Application Support/HogWatch/mcp.sock` on macOS/Unix).
    pub fn start_default(state: McpHostState) -> Result<Self, McpError> {
        #[cfg(windows)]
        {
            Ok(Self {
                inner: crate::win_pipe::WinPipeServerHandle::start_default(state)?,
            })
        }
        #[cfg(not(windows))]
        {
            let socket_path = crate::unix_ipc::default_unix_socket_path()?;
            Self::start_unix_at(socket_path, state)
        }
    }

    /// Starts an `AF_UNIX` IPC server at an explicit `socket_path` (for isolated tests on Unix).
    #[cfg(not(windows))]
    pub fn start_unix_at(
        socket_path: impl AsRef<Path>,
        state: McpHostState,
    ) -> Result<Self, McpError> {
        Ok(Self {
            inner: crate::unix_ipc::UnixIpcServerHandle::start_at(socket_path, state)?,
        })
    }

    /// Returns the active endpoint identifier (Named Pipe path on Windows, socket path on Unix).
    pub fn endpoint_label(&self) -> String {
        #[cfg(windows)]
        {
            self.inner.pipe_name().to_string()
        }
        #[cfg(not(windows))]
        {
            self.inner.socket_path().display().to_string()
        }
    }

    /// Gracefully stops the IPC server and cleans up resources.
    pub fn shutdown(&mut self) {
        self.inner.shutdown();
    }
}

/// Client used by `--mcp` stdio bridge to forward `tools/call` envelopes to the running app.
#[derive(Debug, Clone)]
pub struct IpcClient {
    #[cfg(not(windows))]
    socket_path: PathBuf,
    #[cfg(windows)]
    pipe_name: Option<String>,
}

impl IpcClient {
    /// Creates an IPC client targeting the platform default user-scoped endpoint.
    pub fn default_client() -> Result<Self, McpError> {
        #[cfg(windows)]
        {
            let sid = crate::win_pipe::current_user_sid_string()?;
            Ok(Self {
                pipe_name: Some(windows_pipe_name(&sid)),
            })
        }
        #[cfg(not(windows))]
        {
            Ok(Self {
                socket_path: crate::unix_ipc::default_unix_socket_path()?,
            })
        }
    }

    /// Creates an IPC client targeting an explicit `AF_UNIX` socket path (for isolated tests).
    #[cfg(not(windows))]
    pub fn unix_at(socket_path: impl AsRef<Path>) -> Self {
        Self {
            socket_path: socket_path.as_ref().to_path_buf(),
        }
    }

    /// Sends a [`WireEnvelope`] to the running desktop host and awaits its [`JsonRpcResponse`].
    pub fn send(&self, envelope: &WireEnvelope) -> Result<JsonRpcResponse, McpError> {
        #[cfg(windows)]
        {
            match &self.pipe_name {
                Some(name) => crate::win_pipe::call_pipe(name, envelope),
                None => crate::win_pipe::call_default_pipe(envelope),
            }
        }
        #[cfg(not(windows))]
        {
            crate::unix_ipc::call_unix_socket(&self.socket_path, envelope)
        }
    }
}

/// Convenience wrapper to start the platform default IPC server.
pub fn start_ipc_server(state: McpHostState) -> Result<IpcServerHandle, McpError> {
    IpcServerHandle::start_default(state)
}
