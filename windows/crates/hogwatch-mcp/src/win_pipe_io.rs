//! Win32 RAII handles, SID/SDDL security helpers, single-instance Mutex, and overlapped pipe I/O.

use std::mem::size_of;
use std::time::{Duration, Instant};

use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{
    CloseHandle, GetLastError, LocalFree, ERROR_ALREADY_EXISTS, ERROR_BROKEN_PIPE,
    ERROR_IO_PENDING, ERROR_NO_DATA, HANDLE, HLOCAL, WAIT_OBJECT_0, WAIT_TIMEOUT, WIN32_ERROR,
};
use windows::Win32::Security::Authorization::{
    ConvertSidToStringSidW, ConvertStringSecurityDescriptorToSecurityDescriptorW, SDDL_REVISION_1,
};
use windows::Win32::Security::{
    GetTokenInformation, TokenUser, PSECURITY_DESCRIPTOR, TOKEN_QUERY, TOKEN_USER,
};
use windows::Win32::Storage::FileSystem::{ReadFile, WriteFile};
use windows::Win32::System::Threading::{
    CreateEventW, CreateMutexW, GetCurrentProcess, OpenProcessToken, WaitForSingleObject,
};
use windows::Win32::System::IO::{CancelIoEx, GetOverlappedResult, OVERLAPPED};

use crate::error::McpError;
use crate::ipc::windows_instance_mutex_name;

pub(crate) struct OwnedHandle(pub HANDLE);

// SAFETY: Exclusively owned Win32 kernel handles (mutex, event, pipe) may be sent and closed
// across threads safely.
unsafe impl Send for OwnedHandle {}
// SAFETY: Shared references to `OwnedHandle` do not mutate interior state without Win32 kernel sync.
unsafe impl Sync for OwnedHandle {}

impl Drop for OwnedHandle {
    fn drop(&mut self) {
        if !self.0.is_invalid() {
            // SAFETY: `self.0` is an exclusively owned valid Win32 handle.
            unsafe {
                let _ = CloseHandle(self.0);
            }
        }
    }
}

pub(crate) struct OwnedSecurityDescriptor(pub PSECURITY_DESCRIPTOR);

impl Drop for OwnedSecurityDescriptor {
    fn drop(&mut self) {
        if !self.0 .0.is_null() {
            // SAFETY: Allocated by `ConvertStringSecurityDescriptorToSecurityDescriptorW`.
            unsafe {
                let _ = LocalFree(Some(HLOCAL(self.0 .0)));
            }
        }
    }
}

struct OwnedLocalPwstr(PWSTR);

impl Drop for OwnedLocalPwstr {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // SAFETY: Allocated by `ConvertSidToStringSidW`.
            unsafe {
                let _ = LocalFree(Some(HLOCAL(self.0 .0.cast())));
            }
        }
    }
}

/// RAII single-instance mutex guard (`Local\HogWatch-SingleInstance-<USER_SID>`).
pub struct WinSingleInstanceGuard {
    _mutex: OwnedHandle,
}

impl std::fmt::Debug for WinSingleInstanceGuard {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("WinSingleInstanceGuard").finish()
    }
}

/// Resolves the current process user SID string (e.g. `S-1-5-21-...`).
pub fn current_user_sid_string() -> Result<String, McpError> {
    let mut raw_tok = HANDLE::default();
    // SAFETY: Opens current process token for read-only `TokenUser` query.
    unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut raw_tok) }
        .map_err(|e| McpError::Transport(format!("OpenProcessToken failed: {e}")))?;
    let tok = OwnedHandle(raw_tok);

    let mut needed = 0_u32;
    let _ = unsafe { GetTokenInformation(tok.0, TokenUser, None, 0, &mut needed) };
    if needed < size_of::<TOKEN_USER>() as u32 {
        return Err(McpError::Transport(
            "GetTokenInformation returned invalid buffer size".to_string(),
        ));
    }

    let word_count = (needed as usize).max(1).div_ceil(size_of::<u64>());
    let mut buf = vec![0_u64; word_count];
    // SAFETY: Buffer size is 8-byte aligned and holds at least `needed` bytes.
    unsafe {
        GetTokenInformation(
            tok.0,
            TokenUser,
            Some(buf.as_mut_ptr().cast()),
            needed,
            &mut needed,
        )
    }
    .map_err(|e| McpError::Transport(format!("GetTokenInformation(TokenUser) failed: {e}")))?;

    // SAFETY: `buf` is 8-byte aligned and contains a valid `TOKEN_USER` structure.
    let token_user = unsafe { &*buf.as_ptr().cast::<TOKEN_USER>() };
    let mut raw_sid = PWSTR::null();
    // SAFETY: `token_user.User.Sid` points inside `buf` and remains valid for this call.
    unsafe { ConvertSidToStringSidW(token_user.User.Sid, &mut raw_sid) }
        .map_err(|e| McpError::Transport(format!("ConvertSidToStringSidW failed: {e}")))?;
    let sid_guard = OwnedLocalPwstr(raw_sid);

    // SAFETY: `ConvertSidToStringSidW` produced a NUL-terminated UTF-16 SID string.
    let wide = unsafe { sid_guard.0.as_wide() };
    Ok(String::from_utf16_lossy(wide))
}

