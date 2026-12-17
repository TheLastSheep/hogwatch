//! Windows Named Pipe IPC server and client (`PIPE_REJECT_REMOTE_CLIENTS`, user-only DACL).

use std::ffi::c_void;
use std::mem::size_of;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use windows::core::{BOOL, PCWSTR};
use windows::Win32::Foundation::{
    GetLastError, ERROR_FILE_NOT_FOUND, ERROR_IO_PENDING, ERROR_PIPE_BUSY, ERROR_PIPE_CONNECTED,
    GENERIC_READ, GENERIC_WRITE, HANDLE, WAIT_OBJECT_0, WIN32_ERROR,
};
use windows::Win32::Security::{PSECURITY_DESCRIPTOR, SECURITY_ATTRIBUTES};
use windows::Win32::Storage::FileSystem::{
    CreateFileW, FlushFileBuffers, FILE_ATTRIBUTE_NORMAL, FILE_FLAG_FIRST_PIPE_INSTANCE,
    FILE_FLAG_OVERLAPPED, FILE_SHARE_NONE, OPEN_EXISTING, PIPE_ACCESS_DUPLEX,
};
use windows::Win32::System::Pipes::{
    ConnectNamedPipe, CreateNamedPipeW, DisconnectNamedPipe, WaitNamedPipeW, PIPE_READMODE_BYTE,
    PIPE_REJECT_REMOTE_CLIENTS, PIPE_TYPE_BYTE, PIPE_UNLIMITED_INSTANCES, PIPE_WAIT,
};
use windows::Win32::System::Threading::{CreateEventW, SetEvent, WaitForMultipleObjects, INFINITE};
use windows::Win32::System::IO::{CancelIoEx, GetOverlappedResult, OVERLAPPED};

use crate::error::McpError;
use crate::host::{dispatch_envelope, McpHostState};
use crate::ipc::{windows_pipe_name, windows_user_only_sddl};
use crate::protocol::{
    JsonRpcResponse, WireEnvelope, CLIENT_RECV_TIMEOUT_SECS, CLIENT_SEND_TIMEOUT_SECS,
    ERR_LINE_TOO_LONG, ERR_PARSE_ERROR, JSONRPC_INVALID_REQUEST, JSONRPC_PARSE_ERROR,
    MAX_CONCURRENT_CLIENTS, MAX_LINE_BYTES, SERVER_RECV_TIMEOUT_SECS, SERVER_SEND_TIMEOUT_SECS,
};
use crate::win_pipe_io::{
    create_user_only_sd, overlapped_read_line, overlapped_write_all, to_wide_null, OwnedHandle,
    PipeLine,
};

pub use crate::win_pipe_io::{
    current_user_sid_string, try_acquire_single_instance_mutex, WinSingleInstanceGuard,
};

/// Background Windows Named Pipe IPC server handle.
pub struct WinPipeServerHandle {
    pipe_name: String,
    shutdown: Arc<AtomicBool>,
    stop_event: Arc<OwnedHandle>,
    semaphore: Arc<PipeSemaphore>,
    active_pipes: Arc<Mutex<Vec<isize>>>,
    thread: Option<JoinHandle<()>>,
}

impl WinPipeServerHandle {
    /// Starts the Named Pipe server on `\\.\pipe\HogWatch-MCP-<USER_SID>` with user-only DACL.
    pub fn start_default(state: McpHostState) -> Result<Self, McpError> {
        let sid = current_user_sid_string()?;
        let pipe_name = windows_pipe_name(&sid);
        let sddl = windows_user_only_sddl(&sid);
        Self::start_with_sddl(pipe_name, &sddl, state)
    }

