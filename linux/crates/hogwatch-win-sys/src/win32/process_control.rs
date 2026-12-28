use std::mem::size_of;

use windows::Win32::Foundation::{
    ERROR_ACCESS_DENIED, ERROR_INVALID_PARAMETER, ERROR_NOT_SUPPORTED, ERROR_NO_MORE_ITEMS,
    WIN32_ERROR,
};
use windows::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Thread32First, Thread32Next, TH32CS_SNAPTHREAD, THREADENTRY32,
};
use windows::Win32::System::Threading::{
    OpenProcess, OpenThread, ProcessPowerThrottling, ResumeThread, SetPriorityClass,
    SetProcessInformation, SuspendThread, TerminateProcess, PROCESS_ACCESS_RIGHTS,
    PROCESS_CREATION_FLAGS, PROCESS_POWER_THROTTLING_CURRENT_VERSION,
    PROCESS_POWER_THROTTLING_EXECUTION_SPEED, PROCESS_POWER_THROTTLING_STATE,
    PROCESS_SET_INFORMATION, PROCESS_TERMINATE, THREAD_SUSPEND_RESUME,
};

use crate::error::WinSysError;
use crate::traits::nice_to_windows_priority;
use crate::win32::util::OwnedHandle;

fn open_process_checked(
    pid: u32,
    access: PROCESS_ACCESS_RIGHTS,
    op: &'static str,
) -> Result<OwnedHandle, WinSysError> {
    if pid == 0 || pid == 4 {
        return Err(WinSysError::AccessDenied(format!(
            "cannot modify protected kernel process {pid}"
        )));
    }
    // SAFETY: Standard Win32 OpenProcess call with explicit PID and access mask.
    let handle = unsafe { OpenProcess(access, false, pid) }.map_err(|err| {
        if let Some(code) = WIN32_ERROR::from_error(&err) {
            if code == ERROR_INVALID_PARAMETER {
                return WinSysError::ProcessNotFound(pid);
            }
            if code == ERROR_ACCESS_DENIED {
                return WinSysError::AccessDenied(format!("{op} on PID {pid}: {}", err.message()));
            }
        }
        WinSysError::from_windows_error(op, err)
    })?;
    Ok(OwnedHandle(handle))
}

/// Terminates a running process via `TerminateProcess`.
pub fn terminate_process(pid: u32) -> Result<(), WinSysError> {
    let handle = open_process_checked(pid, PROCESS_TERMINATE, "OpenProcess(TERMINATE)")?;
    // SAFETY: `handle` is an owned valid handle with `PROCESS_TERMINATE` access.
    unsafe { TerminateProcess(handle.0, 1) }
        .map_err(|e| WinSysError::from_windows_error("TerminateProcess", e))
}

/// Suspends all threads belonging to `pid` via Toolhelp32 thread snapshot.
pub fn suspend_process(pid: u32) -> Result<(), WinSysError> {
    toggle_process_threads(pid, true)
}

/// Resumes all threads belonging to `pid` via Toolhelp32 thread snapshot.
pub fn resume_process(pid: u32) -> Result<(), WinSysError> {
    toggle_process_threads(pid, false)
}