/// Attempts to acquire the per-user single-instance Mutex (`Local\HogWatch-SingleInstance-<USER_SID>`).
pub fn try_acquire_single_instance_mutex() -> Result<Option<WinSingleInstanceGuard>, McpError> {
    let sid = current_user_sid_string()?;
    let mutex_name = windows_instance_mutex_name(&sid);
    let wide = to_wide_null(&mutex_name);

    // SAFETY: NUL-terminated local-session mutex name.
    let handle = unsafe { CreateMutexW(None, false, PCWSTR(wide.as_ptr())) }
        .map_err(|e| McpError::Transport(format!("CreateMutexW failed: {e}")))?;
    let owned = OwnedHandle(handle);
    // SAFETY: Reading thread-local last error immediately after `CreateMutexW`.
    if unsafe { GetLastError() } == ERROR_ALREADY_EXISTS {
        return Ok(None);
    }
    Ok(Some(WinSingleInstanceGuard { _mutex: owned }))
}

pub(crate) fn create_user_only_sd(sddl: &str) -> Result<OwnedSecurityDescriptor, McpError> {
    let sddl_w = to_wide_null(sddl);
    let mut psd = PSECURITY_DESCRIPTOR::default();
    // SAFETY: Converts `D:P(A;;GRGW;;;<USER_SID>)` SDDL string into a Win32 security descriptor.
    unsafe {
        ConvertStringSecurityDescriptorToSecurityDescriptorW(
            PCWSTR(sddl_w.as_ptr()),
            SDDL_REVISION_1,
            &mut psd,
            None,
        )
    }
    .map_err(|e| {
        McpError::Transport(format!(
            "ConvertStringSecurityDescriptorToSecurityDescriptorW failed: {e}"
        ))
    })?;
    Ok(OwnedSecurityDescriptor(psd))
}