    fn start_with_sddl(
        pipe_name: String,
        sddl: &str,
        state: McpHostState,
    ) -> Result<Self, McpError> {
        let pipe_w = to_wide_null(&pipe_name);
        let sd = create_user_only_sd(sddl)?;
        let initial_pipe = create_pipe_instance(&pipe_w, sd.0, true)?;

        // SAFETY: Creates unnamed manual-reset event to abort `ConnectNamedPipe` cleanly.
        let stop_handle = unsafe { CreateEventW(None, true, false, PCWSTR::null()) }
            .map_err(|e| McpError::Transport(format!("CreateEventW failed: {e}")))?;
        let stop_event = Arc::new(OwnedHandle(stop_handle));
        let shutdown = Arc::new(AtomicBool::new(false));
        let semaphore = Arc::new(PipeSemaphore::new(MAX_CONCURRENT_CLIENTS));
        let active_pipes = Arc::new(Mutex::new(Vec::new()));

        let thread_stop = Arc::clone(&stop_event);
        let thread_shutdown = Arc::clone(&shutdown);
        let thread_sem = Arc::clone(&semaphore);
        let thread_active = Arc::clone(&active_pipes);
        let sddl_owned = sddl.to_string();
        let thread = std::thread::Builder::new()
            .name("hogwatch-mcp-win-pipe".to_string())
            .spawn(move || {
                run_pipe_accept_loop(
                    pipe_w,
                    sddl_owned,
                    initial_pipe,
                    state,
                    thread_shutdown,
                    thread_stop,
                    thread_sem,
                    thread_active,
                );
            })?;

        Ok(Self {
            pipe_name,
            shutdown,
            stop_event,
            semaphore,
            active_pipes,
            thread: Some(thread),
        })
    }

    /// Returns the Named Pipe path (`\\.\pipe\HogWatch-MCP-<USER_SID>`).
    pub fn pipe_name(&self) -> &str {
        &self.pipe_name
    }

    /// Signals the Named Pipe server to stop and waits for the acceptor thread to exit.
    pub fn shutdown(&mut self) {
        self.shutdown.store(true, Ordering::SeqCst);
        self.semaphore.close();
        // SAFETY: `stop_event` is an owned valid Win32 event handle.
        unsafe {
            let _ = SetEvent(self.stop_event.0);
        }
        // Cancel in-flight overlapped I/O on active client handles before `CloseHandle` can run.
        if let Ok(pipes) = self.active_pipes.lock() {
            for &raw in pipes.iter() {
                unsafe {
                    let _ = CancelIoEx(HANDLE(raw as *mut c_void), None);
                }
            }
        }
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
    }
}

impl Drop for WinPipeServerHandle {
    fn drop(&mut self) {
        self.shutdown();
    }
}

/// Connects to the user's Named Pipe (`\\.\pipe\HogWatch-MCP-<USER_SID>`) and sends one [`WireEnvelope`].
pub fn call_default_pipe(envelope: &WireEnvelope) -> Result<JsonRpcResponse, McpError> {
    let sid = current_user_sid_string()?;
    let pipe_name = windows_pipe_name(&sid);
    call_pipe(&pipe_name, envelope)
}

/// Connects to `pipe_name`, writes `envelope`, and reads one JSON-RPC response line.
pub fn call_pipe(pipe_name: &str, envelope: &WireEnvelope) -> Result<JsonRpcResponse, McpError> {
    let pipe_w = to_wide_null(pipe_name);
    let deadline = Instant::now() + Duration::from_secs(CLIENT_SEND_TIMEOUT_SECS);
    let handle = loop {
        // SAFETY: Opens existing local Named Pipe instance for overlapped duplex I/O.
        let res = unsafe {
            CreateFileW(
                PCWSTR(pipe_w.as_ptr()),
                GENERIC_READ.0 | GENERIC_WRITE.0,
                FILE_SHARE_NONE,
                None,
                OPEN_EXISTING,
                FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED,
                None,
            )
        };
        match res {
            Ok(h) => break OwnedHandle(h),
            Err(err) => {
                let code = WIN32_ERROR::from_error(&err);
                if code == Some(ERROR_FILE_NOT_FOUND) {
                    return Err(McpError::NotRunning);
                }
                if code == Some(ERROR_PIPE_BUSY) {
                    let rem_ms = deadline
                        .saturating_duration_since(Instant::now())
                        .as_millis()
                        .min(u128::from(u32::MAX)) as u32;
                    if rem_ms == 0 {
                        return Err(McpError::Timeout);
                    }
                    // SAFETY: `pipe_w` is NUL-terminated UTF-16.
                    let _ = unsafe { WaitNamedPipeW(PCWSTR(pipe_w.as_ptr()), rem_ms) };
                    continue;
                }
                return Err(McpError::Transport(format!("CreateFileW failed: {err}")));
            }
        }
    };

    let mut payload = serde_json::to_vec(envelope)?;
    payload.push(b'\n');
    overlapped_write_all(
        handle.0,
        &payload,
        Duration::from_secs(CLIENT_SEND_TIMEOUT_SECS),
    )?;
    let _ = unsafe { FlushFileBuffers(handle.0) };

    let line = overlapped_read_line(
        handle.0,
        MAX_LINE_BYTES,
        Duration::from_secs(CLIENT_RECV_TIMEOUT_SECS),
    )?;
    match line {
        PipeLine::TooLong => Err(McpError::LineTooLong),
        PipeLine::Eof => Err(McpError::Transport(
            "Named Pipe closed before response".to_string(),
        )),
        PipeLine::Line(bytes) => Ok(serde_json::from_slice(&bytes)?),
    }
}