fn toggle_process_threads(pid: u32, suspend: bool) -> Result<(), WinSysError> {
    if pid == 0 || pid == 4 {
        return Err(WinSysError::AccessDenied(format!(
            "cannot suspend/resume protected kernel process {pid}"
        )));
    }
    // SAFETY: Captures system-wide thread snapshot; wrapped in `OwnedHandle`.
    let snap = OwnedHandle(
        unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0) }
            .map_err(|e| WinSysError::from_windows_error("CreateToolhelp32Snapshot", e))?,
    );

    let mut entry = THREADENTRY32 {
        dwSize: size_of::<THREADENTRY32>() as u32,
        ..Default::default()
    };
    let mut matched = 0_usize;
    let mut toggled = 0_usize;
    let mut last_err: Option<WinSysError> = None;

    // SAFETY: `snap.0` is a valid snapshot handle and `entry.dwSize` is initialized.
    if let Err(err) = unsafe { Thread32First(snap.0, &mut entry) } {
        if WIN32_ERROR::from_error(&err) == Some(ERROR_NO_MORE_ITEMS) {
            return Err(WinSysError::ProcessNotFound(pid));
        }
        return Err(WinSysError::from_windows_error("Thread32First", err));
    }

    loop {
        if entry.th32OwnerProcessID == pid {
            matched += 1;
            // SAFETY: Opening thread handle with suspend/resume access right.
            match unsafe { OpenThread(THREAD_SUSPEND_RESUME, false, entry.th32ThreadID) } {
                Ok(thread_raw) => {
                    let thread = OwnedHandle(thread_raw);
                    // SAFETY: Valid thread handle with `THREAD_SUSPEND_RESUME`.
                    let prev = unsafe {
                        if suspend {
                            SuspendThread(thread.0)
                        } else {
                            ResumeThread(thread.0)
                        }
                    };
                    if prev == u32::MAX {
                        let code = WIN32_ERROR::from_thread();
                        let op = if suspend {
                            "SuspendThread"
                        } else {
                            "ResumeThread"
                        };
                        last_err =
                            Some(WinSysError::win32(op, code.0, code.to_hresult().message()));
                    } else {
                        toggled += 1;
                    }
                }
                Err(err) => {
                    last_err = Some(WinSysError::from_windows_error("OpenThread", err));
                }
            }
        }
        entry.dwSize = size_of::<THREADENTRY32>() as u32;
        // SAFETY: Advancing enumeration within the valid thread snapshot.
        if let Err(err) = unsafe { Thread32Next(snap.0, &mut entry) } {
            if WIN32_ERROR::from_error(&err) == Some(ERROR_NO_MORE_ITEMS) {
                break;
            }
            return Err(WinSysError::from_windows_error("Thread32Next", err));
        }
    }

    if matched == 0 {
        return Err(WinSysError::ProcessNotFound(pid));
    }
    if toggled == 0 {
        return Err(last_err.unwrap_or(WinSysError::ProcessNotFound(pid)));
    }
    Ok(())
}

/// Maps POSIX `nice` (`-20..=20`) into a Win32 priority class and calls `SetPriorityClass`.
pub fn set_process_priority(pid: u32, nice: i8) -> Result<(), WinSysError> {
    let handle = open_process_checked(pid, PROCESS_SET_INFORMATION, "OpenProcess(SET_INFO)")?;
    let class = nice_to_windows_priority(nice);
    // SAFETY: Valid handle with `PROCESS_SET_INFORMATION` and valid priority class flag.
    unsafe { SetPriorityClass(handle.0, PROCESS_CREATION_FLAGS(class.as_win32_flag())) }
        .map_err(|e| WinSysError::from_windows_error("SetPriorityClass", e))
}

/// Enables or disables Windows 11 EcoQoS (`PROCESS_POWER_THROTTLING_EXECUTION_SPEED`).
pub fn set_process_efficiency_mode(pid: u32, enabled: bool) -> Result<(), WinSysError> {
    let handle = open_process_checked(pid, PROCESS_SET_INFORMATION, "OpenProcess(SET_INFO)")?;
    let mask = if enabled {
        PROCESS_POWER_THROTTLING_EXECUTION_SPEED
    } else {
        0
    };
    let state = PROCESS_POWER_THROTTLING_STATE {
        Version: PROCESS_POWER_THROTTLING_CURRENT_VERSION,
        ControlMask: PROCESS_POWER_THROTTLING_EXECUTION_SPEED,
        StateMask: mask,
    };
    // SAFETY: `state` is initialized with `Version` and exact struct size.
    unsafe {
        SetProcessInformation(
            handle.0,
            ProcessPowerThrottling,
            (&state as *const PROCESS_POWER_THROTTLING_STATE).cast(),
            size_of::<PROCESS_POWER_THROTTLING_STATE>() as u32,
        )
    }
    .map_err(|err| {
        if matches!(
            WIN32_ERROR::from_error(&err),
            Some(ERROR_INVALID_PARAMETER | ERROR_NOT_SUPPORTED)
        ) {
            return WinSysError::Unsupported(
                "ProcessPowerThrottling (EcoQoS) requires Windows 10 1709+ or Windows 11"
                    .to_string(),
            );
        }
        WinSysError::from_windows_error("SetProcessInformation(PowerThrottling)", err)
    })
}
