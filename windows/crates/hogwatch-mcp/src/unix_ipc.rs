//! Non-Windows `AF_UNIX` stream socket IPC bridge and lockfile single-instance guard.

use std::fs::{self, File, OpenOptions, TryLockError};
use std::io::{self, BufReader, ErrorKind, Write};
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::os::unix::net::{UnixListener as StdUnixListener, UnixStream as StdUnixStream};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread::JoinHandle;
use std::time::Duration;

use directories::BaseDirs;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader as TokioBufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::{watch, Semaphore};

use crate::error::McpError;
use crate::host::{dispatch_envelope, McpHostState};
use crate::protocol::{
    JsonRpcResponse, WireEnvelope, CLIENT_RECV_TIMEOUT_SECS, CLIENT_SEND_TIMEOUT_SECS,
    ERR_LINE_TOO_LONG, ERR_PARSE_ERROR, JSONRPC_INVALID_REQUEST, JSONRPC_PARSE_ERROR,
    MAX_CONCURRENT_CLIENTS, MAX_LINE_BYTES, SERVER_RECV_TIMEOUT_SECS, SERVER_SEND_TIMEOUT_SECS,
};
use crate::stdio::{read_bounded_line, BoundedLine};

/// Resolves `~/Library/Application Support/HogWatch/mcp.sock` (or XDG data dir on Linux).
pub fn default_unix_socket_path() -> Result<PathBuf, McpError> {
    let base = BaseDirs::new().ok_or(McpError::NoDefaultDataDir)?;
    Ok(base.data_local_dir().join("HogWatch").join("mcp.sock"))
}

/// Resolves `~/Library/Application Support/HogWatch/hogwatch.pid` (or XDG data dir on Linux).
pub fn default_pid_file_path() -> Result<PathBuf, McpError> {
    let base = BaseDirs::new().ok_or(McpError::NoDefaultDataDir)?;
    Ok(base.data_local_dir().join("HogWatch").join("hogwatch.pid"))
}

/// RAII lockfile guard enforcing single desktop instance on Unix/macOS hosts.
#[derive(Debug)]
pub struct UnixSingleInstanceGuard {
    _file: File,
}

/// Attempts to acquire the user-scoped single-instance lock at `pid_path` (`0700` dir, `0600` file).
pub fn try_acquire_single_instance_at(
    pid_path: impl AsRef<Path>,
) -> Result<Option<UnixSingleInstanceGuard>, McpError> {
    let path = pid_path.as_ref();
    ensure_secure_parent_dir(path)?;
    let mut file = OpenOptions::new()
        .create(true)
        .read(true)
        .write(true)
        .truncate(false)
        .open(path)?;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;

    match file.try_lock() {
        Ok(()) => {
            file.set_len(0)?;
            writeln!(file, "{}", std::process::id())?;
            file.flush()?;
            Ok(Some(UnixSingleInstanceGuard { _file: file }))
        }
        Err(TryLockError::WouldBlock) => Ok(None),
        Err(TryLockError::Error(err)) => Err(McpError::Io(err)),
    }
}

/// Background `AF_UNIX` IPC server handle with clean drop/shutdown.
pub struct UnixIpcServerHandle {
    socket_path: PathBuf,
    shutdown_tx: watch::Sender<bool>,
    thread: Option<JoinHandle<()>>,
}

impl UnixIpcServerHandle {
    /// Starts an `AF_UNIX` `0600` stream socket server at `socket_path` with `MAX_CONCURRENT_CLIENTS = 8`
    /// and effective-UID peer verification.
    pub fn start_at(socket_path: impl AsRef<Path>, state: McpHostState) -> Result<Self, McpError> {
        let path = socket_path.as_ref().to_path_buf();
        ensure_secure_parent_dir(&path)?;
        clean_stale_socket(&path)?;

        let std_listener = StdUnixListener::bind(&path)?;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
        let expected_uid = fs::metadata(&path)?.uid();
        std_listener.set_nonblocking(true)?;

        let (shutdown_tx, shutdown_rx) = watch::channel(false);
        let thread_path = path.clone();
        let thread = std::thread::Builder::new()
            .name("hogwatch-mcp-unix-ipc".to_string())
            .spawn(move || {
                run_server_runtime(std_listener, expected_uid, state, shutdown_rx);
                let _ = fs::remove_file(&thread_path);
            })?;

        Ok(Self {
            socket_path: path,
            shutdown_tx,
            thread: Some(thread),
        })
    }

    /// Returns the filesystem path of the bound socket.
    pub fn socket_path(&self) -> &Path {
        &self.socket_path
    }

    /// Signals the IPC server to stop and joins its worker thread.
    pub fn shutdown(&mut self) {
        let _ = self.shutdown_tx.send(true);
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
        let _ = fs::remove_file(&self.socket_path);
    }
}

impl Drop for UnixIpcServerHandle {
    fn drop(&mut self) {
        self.shutdown();
    }
}