struct SemaphoreState {
    permits: usize,
    closed: bool,
}

struct PipeSemaphore {
    state: Mutex<SemaphoreState>,
    cv: Condvar,
}

impl PipeSemaphore {
    fn new(limit: usize) -> Self {
        Self {
            state: Mutex::new(SemaphoreState {
                permits: limit,
                closed: false,
            }),
            cv: Condvar::new(),
        }
    }

    fn close(&self) {
        if let Ok(mut guard) = self.state.lock() {
            guard.closed = true;
            self.cv.notify_all();
        }
    }

    fn acquire(self: &Arc<Self>) -> Option<PipePermit> {
        let mut guard = self.state.lock().ok()?;
        while guard.permits == 0 && !guard.closed {
            guard = self.cv.wait(guard).ok()?;
        }
        if guard.closed {
            return None;
        }
        guard.permits -= 1;
        Some(PipePermit {
            sem: Arc::clone(self),
        })
    }
}

struct PipePermit {
    sem: Arc<PipeSemaphore>,
}

impl Drop for PipePermit {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.sem.state.lock() {
            guard.permits += 1;
            self.sem.cv.notify_one();
        }
    }
}

struct ActivePipeGuard {
    active_pipes: Arc<Mutex<Vec<isize>>>,
    raw_handle: isize,
}

impl ActivePipeGuard {
    fn register(active_pipes: Arc<Mutex<Vec<isize>>>, handle: HANDLE) -> Self {
        let raw_handle = handle.0 as isize;
        if let Ok(mut guard) = active_pipes.lock() {
            guard.push(raw_handle);
        }
        Self {
            active_pipes,
            raw_handle,
        }
    }
}