pub(crate) fn to_wide_null(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

pub(crate) enum PipeLine {
    Eof,
    Line(Vec<u8>),
    TooLong,
}

pub(crate) fn overlapped_read_line(
    handle: HANDLE,
    max_bytes: usize,
    timeout: Duration,
) -> Result<PipeLine, McpError> {
    let deadline = Instant::now() + timeout;
    let mut out = Vec::new();
    let mut chunk = [0_u8; 4096];
    let mut exceeded = false;

    loop {
        let rem_ms = remaining_millis(deadline)?;
        let n = overlapped_read_chunk(handle, &mut chunk, rem_ms)?;
        if n == 0 {
            return if exceeded {
                Ok(PipeLine::TooLong)
            } else if out.is_empty() {
                Ok(PipeLine::Eof)
            } else {
                Ok(PipeLine::Line(out))
            };
        }

        let slice = &chunk[..n];
        if let Some(nl_idx) = slice.iter().position(|&b| b == b'\n') {
            if exceeded || out.len() + nl_idx > max_bytes {
                return Ok(PipeLine::TooLong);
            }
            out.extend_from_slice(&slice[..nl_idx]);
            return Ok(PipeLine::Line(out));
        }

        if !exceeded {
            if out.len() + slice.len() > max_bytes {
                out.clear();
                exceeded = true;
            } else {
                out.extend_from_slice(slice);
            }
        }
    }
}

fn overlapped_read_chunk(
    handle: HANDLE,
    buf: &mut [u8],
    timeout_ms: u32,
) -> Result<usize, McpError> {
    let ev_raw = unsafe { CreateEventW(None, true, false, PCWSTR::null()) }
        .map_err(|e| McpError::Transport(format!("CreateEventW failed: {e}")))?;
    let ev = OwnedHandle(ev_raw);
    let mut ov = OVERLAPPED {
        hEvent: ev.0,
        ..Default::default()
    };
    let mut read_bytes = 0_u32;

    let res = unsafe { ReadFile(handle, Some(buf), Some(&mut read_bytes), Some(&mut ov)) };
    match res {
        Ok(()) => Ok(read_bytes as usize),
        Err(err) => {
            let code = WIN32_ERROR::from_error(&err);
            if matches!(code, Some(ERROR_BROKEN_PIPE | ERROR_NO_DATA)) {
                return Ok(0);
            }
            if code != Some(ERROR_IO_PENDING) {
                return Err(McpError::Transport(format!("ReadFile failed: {err}")));
            }
            wait_overlapped(handle, ev.0, &mut ov, &mut read_bytes, timeout_ms, "read").or_else(
                |e| match e {
                    McpError::Transport(_) if is_pipe_closed_last_error() => Ok(0),
                    other => Err(other),
                },
            )
        }
    }
}

pub(crate) fn overlapped_write_all(
    handle: HANDLE,
    data: &[u8],
    timeout: Duration,
) -> Result<(), McpError> {
    let deadline = Instant::now() + timeout;
    let mut offset = 0_usize;

    while offset < data.len() {
        let rem_ms = remaining_millis(deadline)?;
        let ev_raw = unsafe { CreateEventW(None, true, false, PCWSTR::null()) }
            .map_err(|e| McpError::Transport(format!("CreateEventW failed: {e}")))?;
        let ev = OwnedHandle(ev_raw);
        let mut ov = OVERLAPPED {
            hEvent: ev.0,
            ..Default::default()
        };
        let mut written = 0_u32;

        let res = unsafe {
            WriteFile(
                handle,
                Some(&data[offset..]),
                Some(&mut written),
                Some(&mut ov),
            )
        };
        let step = match res {
            Ok(()) => written as usize,
            Err(err) if WIN32_ERROR::from_error(&err) == Some(ERROR_IO_PENDING) => {
                wait_overlapped(handle, ev.0, &mut ov, &mut written, rem_ms, "write")?
            }
            Err(err) => return Err(McpError::Transport(format!("WriteFile failed: {err}"))),
        };
        if step == 0 {
            return Err(McpError::Transport(
                "Named Pipe write made zero progress".to_string(),
            ));
        }
        offset += step;
    }
    Ok(())
}

fn wait_overlapped(
    handle: HANDLE,
    event: HANDLE,
    ov: &mut OVERLAPPED,
    transferred: &mut u32,
    timeout_ms: u32,
    op: &str,
) -> Result<usize, McpError> {
    let wait = unsafe { WaitForSingleObject(event, timeout_ms) };
    if wait == WAIT_TIMEOUT {
        unsafe {
            let _ = CancelIoEx(handle, Some(ov));
            let mut cancelled_bytes = 0_u32;
            let _ = GetOverlappedResult(handle, ov, &mut cancelled_bytes, true);
        }
        return Err(McpError::Timeout);
    }
    if wait != WAIT_OBJECT_0 {
        unsafe {
            let _ = CancelIoEx(handle, Some(ov));
            let mut cancelled_bytes = 0_u32;
            let _ = GetOverlappedResult(handle, ov, &mut cancelled_bytes, true);
        }
        return Err(McpError::Transport(format!(
            "WaitForSingleObject failed during pipe {op}"
        )));
    }
    unsafe { GetOverlappedResult(handle, ov, transferred, false) }
        .map(|()| *transferred as usize)
        .map_err(|e| McpError::Transport(format!("GetOverlappedResult({op}) failed: {e}")))
}

fn remaining_millis(deadline: Instant) -> Result<u32, McpError> {
    let rem = deadline
        .saturating_duration_since(Instant::now())
        .as_millis()
        .min(u128::from(u32::MAX)) as u32;
    if rem == 0 {
        Err(McpError::Timeout)
    } else {
        Ok(rem)
    }
}

fn is_pipe_closed_last_error() -> bool {
    let err = unsafe { GetLastError() };
    matches!(err, ERROR_BROKEN_PIPE | ERROR_NO_DATA)
}