/// Sends one [`WireEnvelope`] to the Unix IPC server and reads the [`JsonRpcResponse`].
pub fn call_unix_socket(
    socket_path: &Path,
    envelope: &WireEnvelope,
) -> Result<JsonRpcResponse, McpError> {
    let mut stream = match StdUnixStream::connect(socket_path) {
        Ok(s) => s,
        Err(err)
            if matches!(
                err.kind(),
                ErrorKind::NotFound | ErrorKind::ConnectionRefused
            ) =>
        {
            return Err(McpError::NotRunning);
        }
        Err(err) => return Err(McpError::Io(err)),
    };

    stream.set_write_timeout(Some(Duration::from_secs(CLIENT_SEND_TIMEOUT_SECS)))?;
    stream.set_read_timeout(Some(Duration::from_secs(CLIENT_RECV_TIMEOUT_SECS)))?;

    let mut payload = serde_json::to_vec(envelope)?;
    payload.push(b'\n');
    stream.write_all(&payload).map_err(map_timeout_io)?;
    stream.flush().map_err(map_timeout_io)?;

    let mut reader = BufReader::new(stream);
    match read_bounded_line(&mut reader, MAX_LINE_BYTES).map_err(map_timeout_io)? {
        BoundedLine::Eof => Err(McpError::Transport(
            "IPC server closed connection before sending a response".to_string(),
        )),
        BoundedLine::TooLong => Err(McpError::LineTooLong),
        BoundedLine::Line(bytes) => Ok(serde_json::from_slice(&bytes)?),
    }
}

fn ensure_secure_parent_dir(path: &Path) -> Result<(), McpError> {
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent)?;
        fs::set_permissions(parent, fs::Permissions::from_mode(0o700))?;
    }
    Ok(())
}

fn clean_stale_socket(path: &Path) -> Result<(), McpError> {
    if !path.exists() {
        return Ok(());
    }
    match StdUnixStream::connect(path) {
        Ok(_) => Err(McpError::Transport(format!(
            "IPC socket already active at {}",
            path.display()
        ))),
        Err(_) => {
            let _ = fs::remove_file(path);
            Ok(())
        }
    }
}

fn map_timeout_io(err: io::Error) -> McpError {
    if matches!(err.kind(), ErrorKind::TimedOut | ErrorKind::WouldBlock) {
        McpError::Timeout
    } else {
        McpError::Io(err)
    }
}

fn run_server_runtime(
    std_listener: StdUnixListener,
    expected_uid: u32,
    state: McpHostState,
    mut shutdown_rx: watch::Receiver<bool>,
) {
    let Ok(rt) = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
    else {
        return;
    };

    rt.block_on(async move {
        let Ok(listener) = UnixListener::from_std(std_listener) else {
            return;
        };
        let semaphore = Arc::new(Semaphore::new(MAX_CONCURRENT_CLIENTS));

        loop {
            if *shutdown_rx.borrow() {
                break;
            }
            tokio::select! {
                _ = shutdown_rx.changed() => {
                    if *shutdown_rx.borrow() {
                        break;
                    }
                }
                accepted = listener.accept() => {
                    let Ok((stream, _)) = accepted else {
                        continue;
                    };
                    let sem = Arc::clone(&semaphore);
                    let st = state.clone();
                    tokio::spawn(async move {
                        let Ok(_permit) = sem.acquire_owned().await else {
                            return;
                        };
                        let _ = handle_client(stream, expected_uid, st).await;
                    });
                }
            }
        }
    });
}

async fn handle_client(
    stream: UnixStream,
    expected_uid: u32,
    state: McpHostState,
) -> Result<(), McpError> {
    let peer = stream.peer_cred()?;
    if peer.uid() != expected_uid {
        return Err(McpError::UnauthorizedPeer);
    }

    let (read_half, mut write_half) = stream.into_split();
    let mut reader = TokioBufReader::new(read_half);

    let read_res = tokio::time::timeout(
        Duration::from_secs(SERVER_RECV_TIMEOUT_SECS),
        read_bounded_async_line(&mut reader, MAX_LINE_BYTES),
    )
    .await
    .map_err(|_| McpError::Timeout)??;

    let response = match read_res {
        BoundedLine::Eof => return Ok(()),
        BoundedLine::TooLong => {
            JsonRpcResponse::error(None, JSONRPC_INVALID_REQUEST, ERR_LINE_TOO_LONG)
        }
        BoundedLine::Line(bytes) => match serde_json::from_slice::<WireEnvelope>(&bytes) {
            Ok(envelope) => dispatch_envelope(&state, &envelope),
            Err(_) => JsonRpcResponse::error(None, JSONRPC_PARSE_ERROR, ERR_PARSE_ERROR),
        },
    };

    let mut out = serde_json::to_vec(&response)?;
    out.push(b'\n');
    tokio::time::timeout(Duration::from_secs(SERVER_SEND_TIMEOUT_SECS), async {
        write_half.write_all(&out).await?;
        write_half.flush().await
    })
    .await
    .map_err(|_| McpError::Timeout)??;

    Ok(())
}

async fn read_bounded_async_line<R: AsyncBufReadExt + Unpin>(
    reader: &mut R,
    max_bytes: usize,
) -> io::Result<BoundedLine> {
    let mut buf = Vec::new();
    loop {
        let available = reader.fill_buf().await?;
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
            while !reader.fill_buf().await?.is_empty() {
                let avail = reader.fill_buf().await?;
                if let Some(nl_idx) = avail.iter().position(|&b| b == b'\n') {
                    reader.consume(nl_idx + 1);
                    break;
                }
                let len = avail.len();
                reader.consume(len);
            }
            return Ok(BoundedLine::TooLong);
        }
        buf.extend_from_slice(available);
        reader.consume(chunk_len);
    }
}