impl Drop for ActivePipeGuard {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.active_pipes.lock() {
            guard.retain(|&h| h != self.raw_handle);
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn run_pipe_accept_loop(
    pipe_w: Vec<u16>,
    sddl: String,
    mut current_pipe: OwnedHandle,
    state: McpHostState,
    shutdown: Arc<AtomicBool>,
    stop_event: Arc<OwnedHandle>,
    semaphore: Arc<PipeSemaphore>,
    active_pipes: Arc<Mutex<Vec<isize>>>,
) {
    let Ok(sd) = create_user_only_sd(&sddl) else {
        return;
    };

    while !shutdown.load(Ordering::SeqCst) {
        let connected = connect_named_pipe_overlapped(current_pipe.0, stop_event.0);
        if !connected || shutdown.load(Ordering::SeqCst) {
            break;
        }

        let Some(permit) = semaphore.acquire() else {
            break;
        };
        let next_pipe = match create_pipe_instance(&pipe_w, sd.0, false) {
            Ok(h) => h,
            Err(_) => break,
        };
        let client_pipe = std::mem::replace(&mut current_pipe, next_pipe);
        let st = state.clone();
        let active = Arc::clone(&active_pipes);
        let _ = std::thread::Builder::new()
            .name("hogwatch-mcp-pipe-client".to_string())
            .spawn(move || {
                let _permit = permit;
                handle_pipe_client(client_pipe, st, active);
            });
    }
}

fn handle_pipe_client(
    pipe: OwnedHandle,
    state: McpHostState,
    active_pipes: Arc<Mutex<Vec<isize>>>,
) {
    // Declare `_pipe_reg` AFTER `pipe` so `_pipe_reg` drops (unregistering under the mutex)
    // BEFORE `OwnedHandle` calls `CloseHandle`, avoiding handle-reuse ABA with `CancelIoEx`.
    let pipe = pipe;
    let _pipe_reg = ActivePipeGuard::register(active_pipes, pipe.0);
    let response = match overlapped_read_line(
        pipe.0,
        MAX_LINE_BYTES,
        Duration::from_secs(SERVER_RECV_TIMEOUT_SECS),
    ) {
        Ok(PipeLine::Eof) => return,
        Ok(PipeLine::TooLong) => {
            JsonRpcResponse::error(None, JSONRPC_INVALID_REQUEST, ERR_LINE_TOO_LONG)
        }
        Ok(PipeLine::Line(bytes)) => match serde_json::from_slice::<WireEnvelope>(&bytes) {
            Ok(env) => dispatch_envelope(&state, &env),
            Err(_) => JsonRpcResponse::error(None, JSONRPC_PARSE_ERROR, ERR_PARSE_ERROR),
        },
        Err(_) => return,
    };

    if let Ok(mut out) = serde_json::to_vec(&response) {
        out.push(b'\n');
        let _ = overlapped_write_all(pipe.0, &out, Duration::from_secs(SERVER_SEND_TIMEOUT_SECS));
        unsafe {
            let _ = FlushFileBuffers(pipe.0);
            let _ = DisconnectNamedPipe(pipe.0);
        }
    }
}

fn create_pipe_instance(
    pipe_w: &[u16],
    psd: PSECURITY_DESCRIPTOR,
    first_instance: bool,
) -> Result<OwnedHandle, McpError> {
    let sa = SECURITY_ATTRIBUTES {
        nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
        lpSecurityDescriptor: psd.0,
        bInheritHandle: BOOL(0),
    };
    let mut open_mode = PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED;
    if first_instance {
        open_mode |= FILE_FLAG_FIRST_PIPE_INSTANCE;
    }
    // SAFETY: Creates user-restricted byte-mode local Named Pipe rejecting remote clients.
    let handle = unsafe {
        CreateNamedPipeW(
            PCWSTR(pipe_w.as_ptr()),
            open_mode,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
            PIPE_UNLIMITED_INSTANCES,
            65_536,
            65_536,
            (SERVER_RECV_TIMEOUT_SECS * 1000) as u32,
            Some(&sa),
        )
    };
    if handle.is_invalid() {
        return Err(McpError::Transport(format!(
            "CreateNamedPipeW failed: {:?}",
            unsafe { GetLastError() }
        )));
    }
    Ok(OwnedHandle(handle))
}

fn connect_named_pipe_overlapped(pipe: HANDLE, stop_event: HANDLE) -> bool {
    let Ok(ev_handle) = (unsafe { CreateEventW(None, true, false, PCWSTR::null()) }) else {
        return false;
    };
    let ev = OwnedHandle(ev_handle);
    let mut ov = OVERLAPPED {
        hEvent: ev.0,
        ..Default::default()
    };

    // SAFETY: `ov` stays pinned in this stack frame until completion or cancellation.
    let res = unsafe { ConnectNamedPipe(pipe, Some(&mut ov)) };
    match res {
        Ok(()) => true,
        Err(err) if WIN32_ERROR::from_error(&err) == Some(ERROR_PIPE_CONNECTED) => true,
        Err(err) if WIN32_ERROR::from_error(&err) == Some(ERROR_IO_PENDING) => {
            let handles = [ev.0, stop_event];
            // SAFETY: Both event handles are valid for the duration of `WaitForMultipleObjects`.
            let wait = unsafe { WaitForMultipleObjects(&handles, false, INFINITE) };
            if wait == WAIT_OBJECT_0 {
                let mut dummy = 0_u32;
                unsafe { GetOverlappedResult(pipe, &ov, &mut dummy, false) }.is_ok()
            } else {
                unsafe {
                    let _ = CancelIoEx(pipe, Some(&ov));
                    let mut dummy = 0_u32;
                    let _ = GetOverlappedResult(pipe, &ov, &mut dummy, true);
                }
                false
            }
        }
        Err(_) => false,
    }
}
